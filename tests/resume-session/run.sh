#!/usr/bin/env bash
# #787: scripts/resume-session.sh against a stub claude (the real one is never called). Exit 1 if any check fails.
#   tests/resume-session/run.sh sh
# The stopped and resumed rows, the resume's stdout and its `woke` stderr are as measured (Claude Code 2.1.350,
# Windows); the copies' outputs are made up (not measured). The .ps1 shim: tests/check-shims/run.sh.
# The stub ($STUB_D, one folder a case): every call is a line of `calls` (its arguments, each followed by `|`);
# `agents --json --all` prints `before`, after a resume `after` (without --all: the live decoy row only; `listfail`:
# exit 1); `--bg` writes its folder to `pwd`, prints `out` and, on stderr, `err`, and exits 1 with `bgfail` (#796); `stop` /
# `rm` fail with `fail-<verb>`. The saved options (#916): `cfg/jobs/<short>/state.json`, which `--bg` overwrites with `rewrite`.
# The n-th `agents` call (#926, counted from `calls`): `read<n>` becomes `before` from then on, `listfail<n>` makes `listfail`.
set -u
[ "${1:-sh}" = sh ] || { echo "usage: $0 sh" >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
command -v cygpath >/dev/null 2>&1 && win=1 || win=""
mkdir -p "$tmp/bin" "$tmp/proj/.claude/worktrees/787-resume-probe" "$tmp/elsewhere" "$tmp/cfg/projects/p"
git init -q "$tmp/proj"
R="$(cd "$tmp/proj" && pwd -P)"; [ -z "$win" ] || R="$(cygpath -m "$R")"
# js <path>: as the listing writes a folder - on Windows backslashes, each doubled in JSON
js() { if [ -n "$win" ]; then cygpath -w "$1" | sed 's/\\/\\\\/g'; else printf '%s' "$1"; fi; }
cat > "$tmp/bin/claude" <<'EOF'
#!/usr/bin/env bash
D="$STUB_D"
{ printf '%s|' "$@"; echo; } >> "$D/calls"
case "${1:-}" in
  agents)
    k="$(grep -c '^agents|' "$D/calls")"; [ ! -e "$D/read$k" ] || cp "$D/read$k" "$D/before"; [ ! -e "$D/listfail$k" ] || : > "$D/listfail"
    [ ! -e "$D/listfail" ] || { echo "Error: cannot reach the background daemon" >&2; exit 1; }
    case " $* " in *" --all "*) ;; *) cat "$D/live"; exit 0 ;; esac
    if [ -e "$D/resumed" ]; then cat "$D/after"; else cat "$D/before"; fi ;;
  --bg) pwd -P > "$D/pwd"; : > "$D/resumed"; [ ! -e "$D/rewrite" ] || cp "$D/rewrite" "$D/cfg/jobs/f018818b/state.json"
    [ ! -e "$D/hold" ] || { sleep 30 & echo $! > "$D/held"; }; cat "$D/out"; cat "$D/err" >&2; [ ! -e "$D/bgfail" ] || exit 1 ;;
  stop|rm) [ ! -e "$D/fail-$1" ] || { echo "No job matching '$2'. Run claude agents to list jobs." >&2; exit 1; }; echo "$1 $2" ;;
esac
exit 0
EOF
chmod +x "$tmp/bin/claude"; export PATH="$tmp/bin:$PATH" CLAUDE_CONFIG_DIR="$tmp/cfg"
[ "$(command -v claude)" = "$tmp/bin/claude" ] || { echo "FAIL: the stub claude is not first on PATH"; exit 1; }
SID=f018818b-55d3-485a-9d19-5f005265788d; NAME="#787 resume probe"; MSG='Re-read BRIEF.md and "NOTES.md", then continue'
WOKE="note: woke session f018818b with its saved options (--name, --effort, --permission-mode, --settings, --model)."
JR="$(js "$R")"; JW="$(js "$R/.claude/worktrees/787-resume-probe")"
# the original's start, which its run row holds; the task's later row is another session's
printf '{"type":"assistant","sessionId":"%s","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":1}},"timestamp":"2026-12-10T09:00:00.000Z"}\n' "$SID" > "$tmp/cfg/projects/p/$SID.jsonl"
runs="$tmp/RUNS.tsv"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' date task role kind model effort estimate tokens cost result start \
  2026-12-10 787 worker ordinary opus high 1 100 0.50 done 2026-12-10T09:00:00Z \
  2026-12-11 787 verifier ordinary sonnet high 1 100 0.20 approved 2026-12-11T09:00:00Z > "$runs"
