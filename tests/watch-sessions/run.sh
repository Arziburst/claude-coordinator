#!/usr/bin/env bash
# Checks of watch-sessions against a stub `claude` on PATH (the real claude is never called): the stub
# answers `agents --json --all` from a scripted sequence and logs every call.
#   tests/watch-sessions/run.sh sh                 # watch-sessions.sh, with the bash running this file (Git Bash on Windows)
# watch-sessions.ps1 is a thin shim over the .sh (#705): tests/check-shims/run.sh.
# Exit 1 if any check fails.
#
# Access points the script implements as written here (#342):
#   watch-sessions.sh  --list <file> [--interval <s>] [--quiet-minutes <m>] [--quiet-seconds <s>]
#                      [--agents-timeout <s>] [--once]
#   watch-sessions.ps1 -List <file>  [-Interval <s>]  [-QuietMinutes <m>]  [-QuietSeconds <s>]
#                      [-AgentsTimeout <s>]  [-Once]
#   --quiet-seconds: the quiet limit in seconds, in place of --quiet-minutes (for tests: minutes are too
#   coarse); the QUIET line's <minutes> are then the whole minutes idle (0 here).
#   Output lines (stdout, one per finding): `STOPPED <id> <name>`, `GONE <id or name as listed>`,
#   `QUIET <id> <name> <minutes>`, `BLOCKED <id> <name>`, `EMPTY`, `ERROR <first line of claude's failure>`.
#   Exit codes: 0 for a finding, EMPTY, or --once with nothing found (nothing printed); 1 for ERROR.
#   --agents-timeout: seconds one `claude agents` call may take; a call past it is a failed poll (the
#   same retry once on the next poll, then `ERROR <text>`, exit 1): the watcher never waits on a hung
#   listing.
#   State and status (claude agents --json gives `state`, and `status` busy / idle only while the
#   session's process lives): state working or status busy = at work; state stopped / failed = STOPPED;
#   state done with no status = STOPPED (its process ended); state done + status idle = quiet (a live
#   session between turns); state blocked (a permission prompt) with any status but busy = BLOCKED on the first
#   poll that sees it, once per stretch (#574), then quiet; any other state (idle ...), with or without a status =
#   quiet, measured from the first poll that saw it quiet.
#   A per-line limit: `<id or name> @<n>` - this session's quiet limit is <n> minutes (`@<n>s`: <n>
#   seconds, for tests) in place of the global one; lines without it use the global limit. The entry is
#   the line without its ` @<n>` / ` @<n>s` end (a name may hold blanks); GONE prints that entry.
#   The list file may start with a UTF-8 BOM (not part of the first entry); claude's JSON may end
#   without a final newline (the same finding in both scripts).
#   The list file: a comment is a line whose first non-blank `#` is followed by a blank or the line's
#   end (`# text`, `#`); `#12 worker: Fix` is a session name (start-worker names begin with `#<n>`).
#   A line matches a session by the whole short id or the whole name, never a part of it.
#   LONG (#467): `--long-minutes <m>` (default 45), `--long-seconds <s>` in its place (tests); .ps1 -LongMinutes,
#   -LongSeconds. Line: `LONG <id> <name> <minutes>`, <minutes> whole, from the transcript's time; exit 0. A
#   list line's own `@<n>` is its limit in place of the default or the flag. For a session in state `working`:
#   its transcript is <config>/projects/<cwd, every character but A-Za-z0-9 as ->/<sessionId>.jsonl, with cwd
#   and sessionId from claude agents --json, <config> = CLAUDE_CONFIG_DIR, else the home's .claude (home: .sh
#   $HOME; .ps1 $env:USERPROFILE, else $env:HOME); its time is the file's modification time. No such file: no LONG.
#   Once per stretch, across restarts (the watcher exits on a finding, the coordinator starts it again): one
#   file per session in <temp>/watch-sessions-long/ holds the transcript time LONG last printed, and the same
#   time never prints again; a newer one past the limit does. <temp>: .sh ${TMPDIR:-/tmp}, .ps1
#   [IO.Path]::GetTempPath(), so the test sets TMPDIR, TMP, TEMP to a scratch folder.
#   BLOCKED's stretch: one file per session, watch-sessions-blocked/<sessionId>, made when BLOCKED prints and
#   removed when the session is seen at work. Nothing else is written.
set -u
[ $# -eq 1 ] && [ "$1" = sh ] || { sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 2; }
kind=sh; shift
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"   # PATH takes this form; the paths handed to the script take the Windows form below
command -v cygpath >/dev/null 2>&1 && { core="$(cygpath -m "$core")"; tmp="$(cygpath -m "$tmp")"; }
mkdir -p "$tmp/temp"; export TMPDIR="$tmp/temp" TMP="$tmp/temp" TEMP="$tmp/temp"   # the owner files (#528) stay in the scratch

# The stub's state folder $STUB_D:
#   list-<n>    the sessions call <n> lists, `<id> <state> <name...>` per line (no status field), or
#               `<id> <state> <status> <name...>` with <status> busy, idle, waiting or `-` (no status field);
#               an empty file: none; past the last list-<n> the last one repeats
#   sleep-<n>   call <n> waits this many seconds before it answers (a hung listing)
#   nonl        the JSON ends without a final newline
#   fail-<n>    call <n> fails (exit 1) with this text on stderr
#   cwd         every session's cwd, as JSON text (backslashes doubled); no file: no cwd field
#   after-<n>   a shell script run after call <n> answered (the coordinator editing the list between
#               two polls)
#   log         every call's arguments, one call a line;  n  the number of calls so far
mkdir -p "$bin"
cat > "$bin/claude" <<'EOF'
#!/usr/bin/env bash
D="$STUB_D"
printf '%s\n' "$*" >> "$D/log"
k=$(cat "$D/n" 2>/dev/null || echo 0); k=$((k + 1)); echo $k > "$D/n"
[ -f "$D/after-$k" ] && trap 'sh "$D/after-$k"' EXIT
[ -f "$D/sleep-$k" ] && ( cd / && sleep "$(cat "$D/sleep-$k")" </dev/null >/dev/null 2>&1 )
[ -f "$D/fail-$k" ] && { cat "$D/fail-$k" >&2; exit 1; }
f="$D/list-$k"
if [ ! -f "$f" ]; then f=""; for x in "$D"/list-*; do [ -f "$x" ] || continue
  i="${x##*-}"; [ "$i" -lt "$k" ] && { [ -z "$f" ] || [ "$i" -gt "${f##*-}" ]; } && f="$x"; done; fi
[ -n "$f" ] || { echo "[]"; exit 0; }
nonl=""; [ -f "$D/nonl" ] && nonl=1
CWD="$(cat "$D/cwd" 2>/dev/null)" awk -v nonl="$nonl" '{ n = $0; st = ""; c = ENVIRON["CWD"]
  if ($3 == "busy" || $3 == "idle" || $3 == "waiting" || $3 == "-") { sub(/^[^ ]+ [^ ]+ [^ ]+ /, "", n); if ($3 != "-") st = $3 }
  else sub(/^[^ ]+ [^ ]+ /, "", n)
  gsub(/\\/, "\\\\", n); gsub(/"/, "\\\"", n)
  printf "%s{\n    \"id\": \"%s\",%s\n    \"sessionId\": \"5e550000-0000-4000-8000-%012d\",\n    \"name\": \"%s\",\n    \"state\": \"%s\"%s\n  }", (m++ ? ",\n  " : "[\n  "), $1, (c == "" ? "" : "\n    \"cwd\": \"" c "\","), NR, n, $2, (st == "" ? "" : ",\n    \"status\": \"" st "\"") }
  END { printf "%s%s", (m ? "\n]" : "[]"), (nonl ? "" : "\n") }' "$f"
