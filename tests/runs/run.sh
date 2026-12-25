#!/usr/bin/env bash
# The runs cases (#332): `add` appends one run row to a RUNS.tsv with its numbers from session-tokens
# (every allowed result word, a header in another order, no header, a free-text result refused, a missing
# transcript refused, the same session and role twice refused, an assistant twice allowed, CRLF and a BOM
# kept, a file without a final newline, a subagent row `--in <parent>`), and `check` lists the project's
# finished sessions with no row (another folder, the coordinator's own session, an assistant, a working
# session and a logged one never listed; a worktree outside the root listed; --since; ALL LOGGED; a failed
# listing), reading only. Fixture transcripts in a temporary config folder (CLAUDE_CONFIG_DIR, never the
# real ~/.claude) and a stub `claude` first on PATH (the real claude is never called).
#   tests/runs/run.sh sh                 # scripts/runs.sh, with the bash running this file (Git Bash on Windows)
# Exit 1 if any case fails. runs.ps1 is a shim over the .sh (#705): tests/check-shims/run.sh.
#
# Access points the script implements as written here (#332):
#   runs.sh  add --log <RUNS.tsv> --session <id> --task <n> --role <role> --kind <kind> --model <m>
#                --effort <e> --estimate <cost|-> --estimate-time <t|-> --result <word> [--date <YYYY-MM-DD>]
#   runs.sh  add --log <RUNS.tsv> --in <parent> --tokens <n> --task … --result <word> [--date …]
#                (a subagent row: no --session)
#   runs.sh  check --log <RUNS.tsv> --root <project root> [--self <sessionId>] [--since <YYYY-MM-DD>]
#   runs.ps1 add|check (the first argument) with -Log -Session -Task -Role -Kind -Model -Effort -Estimate
#            -EstimateTime -Result -Date -In -Tokens -Root -Self -Since (each --x-y as -XY)
#   add: the row's cells by the file's header (a first line whose fields include `date` and `role`), else
#     CORE §7's order: date task role kind model effort estimate tokens cost result start wall active wait
#     estimate_time. tokens = the `total` line's number of `scripts/session-tokens <id>` (the same config
#     folder, CLAUDE_CONFIG_DIR); cost = its `cost` line's number (a leading `$` optional, words after it
#     allowed); start / wall / active = its `time` line's start= / wall= / active= (minutes, no `m`); wait
#     empty; estimate_time = --estimate-time. With --in: tokens = --tokens, cost `in <parent>`, start, wall
#     and active empty. The written row is printed on stdout. The file keeps its BOM and its line ends (a
#     CRLF file gets a CRLF row, an LF file an LF row); a last line without a newline is ended first.
#     Result words: approved done pass `rework <n>` (one argument, n a number) escalated failed dropped
#     ready; any other: exit 2, the file byte-identical. No transcript for --session: exit 1, file
#     unchanged. A row already there with the same start and role: refused, exit non-zero, file unchanged
#     — except roles `assistant` and `coordinator` (#389: `--role coordinator`, a row per day): its cost cell = the
#     session's cost less the earlier rows' of the same start, task and role, four decimals.
#     add --later-round (#806): that row allowed, its cost, tokens and active the session's less those rows' (floored at 0).
#   add / check: a log that cannot be written (add) or read (add, check; e.g. a directory in its place, a
#     file held open without sharing): exit 1 with a line starting `runs:`, no row on stdout, never
#     ALL LOGGED, the log unchanged.
#   check: the sessions from `claude agents --json --all` (its only claude call; fields id, sessionId,
#     name, cwd, state, status). Finished = the process ended: state done, stopped or failed and no
#     status field; working, or any status (idle - a worker waiting between rounds - or busy) = not
#     finished. A session belongs to the project when its cwd is the root or
#     inside it, or the root or inside of a worktree of the root's git repository (`git worktree list`),
#     compared as paths (C:\x and C:/x the same; /x/app-other is not inside /x/app). Never listed: --self
#     (its sessionId or short id), a name starting `assistant:`. Its start = the session-tokens `time`
#     line's start=; a session is logged when a row's start cell equals it. --since: only sessions whose
#     start date is that date or later. Output: `MISSING <id> <name> <start>` per session, exit 0; none:
#     `ALL LOGGED`, exit 0; claude failing: exit 1, never ALL LOGGED. It writes nothing.
#   check --self <id> (#883): also that session's subagents with no row - <config>/projects/<any folder>/<self>/subagents/agent-<id>.jsonl (a short --self, 8
#     characters: the folder whose name starts with it). Start = the first record's timestamp cut to the second (none in it: `-`); type = `agentType` of the sibling
#     agent-<id>.meta.json (`isBuiltIn` true: never listed; no meta, or neither field: `-`). Covered per start second by the rows whose cost cell starts `in ` (k rows
#     cover k of its n; a row without a start covers nothing). After the session lines, newest first, at most 10: `MISSING-AGENT <id> <type> <start>`, then one line
#     `MISSING-AGENT <n> more, the oldest <start> (--since <YYYY-MM-DD> lists from a date)`; with --since every one from that date, no limit. No word of a prompt or
#     a description is printed. `ALL LOGGED` only with no session and no agent missing. No --self, or no such folder: the output as before.
set -u
[ $# -eq 1 ] && [ "$1" = sh ] || { sed -n '2,12s/^# \{0,1\}//p' "$0"; exit 2; }
kind="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"   # PATH takes this form; the paths handed to the scripts take the Windows form below
command -v cygpath >/dev/null 2>&1 && { core="$(cygpath -m "$core")"; tmp="$(cygpath -m "$tmp")"; }
unset CLAUDE_CODE_SESSION_ID
export CLAUDE_CONFIG_DIR="$tmp/cfg"   # session-tokens reads the fixture transcripts here, never ~/.claude

# The stub claude: logs every call's arguments to $STUB_D/log; answers with $STUB_D/agents.json, or fails
# (exit 1) when $STUB_D/fail exists.
mkdir -p "$bin"
cat > "$bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_D/log"
[ -f "$STUB_D/fail" ] && { echo "stub: listing failed" >&2; exit 1; }
[ "$*" = "agents --json --all" ] || { echo "stub: unexpected call: $*" >&2; exit 3; }
cat "$STUB_D/agents.json"
EOF
chmod +x "$bin/claude"
export PATH="$bin:$PATH"
[ "$(command -v claude)" = "$bin/claude" ] || { echo "FAIL: the stub claude is not first on PATH ($(command -v claude))"; exit 1; }
export STUB_D="$tmp/stub"; mkdir -p "$STUB_D"

runs() { bash "$core/scripts/runs.sh" "$@"; }

# ---- fixtures ----
# tx <folder> <sessionId> <cwd> <t1> <t2> <t3> <cost>: a transcript of three assistant messages at those
# times (10:00, +3 m, +20 m: wall 20, active 3) and the status line's file with its cost
tx() { local d="$CLAUDE_CONFIG_DIR/projects/$1" s="$2" c="$3"; mkdir -p "$d" "$CLAUDE_CONFIG_DIR/coordinator/sessions"
  local i=0 t
  for t in "$4" "$5" "$6"; do i=$((i + 1))
    printf '{"parentUuid":null,"isSidechain":false,"cwd":"%s","sessionId":"%s","version":"2.1.296","type":"assistant","message":{"id":"msg_%s_%d","type":"message","role":"assistant","model":"claude-opus-5-5","content":[{"type":"text","text":"ok"}],"usage":{"input_tokens":%d,"cache_creation_input_tokens":1000,"cache_read_input_tokens":20000,"output_tokens":300}},"uuid":"u%d","timestamp":"%s"}\n' \
      "$c" "$s" "${s:0:8}" $i $((i * 7)) $i "$t" >> "$d/$s.jsonl"
  done
  printf '{"session_id":"%s","cost":{"total_cost_usd":%s}}\n' "$s" "$7" > "$CLAUDE_CONFIG_DIR/coordinator/sessions/$s.json"
}
ROOT="$tmp/proj"; WT="$tmp/elsewhere/wt"; OTHER="$tmp/proj-other"
mkdir -p "$ROOT/sub/dir" "$OTHER" "$tmp/elsewhere"
git -C "$ROOT" init -q && git -C "$ROOT" -c user.name=t -c user.email=t@t.invalid commit -q --allow-empty -m init &&
  git -C "$ROOT" worktree add -q "$WT" -b wt-332 || { echo "FAIL: cannot set up the git fixture"; exit 1; }
# the sessions: <var> <short id> <sessionId>
W1=a1b2c3d4 W1S=a1b2c3d4-0000-4000-8000-000000000001   # worker in a subfolder of the root, done
W2=b2c3d4e5 W2S=b2c3d4e5-0000-4000-8000-000000000002   # tester in a worktree outside the root, stopped
W3=c3d4e5f6 W3S=c3d4e5f6-0000-4000-8000-000000000003   # verifier in the root, failed, logged
FO=d4e5f6a7 FOS=d4e5f6a7-0000-4000-8000-000000000004   # another folder (its path starts as the root's), done
CO=e5f6a7b8 COS=e5f6a7b8-0000-4000-8000-000000000005   # the coordinator's own session, done
AS=f6a7b8c9 ASS=f6a7b8c9-0000-4000-8000-000000000006   # an assistant in the root, done
WK=a7b8c9d0 WKS=a7b8c9d0-0000-4000-8000-000000000007   # a working session in the root
BZ=b8c9d0e1 BZS=b8c9d0e1-0000-4000-8000-000000000008   # done but status busy, in the root
OL=c9d0e1f2 OLS=c9d0e1f2-0000-4000-8000-000000000009   # an older finished session in the root, before --since
tx -proj-sub-dir "$W1S" "$ROOT/sub/dir" 2026-10-01T10:00:00.000Z 2026-10-01T10:03:00.000Z 2026-10-01T10:20:00.000Z 1.2345
tx -elsewhere-wt "$W2S" "$WT" 2026-10-02T10:00:00.000Z 2026-10-02T10:03:00.000Z 2026-10-02T10:20:00.000Z 0.5
tx -proj "$W3S" "$ROOT" 2026-10-03T10:00:00.000Z 2026-10-03T10:03:00.000Z 2026-10-03T10:20:00.000Z 0.25
tx -proj-other "$FOS" "$OTHER" 2026-10-04T10:00:00.000Z 2026-10-04T10:03:00.000Z 2026-10-04T10:20:00.000Z 0.75
tx -proj "$COS" "$ROOT" 2026-10-05T10:00:00.000Z 2026-10-05T10:03:00.000Z 2026-10-05T10:20:00.000Z 2.0
tx -proj "$ASS" "$ROOT" 2026-10-06T10:00:00.000Z 2026-10-06T10:03:00.000Z 2026-10-06T10:20:00.000Z 0.125
tx -proj "$WKS" "$ROOT" 2026-10-07T10:00:00.000Z 2026-10-07T10:03:00.000Z 2026-10-07T10:20:00.000Z 0.1
tx -proj "$BZS" "$ROOT" 2026-10-08T10:00:00.000Z 2026-10-08T10:03:00.000Z 2026-10-08T10:20:00.000Z 0.1
tx -proj "$OLS" "$ROOT" 2026-09-01T10:00:00.000Z 2026-09-01T10:03:00.000Z 2026-09-01T10:20:00.000Z 0.3
# jpath <dir>: the cwd as claude prints it, JSON-escaped (on Windows the C:\... form)
jpath() { local p="$1"; command -v cygpath >/dev/null 2>&1 && p="$(cygpath -w "$p")"; printf '%s' "$p" | sed 's/\\/\\\\/g'; }
# agent <id> <sessionId> <name> <cwd> <state> [<status>]
agent() { printf '  {\n    "id": "%s",\n    "sessionId": "%s",\n    "name": "%s",\n    "cwd": "%s",\n    "state": "%s"%s\n  }' \
  "$1" "$2" "$3" "$(jpath "$4")" "$5" "${6:+,
    \"status\": \"$6\"}"; }
{ echo "["
  agent $W1 $W1S "#12 worker: Fix the log" "$ROOT/sub/dir" done; echo ","
  agent $W2 $W2S "#12 tester" "$WT" stopped; echo ","
  agent $W3 $W3S "#11 verifier" "$ROOT" failed; echo ","
  agent $FO $FOS "#12 worker: other project" "$OTHER" done; echo ","
  agent $CO $COS "coordinator" "$ROOT" done; echo ","
  agent $AS $ASS "assistant: hours" "$ROOT" done; echo ","
  agent $WK $WKS "#13 worker" "$ROOT" working busy; echo ","
  agent $BZ $BZS "#14 worker" "$ROOT" done busy; echo ","
  agent $OL $OLS "#9 worker" "$ROOT" done
  echo; echo "]"; } > "$STUB_D/agents.json"

# st <sessionId> <what>: what session-tokens prints for the fixture: tokens, cost, start, wall, active
# (read once per session into $tmp/st/)
mkdir -p "$tmp/st"
for s in $W1S $W2S $W3S $OLS $ASS; do bash "$core/scripts/session-tokens.sh" "$s" | tr -d '\r' > "$tmp/st/$s" &&
  grep -q '^time' "$tmp/st/$s" || { echo "FAIL: session-tokens does not read the fixture $s"; exit 1; }; done
st() { awk -v w="$2" '
  $1 == "total" && w == "tokens" { print $2 }
  $1 == "cost" && w == "cost" { v = $2; sub(/^\$/, "", v); print v }
  $1 == "time" { for (i = 2; i <= NF; i++) { split($i, kv, "="); if (kv[1] == w) { v = kv[2]; sub(/m$/, "", v); print v } } }' "$tmp/st/$1"; }

# ---- the checks ----
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL [$name] $*"; printf '%s\n' "$out" | sed 's/^/    | /'; }
H="$(printf 'date\ttask\trole\tkind\tmodel\teffort\testimate\ttokens\tcost\tresult\tstart\twall\tactive\twait\testimate_time')"
OLD="$(printf '2026-10-01\t11\tverifier\tverifier\thaiku\tlow\t-\t900\tin 11\tpass\t2026-10-03T10:00:00Z\t9\t7\t\t-')"
n=0
# fresh <name>: a new run log path $L (not created; one that is there already fails: something else wrote to n); the stub's call log emptied
fresh() { name="$1"; n=$((n + 1)); L="$tmp/log$n.tsv"; [ ! -e "$L" ] || { out=""; bad "the log name log$n.tsv was used before"; }; : > "$STUB_D/log"; rm -f "$STUB_D/fail"; }
run() { runs "$@" > "$tmp/out.raw" 2>&1; rc=$?; out="$(tr -d '\r' < "$tmp/out.raw")"; }
code() { [ "$rc" = "$1" ] && ok || bad "expected exit $1, got $rc"; }
fails() { [ "$rc" != 0 ] && ok || bad "expected a refusal (exit non-zero), got 0"; }
has() { printf '%s\n' "$out" | grep -qE -- "$1" && ok || bad "expected a line matching: $1"; }
hasnt() { printf '%s\n' "$out" | grep -qE -- "$1" && bad "unexpected: $1" || ok; }
same() { cmp -s "$1" "$2" && ok || bad "the file changed"; }
# rows <file>: the number of data rows (no header, no comment, no empty line)
rows() { tr -d '\r' < "$1" | sed '1s/^\xEF\xBB\xBF//' | awk -F'\t' '
  NR == 1 { h = 0; for (i = 1; i <= NF; i++) if ($i == "date" || $i == "role") h++; if (h == 2) next }
  /^#/ || /^$/ { next } { n++ } END { print n + 0 }'; }
# crs <file>: the number of CR bytes in it (grep on Windows may hide them)
crs() { tr -cd '\r' < "$1" | wc -c | tr -d ' '; }
# cell <file> <column> [<row from the end, 1 the last>]: by the file's header, else CORE §7's order
cell() { tr -d '\r' < "$1" | sed '1s/^\xEF\xBB\xBF//' | awk -F'\t' -v c="$2" -v k="${3:-1}" -v H="$H" '
  NR == 1 { h = 0; for (i = 1; i <= NF; i++) if ($i == "date") h++; else if ($i == "role") h++
            if (h == 2) { for (i = 1; i <= NF; i++) col[$i] = i; next }
            m = split(H, d, "\t"); for (i = 1; i <= m; i++) col[d[i]] = i }
  /^#/ || /^$/ { next } { r[++nr] = $0 }
  END { split(r[nr - k + 1], f, "\t"); print f[col[c]] }'; }
lastline() { tr -d '\r' < "$1" | awk 'NF { l = $0 } END { print l }'; }
# row_ok <file> <sessionId> <task> <role> <result>: the last row's cells against the options and session-tokens
row_ok() { local f="$1" s="$2" v want
  for v in date:2026-10-31 task:$3 role:$4 kind:ordinary model:opus effort:medium estimate:3 estimate_time:30-60 wait:; do
    want="${v#*:}"; [ "$(cell "$f" "${v%%:*}")" = "$want" ] && ok || bad "column ${v%%:*}: '$(cell "$f" "${v%%:*}")', want '$want'"
  done
  [ "$(cell "$f" result)" = "$5" ] && ok || bad "column result: '$(cell "$f" result)', want '$5'"
  for v in tokens start wall active; do
    want="$(st "$s" $v)"; [ -n "$want" ] && [ "$(cell "$f" $v)" = "$want" ] && ok || bad "column $v: '$(cell "$f" $v)', want session-tokens' '$want'"
  done
  want="$(st "$s" cost)"; v="$(cell "$f" cost | sed 's/^\$//; s/ .*//')"
  [ -n "$want" ] && awk -v a="$v" -v b="$want" 'BEGIN { exit !(a != "" && a + 0 == b + 0) }' && ok || bad "column cost: '$(cell "$f" cost)', want session-tokens' '$want'"
  printf '%s\n' "$out" | grep -qxF -- "$(lastline "$f")" && ok || bad "the written row is not printed"
}
A=(--task 12 --role worker --kind ordinary --model opus --effort medium --estimate 3 --estimate-time 30-60 --date 2026-10-31)

# add: every allowed result word; the full row checks on two of them (one plain, the two-word rework), the rest by
# the result cell (the same code writes every other cell)
for w in approved "rework 2"; do
  fresh "add --result $w: one row in the header's order, numbers from session-tokens"
  printf '%s\n%s\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"
  run add --log "$L" --session $W1S "${A[@]}" --result "$w"
  code 0; [ "$(rows "$L")" = 2 ] && ok || bad "rows: $(rows "$L"), want 2"
  [ "$(head -c "$(wc -c < "$L.before")" "$L" | cmp -s - "$L.before"; echo $?)" = 0 ] && ok || bad "the earlier lines changed"
  [ "$(crs "$L")" = 0 ] && ok || bad "an LF file got a CR"
  row_ok "$L" $W1S 12 worker "$w"
done
for w in done pass escalated failed dropped ready; do
  fresh "add --result $w: written"; printf '%s\n%s\n' "$H" "$OLD" > "$L"
  run add --log "$L" --session $W1S "${A[@]}" --result "$w"
  code 0; [ "$(rows "$L")" = 2 ] && [ "$(cell "$L" result)" = "$w" ] && ok || bad "rows $(rows "$L"), result '$(cell "$L" result)', want 2 and '$w'"
done

fresh "add: a header in another order - the cells by that header"
printf 'task\tdate\tresult\trole\tkind\tmodel\teffort\testimate\testimate_time\ttokens\tcost\tstart\twall\tactive\twait\n' > "$L"
run add --log "$L" --session $W1S "${A[@]}" --result approved
code 0; [ "$(rows "$L")" = 1 ] && ok || bad "rows: $(rows "$L"), want 1"; row_ok "$L" $W1S 12 worker approved

fresh "add: a file without a header - CORE §7's order"
printf '%s\n' "$OLD" > "$L"
run add --log "$L" --session $W1S "${A[@]}" --result done
code 0; [ "$(rows "$L")" = 2 ] && ok || bad "rows: $(rows "$L"), want 2"; row_ok "$L" $W1S 12 worker done
[ "$(lastline "$L" | awk -F'\t' '{ print NF }')" = 15 ] && ok || bad "the row has $(lastline "$L" | awk -F'\t' '{ print NF }') fields, want 15"

for w in "looks fine" "rework two" "approved!"; do   # a bare rework: the --findings case below
  fresh "add --result '$w': refused, exit 2, the file byte-identical"
  printf '%s\n%s\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"
  run add --log "$L" --session $W1S "${A[@]}" --result "$w"
  code 2; same "$L" "$L.before"
done

fresh "add: no transcript for the session - exit 1, the file unchanged"
printf '%s\n%s\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"
run add --log "$L" --session 0badf00d-0000-4000-8000-00000000dead "${A[@]}" --result approved
code 1; same "$L" "$L.before"

fresh "add: the same session and role twice - the second refused, the file unchanged"
printf '%s\n' "$H" > "$L"
run add --log "$L" --session $W1S "${A[@]}" --result approved; code 0; cp "$L" "$L.before"
run add --log "$L" --session $W1S "${A[@]}" --result approved; fails; same "$L" "$L.before"

fresh "an old header without start wall active wait (#497): add writes them after it; the same session twice refused; check finds the row"
printf 'date\ttask\trole\tkind\tmodel\teffort\testimate\ttokens\tcost\tresult\testimate_time\n' > "$L"
run add --log "$L" --session $W1S "${A[@]}" --result approved; code 0
[ "$(lastline "$L" | awk -F'\t' '{ print NF, $11, $12 }')" = "15 30-60 $(st $W1S start)" ] && ok || bad "the row: $(lastline "$L")"
cp "$L" "$L.before"; run add --log "$L" --session $W1S "${A[@]}" --result approved; fails; same "$L" "$L.before"
run check --log "$L" --root "$ROOT" --self $COS; code 0; same "$L" "$L.before"; hasnt "^MISSING $W1 "; has "^MISSING $W2 "
run task --log "$L" --task 12; code 0; has '^1 '

fresh "add: role assistant twice in one session - both written, the same start"
printf '%s\n' "$H" > "$L"
B=(--task hours --role assistant --kind assistant --model sonnet --effort low --estimate - --estimate-time - --result done)
run add --log "$L" --session $ASS "${B[@]}" --date 2026-10-30; code 0
run add --log "$L" --session $ASS "${B[@]}" --date 2026-10-31; code 0
[ "$(rows "$L")" = 2 ] && ok || bad "rows: $(rows "$L"), want 2"
[ "$(cell "$L" start 1)" = "$(st $ASS start)" ] && [ "$(cell "$L" start 2)" = "$(st $ASS start)" ] && ok || bad "the assistant rows' start differs from session-tokens'"

fresh "add: role coordinator, a row per day - each holds the cost since the previous, the same start (#389)"
printf '%s\n' "$H" > "$L"
B=(--task core --role coordinator --kind coordinator --model opus --effort high --estimate - --estimate-time - --result done)
for x in 28:1.5:1.5 29:4:2.5 30:4.75:0.75; do IFS=: read -r d c w <<< "$x"
  printf '{"session_id":"%s","cost":{"total_cost_usd":%s}}\n' $COS "$c" > "$CLAUDE_CONFIG_DIR/coordinator/sessions/$COS.json"
  run add --log "$L" --session $COS "${B[@]}" --date 2026-10-$d; code 0
  awk -v a="$(cell "$L" cost)" -v b="$w" 'BEGIN { exit !(a != "" && a + 0 == b + 0) }' && ok || bad "the row of day $d: cost '$(cell "$L" cost)', want $w"
done
[ "$(rows "$L")" = 3 ] && ok || bad "rows: $(rows "$L"), want 3"
[ -n "$(cell "$L" start 1)" ] && [ "$(cell "$L" start 1)" = "$(cell "$L" start 3)" ] && ok || bad "the coordinator rows' start differs"

fresh "add: a CRLF file with a BOM keeps both; the row ends CRLF"
printf '\xEF\xBB\xBF%s\r\n%s\r\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"
run add --log "$L" --session $W1S "${A[@]}" --result approved
code 0; [ "$(rows "$L")" = 2 ] && ok || bad "rows: $(rows "$L"), want 2"
[ "$(head -c "$(wc -c < "$L.before")" "$L" | cmp -s - "$L.before"; echo $?)" = 0 ] && ok || bad "the BOM or the earlier lines changed"
[ "$(grep -c $'\xEF\xBB\xBF' "$L")" = 1 ] && ok || bad "BOMs: $(grep -c $'\xEF\xBB\xBF' "$L"), want 1"
[ "$(tail -c 2 "$L" | od -An -c | tr -d ' ')" = '\r\n' ] && ok || bad "the last line does not end CRLF"
[ "$(tr -cd '\n' < "$L" | wc -c | tr -d ' ')" = "$(crs "$L")" ] && ok || bad "a line without its CR"
row_ok "$L" $W1S 12 worker approved

fresh "add: a last line without a newline - the row on a line of its own"
printf '%s\n%s' "$H" "$OLD" > "$L"
run add --log "$L" --session $W1S "${A[@]}" --result approved
code 0; [ "$(rows "$L")" = 2 ] && ok || bad "rows: $(rows "$L"), want 2"
tr -d '\r' < "$L" | grep -qxF -- "$OLD" && ok || bad "the earlier last row was changed"
row_ok "$L" $W1S 12 worker approved

fresh "add --in <parent> --tokens <n>: a subagent row, cost 'in <parent>', time columns empty"
printf '%s\n' "$H" > "$L"
run add --log "$L" --in 12 --tokens 4567 --task 12 --role verifier --kind verifier --model haiku --effort low --estimate - --estimate-time - --result pass --date 2026-10-31
code 0; [ "$(rows "$L")" = 1 ] && ok || bad "rows: $(rows "$L"), want 1"
for v in tokens:4567 "cost:in 12" role:verifier result:pass start: wall: active:; do
  [ "$(cell "$L" "${v%%:*}")" = "${v#*:}" ] && ok || bad "column ${v%%:*}: '$(cell "$L" "${v%%:*}")', want '${v#*:}'"
done
printf '%s\n' "$out" | grep -qxF -- "$(lastline "$L")" && ok || bad "the written row is not printed"

# check
LOGGED="$(printf '2026-10-03\t11\tverifier\tverifier\thaiku\tlow\t-\t900\t0.25\tfailed\t%s\t20\t3\t\t-' "$(st $W3S start)")"
calls_ok() { [ -s "$STUB_D/log" ] && ! grep -vxq -- 'agents --json --all' "$STUB_D/log" && ok || bad "claude calls: $(tr '\n' ';' < "$STUB_D/log"), want only 'agents --json --all'"; }

fresh "check: MISSING for this project's finished sessions with no row, nothing else; reads only"
printf '%s\n%s\n' "$H" "$LOGGED" > "$L"; cp "$L" "$L.before"
run check --log "$L" --root "$ROOT" --self $COS
code 0; same "$L" "$L.before"; calls_ok
has "^MISSING $W1 #12 worker: Fix the log $(st $W1S start)\$"
has "^MISSING $W2 #12 tester $(st $W2S start)\$"
has "^MISSING $OL #9 worker $(st $OLS start)\$"
for x in $W3 $FO $CO $AS $WK $BZ; do hasnt "$x"; done
hasnt "ALL LOGGED"
[ "$(printf '%s\n' "$out" | grep -c '^MISSING ')" = 3 ] && ok || bad "MISSING lines: $(printf '%s\n' "$out" | grep -c '^MISSING '), want 3"

fresh "check --since: a session started before that date is not listed"
printf '%s\n%s\n' "$H" "$LOGGED" > "$L"; cp "$L" "$L.before"
run check --log "$L" --root "$ROOT" --self $COS --since 2026-10-01
code 0; same "$L" "$L.before"; calls_ok
has "^MISSING $W1 "; has "^MISSING $W2 "; hasnt "$OL"

fresh "check: every finished session logged - ALL LOGGED"
{ printf '\xEF\xBB\xBF%s\r\n%s\r\n' "$H" "$LOGGED"
  for s in $W1S $W2S $OLS; do printf '2026-10-01\t12\tworker\tordinary\topus\tmedium\t3\t1\t0.1\tapproved\t%s\t20\t3\t\t-\r\n' "$(st $s start)"; done; } > "$L"
cp "$L" "$L.before"
run check --log "$L" --root "$ROOT" --self $COS
code 0; same "$L" "$L.before"; calls_ok; has "^ALL LOGGED\$"; hasnt "^MISSING"

fresh "check: the coordinator's own session by its short id with --self"
printf '%s\n%s\n' "$H" "$LOGGED" > "$L"
run check --log "$L" --root "$ROOT" --self $CO
code 0; hasnt "$CO"; has "^MISSING $W1 "

fresh "check: claude agents fails - exit 1, never ALL LOGGED, nothing written"
printf '%s\n%s\n' "$H" "$LOGGED" > "$L"; cp "$L" "$L.before"; : > "$STUB_D/fail"
run check --log "$L" --root "$ROOT" --self $COS
code 1; hasnt "ALL LOGGED"; same "$L" "$L.before"; rm -f "$STUB_D/fail"

# a log that cannot be written or read: exit 1, a line `runs:`, no row claimed on stdout, the log unchanged
# runio <args>: as run, with stdout alone in $sout
runio() { runs "$@" > "$tmp/out.raw" 2> "$tmp/err.raw"; rc=$?; sout="$(tr -d '\r' < "$tmp/out.raw")"
  out="$(cat "$tmp/out.raw" "$tmp/err.raw" | tr -d '\r')"; }
norow() { printf '%s\n' "$sout" | grep -q "$(printf '\t')" && bad "stdout claims a row: $sout" || ok; }
refused_io() { code 1; has "^runs: "; norow; hasnt "ALL LOGGED"; }

fresh "add: a read-only log - exit 1, runs:, no row, the file byte-identical"
printf '%s\n%s\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"; chmod a-w "$L"
if [ -w "$L" ]; then echo "SKIP [$name] the file stays writable here (root?)"
else runio add --log "$L" --session $W1S "${A[@]}" --result approved; refused_io; fi
chmod u+w "$L"; same "$L" "$L.before"

fresh "add: a directory in place of the log - exit 1, runs:, no row, nothing written"
mkdir "$L"
runio add --log "$L" --session $W1S "${A[@]}" --result approved
refused_io; [ -d "$L" ] && [ -z "$(ls -A "$L")" ] && ok || bad "the directory changed"

fresh "check: a directory in place of the log - exit 1, runs:, never ALL LOGGED or a silent 0"
mkdir "$L"
runio check --log "$L" --root "$ROOT" --self $COS
refused_io; [ "$rc" = 0 ] && [ -z "$out" ] && bad "a silent exit 0" || ok; hasnt "^MISSING"

if command -v cygpath >/dev/null 2>&1; then
  # a log held open without sharing (Windows): a powershell this harness starts holds it until $L.go is gone
  fresh "add: a log held open without sharing - exit 1, runs:, the file byte-identical"
  printf '%s\n%s\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"; : > "$L.go"
  powershell -NoProfile -Command "\$f = [IO.File]::Open('$L', 'Open', 'ReadWrite', 'None'); New-Item -ItemType File '$L.ready' | Out-Null; while (Test-Path '$L.go') { Start-Sleep -Milliseconds 100 }; \$f.Close()" &
  lockpid=$!; i=0; while [ ! -f "$L.ready" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i + 1)); done
  if [ -f "$L.ready" ]; then
    runio add --log "$L" --session $W1S "${A[@]}" --result approved; refused_io
    name="check: a log held open without sharing - exit 1, runs:, never ALL LOGGED"
    runio check --log "$L" --root "$ROOT" --self $COS; refused_io; hasnt "^MISSING"
  else echo "SKIP [$name] the log could not be held open"; fi
  rm -f "$L.go"; wait "$lockpid"; rm -f "$L.ready"; same "$L" "$L.before"
fi

# finished = the process ended: no status field and state done, stopped or failed (the coordinator's
# decision, round 2); a status idle (a worker waiting between rounds) or busy is never finished. Stopped and
# failed with no status, and done + busy: the first check's listing above. Each case's listing holds one session
# in the root.
DN=d0e1f2a3 DNS=d0e1f2a3-0000-4000-8000-00000000000a   # done, no status
DI=f2a3b4c5 DIS=f2a3b4c5-0000-4000-8000-00000000000c   # done + idle
tx -proj "$DNS" "$ROOT" 2026-10-10T10:00:00.000Z 2026-10-10T10:03:00.000Z 2026-10-10T10:20:00.000Z 0.1
tx -proj "$DIS" "$ROOT" 2026-10-12T10:00:00.000Z 2026-10-12T10:03:00.000Z 2026-10-12T10:20:00.000Z 0.1
bash "$core/scripts/session-tokens.sh" "$DNS" | tr -d '\r' > "$tmp/st/$DNS"
cp "$STUB_D/agents.json" "$tmp/agents.main.json"
# one <id> <sessionId> <name> <state> [<status>]: the listing holds this one session, in the root
one() { { echo "["; agent "$1" "$2" "$3" "$ROOT" "$4" ${5:+"$5"}; echo; echo "]"; } > "$STUB_D/agents.json"; }

fresh "check: done with no status - finished, listed"
printf '%s\n' "$H" > "$L"; one $DN $DNS "#20 worker" done
run check --log "$L" --root "$ROOT" --self $COS
code 0; has "^MISSING $DN #20 worker $(st $DNS start)\$"; hasnt "ALL LOGGED"

fresh "check: done + idle (a worker waiting between rounds) - not finished, not listed"
printf '%s\n' "$H" > "$L"; one $DI $DIS "#22 worker" done idle
run check --log "$L" --root "$ROOT" --self $COS
code 0; hasnt "$DI"; has "^ALL LOGGED\$"
cp "$tmp/agents.main.json" "$STUB_D/agents.json"

# task (#381), read-only: `<worker rows of the exact id> <the task's spend, before its first dot>`
trow() { printf '2026-11-01\t%s\t%s\t%s\topus\n' "$1" "$2" "$3"; }
fresh "task: columns by the header; another task, a cell without a number and a task row add nothing; nothing written"
{ printf 'date\trole\ttask\tcost\tmodel\n'; trow tester 50 1.25; trow worker 50 '$2.50 prices'; trow verifier 50 'in a1b2'; trow worker 50 -; trow worker 500 9; trow worker 50.1 0.5; trow task 50 -; } > "$L"; cp "$L" "$L.before"
run task --log "$L" --task 50; code 0; has '^2 4\.25$'; same "$L" "$L.before"
run task --log "$L" --task 50.1; code 0; has '^1 4\.25$'
fresh "task: a part's own id <n>-<part> (#793) counts its own rows; the task's id keeps its own"
{ printf 'date\trole\ttask\tcost\tmodel\n'; trow worker 613 4.00; trow worker 613 4.00; trow tester 613-C 1.25; } > "$L"
run task --log "$L" --task 613-C; code 0; has '^0 1\.25$'
run task --log "$L" --task 613; code 0; has '^2 8\.00$'
fresh "task: no header, a BOM and CRLF read as plain; no row at all"
{ printf '\357\273\277'; printf '2026-11-01\t50\tworker\tordinary\topus\thigh\t14\t100\t1.5\tdone\r\n'; } > "$L"
run task --log "$L" --task 50; code 0; has '^1 1\.50$'
run task --log "$L" --task 7; code 0; has '^0 0\.00$'
fresh "task: a directory in place of the log, no --task, a flag of another command"
mkdir "$L"; runio task --log "$L" --task 50; refused_io
rmdir "$L"; : > "$L"; run task --log "$L"; code 2
run task --log "$L" --task 50 --root x; code 2

# #490: a verifier's count line and a subagent's own reading, new last columns past a header of CORE 7's 15 names (own_cost machine fix_now)
F="Fix now: blocker=0 major=2 minor=1 nit=0"; AG=abc490; f() { lastline "$1" | awk -F'\t' -v i="$2" '{ print $i }'; }
tx p490/parent490/subagents agent-$AG /x 2026-10-05T10:00:00Z 2026-10-05T10:03:00Z 2026-10-05T10:20:00Z 0
case "$(uname -s)" in Darwin) os=macos ;; Linux) os=linux ;; *) os=windows ;; esac
V=(--task 49 --role verifier --kind verifier --model opus --effort low --estimate - --estimate-time - --result pass --date 2026-10-31)
fresh "add --in --agent: its tokens, start, wall, active and own cost from its transcript; the cost cell still in the parent, so summed once; the machine"
printf '%s\n%s\n' "$H" "$OLD" > "$L"; printf 'claude-opus-5-5 1 1 1 1\n' > "$tmp/prices.txt"
run add --log "$L" --in coordinator --tokens 1 --agent $AG "${V[@]}"; code 0
[ "$(lastline "$L" | awk -F'\t' '{ print $8, $9, $11, $12, $13, $16, NF }')" = "63942 in coordinator 2026-10-05T10:00:00Z 20 3 0.0639 17" ] && [ "$(f "$L" 17)" = "$os" ] && ok || bad "own reading: $(lastline "$L")"
fresh "add --agent: each cache write priced by its own 5m/1h split (5m at 1.25 x input, 1h at the write price), the pair alike"; AG2=def490
d="$CLAUDE_CONFIG_DIR/projects/p490/parent490/subagents"; mkdir -p "$d"; printf 'claude-opus-5-5 1 0 0 2\n' > "$tmp/prices.txt"; printf '%s\n' "$H" > "$L"
while read -r id a b m; do
  printf '{"type":"assistant","message":{"id":"msg_s%s","model":"claude-opus-5-5","usage":{"input_tokens":0,"cache_creation_input_tokens":%d,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":%d,"ephemeral_1h_input_tokens":%d},"output_tokens":0}},"timestamp":"2026-10-05T10:0%s:00Z"}\n' "$id" $((a + b)) "$a" "$b" "$m" >> "$d/agent-$AG2.jsonl"
