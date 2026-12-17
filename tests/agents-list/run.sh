#!/usr/bin/env bash
# #706: scripts/agents-list.sh, the one parser of `claude agents --json [--all]`, on fixture listings and a stub claude
# (the real one is never called). Exit 1 if any check fails.
#   tests/agents-list/run.sh sh
# Access points: `agents-list.sh --from <file|->` (a listing already read) and `agents-list.sh [--all]` (it calls claude).
# One line a session, in the listing's order: id sessionId status state name cwd kind, TAB between, an absent or empty
# field `-`, \\ and \" unescaped. A failed claude or no JSON list: no stdout, one stderr line, exit 4.
# The .ps1: tests/check-shims/run.sh.
set -u
[ "${1:-sh}" = sh ] || { echo "usage: $0 sh" >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
S="$core/scripts/agents-list.sh"; F="$tmp/in put"; D="$tmp/stub"; mkdir -p "$F" "$D" "$tmp/bin"
n=0; fail=0; bad() { echo "FAIL ($what) $1"; fail=1; }; new() { what="$1"; n=$((n + 1)); }
printf '%s\n' '#!/usr/bin/env bash' "{ printf '%s|' \"\$@\"; echo; } >> \"\$STUB_D/calls\"" 'cat "$STUB_D/out"; cat "$STUB_D/err" >&2; exit "$(cat "$STUB_D/code")"' > "$tmp/bin/claude"
chmod +x "$tmp/bin/claude"; export PATH="$tmp/bin:$PATH" STUB_D="$D"; : > "$D/calls"
[ "$(command -v claude)" = "$tmp/bin/claude" ] || { echo "FAIL: the stub claude is not first on PATH"; exit 1; }
# row <7 fields>: one expected line
row() { local IFS=$'\t'; printf '%s\n' "$*"; }
run() { bash "$S" "$@" > "$tmp/o" 2> "$tmp/e"; rc=$?; }
shown() { head -c 400 "$1" | tr '\t\r\n' '~^|'; }
# ok <expected file>: exit 0, exactly these bytes on stdout, nothing on stderr
ok() { [ "$rc" = 0 ] && cmp -s "$tmp/o" "$1" && [ ! -s "$tmp/e" ] || bad "exit $rc, got '$(shown "$tmp/o")' err '$(shown "$tmp/e")', expected '$(shown "$1")'"; }
# refused: exit 4, no row, one line on stderr
refused() { [ "$rc" = 4 ] && [ ! -s "$tmp/o" ] && [ "$(grep -c '' "$tmp/e")" = 1 ] || bad "exit $rc (expected 4), stdout '$(shown "$tmp/o")', stderr '$(shown "$tmp/e")' (expected one line)"; }
# from <what> <name>: the listing $F/<name>.json gives the lines of $F/<name>.want
from() { new "$1"; run --from "$F/$2.json"; ok "$F/$2.want"; }
# --- the filter mode. The real rows (Claude Code 2.1.350): a stopped session has no status, a resumed one has
cat > "$F/real.json" <<'EOF'
[
{
 "id": "f018818b",
 "cwd": "E:\\dev\\cc-dev",
 "kind": "background",
 "startedAt": 1797451404208,
 "sessionId": "f018818b-55d3-485a-9d19-5f005265788d",
 "name": "#787 resume probe",
 "state": "done"
},
{
 "pid": 19328,
 "id": "f018818b",
 "cwd": "E:\\dev\\cc-dev\\.claude\\worktrees\\787-resume-probe",
 "kind": "background",
 "startedAt": 1797451424650,
 "sessionId": "f018818b-55d3-485a-9d19-5f005265788d",
 "name": "#787 resume probe",
 "status": "idle",
 "state": "done"
}
]
EOF
sid=f018818b-55d3-485a-9d19-5f005265788d
{ row f018818b $sid - done '#787 resume probe' 'E:\dev\cc-dev' background
  row f018818b $sid idle done '#787 resume probe' 'E:\dev\cc-dev\.claude\worktrees\787-resume-probe' background; } > "$F/real.want"
from "the real rows, a path with a space" real
new "--from -, stdin"; run --from - < "$F/real.json"; ok "$F/real.want"
awk '{ printf "%s\r\n", $0 }' "$F/real.json" > "$F/crlf.json"; cp "$F/real.want" "$F/crlf.want"; from "CRLF line ends: no CR in a field" crlf
# strings: a quote and another field's text, spaces and backslashes, non-ASCII, } and ] inside, a backslash at the end
cat > "$F/strings.json" <<'EOF'
[
 {"id": "b0000001", "sessionId": "s-1", "name": "say \"hi\", \"status\": \"busy\"", "cwd": "C:\\Program Files\\my app", "state": "working", "kind": "background"},
 {"id": "b0000002", "sessionId": "s-2", "name": "Проверка — café ü", "cwd": "D:\\Мои проекты\\ü", "status": "idle", "state": "done", "kind": "background"},
 {"id": "b0000003", "name": "close } then ] {here", "sessionId": "s-3", "cwd": "/home/a}b", "state": "blocked", "kind": "background"},
 {"id": "b0000004", "cwd": "D:\\", "name": "ends with a backslash \\", "sessionId": "s-4", "state": "done", "kind": "background"}
]
EOF
{ row b0000001 s-1 - working 'say "hi", "status": "busy"' 'C:\Program Files\my app' background
  row b0000002 s-2 idle done 'Проверка — café ü' 'D:\Мои проекты\ü' background
  row b0000003 s-3 - blocked 'close } then ] {here' '/home/a}b' background
  row b0000004 s-4 - done 'ends with a backslash \' 'D:\' background; } > "$F/strings.want"
from "strings" strings
# absent and empty fields, each after a row that has them: an interactive session (no id, name, state), no cwd, "" values
cat > "$F/absent.json" <<'EOF'
[
 {"id": "b0000005", "sessionId": "s-5", "name": "full", "cwd": "/work/full", "status": "busy", "state": "working", "kind": "background"},
 {"pid": 11, "cwd": "/work/p", "kind": "interactive", "startedAt": 1, "sessionId": "s-6", "status": "busy"},
 {"id": "b0000007", "sessionId": "s-7", "name": "no cwd", "state": "working", "kind": "background"},
 {"id": "b0000008", "sessionId": "s-8", "name": "", "cwd": "", "status": "", "state": "done", "kind": "background"}
]
EOF
{ row b0000005 s-5 busy working full /work/full background
  row - s-6 busy - - /work/p interactive
  row b0000007 s-7 - working 'no cwd' - background
  row b0000008 s-8 - done - - background; } > "$F/absent.want"
from "absent and empty fields" absent
# the whole list on one line; the order is the listing's, not a sorted one
printf '%s\n' '[{"id":"ff000001","sessionId":"s-z","name":"zeta","status":"busy","state":"working","cwd":"/z","kind":"background"},{"id":"00000002","sessionId":"s-a","name":"alpha","state":"stopped","cwd":"/a","kind":"background"},{"id":"88000003","sessionId":"s-m","name":"mu","state":"done","cwd":"/m","kind":"background"}]' > "$F/line.json"
{ row ff000001 s-z busy working zeta /z background; row 00000002 s-a - stopped alpha /a background; row 88000003 s-m - done mu /m background; } > "$F/line.want"
from "one line, the order kept" line
: > "$F/none.want"
printf '[]\n' > "$F/none.json"; from "an empty list" none
printf '[\n]\n' > "$F/none.json"; from "an empty list, two lines" none
: > "$F/x.json"; new "no JSON: an empty answer"; run --from "$F/x.json"; refused
echo 'Error: not logged in' > "$F/x.json"; new "no JSON: an error text"; run --from "$F/x.json"; refused
printf '%s\n' '[' ' {"id": "f018818b", "cwd": "E:\\dev",' > "$F/x.json"; new "no JSON: a list cut off"; run --from "$F/x.json"; refused
new "--from never calls claude"; [ ! -s "$D/calls" ] || bad "claude was called: $(shown "$D/calls")"
# --- the call mode: claude answers $D/out, $D/err, $D/code
ans() { cp "$1" "$D/out"; : > "$D/err"; echo "${2:-0}" > "$D/code"; : > "$D/calls"; }
called() { [ "$(cat "$D/calls")" = "$1" ] || bad "claude got '$(shown "$D/calls")', expected '$1'"; }
ans "$F/real.json"; new "no argument"; run; ok "$F/real.want"; called 'agents|--json|'
ans "$F/real.json"; new "--all"; run --all; ok "$F/real.want"; called 'agents|--json|--all|'
ans "$F/line.json" 73; printf '%s\n' 'Error: cannot reach the daemon' 'zq-second line' > "$D/err"
new "claude fails, a list on its stdout"; run --all; refused
grep -q 73 "$tmp/e" && grep -qF 'Error: cannot reach the daemon' "$tmp/e" && ! grep -q zq-second "$tmp/e" || bad "the line does not hold exit 73 and the first stderr line only: $(shown "$tmp/e")"
echo 'Not logged in' > "$D/x"; ans "$D/x"; echo 'zq-warn: first' > "$D/err"
new "claude answers no JSON"; run; refused
grep -qE '(^|[^0-9])0([^0-9]|$)' "$tmp/e" && grep -qF 'zq-warn: first' "$tmp/e" || bad "the line does not hold exit 0 and the stderr line: $(shown "$tmp/e")"
# --- the readers call it, and a change to it runs their sets
for r in start-worker cleanup-worker merge-queue runs selftest watch-sessions resume-session; do
  new "$r.sh uses agents-list"; grep -v '^[[:space:]]*#' "$core/scripts/$r.sh" | grep -q 'agents-list' || bad "no agents-list in scripts/$r.sh"; done
for k in selftest workers mergequeue shims resume watch runs variants; do
  new "#need $k"; read -r _ _ pats <<< "$(grep "^#need $k " "$core/.github/workflows/check-core.yml" | head -n 1 | sed 's/ *# .*//')"
  hit=""; set -f; for p in $pats; do echo scripts/agents-list.sh | grep -qE -- "${p#+}" 2>/dev/null && hit=1; done; set +f
  [ -n "$hit" ] || bad "a change to scripts/agents-list.sh does not run the $k set"; done
echo "agents-list: $n checks, $( [ $fail = 0 ] && echo all pass || echo FAILURES )"
exit $fail