exit 0
EOF
# PowerShell finds claude.ps1 first on Windows; it hands the arguments to the bash stub as a native
# process, as claude.exe gets them
cat > "$bin/claude.ps1" <<'EOF'
& bash (Join-Path $PSScriptRoot 'claude') @args
exit $LASTEXITCODE
EOF
chmod +x "$bin/claude"
export PATH="$bin:$PATH"
[ "$(command -v claude)" = "$bin/claude" ] || { echo "FAIL: the stub claude is not first on PATH ($(command -v claude))"; exit 1; }

ws() { bash "$core/scripts/watch-sessions.sh" "$@"; }

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL [$name] $*"; printf '%s\n' "$out" | sed 's/^/    | /'; }
# fresh <name>: a new state folder and an empty working folder; the list file is $L (not created)
fresh() { name="$1"; export STUB_D="$tmp/s$((pass + fail))-$RANDOM"; mkdir -p "$STUB_D" "$STUB_D.cwd"
  : > "$STUB_D/log"; L="$STUB_D.cwd/watch.txt"; }
# bfresh <name>: fresh, with a temp folder of its own (BLOCKED's stretch files, #574)
bfresh() { fresh "$1"; export TMPDIR="$STUB_D.tmp" TMP="$STUB_D.tmp" TEMP="$STUB_D.tmp"; mkdir -p "$TMPDIR"; }
# run <args>: the watcher's output and exit code, run from the working folder, killed after 60 s (exit 124)
run() { ( cd "$STUB_D.cwd" && ws "$@" ) > "$STUB_D.out" 2>&1 & local p=$! t=0
  while kill -0 $p 2>/dev/null && [ $t -lt 600 ]; do sleep 0.1; t=$((t + 1)); done
  if kill -0 $p 2>/dev/null; then kill $p 2>/dev/null; wait $p 2>/dev/null; rc=124; else wait $p; rc=$?; fi
  out="$(tr -d '\r' < "$STUB_D.out")"; rm -f "$STUB_D.out"; }
has() { printf '%s\n' "$out" | grep -qE -- "$1" && ok || bad "expected a line matching: $1"; }
hasnt() { printf '%s\n' "$out" | grep -qE -- "$1" && bad "unexpected: $1" || ok; }
silent() { [ -z "$out" ] && ok || bad "expected no output"; }
code() { [ "$rc" = "$1" ] && ok || bad "expected exit $1, got $rc"; }
calls() { local c; c=$(cat "$STUB_D/n" 2>/dev/null || echo 0); [ "$c" "$1" "$2" ] && ok || bad "claude called $c times, expected $1 $2"; }
A=a1b2c3d4 B=b2c3d4e5 C=c3d4e5f6

fresh "all working, --once: nothing printed, exit 0"
printf '%s\n%s\n' $A $B > "$L"; printf '%s working w-a\n%s busy w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --once
code 0; silent; calls -eq 1

for st in stopped; do
  fresh "a listed session $st: STOPPED with its id and name"
  printf '%s\n%s\n' $A $B > "$L"; printf '%s working w-a\n%s %s #12 worker: Fix\n' $A $B $st > "$STUB_D/list-1"
  run --list "$L" --interval 1
  code 0; has "^STOPPED $B #12 worker: Fix\$"; hasnt "^STOPPED $A"
done

fresh "stopped on the second poll: nothing on the first, STOPPED after it"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-2"
run --list "$L" --interval 1
code 0; has "^STOPPED $A w-a\$"; calls -eq 2

fresh "a listed session claude does not list: GONE"
printf '%s\n%s\n' $A $C > "$L"; echo "$A working w-a" > "$STUB_D/list-1"
run --list "$L" --interval 1
code 0; has "^GONE $C\$"; hasnt "^(STOPPED|GONE|QUIET) $A"

fresh "a listed name claude does not list: GONE with the name as listed"
printf '%s\n' "#13 worker: Gone away" > "$L"; echo "$A working w-a" > "$STUB_D/list-1"
run --list "$L" --interval 1
code 0; has "^GONE #13 worker: Gone away\$"

fresh "idle past the limit: QUIET with its id, name and minutes"
echo $A > "$L"; echo "$A idle w-a" > "$STUB_D/list-1"
run --list "$L" --interval 1 --quiet-seconds 2
code 0; has "^QUIET $A w-a [0-9]+\$"; calls -ge 2

fresh "the quiet time counts from the first poll that saw it idle, not from the watcher's start"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A idle w-a" > "$STUB_D/list-3"
run --list "$L" --interval 1 --quiet-seconds 2
code 0; has "^QUIET $A w-a [0-9]+\$"; calls -ge 4

fresh "idle under the default limit (20 minutes), --once: nothing"
echo $A > "$L"; echo "$A idle w-a" > "$STUB_D/list-1"
run --list "$L" --once
code 0; silent