done <<'EOT'
A 600 400 0
B 1000 0 1
EOT
run add --log "$L" --in coordinator --tokens 1 --agent $AG2 "${V[@]}"; code 0
[ "$(f "$L" 16)" = 0.0028 ] && ok || bad "split pricing (want 0.0028 = 600*1.25 + 400*2 + 1000*1.25): $(lastline "$L")"
fresh "add --agent, no prices file: start and machine, no own cost"; rm -f "$tmp/prices.txt"; printf '%s\n' "$H" > "$L"
run add --log "$L" --in coordinator --tokens 1 --agent $AG "${V[@]}"; code 0; [ -z "$(f "$L" 16)" ] && [ "$(f "$L" 11)" = 2026-10-05T10:00:00Z ] && [ "$(f "$L" 17)" = "$os" ] && ok || bad "no prices: $(lastline "$L")"
fresh "add --agent that cannot be read: the row as today, a note"; printf '%s\n' "$H" > "$L"
run add --log "$L" --in coordinator --tokens 7 --agent nobody "${V[@]}"; code 0; has '^runs: .*nobody'
[ "$(lastline "$L" | awk -F'\t' '{ print NF, $8, $9, $11 }')" = "15 7 in coordinator " ] && ok || bad "unread: $(lastline "$L")"
run add --log "$L" --session $W1S --agent $AG "${A[@]}" --result done; code 2
fresh "add --findings: the verifier's line as written, the last column; another form refused, the rework form named"; printf '%s\n%s\n' "$H" "$OLD" > "$L"
run add --log "$L" --in 12 --tokens 1 --findings "$F" "${V[@]}"; code 0; [ "$(f "$L" 18)" = "$F" ] && [ -z "$(f "$L" 16)$(f "$L" 17)" ] && ok || bad "findings: $(lastline "$L")"
cp "$L" "$L.before"; run add --log "$L" --in 12 --tokens 1 --findings "2 majors" "${V[@]}"; code 2; has 'Fix now: blocker=<n> major=<n> minor=<n> nit=<n>'; same "$L" "$L.before"
run add --log "$L" --session $W1S "${A[@]}" --result rework; code 2; has "'rework <n>'"; same "$L" "$L.before"
fresh "add --findings under a header naming the column: by the header"; printf '%s\tfix_now\tmachine\n' "$H" > "$L"
run add --log "$L" --in 12 --tokens 1 --findings "$F" "${V[@]}"; code 0; [ "$(f "$L" 16)" = "$F" ] && [ "$(lastline "$L" | awk -F'\t' '{ print NF }')" = 17 ] && ok || bad "by header: $(lastline "$L")"
fresh "run-stats: old rows with the new last columns read as without them"; printf '%s\n%s\n' "$H" "$OLD" > "$L"; printf '%s\n%s\t0.5\tmacos\t%s\n' "$H" "$OLD" "$F" > "$L.new"
stats() { bash "$core/scripts/run-stats.sh" "$1"; }
[ "$(stats "$L" 2>&1)" = "$(stats "$L.new" 2>&1)" ] && ok || bad "run-stats differs with new columns"