cp "$runs" "$tmp/RUNS.orig"
DECOY='{"pid": 7, "id": "a1111111", "cwd": "'"$JR"'", "kind": "background", "sessionId": "a1111111-0000-4000-8000-000000000001", "name": "#5 other", "status": "busy", "state": "working"}'
# row <cwd as JSON> <name> [status] [state]: the probed session's row (state: done)
row() { local s=""; [ -z "${3:-}" ] || s=' "status": "'"$3"'",'
  printf '{\n "id": "f018818b",\n "cwd": "%s",\n "kind": "background",\n "startedAt": 1797451404208,\n "sessionId": "%s",\n "name": "%s",\n%s "state": "%s"\n}' "$1" "$SID" "$2" "$s" "${4:-done}"; }
list() { if [ -n "${2:-}" ]; then printf '[\n%s,\n%s\n]\n' "$DECOY" "$2"; else printf '[\n%s\n]\n' "$DECOY"; fi > "$1"; }
printed() { printf 'backgrounded · %s · %s\n  claude agents             list sessions\n  claude attach %s    open in this terminal\n  claude logs %s      show recent output\n  claude stop %s      stop this session\n' "$1" "$NAME" "$1" "$1" "$1" > "$D/out"; }
n=0; fail=0; bad() { echo "FAIL ($what) $1"; fail=1; }
new() { what="$1"; n=$((n + 1)); D="$tmp/c$n"; cfg="$tmp/cfg"; hm=""; mkdir -p "$D"; : > "$D/calls"; list "$D/live"
  list "$D/before" "$(row "$JR" "$NAME")"; list "$D/after" "$(row "$JW" "$NAME" idle)"; printed f018818b; printf '%s\n' "$WOKE" > "$D/err"; }
# run: with cfg as CLAUDE_CONFIG_DIR, or, with hm set, without it and hm as HOME
run() { (export CLAUDE_CONFIG_DIR="$cfg"; [ -z "$hm" ] || { unset CLAUDE_CONFIG_DIR; export HOME="$hm"; }
  cd "${wd:-$R}" && STUB_D="$D" bash "$core/scripts/resume-session.sh" "$@") > "$D/o" 2> "$D/e" < /dev/null; rc=$?; out="$(cat "$D/o" "$D/e" | tr -d '\r')"; wd=""; }
ex() { [ "$rc" = "$1" ] || bad "exit $rc, expected $1: $(printf '%s' "$out" | head -c 300)"; }
has() { printf '%s\n' "$out" | grep -qF -- "$1" || bad "no '$1' in: $(printf '%s' "$out" | head -c 300)"; }
isline() { printf '%s\n' "$out" | grep -qxF -- "$1" || bad "no line '$1' in: $(printf '%s' "$out" | head -c 300)"; }
hasnot() { ! printf '%s\n' "$out" | grep -qF -- "$1" || bad "'$1' is printed: $(printf '%s' "$out" | head -c 300)"; }
# untouched [verbs]: no such call was made (default: no resume, stop or rm)
untouched() { ! grep -qE "^(${1:---bg|stop|rm})\|" "$D/calls" || bad "claude was called: $(grep -v '^agents' "$D/calls" | head -c 300)"; }
resumed() { [ "$(grep '^--bg|' "$D/calls")" = "--bg|--resume|$SID|$MSG|" ] || bad "the resume call: '$(grep -v '^agents' "$D/calls" | head -c 300)', expected '--bg|--resume|$SID|<the message>|' once"; }
# copy <short>: the resume, then stop and rm of the printed short id, exit 3
copy() { ex 3; resumed; isline "COPY STOPPED $1"; has start-worker; hasnot "RESUMED "
  [ "$(grep -E '^(stop|rm)\|' "$D/calls")" = "$(printf 'stop|%s|\nrm|%s|' "$1" "$1")" ] || bad "expected claude stop $1, then rm $1: $(grep -E '^(stop|rm)\|' "$D/calls" | tr '\n' ' ')"; }