fresh "idle, working, idle again: the quiet time starts again, no QUIET under the limit"
printf '%s\n%s\n' $A $B > "$L"; printf '%s idle w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"
for n in 4 8 11; do printf '%s working w-a\n%s working w-b\n' $A $B > "$STUB_D/list-$n"; done
for n in 5 9; do printf '%s idle w-a\n%s working w-b\n' $A $B > "$STUB_D/list-$n"; done; printf '%s idle w-a\n%s done w-b\n' $A $B > "$STUB_D/list-12"
# w-a: idle polls 1-3, 5-7, 9-10, 12, at work 4, 8, 11. Each idle stretch <= 2 intervals against a limit of 10 s: holds up to ~5 s a poll;
# with no restart, poll 12 is 11 intervals idle: past the limit (#593)
run --list "$L" --interval 1 --quiet-seconds 10
code 0; has "^STOPPED $B w-b\$"; hasnt "^QUIET"; calls -eq 12

fresh "the list file missing: EMPTY, claude not called"
run --list "$L" --interval 1
code 0; has "^EMPTY\$"; calls -eq 0

fresh "the list file only comments and blank lines: EMPTY"
printf '# awaited reports\n\n   \n# %s\n#\n  #\tindented\n' $A > "$L"; echo "$A done w-a" > "$STUB_D/list-1"
run --list "$L" --interval 1
code 0; has "^EMPTY\$"; hasnt "^STOPPED"

fresh "comments and blank lines around sessions are ignored; a name with spaces matches the full name"
printf '# awaited\n\n#12 worker: Fix the thing\n  \n%s\n' $B > "$L"
printf '%s working #12 worker: Fix the thing\n%s working w-b\n' $A $B > "$STUB_D/list-1"
printf '%s done #12 worker: Fix the thing\n%s working w-b\n' $A $B > "$STUB_D/list-2"
run --list "$L" --interval 1
code 0; has "^STOPPED $A #12 worker: Fix the thing\$"; hasnt "GONE"; hasnt "^STOPPED $B"

fresh "a name that is only a prefix of a listed name is not that session: GONE"
printf '#12 worker\n' > "$L"; printf '%s working #12 worker: Fix the thing\n' $A > "$STUB_D/list-1"
run --list "$L" --interval 1
code 0; has "^GONE #12 worker\$"

fresh "the list read again on every poll: a session removed after its report gets no finding"
printf '%s\n%s\n' $A $B > "$L"; printf '%s working w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"
printf 'grep -v "^%s$" "%s" > "%s.x"; cat "%s.x" > "%s"; rm -f "%s.x"\n' $A "$L" "$STUB_D" "$STUB_D" "$L" "$STUB_D" > "$STUB_D/after-1"
printf '%s done w-a\n%s done w-b\n' $A $B > "$STUB_D/list-2"
run --list "$L" --interval 1
code 0; has "^STOPPED $B w-b\$"; hasnt "^STOPPED $A"

fresh "the list read again on every poll: a session added meanwhile is watched"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"
printf 'echo %s >> "%s"\n' $C "$L" > "$STUB_D/after-1"
echo "$A working w-a" > "$STUB_D/list-2"
run --list "$L" --interval 1
code 0; has "^GONE $C\$"; hasnt "^(STOPPED|GONE|QUIET) $A"

fresh "the list emptied while watching, --empty-seconds 0: EMPTY"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"
printf ': > "%s"\n' "$L" > "$STUB_D/after-1"
run --list "$L" --interval 1 --empty-seconds 0
code 0; has "^EMPTY\$"; hasnt "^STOPPED"

fresh "several findings at once: one line each, exit 0"
printf '%s\n%s\n%s\n' $A $B $C > "$L"; printf '%s done w-a\n%s failed w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --interval 1
code 0; has "^STOPPED $A w-a\$"; has "^STOPPED $B w-b\$"; has "^GONE $C\$"

fresh "claude agents failing once, then working: no ERROR, the next finding"
echo $A > "$L"; echo "connection reset" > "$STUB_D/fail-1"; echo "$A done w-a" > "$STUB_D/list-2"
run --list "$L" --interval 1
code 0; hasnt "^ERROR"; has "^STOPPED $A w-a\$"; calls -eq 2

fresh "claude agents failing twice in a row: ERROR with the first line, exit 1"
echo $A > "$L"; printf 'agents: backend unavailable\nsecond line\n' > "$STUB_D/fail-1"; cp "$STUB_D/fail-1" "$STUB_D/fail-2"
echo "$A done w-a" > "$STUB_D/list-3"
run --list "$L" --interval 1
code 1; has "^ERROR .*backend unavailable"; hasnt "second line"; hasnt "^STOPPED"; calls -eq 2

fresh "failures that are not in a row: no ERROR"
echo $A > "$L"; echo "x" > "$STUB_D/fail-1"; echo "$A working w-a" > "$STUB_D/list-2"; echo "x" > "$STUB_D/fail-3"
echo "$A done w-a" > "$STUB_D/list-4"
run --list "$L" --interval 1
code 0; hasnt "^ERROR"; has "^STOPPED $A w-a\$"

fresh "the watcher writes nothing and calls nothing but claude agents --json --all"
printf '# keep\n%s\n%s\n' $A $B > "$L"; cp "$L" "$STUB_D/list.orig"
printf '%s working w-a\n%s idle w-b\n' $A $B > "$STUB_D/list-1"; printf '%s working w-a\n%s working w-b\n' $A $B > "$STUB_D/list-2"
printf '%s done w-a\n%s working w-b\n' $A $B > "$STUB_D/list-3"
before="$(ls -A "$STUB_D.cwd")"
run --list "$L" --interval 1 --quiet-seconds 600
code 0; has "^STOPPED $A w-a\$"
cmp -s "$L" "$STUB_D/list.orig" && ok || bad "the list file changed"
[ "$(ls -A "$STUB_D.cwd")" = "$before" ] && ok || bad "new files in the working folder: $(ls -A "$STUB_D.cwd" | tr '\n' ' ')"
calls -eq 3
others="$(grep -v -- '^agents ' "$STUB_D/log")"
[ -z "$others" ] && ok || bad "claude called with: $others"
grep -- '^agents ' "$STUB_D/log" | grep -v -- '--json' >/dev/null && bad "a call without --json" || ok
grep -- '^agents ' "$STUB_D/log" | grep -v -- '--all' >/dev/null && bad "a call without --all" || ok

fresh "the interval is kept: three polls take at least two seconds"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-3"
t0=$(date +%s); run --list "$L" --interval 1; t1=$(date +%s)
code 0; has "^STOPPED $A w-a\$"; calls -eq 3; [ $((t1 - t0)) -ge 2 ] && ok || bad "3 polls in $((t1 - t0)) s"

# --- state and status: claude agents gives `status` (busy / idle) only while the session's process lives