# #597: a transcript that begins with a file-history-snapshot record. A session's start stays the file's first timestamp,
# the snapshot's (as before #597, and as the status line reads it), so a row logged before still names its session: a
# coordinator's next row holds only the spend since that row, and check does not list a logged session again.
SN=e1f2a3b4 SNS=e1f2a3b4-0000-4000-8000-00000000000b; S0=2026-10-09T09:59:57Z
printf '{"type":"file-history-snapshot","messageId":"m0","snapshot":{"messageId":"m0","trackedFileBackups":{},"timestamp":"2026-10-09T09:59:57.000Z"},"isSnapshotUpdate":false}\n' > "$CLAUDE_CONFIG_DIR/projects/-proj/$SNS.jsonl"
tx -proj "$SNS" "$ROOT" 2026-10-09T10:00:00.000Z 2026-10-09T10:03:00.000Z 2026-10-09T10:20:00.000Z 4
fresh "add: a transcript that begins with a snapshot - the start as before #597; a coordinator row after an earlier one holds the spend since it"
printf '%s\n2026-10-28\tcore\tcoordinator\tcoordinator\topus\thigh\t-\t100\t1.5\tdone\t%s\t20\t3\t\t-\n' "$H" "$S0" > "$L"
run add --log "$L" --session $SNS --task core --role coordinator --kind coordinator --model opus --effort high --estimate - --estimate-time - --result done --date 2026-10-29; code 0
[ "$(cell "$L" start)" = "$S0" ] && ok || bad "start '$(cell "$L" start)', want the snapshot's $S0"
awk -v a="$(cell "$L" cost)" 'BEGIN { exit !(a != "" && a + 0 == 2.5) }' && ok || bad "cost '$(cell "$L" cost)', want 2.5: the session's 4 less the earlier row's 1.5"
fresh "check: a session that begins with a snapshot, logged by that start before #597, is not MISSING"
{ echo "["; agent $SN $SNS "#15 worker" "$ROOT" done; echo; echo "]"; } > "$STUB_D/agents.json"
printf '%s\n2026-10-09\t15\tworker\tordinary\topus\tmedium\t3\t1\t0.1\tapproved\t%s\t20\t3\t\t-\n' "$H" "$S0" > "$L"
run check --log "$L" --root "$ROOT"; code 0; has "^ALL LOGGED\$"; hasnt "^MISSING"