# --- resumed: the woke line with --settings; from another folder, the resume runs in --root
new "resumed, a short id"; : > "$D/hold"; wd="$tmp/elsewhere"; run f018818b "$MSG" --root "$R"
ex 0; resumed; isline "RESUMED f018818b $NAME"; hasnot "NAME CHANGED"; untouched "stop|rm"
kill "$(cat "$D/held" 2>/dev/null)" 2>/dev/null || bad "a process claude left running: the script waited for it (#770), or claude was not called"
want="$(cd "$R" && pwd -P)"; [ "$(cat "$D/pwd" 2>/dev/null)" = "$want" ] || bad "the resume ran in '$(cat "$D/pwd" 2>/dev/null)', not in the project root $want"
new "resumed, the full id, a worktree cwd, no --root"; list "$D/before" "$(row "$JW" "$NAME")"; run "$SID" "$MSG"
ex 0; resumed; isline "RESUMED f018818b $NAME"
new "a changed name"; list "$D/after" "$(row "$JW" "Re-read BRIEF.md and continue" idle)"; run f018818b "$MSG" --root "$R"
ex 0; has "RESUMED f018818b "; untouched "stop|rm"
isline "NAME CHANGED $NAME -> Re-read BRIEF.md and continue: the owner types /rename $NAME in that session"
new "a changed name, the full id, another sessionId in the row right after the resume"   # measured on 2.1.358 (#916)
list "$D/after" "$(SID=0ddba11e-0000-4000-8000-000000000002; row "$JW" "Re-read" idle)"; run "$SID" "$MSG" --root "$R"
ex 0; isline "RESUMED f018818b $NAME"; isline "NAME CHANGED $NAME -> Re-read: the owner types /rename $NAME in that session"
# --- refused: nothing resumed, stopped or removed
new "a removed session"; list "$D/before"; run f018818b "$MSG" --root "$R"; ex 1; untouched; has start-worker
new "a row with a status"; list "$D/before" "$(row "$JW" "$NAME" idle)"; run f018818b "$MSG" --root "$R"; ex 1; untouched
new "a failed listing"; : > "$D/listfail"; run f018818b "$MSG" --root "$R"; ex 4; untouched
new "another project: a folder whose name begins as the root's"; list "$D/before" "$(row "$(js "$R-2")" "$NAME")"; run f018818b "$MSG" --root "$R"; ex 5; untouched
new "another project: a C:\\ cwd"; list "$D/before" "$(row 'C:\\dev\\other-project' "$NAME")"; run "$SID" "$MSG" --root "$R"; ex 5; untouched
# --- a copy, or a lost guard: stopped and removed
new "started a copy"; printed c0ffee12; echo "note: session f018818b is still running; started a copy as c0ffee12." > "$D/err"
run f018818b "$MSG" --root "$R" --runs "$runs"; copy c0ffee12
j="$(printf '%s\n' "$out" | grep -F c0ffee12 | grep -w dropped | sed 's/start-worker//g')"
{ printf '%s\n' "$j" | grep -w 787 | grep -qw worker && ! printf '%s\n' "$j" | grep -qw verifier; } ||
  bad "no line with the copy's id, task 787, role worker (the original's row) and dropped: $(printf '%s' "$out" | head -c 400)"
cmp -s "$runs" "$tmp/RUNS.orig" || bad "the run log was changed"
new "only backgrounded, no --runs"; printed c0ffee12; : > "$D/err"; run f018818b "$MSG" --root "$R"; copy c0ffee12
printf '%s\n' "$out" | grep -F c0ffee12 | grep -qw dropped || bad "no line with the copy's id and dropped"
# --- the original printed (#796): stopped, never removed, exit 6, no dropped line
# kept <line>: the resume, one claude stop of the original (its short or full id), no claude rm, the line given, exit 6
kept() { ex 6; resumed; untouched rm; isline "$1"; hasnot dropped; hasnot "COPY STOPPED"; hasnot "RESUMED "
  local s; s="$(grep -E '^stop\|' "$D/calls")"
  [ "$s" = "stop|f018818b|" ] || [ "$s" = "stop|$SID|" ] || bad "expected one claude stop of f018818b or $SID: '$(grep -v '^agents' "$D/calls" | tr '\n' ' ')'"; }