fresh "done + status idle past the limit: QUIET, not STOPPED"
echo $A > "$L"; echo "$A done idle w-a" > "$STUB_D/list-1"
run --list "$L" --interval 1 --quiet-seconds 2
code 0; has "^QUIET $A w-a [0-9]+\$"; hasnt "^STOPPED"; calls -ge 2

fresh "state working or status busy: at work, even with a zero quiet limit"
printf '%s\n%s\n%s\n' $A $B $C > "$L"
printf '%s working idle w-a\n%s done busy w-b\n%s blocked busy w-c\n' $A $B $C > "$STUB_D/list-1"
run --list "$L" --once --quiet-seconds 0
code 0; silent

bfresh "blocked, with status idle or none: BLOCKED on the first poll, before the quiet limit (#574)"
printf '%s\n%s\n' $A $B > "$L"; printf '%s blocked idle w-a\n%s blocked - w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --interval 1 --quiet-seconds 2
code 0; has "^BLOCKED $A w-a\$"; has "^BLOCKED $B w-b\$"; hasnt "^(STOPPED|QUIET)"; calls -eq 1

fresh "done with no status (its process ended): STOPPED"
echo $A > "$L"; echo "$A done - w-a" > "$STUB_D/list-1"
run --list "$L" --once
code 0; has "^STOPPED $A w-a\$"

for st in stopped failed; do
  fresh "$st, with status idle or none: STOPPED"
  printf '%s\n%s\n' $A $B > "$L"; printf '%s %s idle w-a\n%s %s - w-b\n' $A $st $B $st > "$STUB_D/list-1"
  run --list "$L" --once
  code 0; has "^STOPPED $A w-a\$"; has "^STOPPED $B w-b\$"
done

fresh "done + idle on one poll, done with no status on the next: nothing, then STOPPED"
echo $A > "$L"; echo "$A done idle w-a" > "$STUB_D/list-1"; echo "$A done - w-a" > "$STUB_D/list-2"
run --list "$L" --interval 1 --quiet-seconds 600
code 0; has "^STOPPED $A w-a\$"; hasnt "^QUIET"; calls -eq 2

# --- a per-line quiet limit: `<entry> @<minutes>` (`@<seconds>s` for tests)

fresh "a quiet session past its own shorter limit: QUIET, though under the global one"
echo "$A @2s" > "$L"; echo "$A idle w-a" > "$STUB_D/list-1"
run --list "$L" --interval 1 --quiet-seconds 600
code 0; has "^QUIET $A w-a [0-9]+\$"; hasnt "GONE"; calls -ge 2

fresh "a line without @ uses the global limit, the line with @ its own"
printf '%s @600s\n%s\n' $A $B > "$L"; printf '%s idle w-a\n%s idle w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --interval 1 --quiet-seconds 2
code 0; has "^QUIET $B w-b [0-9]+\$"; hasnt "^QUIET $A"; hasnt "GONE"

fresh "a listed name with its own limit claude does not list: GONE with the entry, without the limit"
printf '#13 worker: Gone away @30\n' > "$L"; echo "$A working w-a" > "$STUB_D/list-1"
run --list "$L" --once
code 0; has "^GONE #13 worker: Gone away\$"

# --- a hung listing: --agents-timeout
# The three `-lt 25` below prove the watcher did not wait for the stub's 40 s sleep (#869). Measured, each case alone, 5 runs idle and 5 under 28 busy loops (14 cores, macOS): twice 5-6 and 5-6 s, once 3-4 and 3-4 s, --once 2-3 and 2-3 s; 25 is over 4 times the largest, 15 s under the sleep

fresh "claude agents hanging twice: two failed polls, ERROR, exit 1, in bounded time"
echo $A > "$L"; echo 40 > "$STUB_D/sleep-1"; echo 40 > "$STUB_D/sleep-2"; echo "$A done w-a" > "$STUB_D/list-3"
t0=$(date +%s); run --list "$L" --interval 1 --agents-timeout 2; t1=$(date +%s)
code 1; has "^ERROR .+"; hasnt "^STOPPED"; calls -eq 2
[ $((t1 - t0)) -lt 25 ] && ok || bad "ended after $((t1 - t0)) s (two 2 s timeouts and a 1 s interval)"

fresh "claude agents hanging once, then answering: no ERROR, the next finding"
echo $A > "$L"; echo 40 > "$STUB_D/sleep-1"; echo "$A done w-a" > "$STUB_D/list-2"
t0=$(date +%s); run --list "$L" --interval 1 --agents-timeout 2; t1=$(date +%s)
code 0; hasnt "^ERROR"; has "^STOPPED $A w-a\$"; calls -eq 2
[ $((t1 - t0)) -lt 25 ] && ok || bad "ended after $((t1 - t0)) s (one 2 s timeout and a 1 s interval)"

fresh "claude agents hanging with --once: ERROR, exit 1, in bounded time"
echo $A > "$L"; echo 40 > "$STUB_D/sleep-1"; echo "$A done w-a" > "$STUB_D/list-1"
t0=$(date +%s); run --list "$L" --once --agents-timeout 2; t1=$(date +%s)
code 1; has "^ERROR .+"; hasnt "^STOPPED"
[ $((t1 - t0)) -lt 25 ] && ok || bad "ended after $((t1 - t0)) s (one 2 s timeout)"

fresh "a slow answer within --agents-timeout is a good poll"
echo $A > "$L"; echo 1 > "$STUB_D/sleep-1"; echo "$A done w-a" > "$STUB_D/list-1"
run --list "$L" --once --agents-timeout 10
code 0; hasnt "^ERROR"; has "^STOPPED $A w-a\$"

# --- parity of the two scripts

fresh "claude's JSON without a final newline: the finding, not ERROR"
echo $A > "$L"; echo "$A done w-a" > "$STUB_D/list-1"; : > "$STUB_D/nonl"
run --list "$L" --once
code 0; has "^STOPPED $A w-a\$"; hasnt "^ERROR"

fresh "a list file starting with a UTF-8 BOM: the first id matches"
printf '\357\273\277%s\n%s\n' $A $B > "$L"; printf '%s done w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --once
code 0; has "^STOPPED $A w-a\$"; hasnt "GONE"

fresh "a list file holding only a UTF-8 BOM and a comment: EMPTY"
printf '\357\273\277# awaited\n' > "$L"
run --list "$L" --once
code 0; has "^EMPTY\$"