# #624: a coordinator's and an assistant's row rest on the priced total (the requests at prices.txt next to the log), not
# on the cost line, which reads low when a process of the session ended without a stop; other roles as before.
PRS=a6b2c4d0-0000-4000-8000-00000000000c
for m in 0 5; do printf '{"type":"assistant","sessionId":"%s","message":{"id":"msg_p%s","model":"claude-opus-5-5","usage":{"input_tokens":500000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":0}},"timestamp":"2026-10-10T10:0%s:00.000Z"}\n' $PRS $m $m; done > "$CLAUDE_CONFIG_DIR/projects/-proj/$PRS.jsonl"
printf '{"session_id":"%s","cost":{"total_cost_usd":2.5}}\n' $PRS > "$CLAUDE_CONFIG_DIR/coordinator/sessions/$PRS.json"
# priced <role> <prices line|-> <want> <note pattern|->: an earlier row of 1.5, the cost line 2.5, the priced total 4.0
priced() { if [ "$2" = - ]; then rm -f "$tmp/prices.txt"; else printf '%s\n' "$2" > "$tmp/prices.txt"; fi
  printf '%s\n2026-10-28\tcore\t%s\t%s\topus\thigh\t-\t100\t1.5\tdone\t2026-10-10T10:00:00Z\t5\t5\t\t-\n' "$H" "$1" "$1" > "$L"
  run add --log "$L" --session $PRS --task core --role "$1" --kind "$1" --model opus --effort high --estimate - --estimate-time - --result done --date 2026-10-29; code 0
  [ "$(cell "$L" cost)" = "$3" ] && [ "$(rows "$L")" = 2 ] && ok || bad "cost '$(cell "$L" cost)', want the plain number $3"
  if [ "$4" = - ]; then hasnt '^runs: '; else has "$4"; fi; }