UNREAD="RESUME UNREAD f018818b: no woke line it can read - stopped, not removed; the resume's output may have changed form: read its transcript, fix the reader (cc-formats), then resume again"
new "the short id printed, no woke line"; : > "$D/err"; run f018818b "$MSG" --root "$R"; kept "$UNREAD"
new "the full sessionId printed, no woke line"; printed "$SID"; : > "$D/err"; run f018818b "$MSG" --root "$R"; kept "$UNREAD"
new "the short id printed, a woke line in another form"
echo "note: resumed session f018818b with its saved options (--name, --effort, --permission-mode, --settings, --model)." > "$D/err"
run f018818b "$MSG" --root "$R"; kept "$UNREAD"
new "the short id printed and the woke line, a non-zero exit"; : > "$D/bgfail"; run f018818b "$MSG" --root "$R"; kept "$UNREAD"
new "woke without --settings"; echo "${WOKE/ --settings,/}" > "$D/err"; run f018818b "$MSG" --root "$R"
kept "GUARD LOST f018818b: woke without --settings - stopped, not removed; never resume it again, a fresh session through start-worker"
for v in stop rm; do
  new "a copy, claude $v fails"; printed c0ffee12; : > "$D/err"; : > "$D/fail-$v"; run f018818b "$MSG" --root "$R"
  ex 4; has c0ffee12; grep -qx "$v|c0ffee12|" "$D/calls" || bad "claude $v c0ffee12 was not called"
done
# --- a session saved without --settings (#916). BARE and the state file's form are measured (2.1.358, Windows: a session started
# without --settings, stopped, resumed raw: the same id, one row, respawnFlags unchanged)
BARE="note: woke session f018818b with its saved options (--name, --model)."
NOSET="no --settings saved: started without a safety file, resumed as it was"
LOST="GUARD LOST f018818b: woke without --settings - stopped, not removed; never resume it again, a fresh session through start-worker"
CC="CORE Coordinator"
items() { printf '[\n    "%s"' "$1"; shift; printf ',\n    "%s"' "$@"; printf '\n  ]'; }
# state <the value of respawnFlags as JSON>: the state file's text; its intent names --settings, which is no saved option
state() { printf '{\n  "state": "done",\n  "template": "bg",\n  "respawnFlags": %s,\n  "intent": "start without --settings",\n  "name": "x"\n}\n' "$1"; }
# bare <case> <name as JSON> [item...]: a row of this name that wakes with BARE; saved: --name, --model and the items
bare() { new "$1"; local nm="$2"; shift 2; list "$D/before" "$(row "$JR" "$nm")"; list "$D/after" "$(row "$JR" "$nm" idle)"
  echo "$BARE" > "$D/err"; cfg="$D/cfg"; S="$cfg/jobs/f018818b/state.json"; mkdir -p "$cfg/jobs/f018818b"
  state "$(items --name "$nm" --model opus "$@")" > "$S"; }