# --- LONG: one long command (#467). A scratch home and temp folder per case; the transcript's age is set
unset CLAUDE_CONFIG_DIR; SID=5e550000-0000-4000-8000-000000000001 ENC=-work-my-proj-v2--claude-worktrees-467-x
lfresh() { fresh "$1"; export HOME="$STUB_D.home" USERPROFILE="$STUB_D.home" TMPDIR="$STUB_D.tmp" TMP="$STUB_D.tmp" TEMP="$STUB_D.tmp"
  mkdir -p "$TMPDIR" "$HOME/.claude/projects/$ENC"; T="$HOME/.claude/projects/$ENC/$SID.jsonl"; echo '{}' > "$T"; echo "$A" > "$L"
  echo '/work/my_proj.v2/.claude/worktrees/467-x' > "$STUB_D/cwd"; echo "$A working w-a" > "$STUB_D/list-1"; }
age() { local t=$(($(date +%s) - $1)); touch -t "$(date -d "@$t" +%Y%m%d%H%M.%S 2>/dev/null || date -r "$t" +%Y%m%d%H%M.%S)" "$T"; }
lfresh "working past the default 45 minutes: LONG with the transcript's minutes, exit 0"; age 3030
run --list "$L" --once; code 0; has "^LONG $A w-a 50\$"
lfresh "working under the default, past the quiet limit: nothing (LONG is not the quiet limit)"; age 2600
run --list "$L" --once --quiet-seconds 0; code 0; silent
lfresh "--long-minutes sets the limit, both ways"; age 3030
run --list "$L" --once --long-minutes 60; code 0; silent; run --list "$L" --once --long-minutes 40; code 0; has "^LONG $A w-a 50\$"
lfresh "the same stretch after a restart: no second LONG, the watcher keeps watching"; age 3030; echo "$A done w-a" > "$STUB_D/list-3"
run --list "$L" --once; has "^LONG $A w-a 50\$"; run --list "$L" --interval 1; code 0; hasnt "^LONG"; has "^STOPPED $A w-a\$"; calls -eq 3
lfresh "a new record starts a new stretch: under the limit nothing, past it LONG once more"; age 7200
run --list "$L" --once; has "^LONG $A w-a 120\$"; age 5430; run --list "$L" --once --long-minutes 100; code 0; silent
run --list "$L" --once; has "^LONG $A w-a 90\$"; run --list "$L" --once; code 0; silent
lfresh "a line's @<n> holds LONG back, past the flag"; age 3030; echo "$A @120" > "$L"; run --list "$L" --once --long-seconds 0; code 0; silent
lfresh "a line's @<n> sets a shorter limit than the default"; age 2000; echo "$A @30" > "$L"; run --list "$L" --once; code 0; has "^LONG $A w-a 33\$"
lfresh "no transcript: no LONG"; rm -f "$T"; run --list "$L" --once --long-seconds 0; code 0; silent
lfresh "LONG and STOPPED in one poll: both lines"; age 3030; echo "$B" >> "$L"; printf '%s working w-a\n%s done w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --once; code 0; has "^LONG $A w-a 50\$"; has "^STOPPED $B w-b\$"
lfresh "CLAUDE_CONFIG_DIR in place of the home"; mv "$HOME/.claude" "$STUB_D.cfg"; T="$STUB_D.cfg/projects/$ENC/$SID.jsonl"; age 3030
export CLAUDE_CONFIG_DIR="$STUB_D.cfg"; run --list "$L" --once; unset CLAUDE_CONFIG_DIR; code 0; has "^LONG $A w-a 50\$"
lfresh "a Windows cwd in the listing: its folder name"; printf '%s' 'C:\\Users\\me_x\\proj' > "$STUB_D/cwd"; mkdir -p "$HOME/.claude/projects/C--Users-me-x-proj"
T="$HOME/.claude/projects/C--Users-me-x-proj/$SID.jsonl"; echo '{}' > "$T"; age 3030; run --list "$L" --once; code 0; has "^LONG $A w-a 50\$"
lfresh "LONG stops nothing and writes only under the temp folder"; age 3030; touch -r "$T" "$STUB_D.ref"
run --list "$L" --once; has "^LONG $A"; grep -qv '^agents --json --all$' "$STUB_D/log" && bad "another claude call" || ok
[ "$T" -nt "$STUB_D.ref" ] && bad "the transcript changed" || ok
[ "$(find "$HOME/.claude" "$STUB_D.cwd" -type f | wc -l | tr -d ' ')" = 2 ] && [ -n "$(ls -A "$TMPDIR/watch-sessions-long" 2>/dev/null)" ] && ok || bad "files: $(find "$HOME/.claude" "$STUB_D.cwd" "$TMPDIR" -type f)"

# --- one watcher per list (#528) and a list gone empty (#471). CLAUDE_PID: a sleep of the test's own (its Windows pid
# under Git Bash); bgw <tag> <args>: a watcher in the background; waitw <tag> <s>: its output and exit code (124: running)
bgw() { local t="$1"; shift; ( cd "$STUB_D.cwd" && ws "$@" ) > "$STUB_D.o-$t" 2>&1 & eval "W_$t=$!"; }
waitw() { local p t=0; eval "p=\$W_$1"; while kill -0 "$p" 2>/dev/null && [ $t -lt $(($2 * 10)) ]; do sleep 0.1; t=$((t + 1)); done
  if kill -0 "$p" 2>/dev/null; then rc=124; else wait "$p"; rc=$?; fi; out="$(tr -d '\r' < "$STUB_D.o-$1")"; }