fresh "add: a coordinator's row is the priced total less the earlier row (4.0 - 1.5), not the cost line less it (#624)"
priced coordinator 'claude-opus-5-5 4 0 0 0' 2.5000 -
fresh "add: an assistant's row rests on the priced total too"; priced assistant 'claude-opus-5-5 4 0 0 0' 2.5000 -
fresh "add: a model not in the prices file - the row from the cost line as before, one line says why"
priced coordinator 'claude-other-1 4 0 0 0' 1.0000 '^runs: 2 requests of a model not in prices.txt; .*cost line'
[ "$(printf '%s\n' "$out" | grep -c '^runs: ')" = 1 ] && ok || bad "more than one note"
fresh "add: no prices file - the row from the cost line as before, one line says why"
priced coordinator - 1.0000 '^runs: no prices.txt next to the run log; .*cost line'
fresh "add: a worker's row stays the cost line, a prices file or not"; printf '%s\n' "$H" > "$L"; printf 'claude-opus-5-5 4 0 0 0\n' > "$tmp/prices.txt"
run add --log "$L" --session $PRS --task 62 --role worker --kind ordinary --model opus --effort high --estimate 3 --estimate-time 30 --result approved; code 0; hasnt '^runs: '
awk -v a="$(cell "$L" cost)" 'BEGIN { exit !(a + 0 == 2.5) }' && ok || bad "a worker's cost '$(cell "$L" cost)', want the cost line's 2.5"
rm -f "$tmp/prices.txt"