# asitwas <name>: RESUMED and the second line right under it, nothing stopped
asitwas() { ex 0; resumed; untouched "stop|rm"; isline "$NOSET"
  case "$out" in *"RESUMED f018818b $1
$NOSET"*) ;; *) bad "not 'RESUMED f018818b $1' and the second line under it: $(printf '%s' "$out" | head -c 300)" ;; esac; }
lost() { run f018818b "$MSG" --root "$R"; kept "$LOST"; hasnot "$NOSET"; }
# bg, reap: each case is a subshell of its own in the background, six at a time (a case takes seconds on Windows); its exit code is its verdict
pids=""; bg() { pids="$pids $!"; n=$((n + 1)); [ $((n % 6)) != 0 ] || reap; }
reap() { local p; for p in $pids; do wait "$p" || fail=1; done; pids=""; }
( bare "a coordinator, none saved" "$CC"; run f018818b "$MSG" --root "$R"; asitwas "$CC"; hasnot "NAME CHANGED"; exit $fail ) & bg
( bare "a coordinator, none saved, in ~/.claude, the full id" "WOW Coordinator Main"; hm="$D/home"; mkdir -p "$hm/.claude"; mv "$cfg/jobs" "$hm/.claude/jobs"
  run "$SID" "$MSG"; asitwas "WOW Coordinator Main"; exit $fail ) & bg
( bare "a coordinator, none saved, a ] and a \\\" in its name, renamed" 'WOW \"] Coordinator'; list "$D/after" "$(row "$JR" "Re-read" idle)"
  run f018818b "$MSG" --root "$R"; asitwas 'WOW "] Coordinator'
  isline 'NAME CHANGED WOW "] Coordinator -> Re-read: the owner types /rename WOW "] Coordinator in that session'; exit $fail ) & bg
( bare "a coordinator, none saved, Probe916 is not the word probe" "Probe916 Coordinator"; run f018818b "$MSG" --root "$R"
  asitwas "Probe916 Coordinator"; exit $fail ) & bg
# as before #916: no coordinator's name, each for its own reason
for v in "nightly notes" "core coordinator" "pd-105 worker r2: the Coordinator bar" "#7 Coordinator bar" "#7 worker: the Coordinator bar" "worker: x Coordinator" "x Tester: Coordinator" "x lead: Coordinator" \
  "x verifier: Coordinator" "x critic: Coordinator" "x researcher: Coordinator" "x assistant: Coordinator" "x Probe: Coordinator" "Coordinators bar"; do
  ( bare "none saved, the name '$v'" "$v"; lost; exit $fail ) & bg
done
# as before #916: a coordinator that had --settings (the resume rewrites the file without it: it is read before), or whose file is unread
( bare "a coordinator, --settings saved" "$CC"; cp "$S" "$D/rewrite"; state "$(items --name "$CC" --settings "E:\\\\x\\\\s.json")" > "$S"; lost; exit $fail ) & bg
( bare "a coordinator, --settings=<file> saved" "$CC" "--settings=/x/s.json"; lost; exit $fail ) & bg
( bare "a coordinator, a ] and a \\\" in its name before --settings" 'WOW \"] Coordinator' --settings /x/s.json; lost; exit $fail ) & bg
( bare "a coordinator, no state file" "$CC"; mv "$S" "$S.away"; lost; exit $fail ) & bg
( bare "a coordinator, an empty state file" "$CC"; : > "$S"; lost; exit $fail ) & bg
( bare "a coordinator, a state file cut inside the array" "$CC"; printf '{\n  "respawnFlags": [\n    "--name",\n    "%s"' "$CC" > "$S"; lost; exit $fail ) & bg
( bare "a coordinator, no respawnFlags" "$CC"; printf '{\n  "state": "done",\n  "name": "%s"\n}\n' "$CC" > "$S"; lost; exit $fail ) & bg
( bare "a coordinator, an empty array" "$CC"; state "[]" > "$S"; lost; exit $fail ) & bg
( bare "a coordinator, respawnFlags no array" "$CC"; state '"--model opus"' > "$S"; lost; exit $fail ) & bg
# #926: the reader's other conditions, a case each (the name `Coordinators bar` is in the list above)
( bare "a coordinator, a state file cut right after the array" "$CC"; printf '{\n  "respawnFlags": %s' "$(items --name "$CC" --model opus)" > "$S"; lost; exit $fail ) & bg
for v in 5 '["--effort"]'; do
  ( bare "a coordinator, the array holds $v" "$CC"; state "[\"--name\", \"$CC\", $v]" > "$S"; lost; exit $fail ) & bg
done
for v in '"flags": @' '"respawnFlags": {"x": @}' '"respawnFlagsOld": @' '"respawnFlags" @'; do
  ( bare "a coordinator, the array of strings as ${v/@/[...]}" "$CC"; a="$(items --name "$CC" --model opus)"
    printf '{\n  "state": "done",\n  %s,\n  "name": "x"\n}\n' "${v/@/$a}" > "$S"; lost; exit $fail ) & bg
done
( bare "a coordinator, --settings saved and named by the woke line" "$CC" --settings /x/s.json; echo "$WOKE" > "$D/err"
  run f018818b "$MSG" --root "$R"; ex 0; isline "RESUMED f018818b $CC"; hasnot "$NOSET"; untouched "stop|rm"; exit $fail ) & bg
( bare "a coordinator, none saved, a copy" "$CC"; printed c0ffee12; echo "note: session f018818b is still running; started a copy as c0ffee12." > "$D/err"
  run f018818b "$MSG" --root "$R"; copy c0ffee12; exit $fail ) & bg
( bare "a coordinator, none saved, no woke line" "$CC"; : > "$D/err"; run f018818b "$MSG" --root "$R"; kept "$UNREAD"; exit $fail ) & bg
( bare "a coordinator, none saved, a non-zero exit" "$CC"; : > "$D/bgfail"; lost; exit $fail ) & bg
# --- #926: a row `working` with no status is read again, `sleep 1` before each read, at most 15 times. The stub sleep stands first
# on PATH in these cases only and writes its calls down: nothing here waits in real time
mkdir "$tmp/slp"; printf '#!/bin/sh\necho "$*" >> "$STUB_D/sleeps"\n' > "$tmp/slp/sleep"; chmod +x "$tmp/slp/sleep"
# wcase <case> [status]: the row is `working` at every read (with no status unless one is given), until a `read<n>`
wcase() { new "$1"; export PATH="$tmp/slp:$PATH"; : > "$D/sleeps"; list "$D/before" "$(row "$JR" "$NAME" "${2:-}" working)"; }
# waited <n>: n listings read before the resume (with no resume: in all), a `sleep 1` before each but the first
waited() { local r s; r="$(sed '/^--bg|/,$d' "$D/calls" | grep -c '^agents|')"; s="$(grep -cx 1 "$D/sleeps")"
  [ "$r $s $(grep -c '' "$D/sleeps")" = "$1 $(($1 - 1)) $(($1 - 1))" ] || bad "$r listings read before the resume and $s times 'sleep 1' ($(tr '\n' ' ' < "$D/sleeps")), expected $1 and $(($1 - 1))"; }
( wcase "working with no status, a status at the 3rd read"; list "$D/read3" "$(row "$JR" "$NAME" busy working)"; run f018818b "$MSG" --root "$R"
  ex 1; untouched; has "has the status busy"; waited 3; exit $fail ) & bg
( wcase "working with no status, the full id, another sessionId and a status in the 2nd row"
  list "$D/read2" "$(SID=0ddba11e-0000-4000-8000-000000000002; row "$JR" "$NAME" idle)"; run "$SID" "$MSG" --root "$R"
  ex 1; untouched; has "has the status idle"; waited 2; exit $fail ) & bg
for v in "stopped 2" "done 3"; do
  ( wcase "working with no status, ${v% *} with none at read ${v#* }"; list "$D/read${v#* }" "$(row "$JR" "$NAME" "" "${v% *}")"; run f018818b "$MSG" --root "$R"
    ex 0; resumed; isline "RESUMED f018818b $NAME"; waited "${v#* }"; exit $fail ) & bg
done
( wcase "working with no status for good"; run f018818b "$MSG" --root "$R"; ex 0; resumed; isline "RESUMED f018818b $NAME"; waited 16; exit $fail ) & bg
( wcase "working with no status, no row at the 2nd read"; list "$D/read2"; run f018818b "$MSG" --root "$R"; ex 1; untouched; has start-worker; waited 2; exit $fail ) & bg
( wcase "working with no status, the listing fails at the 2nd read"; : > "$D/listfail2"; run f018818b "$MSG" --root "$R"; ex 4; untouched; waited 2; exit $fail ) & bg
# no wait (green before #926 too): a row `done` with no status is read once; one `working` with a status is refused at once
( wcase "done with no status: read once"; list "$D/before" "$(row "$JR" "$NAME")"; run f018818b "$MSG" --root "$R"; ex 0; resumed; waited 1; exit $fail ) & bg
( wcase "working with a status: no wait" busy; run f018818b "$MSG" --root "$R"; ex 1; untouched; has "has the status busy"; waited 1; exit $fail ) & bg
reap
echo "resume-session (sh): $n cases, $([ $fail = 0 ] && echo all pass || echo FAILURES)"
exit $fail