fresh "a newer watcher of the list ends the older without a line; another list's runs on; all end with their coordinator"
sleep 300 & SP=$!; export CLAUDE_PID="$(cat /proc/$SP/winpid 2>/dev/null || echo $SP)"
echo $A > "$L"; echo $A > "$L.2"; echo "$A working w-a" > "$STUB_D/list-1"
bgw a --list "$L" --interval 1; bgw o --list "$L.2" --interval 1; t=0
while [ "$(cat "$STUB_D/n" 2>/dev/null || echo 0)" -lt 4 ] && [ $t -lt 300 ]; do sleep 0.1; t=$((t + 1)); done
bgw b --list "$L" --interval 1
waitw a 20; code 0; silent; waitw o 1; code 124; waitw b 1; code 124
kill $SP; wait $SP 2>/dev/null; waitw o 20; code 0; silent; waitw b 20; code 0; silent; unset CLAUDE_PID
fresh "the list emptied, filled again within --empty-seconds: no EMPTY, the watcher goes on to the finding"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-2"
printf ': > "%s"; ( sleep 3; echo %s > "%s" ) > /dev/null 2>&1 &\n' "$L" $A "$L" > "$STUB_D/after-1"
run --list "$L" --interval 1 --empty-seconds 30; code 0; hasnt "^EMPTY"; has "^STOPPED $A w-a\$"; calls -eq 2
fresh "the list emptied and left empty: EMPTY once --empty-seconds passed, not before, claude not called meanwhile"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; printf ': > "%s"\n' "$L" > "$STUB_D/after-1"; s0=$SECONDS
run --list "$L" --interval 1 --empty-seconds 5; code 0; has "^EMPTY\$"; calls -eq 1
[ $((SECONDS - s0)) -ge 5 ] && ok || bad "EMPTY after $((SECONDS - s0)) s, before the bound"
# --- the lead's start line (roles/lead.md, #610): the wait given in minutes is read as minutes, and it is what ends the wait
fresh "--empty-minutes 2, the list emptied and filled again 6 s later: no EMPTY (minutes, not seconds)"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-2"
printf ': > "%s"; ( sleep 6; echo %s > "%s" ) > /dev/null 2>&1 &\n' "$L" $A "$L" > "$STUB_D/after-1"
run --list "$L" --interval 1 --empty-minutes 2; code 0; hasnt "^EMPTY"; has "^STOPPED $A w-a\$"; calls -eq 2
fresh "--empty-minutes 0, the list emptied: EMPTY at the next poll (the flag sets the wait, not the 30 minutes)"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; printf ': > "%s"\n' "$L" > "$STUB_D/after-1"
run --list "$L" --interval 1 --empty-minutes 0; code 0; has "^EMPTY\$"; calls -eq 1
# --- BLOCKED (#574): state blocked with any status but busy, once per stretch across restarts
bfresh "blocked waiting: BLOCKED; a restarted watcher does not print it again in the same stretch"
echo $A > "$L"; echo "$A blocked waiting w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-3"
run --list "$L" --once; code 0; has "^BLOCKED $A w-a\$"
run --list "$L" --interval 1; code 0; hasnt "^BLOCKED"; has "^STOPPED $A w-a\$"; calls -eq 3
bfresh "blocked, seen at work (working, then blocked busy), blocked again: BLOCKED again each time"
echo $A > "$L"; echo "$A blocked idle w-a" > "$STUB_D/list-1"; echo "$A working w-a" > "$STUB_D/list-2"; echo "$A blocked waiting w-a" > "$STUB_D/list-3"
echo "$A blocked busy w-a" > "$STUB_D/list-4"; echo "$A blocked - w-a" > "$STUB_D/list-5"
run --list "$L" --once; has "^BLOCKED $A w-a\$"; run --list "$L" --interval 1; code 0; has "^BLOCKED $A w-a\$"; calls -eq 3
run --list "$L" --interval 1; code 0; has "^BLOCKED $A w-a\$"; calls -eq 5
bfresh "blocked after its BLOCKED, past the quiet limit: QUIET, not BLOCKED again"
echo $A > "$L"; echo "$A blocked waiting w-a" > "$STUB_D/list-1"
run --list "$L" --once; has "^BLOCKED $A w-a\$"; run --list "$L" --interval 1 --quiet-seconds 2; code 0; has "^QUIET $A w-a [0-9]+\$"; hasnt "^BLOCKED"
bfresh "blocked busy, done + idle, working, stopped and gone beside a blocked one: their lines as before, BLOCKED for it alone"
printf '%s\n%s\n%s\n%s\nd4e5f6a7\ne5f6a7b8\n' $A $B $C 0a1b2c3d > "$L"
printf '%s blocked busy w-a\n%s done idle w-b\n%s working w-c\nd4e5f6a7 stopped w-d\n0a1b2c3d blocked waiting w-0\n' $A $B $C > "$STUB_D/list-1"
run --list "$L" --once --quiet-seconds 600; code 0
[ "$out" = "$(printf 'BLOCKED 0a1b2c3d w-0\nSTOPPED d4e5f6a7 w-d\nGONE e5f6a7b8')" ] && ok || bad "expected exactly BLOCKED 0a1b2c3d, STOPPED d4e5f6a7, GONE e5f6a7b8"
# --- OVER (#831): a line may end with ` $<limit>` (dollars, decimals; after a ` @<n>` too); the cost is the status file's total_cost_usd
# (<config>/coordinator/sessions/<sessionId>.json) read through session-tokens' cost-only mode. Access points (named by the tester):
# `session-tokens.sh --cost-only <sessionId>` prints the full run's `cost` line alone; `OVER <id> <name> <cost> of <limit>`, a `$` before either
# number allowed, trailing zeros too; no status file: a stderr line holding WARN and the session's id, once per session in a run
unset CLAUDE_CONFIG_DIR; SP0=5e550000-0000-4000-8000-00000000000
ofresh() { bfresh "$1"; export HOME="$STUB_D.home" USERPROFILE="$STUB_D.home"; SD="$HOME/.claude/coordinator/sessions"; mkdir -p "$SD"; }
sf() { printf '{"session_id":"%s%s","total_cost_usd":%s}\n' $SP0 "$1" "$2" > "$SD/$SP0$1.json"; }   # sf <row of the listing, 1-9> <cost>
erun() { ( cd "$STUB_D.cwd" && ws "$@" 2> "$STUB_D.err" ) > "$STUB_D.out" & local p=$! t=0   # run, with stderr apart in $err
  while kill -0 $p 2>/dev/null && [ $t -lt 600 ]; do sleep 0.1; t=$((t + 1)); done
  if kill -0 $p 2>/dev/null; then kill $p 2>/dev/null; wait $p 2>/dev/null; rc=124; else wait $p; rc=$?; fi
  out="$(tr -d '\r' < "$STUB_D.out")"; err="$(tr -d '\r' < "$STUB_D.err")"; }