# #806: --later-round, a row for a later round of a resumed session: the session's cost, tokens and active less the earlier rows'
# of its start and role (floored at 0), the same start; without the flag the duplicate is refused as before
LRS=e7f8a9b0-0000-4000-8000-00000000000d; LRF="$CLAUDE_CONFIG_DIR/projects/-proj/$LRS.jsonl"
# grow <cost> <minute>...: the session gets one message of 1000 tokens at each 2026-10-11T10:<minute>, its cost line <cost>
grow() { local c="$1" m; shift; for m in "$@"; do printf '{"type":"assistant","sessionId":"%s","message":{"id":"msg_lr%s","model":"claude-opus-5-5","usage":{"input_tokens":1000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":0}},"timestamp":"2026-10-11T10:%s:00.000Z"}\n' $LRS "$m" "$m" >> "$LRF"; done
  printf '{"session_id":"%s","cost":{"total_cost_usd":%s}}\n' $LRS "$c" > "$CLAUDE_CONFIG_DIR/coordinator/sessions/$LRS.json"; }
LA=(--session $LRS --task 80 --role worker --kind ordinary --model opus --effort high --estimate 3 --estimate-time 30 --date 2026-10-31)
# lrrow <want "tokens cost start wall active">: the last row's cells
lrrow() { local g; g="$(for v in tokens cost start wall active; do cell "$L" $v; done | tr '\n' ' ')"; [ "$g" = "$1 " ] && ok || bad "the row: '$g', want '$1'"; }
fresh "add --later-round: round 2 is the session's numbers less round 1's, round 3 less both; the start the session's (#806)"
printf '%s\n' "$H" > "$L"; grow 1.5 00 02
run add --log "$L" "${LA[@]}" --result "rework 1"; code 0; lrrow "2000 1.5000 2026-10-11T10:00:00Z 2 2"
grow 4 04 05; cp "$L" "$L.before"
run add --log "$L" "${LA[@]}" --result "rework 2"; code 1; has "^runs: a row for session start 2026-10-11T10:00:00Z and role worker is already in "; same "$L" "$L.before"
run add --log "$L" "${LA[@]}" --result "rework 2" --later-round; code 0; lrrow "2000 2.5000 2026-10-11T10:00:00Z 5 3"
printf '%s\n' "$out" | grep -qxF -- "$(lastline "$L")" && ok || bad "the written row is not printed"
grow 4.25 07; run add --log "$L" "${LA[@]}" --result approved --later-round; code 0; lrrow "1000 0.2500 2026-10-11T10:00:00Z 7 2"
[ "$(rows "$L")" = 3 ] && ok || bad "rows: $(rows "$L"), want 3"
run task --log "$L" --task 80; code 0; has '^1 4\.25$'
printf 'date\ttask\trole\tkind\tmodel\tcost\tstart\nx\t80\tworker\tk\tm\t1\tS1\nx\t80\tworker\tk\tm\t1\tS1\nx\t80\tworker\tk\tm\t1\t\nx\t80\tworker\tk\tm\t1\t\nx\t80\tworker\tk\tm\t1\tS2\n' > "$L.t"
run task --log "$L.t" --task 80; code 0; has '^4 5\.00$'
rstats() { bash "$core/scripts/run-stats.sh" "$@" | tr -d '\r'; }
rstats "$L" | grep -q "^ordinary	opus	1	4.25	" && ok || bad "run-stats does not sum the task's rows: $(rstats "$L")"
fresh "add --later-round: the earlier rows more than the session now - each cell floored at 0"
printf '%s\n2026-10-30\t80\tworker\tordinary\topus\thigh\t3\t99999\t9\tdone\t2026-10-11T10:00:00Z\t7\t99\t\t30\n' "$H" > "$L"
run add --log "$L" "${LA[@]}" --result done --later-round; code 0; lrrow "0 0.0000 2026-10-11T10:00:00Z 7 0"
fresh "add --later-round refused, the file unchanged: no earlier row (exit 2), another task id's row (exit 2), --in, roles assistant and coordinator"
printf '%s\n' "$H" > "$L"; cp "$L" "$L.before"
run add --log "$L" "${LA[@]}" --result done --later-round; code 2; has '^runs: --later-round: '; same "$L" "$L.before"
printf '%s\n2026-10-30\t80.1\tworker\tordinary\topus\thigh\t3\t1\t1\tdone\t2026-10-11T10:00:00Z\t7\t1\t\t30\n' "$H" > "$L"; cp "$L" "$L.before"
run add --log "$L" "${LA[@]}" --result done --later-round; code 2; has '^runs: --later-round: .* task 80\.1, not 80$'; same "$L" "$L.before"
run add --log "$L" --in 80 --tokens 5 --task 80 --role verifier --kind verifier --model opus --effort low --estimate - --estimate-time - --result pass --later-round; code 2; same "$L" "$L.before"
for r in assistant coordinator; do run add --log "$L" --session $LRS --task 80 --role $r --kind $r --model opus --effort high --estimate - --estimate-time - --result done --later-round; code 2; same "$L" "$L.before"; done
fresh "add --later-round: a CRLF file with a BOM keeps both; the row ends CRLF"
printf '\xEF\xBB\xBF%s\r\n2026-10-30\t80\tworker\tordinary\topus\thigh\t3\t1000\t1\tdone\t2026-10-11T10:00:00Z\t7\t1\t\t30\r\n' "$H" > "$L"
run add --log "$L" "${LA[@]}" --result done --later-round; code 0; lrrow "4000 3.2500 2026-10-11T10:00:00Z 7 6"
[ "$(grep -c $'\xEF\xBB\xBF' "$L")" = 1 ] && [ "$(tail -c 2 "$L" | od -An -c | tr -d ' ')" = '\r\n' ] && [ "$(tr -cd '\n' < "$L" | wc -c | tr -d ' ')" = "$(crs "$L")" ] && ok || bad "the BOM or a CRLF was lost"

# #863: a subagent resumed for another round appends to its own agent-<id>.jsonl. A later `add --in --agent` row holds the
# transcript's tokens, own cost and active less the earlier rows of its start whose cost is `in ...`; the start and the wall
# stay the transcript's; nothing new since those rows: refused, exit 2, a `runs:` line naming their start, the file unchanged
AG3=abc863; AGF="$CLAUDE_CONFIG_DIR/projects/p490/parent490/subagents/agent-$AG3.jsonl"; S3=2026-10-13T10:00:00Z
# around <HH:MM>...: the agent's transcript gets one message of 1000 tokens (0.1000 at the prices below) at each 2026-10-13T<HH:MM>
around() { local m; for m in "$@"; do printf '{"type":"assistant","message":{"id":"msg_r%s","model":"claude-opus-5-5","usage":{"input_tokens":1000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":0}},"timestamp":"2026-10-13T%s:00.000Z"}\n' "$m" "$m" >> "$AGF"; done; }
# agrow <file> <want "tokens cost start wall active own_cost">: the file's last row
agrow() { local g; g="$(lastline "$1" | awk -F'\t' '{ print $8, $9, $11, $12, $13, $16 }')"; [ "$g" = "$2" ] && ok || bad "the row: '$g', want '$2'"; }
fresh "add --in --agent, an agent resumed for rounds 2 and 3: each row the new records' tokens, own cost and active; the start and the wall the transcript's (#863)"
printf '%s\n' "$H" > "$L"; printf 'claude-opus-5-5 100 0 0 0\n' > "$tmp/prices.txt"; RA=(--in coordinator --tokens 1 --agent $AG3 "${V[@]}")
around 10:00 10:02; run add --log "$L" "${RA[@]}"; code 0; agrow "$L" "2000 in coordinator $S3 2 2 0.2000"
around 10:30 10:31; run add --log "$L" "${RA[@]}"; code 0; agrow "$L" "2000 in coordinator $S3 31 1 0.2000"
printf '%s\n' "$out" | grep -qxF -- "$(lastline "$L")" && ok || bad "the written row is not printed"
around 11:00; run add --log "$L" "${RA[@]}"; code 0; agrow "$L" "1000 in coordinator $S3 60 0 0.1000"
name="add --in --agent: the three rows together are one row over the whole transcript (tokens, active, own cost)"
printf '%s\n' "$H" > "$L.one"; run add --log "$L.one" "${RA[@]}"; code 0; agrow "$L.one" "5000 in coordinator $S3 60 3 0.5000"
g="$(tr -d '\r' < "$L" | awk -F'\t' 'NR > 1 { k += $8; a += $13; o += $16 } END { printf "%d %d %d %.4f", NR - 1, k, a, o }')"
[ "$g" = "3 5000 3 0.5000" ] && ok || bad "the rows' count and sums: '$g', want '3 5000 3 0.5000'"
name="add --in --agent, no record since its rows: refused, exit 2, a line naming their start, the file unchanged"
cp "$L" "$L.before"; run add --log "$L" "${RA[@]}"; code 2; has "^runs: .*$S3"; same "$L" "$L.before"
# round 2 of #863: the earlier rows are the agent's own only when their task and role are the new row's too. Two agents of one
# parent whose first records share a second (parallel critics and verifiers) are not each other's earlier rounds.
# agadd <agentId> <task> <role>: its `add --in coordinator --agent` row
agadd() { run add --log "$L" --in coordinator --tokens 1 --agent "$1" --task "$2" --role "$3" --kind "$3" --model opus --effort low --estimate - --estimate-time - --result pass --date 2026-10-31; }
# twins <id1> <task1> <role1> <id2> <task2> <role2>: agent 1 of two records, agent 2 of three, both from 10:00:00; then agent 1 resumed
twins() { printf '%s\n' "$H" > "$L"; AGF="${AGF%/*}/agent-$1.jsonl"; around 10:00 10:02; AGF="${AGF%/*}/agent-$4.jsonl"; around 10:00 10:01 10:02
  agadd "$1" "$2" "$3"; code 0; agrow "$L" "2000 in coordinator $S3 2 2 0.2000"
  agadd "$4" "$5" "$6"; code 0; agrow "$L" "3000 in coordinator $S3 2 2 0.3000"
  AGF="${AGF%/*}/agent-$1.jsonl"; around 10:30; agadd "$1" "$2" "$3"; code 0; agrow "$L" "1000 in coordinator $S3 30 0 0.1000"; [ "$(rows "$L")" = 3 ] && ok || bad "rows: $(rows "$L"), want 3"; }
fresh "add --in --agent, two agents of one task started in the same second, roles critic and verifier: each first row its whole transcript; the critic's round 2 less its own row only"
twins c863a 49 critic v863a 49 verifier
fresh "add --in --agent, two verifiers of tasks 49 and 50 started in the same second: each first row its whole transcript; round 2 of the first less its own row only"
twins v863b 49 verifier v863c 50 verifier
fresh "add --in --agent: the rows of its start are another task's and another role's, each more than its transcript - not refused, its whole transcript"
printf '%s\n' "$H" > "$L"; for x in "50 verifier" "49 critic"; do printf '2026-10-30\t%s\tverifier\topus\tlow\t-\t99999\tin coordinator\tpass\t%s\t60\t99\t\t-\t9\twindows\n' "${x% *}	${x#* }" "$S3" >> "$L"; done
agadd $AG3 49 verifier; code 0; agrow "$L" "5000 in coordinator $S3 60 3 0.5000"; rm -f "$tmp/prices.txt"

# #866 (task 882): task adds a subagent's own_cost - a row whose cost cell is `in <parent>` - found by the header's name, else in the cell after CORE 7's
# columns, as add finds it; never a sub-contract's `in <lead>` row, a row with a number in its cost cell, an empty or unreadable own_cost; the form, the rounds and the folding as before
orow() { printf '2026-12-01\t%s\t%s\t%s\t%s\topus\n' "$1" "$2" "$3" "$4"; }   # orow <role> <task> <cost> <own_cost>
fresh "task: own_cost by the header's name - an in <parent> row adds it (0.50); an empty one, an unreadable one, a row with a cost number (9), a sub-contract's in <lead> row (7), another task's (5) add nothing"
{ printf 'date\trole\ttask\tcost\town_cost\tmodel\n'; orow worker 60 2.00 ''; orow critic 60 'in coordinator' 0.50; orow verifier 60 'in coordinator' ''; orow tester 60 'in coordinator' x; orow worker 60 1.00 9
  orow tester 60.1 'in 60-lead' 7; orow worker 60.1 0.25 ''; orow critic 600 'in coordinator' 5; orow worker 61 1.00 ''; orow verifier 61 2.50 ''; } > "$L"; cp "$L" "$L.before"
run task --log "$L" --task 60; code 0; has '^2 3\.75$'; same "$L" "$L.before"
run task --log "$L" --task 60.1; code 0; has '^1 3\.75$'
run task --log "$L" --task 61; code 0; has '^1 3\.50$'   # no subagent row: as before
for hd in "$H" ""; do fresh "task: own_cost in the cell after CORE 7's columns (0.75; not a cost row's 9) - ${hd:+a header without the column}${hd:+, not }no header"
  { [ -z "$hd" ] || printf '%s\n' "$hd"; printf '2026-12-01\t62\t%s\tordinary\topus\thigh\t3\t100\t%s\tdone\t\t\t\t\t30\t%s\n' worker 1.00 9 critic 'in coordinator' 0.75; } > "$L"
  run task --log "$L" --task 62; code 0; has '^1 1\.75$'; done
# #884 (task 882): add names what is missing in place of the usage - one line on stderr, exit 2, the log unchanged; a refused result word says which word fits
# one882 <pattern>: exit 2, nothing on stdout, one line, which matches; the log byte for byte
one882() { code 2; [ -z "$sout" ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] && ok || bad "expected one line, on stderr"; has "$1"; same "$L" "$L.before"; }
fresh "add: one missing argument, several, neither --session nor --in, an argument without its value - each named in one line; an unknown argument keeps the usage"
printf '%s\n%s\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"; M=(--task 12 --role worker --kind ordinary --model opus --estimate 3 --result done)
runio add --log "$L" --session $W1S "${M[@]}" --effort medium; one882 '^runs: --estimate-time is missing$'
runio add --log "$L" --session $W1S "${M[@]}"; one882 '^runs: missing: --effort --estimate-time$'
runio add --log "$L" "${A[@]}" --result done; one882 '^runs: .*(--session.*--in|--in.*--session)'
runio add --log "$L" --session $W1S "${A[@]}" --result done --date; one882 '^runs: .*--date'
run add --log "$L" --session $W1S "${A[@]}" --result done --bogus x; code 2; has 'scripts/runs\.sh add --log'; same "$L" "$L.before"
fresh "add: a refused result word - today's line, then in the same line the words that fit: rework <n>, failed, ready"
printf '%s\n%s\n' "$H" "$OLD" > "$L"; cp "$L" "$L.before"; T="runs: result 'changes requested' is not one of: approved done pass 'rework <n>' escalated failed dropped ready"
runio add --log "$L" --session $W1S "${A[@]}" --result "changes requested"; one882 "^$T"; t="${out#"$T"}"
case "$t" in *'rework <n>'*failed*ready*|*'rework <n>'*ready*failed*|*failed*'rework <n>'*ready*|*failed*ready*'rework <n>'*|*ready*'rework <n>'*failed*|*ready*failed*'rework <n>'*) ok ;; *) bad "after today's line, not all of: rework <n>, failed, ready" ;; esac