ofresh "OVER: at the limit (decimals), the watcher ends on that poll, exit 0"
echo "$A \$1.77" > "$L"; sf 1 1.77; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-2"
run --list "$L" --interval 1; code 0; has "^OVER $A w-a "'\$?1\.770* of \$?1\.770*$'; hasnt "^(GONE|STOPPED)"; calls -eq 1
ofresh "OVER: below the limit nothing; the cost passes it on a later poll: OVER"
echo "$A \$1.77" > "$L"; sf 1 1.7699; echo "$A working w-a" > "$STUB_D/list-1"; cp "$SD/${SP0}1.json" "$STUB_D.below"; sf 1 2.5
cp "$SD/${SP0}1.json" "$STUB_D.next"; cp "$STUB_D.below" "$SD/${SP0}1.json"; printf 'cp "%s" "%s"\n' "$STUB_D.next" "$SD/${SP0}1.json" > "$STUB_D/after-2"
run --list "$L" --interval 1; code 0; has "^OVER $A w-a "'\$?2\.50* of \$?1\.770*$'; hasnt "^GONE"; calls -eq 2
ofresh "OVER: a line without a limit is today's output, byte for byte, beside one with a limit"
printf '%s\n%s\n' $A $B > "$L"; sf 1 9; sf 2 9; printf '%s working w-a\n%s done w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --once; code 0; [ "$out" = "STOPPED $B w-b" ] && ok || bad "expected exactly: STOPPED $B w-b"
printf '%s\n%s $1\n' $A $B > "$L"; printf '%s working w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"; rm -f "$STUB_D/n"
run --list "$L" --once; code 0; has "^OVER $B w-b "'\$?9(\.0+)? of \$?1(\.0+)?$'; hasnt "^OVER $A"; [ "$(printf '%s\n' "$out" | grep -c .)" = 1 ] && ok || bad "expected one line"
ofresh "OVER: once per session and limit across restarts; a raised limit re-arms it"
echo "$A \$2" > "$L"; sf 1 3; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-3"; echo "$A working w-a" > "$STUB_D/list-4"
run --list "$L" --once; code 0; has "^OVER $A w-a "'\$?3(\.0+)? of \$?2(\.0+)?$'
run --list "$L" --interval 1; code 0; hasnt "^OVER"; has "^STOPPED $A w-a\$"; calls -eq 3
echo "$A \$2.5" > "$L"; run --list "$L" --once; code 0; has "^OVER $A w-a "'\$?3(\.0+)? of \$?2\.50*$'
ofresh "OVER: \` @<n> \$<l>\` - the own quiet limit still holds, the cost limit too; no GONE"
printf '%s @2s $5\n%s @600s $1.5\n' $A $B > "$L"; sf 1 9; sf 2 1; printf '%s idle w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --interval 1 --quiet-seconds 600; code 0; has "^QUIET $A w-a [0-9]+\$"; hasnt "^(OVER|GONE)"
printf '%s @600s $1\n' $B > "$L"; sf 2 2; run --list "$L" --once; code 0; has "^OVER $B w-b "'\$?2(\.0+)? of \$?1(\.0+)?$'; hasnt "^GONE"
ofresh "OVER: a name holding blanks with a limit matches; GONE prints the entry without it"
printf '#12 worker: Fix the thing $2\n#13 worker: Gone away $2\n' > "$L"; sf 1 3; echo "$A working #12 worker: Fix the thing" > "$STUB_D/list-1"
run --list "$L" --once; code 0; has "^OVER $A #12 worker: Fix the thing "'\$?3(\.0+)? of \$?2(\.0+)?$'; has "^GONE #13 worker: Gone away\$"
ofresh "OVER: no status file - no OVER, one stderr WARN per session over three polls, stdout as before"
printf '%s $1\n%s $1\n' $A $B > "$L"; printf '%s working w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"; printf '%s done w-a\n%s done w-b\n' $A $B > "$STUB_D/list-3"
erun --list "$L" --interval 1; code 0; has "^STOPPED $A w-a\$"; has "^STOPPED $B w-b\$"; hasnt "OVER|WARN"; calls -eq 3
[ "$(printf '%s\n' "$err" | grep -c WARN)" = 2 ] && printf '%s\n' "$err" | grep WARN | grep -q "$A" && printf '%s\n' "$err" | grep WARN | grep -q "$B" && ok || bad "expected two WARN lines on stderr, one naming $A, one $B; stderr: $err"
ofresh "session-tokens --cost-only: the full run's cost line alone, with a status file and with a running session's transcript"
sf 1 1.23456; st() { bash "$core/scripts/session-tokens.sh" "$@" 2>&1 | tr -d '\r'; }
out="$(st ${SP0}1 | grep '^cost')"; [ -n "$out" ] && [ "$(st --cost-only ${SP0}1)" = "$out" ] && ok || bad "--cost-only: $(st --cost-only ${SP0}1)"
mkdir -p "$HOME/.claude/projects/-x"; printf '%s\n' '{"type":"assistant","timestamp":"2026-12-18T00:00:00Z","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}}}' > "$HOME/.claude/projects/-x/${SP0}1.jsonl"
out="$(st ${SP0}1 | grep '^cost')"; [ -n "$out" ] && [ "$(st --cost-only ${SP0}1)" = "$out" ] && ok || bad "--cost-only with a transcript: $(st --cost-only ${SP0}1)"
# --- several --list files in one watcher (#861): `--list <file>` may repeat; the watched sessions are all the files' entries, each file read
# again on every poll (a BOM at any file's start is not its first entry); a missing or empty file adds nothing; EMPTY (at the start, or after
# --empty-seconds) only while every file is missing or empty; the #528 token is of the set of the files' full paths, whatever their order
fresh "two --list files: a finding from either file, one line each"
echo $A > "$L"; printf '\357\273\277%s\n' $B > "$L.2"; printf '%s done w-a\n%s failed w-b\n' $A $B > "$STUB_D/list-1"
run --list "$L" --list "$L.2" --once; code 0; has "^STOPPED $A w-a\$"; has "^STOPPED $B w-b\$"; [ "$(printf '%s\n' "$out" | grep -c .)" = 2 ] && ok || bad "expected two lines"
fresh "two --list files, each read again on every poll: a line added to either mid-run is seen"
echo $A > "$L"; echo $B > "$L.2"; printf '%s working w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"
printf 'echo %s >> "%s"; echo d4e5f6a7 >> "%s"\n' $C "$L" "$L.2" > "$STUB_D/after-1"
run --list "$L" --list "$L.2" --interval 1; code 0; has "^GONE $C\$"; has "^GONE d4e5f6a7\$"; hasnt "^(STOPPED|GONE|QUIET) ($A|$B)"; calls -eq 2
fresh "a missing and an empty file beside one with a session add nothing: its finding alone; every file missing or empty at the start: EMPTY, claude not called"
echo $B > "$L"; : > "$L.e"; echo "$B done w-b" > "$STUB_D/list-1"
run --list "$L.no" --list "$L" --list "$L.e" --once; code 0; [ "$out" = "STOPPED $B w-b" ] && ok || bad "expected exactly: STOPPED $B w-b"
run --list "$L.no" --list "$L.e" --once; code 0; [ "$out" = EMPTY ] && ok || bad "expected exactly: EMPTY"; calls -eq 1
fresh "one of two files emptied mid-run: no EMPTY, the other's session is polled on; the other gone too: EMPTY"
echo $A > "$L"; echo $B > "$L.2"; printf '%s working w-a\n%s working w-b\n' $A $B > "$STUB_D/list-1"
printf ': > "%s"\n' "$L.2" > "$STUB_D/after-1"; printf 'rm -f "%s"\n' "$L" > "$STUB_D/after-2"
run --list "$L" --list "$L.2" --interval 1 --empty-seconds 0; code 0; [ "$out" = EMPTY ] && ok || bad "expected exactly: EMPTY"; calls -eq 2
fresh "a newer watcher of the same set of files (another order, a relative path) ends the older; one of another set sharing a file ends none"
sleep 300 & SP=$!; export CLAUDE_PID="$(cat /proc/$SP/winpid 2>/dev/null || echo $SP)"
echo $A > "$L"; echo $A > "$L.2"; echo $A > "$L.3"; echo "$A working w-a" > "$STUB_D/list-1"
bgw a --list "$L" --list "$L.2" --interval 1; bgw o --list "$L" --list "$L.3" --interval 1; t=0
while [ "$(cat "$STUB_D/n" 2>/dev/null || echo 0)" -lt 4 ] && [ $t -lt 300 ]; do sleep 0.1; t=$((t + 1)); done
waitw a 1; code 124; waitw o 1; code 124; bgw b --list watch.txt.2 --list "$L" --interval 1
waitw a 20; code 0; silent; waitw o 1; code 124; waitw b 1; code 124
kill $SP; wait $SP 2>/dev/null; waitw o 20; waitw b 20; unset CLAUDE_PID
# --- the token's name (#875): the set's paths with all but A-Za-z0-9 as `-` up to 200 characters, as before (key: that name, as main made it);
# past it `set-<cksum of the paths>-<their bytes>`; a missing folder's list is keyed by its path as given; a token not written: one WARN on stderr
key() { local l p; p="$(for l in "$@"; do l="$(cd "$(dirname "$l")" && pwd)/${l##*/}"; command -v cygpath >/dev/null 2>&1 && l="$(cygpath -m "$l")"
  printf '%s\n' "$l"; done | LC_ALL=C sort -u)"; printf '%s' "$p" | tr -c 'A-Za-z0-9' '-'; }
fresh "two watchers of one set of five lists, its name past 255 characters: the newer ends the older without a line, whatever the lists' order"
sleep 300 & SP=$!; export CLAUDE_PID="$(cat /proc/$SP/winpid 2>/dev/null || echo $SP)"; n=-a-list-with-a-name-of-sixty-characters-to-pass-the-limit-xxx
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; k="$(key "$L" "$L.1$n" "$L.2$n" "$L.3$n" "$L.4$n")"; t=0
[ ${#k} -gt 255 ] && ok || bad "the set's name is ${#k} characters, the case needs more than 255"
bgw a --list "$L" --list "$L.1$n" --list "$L.2$n" --list "$L.3$n" --list "$L.4$n" --interval 1
while [ "$(cat "$STUB_D/n" 2>/dev/null || echo 0)" -lt 2 ] && [ $t -lt 300 ]; do sleep 0.1; t=$((t + 1)); done
waitw a 1; code 124; bgw b --list "$L.4$n" --list "$L.2$n" --list "$L" --list "$L.3$n" --list "$L.1$n" --interval 1
waitw a 20; code 0; silent; waitw b 1; code 124; kill $SP; wait $SP 2>/dev/null; waitw b 20; code 0; silent; unset CLAUDE_PID
bfresh "the token's name: one list, a short set and a name of 200 characters as on main, of 201 set-<cksum>-201; two missing folders with one file name: two keys"
sleep 300 & SP=$!; export CLAUDE_PID="$(cat /proc/$SP/winpid 2>/dev/null || echo $SP)"; own="$TMPDIR/watch-sessions-own"; k="$(key "$L")"
p="$(printf "%$((200 - ${#k}))s" x | tr ' ' x)"; for f in "$L" "$L$p" "$L${p}x"; do echo $A > "$f"; done; echo "$A working w-a" > "$STUB_D/list-1"; t=0
bgw a --list "$L" --interval 1; bgw b --list "$STUB_D.cwd/b" --list "$L" --interval 1; bgw c --list "$L$p" --interval 1; bgw d --list "$L${p}x" --interval 1
bgw e --list "$L" --list "$STUB_D.cwd/no1/w.txt" --interval 1; bgw f --list no2/w.txt --list "$L" --interval 1
while [ "$(ls "$own" 2>/dev/null | wc -l)" -lt 6 ] && [ $t -lt 100 ]; do sleep 0.1; t=$((t + 1)); done; out="$(ls "$own")"
for k in "$(key "$L")" "$(key "$STUB_D.cwd/b" "$L")" "$(key "$L$p")"; do [ -f "$own/$k" ] && ok || bad "no token named as on main (${#k} characters): $k"; done
[ ${#k} = 200 ] && [ "$(printf '%s\n' "$out" | grep -c '^set-')" = 1 ] && printf '%s\n' "$out" | grep -qE '^set-[0-9]+-201$' && ok || bad "expected one set-<cksum>-201, for the name of 201 characters alone"
[ "$(printf '%s\n' "$out" | grep -c .)" = 6 ] && ok || bad "expected 6 tokens: the lists in the missing folders no1 and no2 have a key each"
kill $SP; wait $SP 2>/dev/null; for w in a b c d e f; do waitw $w 20; code 0; done; unset CLAUDE_PID
bfresh "a token that cannot be written: one WARN line on stderr naming it; stdout and the exit code as with it"
echo $A > "$L"; echo "$A working w-a" > "$STUB_D/list-1"; echo "$A done w-a" > "$STUB_D/list-2"; : > "$TMPDIR/watch-sessions-own"
erun --list "$L" --interval 1; code 0; [ "$out" = "STOPPED $A w-a" ] && ok || bad "expected exactly: STOPPED $A w-a"; calls -eq 2
[ "$(printf '%s\n' "$err" | grep -c .)" = 1 ] && printf '%s\n' "$err" | grep -q "^watch-sessions: WARN .*watch-sessions-own/$(key "$L")" && ok || bad "expected one stderr line, watch-sessions: WARN naming the token; stderr: $err"
echo "watch-sessions ($kind${1:+ $1}): $pass passed, $fail failed"
[ "$fail" -eq 0 ]