# #883: check --self also names that session's subagents with no row. Fixture agents of two sessions, each in a project folder of another name; no real transcript or text
SX=1a2b3c4d-0000-4000-8000-000000000883 SY=2b3c4d5e-0000-4000-8000-000000000883; SD="$CLAUDE_CONFIG_DIR/projects"; mkdir -p "$SD/-any-883/$SX/subagents" "$SD/-else-883/$SY/subagents"
# sub <folder>/<session> <agent id> <the first record's timestamp|""> <agentType|- for no meta> [<isBuiltIn>]: the transcript's first record, the prompt in it, and its meta (one line, no line end)
sub() { local f="$SD/$1/subagents/agent-$2"
  printf '{"parentUuid":null,"isSidechain":true,"agentId":"%s","type":"user","message":{"role":"user","content":"SECRET883 prompt"},"uuid":"u1"%s,"cwd":"/x"}\n' "$2" "${3:+,\"timestamp\":\"$3\"}" > "$f.jsonl"
  [ "$4" = - ] || printf '{"agentType":"%s","isBuiltIn":%s,"description":"SECRET883 words"}' "$4" "${5:-false}" > "$f.meta.json"; }
arow() { printf '2026-11-22\t88\tverifier\tverifier\topus\tlow\t-\t100\t%s\tpass\t%s\t1\t1\t\t-\n' "$1" "$2"; }   # arow <cost cell> <start>: a run row
x=-any-883/$SX; sub $x aa01 2026-11-01T10:00:00.000Z verifier; sub $x aa02 2026-11-02T10:00:05.250Z tester; sub $x aa03 2026-11-03T10:00:07.000Z critic
sub $x bb01 2026-11-04T09:30:00.100Z critic; sub $x bb02 2026-11-04T09:30:00.900Z critic; sub $x cc01 2026-11-05T10:00:00.000Z claude-code-guide true
sub $x dd01 2026-11-06T08:00:00.000Z -; sub $x dd02 2026-10-20T08:00:00.000Z -; printf '{"description":"SECRET883 words"}' > "$SD/$x/subagents/agent-dd02.meta.json"
sub $x ee01 "" verifier; printf '{"type":"assistant","timestamp":"2026-11-07T10:00:00.000Z"}\n' >> "$SD/$x/subagents/agent-ee01.jsonl"
# the rows: aa01's start twice (a later round), one of bb01 and bb02's second under a short id, an old one without a start; the listing holds no finished session
fresh "check --self: three subagents, one with a row - the two without named with their type and start; the second row of the first's start hides neither"
{ printf '%s\n' "$H"; arow "in coordinator" 2026-11-01T10:00:00Z; arow "in coordinator" 2026-11-01T10:00:00Z; arow "in ${SX:0:8}" 2026-11-04T09:30:00Z; arow "in coordinator" ""; } > "$L"
one $DI $DIS "#22 worker" done idle; run check --log "$L" --root "$ROOT" --self $SX; code 0; o1="$out"
has "^MISSING-AGENT aa03 critic 2026-11-03T10:00:07Z\$"; has "^MISSING-AGENT aa02 tester 2026-11-02T10:00:05Z\$"; hasnt " aa01 "
name="check --self: two of one start second, one row of it (in <short id>) - one named"
[ "$(printf '%s\n' "$out" | grep -cE '^MISSING-AGENT bb0[12] critic 2026-11-04T09:30:00Z$')" = 1 ] && ok || bad "want one line, of bb01 or bb02"
name="check --self: isBuiltIn true is not listed; no meta, and a meta with neither field: listed with -"
hasnt " cc01 "; has "^MISSING-AGENT dd01 - 2026-11-06T08:00:00Z\$"; has "^MISSING-AGENT dd02 - 2026-10-20T08:00:00Z\$"
name="check --self: no timestamp in the first record - listed with -; the row without a start does not cover it"
has "^MISSING-AGENT ee01 verifier -\$"
name="check --self: newest first; six lines, none of another session's agents; never ALL LOGGED with an agent missing; no word of a prompt or a description"
[ "$(printf '%s\n' "$out" | awk '$1 == "MISSING-AGENT" && $4 != "-" { printf "%s ", $2 }' | sed 's/bb0[12]/bb/')" = "dd01 bb aa03 aa02 dd02 " ] && ok || bad "the order by start, want: dd01 bb0x aa03 aa02 dd02"
[ "$(printf '%s\n' "$out" | grep -c .)" = 6 ] && ok || bad "lines: $(printf '%s\n' "$out" | grep -c .), want 6"; hasnt "ALL LOGGED"; hasnt SECRET883
name="check --self: the short id (8 characters) gives the same as the full one"
run check --log "$L" --root "$ROOT" --self ${SX:0:8}; { [ "$out" = "$o1" ] && [ "${out#MISSING-AGENT }" != "$out" ]; } && ok || bad "differs from the full id's output, or names no agent"
fresh "check --self: a row with a number in its cost cell and the start of a subagent with no row - a session's own row, it covers none (#901)"
{ printf '%s\n' "$H"; arow "in coordinator" 2026-11-01T10:00:00Z; arow 1.25 2026-11-02T10:00:05Z; } > "$L"
run check --log "$L" --root "$ROOT" --self $SX; code 0; has "^MISSING-AGENT aa02 tester 2026-11-02T10:00:05Z\$"; hasnt " aa01 "
# 12 agents of the other session, their ids not in the order of their starts (the day 9 + i, the second i); $all their lines newest first, $top the 10 newest, each after a line end
all="" top="" nl=$'\n'; i=12; while [ $i -ge 1 ]; do case $((i % 3)) in 0) ty=verifier ;; 1) ty=critic ;; *) ty=tester ;; esac; printf -v s '%02d' $i; s="2026-11-$((9 + i))T10:00:$s"
  sub -else-883/$SY ff$((i * 5 % 13)) $s.500Z $ty; all="$all${all:+$nl}MISSING-AGENT ff$((i * 5 % 13)) $ty ${s}Z"; [ $i -lt 3 ] || top="$top${nl}MISSING-AGENT ff$((i * 5 % 13)) $ty ${s}Z"
  [ $i -lt 2 ] || arow "in coordinator" ${s}Z >> "$tmp/rows883"; i=$((i - 1)); done
fresh "check --self: 12 without a row - after the session's line the 10 newest, then one line for the 2 more with the oldest's start"
printf '%s\n' "$H" > "$L"; one $DN $DNS "#20 worker" done; run check --log "$L" --root "$ROOT" --self $SY; code 0
[ "$(printf '%s\n' "$out" | head -n 11)" = "MISSING $DN #20 worker $(st $DNS start)$top" ] && ok || bad "the first 11 lines, want the session's line and the 10 newest agents"
has "^MISSING-AGENT 2 more, the oldest 2026-11-10T10:00:01Z \(--since (<YYYY-MM-DD>|2026-11-10) lists from a date\)\$"; [ "$(printf '%s\n' "$out" | grep -c .)" = 12 ] && ok || bad "lines: $(printf '%s\n' "$out" | grep -c .), want 12"
name="check --self --since: every one from that date, the 12, no limit and no line of more"; one $DI $DIS "#22 worker" done idle
run check --log "$L" --root "$ROOT" --self $SY --since 2026-11-10; code 0; [ "$out" = "$all" ] && ok || bad "want the 12 lines, newest first, nothing else"
name="check without --self, the agents there: the output as before, byte for byte"; run check --log "$L" --root "$ROOT"; code 0; [ "$out" = "ALL LOGGED" ] && ok || bad "want ALL LOGGED alone"
name="check --self of a session with no subagents folder: the output as before, byte for byte"; run check --log "$L" --root "$ROOT" --self $COS; code 0; [ "$out" = "ALL LOGGED" ] && ok || bad "want ALL LOGGED alone"
fresh "check --self --since: each agent from that date has its row, the older one is not listed - ALL LOGGED"; { printf '%s\n' "$H"; cat "$tmp/rows883"; } > "$L"
run check --log "$L" --root "$ROOT" --self $SY --since 2026-11-11; code 0; [ "$out" = "ALL LOGGED" ] && ok || bad "want ALL LOGGED alone"

echo "runs ($kind${1:+ $1}): $pass passed, $fail failed"
[ "$fail" = 0 ]
