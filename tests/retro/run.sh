#!/usr/bin/env bash
# The retro cases (the retro report for the core, #303; the weekly report, the summary and the proposal are gone,
# #823): the fixture project core-report/ (a run log over the weeks around its period, its journal and escapes,
# CHECKLIST.md, PROJECT.md, CORE-FINDINGS.md), a small FEATURES.md and the fixture transcripts (claude/) against the
# expected core report; the period, its core commits, the guard over the period, a critic row, an assistant's rows,
# merged by the git log; the checker on a filled body and one refusal each; --new-id; usage errors.
#   tests/retro/run.sh sh              # scripts/retro.sh, with the bash running this file (Git Bash on Windows)
# Exit 1 if any case fails. retro.ps1 is a shim over the .sh (#705): tests/check-shims/run.sh.
set -u
[ $# -eq 1 ] && [ "$1" = sh ] || { sed -n '2,8s/^# \{0,1\}//p' "$0"; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -r "$tmp"' EXIT
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }   # Git Bash -> C:/...
cfg="$(winpath "$here/claude")"

# runs the script under test; stdout to out, stderr to err, \r removed
run() {
  CLAUDE_CONFIG_DIR="$cfg" bash "$core/scripts/retro.sh" "$@" > "$tmp/out.raw" 2> "$tmp/err.raw"
  rc=$?
  tr -d '\r' < "$tmp/out.raw" > "$tmp/out"; tr -d '\r' < "$tmp/err.raw" > "$tmp/err"
}
fail=0; n=0
bad() { echo "FAIL $*"; fail=1; }
# #687: a line of a body is found by its text, never by a number: lineof <file> <text> prints the number of the one line
# that is <text> whole or a row whose whole first cell is <text>; none or several is a failure (exit 1) that says so
lineof() {
  local c; c="$(T="$2" awk '$0 == ENVIRON["T"] || index($0, "| " ENVIRON["T"] " |") == 1 { print NR }' "$1")"
  [ -n "$c" ] && [ "$(printf '%s\n' "$c" | wc -l | tr -d ' ')" = 1 ] || { echo "run.sh: '$2' is not exactly one line of $1 (matches: ${c:-none})" >&2; exit 1; }
  echo "$c"
}
# expect <name> <exit code> <stdout file, - (nothing) or any> <stderr text, - (any), or ~text (contains)> -- <arguments...>
expect() {
  local name="$1" want_rc="$2" want_out="$3" want_err="$4"; shift 5
  n=$((n + 1)); run "$@"
  [ "$rc" = "$want_rc" ] || { bad "$name: exit $rc, want $want_rc"; sed 's/^/  err: /' "$tmp/err"; return 1; }
  if [ "$want_out" = any ]; then :
  elif [ "$want_out" = - ]; then [ ! -s "$tmp/out" ] || { bad "$name: printed"; sed 's/^/  got: /' "$tmp/out"; return 1; }
  elif ! [ "$(cat "$tmp/out")" = "$(tr -d '\r' < "$want_out")" ]; then
    bad "$name: differs from ${want_out#"$here"/}"; diff "$want_out" "$tmp/out" | sed 's/^/  /'; return 1
  fi
  case "$want_err" in
    -) ;;
    "~"*) grep -qF -- "${want_err#"~"}" "$tmp/err" || { bad "$name: stderr lacks ${want_err#"~"}"; sed 's/^/  got: /' "$tmp/err"; return 1; } ;;
    *) [ "$(cat "$tmp/err")" = "$want_err" ] || { bad "$name: stderr"; sed 's/^/  got: /' "$tmp/err"; return 1; } ;;
  esac
  echo "ok   $name"
}
P=C:/work/acme-shop; ID=3f9a0c1b7e42

# a new anonymous id: 12 hex digits, random
expect "--new-id" 0 any - -- --new-id
a="$(cat "$tmp/out")"; run --new-id; b="$(cat "$tmp/out")"
{ [[ $a =~ ^[0-9a-f]{12}$ ]] && [[ $b =~ ^[0-9a-f]{12}$ ]] && [ "$a" != "$b" ]; } || bad "--new-id gave '$a' and '$b'"
# errors
expect "no arguments" 2 any - --
# the retro report for the core (#303): <RUNS.tsv> --core-report --id <id> [--since <date>] over the fixture project
# core-report/ (a run log over the weeks around its period, its journal and escapes, CHECKLIST.md, PROJECT.md,
# CORE-FINDINGS.md) and a small FEATURES.md. The test hook both modes take: --features <FEATURES.md> (PS: -Features;
# default the core's own FEATURES.md). The period runs to today (UTC): from --since, else the day after the end of
# PROJECT.md's Settings row "Last core report" (<from>..<to>), else the first CHECKLIST line's date; the core
# commits: the CHECKLIST commit in use on the period's first day, then those of its lines in the period; os from
# the machine (windows, macos, linux).
cr="$(winpath "$here/core-report/coordinator/RUNS.tsv")"; cf="$(winpath "$here/core-report/FEATURES.md")"
today="$(date -u +%Y-%m-%d)"
case "$(uname -s)" in Darwin) os=macos ;; Linux) os=linux ;; *) os=windows ;; esac
sed -e "s/@TODAY@/$today/" -e "s/@OS@/$os/" "$here/expected-core-report.md" > "$tmp/expected-core-report.md"
expect "--core-report: the template, the period from Last core report, the five axes, runs, findings, a row per feature" 0 "$tmp/expected-core-report.md" - -- "$cr" --core-report --id "$ID" --features "$cf" --no-insights
cp "$tmp/out" "$tmp/core.md"
expect "--core-report --since: the period and the core commit from that day" 0 any - -- "$cr" --core-report --id "$ID" --since 2026-10-05 --features "$cf" --no-insights
{ grep -qxF "| period | 2026-10-05..$today |" "$tmp/out" && grep -qxF '| core commits | 7c2d4a9 |' "$tmp/out" && grep -qxF '| cost | tasks | 2 |' "$tmp/out"; } ||
  bad "--since 2026-10-05: the period, the core commit 7c2d4a9 or the 2 tasks of the period"
mkdir -p "$tmp/first/coordinator" && cp "$here/core-report/coordinator/"* "$tmp/first/coordinator/"
grep -v '^| Last core report |' "$here/core-report/coordinator/PROJECT.md" > "$tmp/first/coordinator/PROJECT.md"
expect "--core-report, no Last core report: the period from the first CHECKLIST line" 0 any - -- "$(winpath "$tmp/first/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
{ grep -qxF "| period | 2026-09-01..$today |" "$tmp/out" && grep -qxF '| core commits | 1ebe968, 7c2d4a9 |' "$tmp/out" && grep -qxF '| cost | tasks | 5 |' "$tmp/out"; } ||
  bad "no Last core report: the period from 2026-09-01, both core commits or the 5 tasks"
# the guard numbers from the transcripts over the period, as session-insights gives them for the project's folders
ins="$(CLAUDE_CONFIG_DIR="$cfg" bash "$core/scripts/session-insights.sh" --since 2026-09-28T00:00:00Z --skip-tests --project "$P|$P/.claude/worktrees" 2>/dev/null)"
gsum() { printf '%s\n' "$ins" | awk -F '\t' -v k="$1" -v d="$2" '$1 == "block" && (d == "all" || $2 != "deny rule") { if (match($3, "(^| )" k "=[0-9]+")) { x = substr($3, RSTART, RLENGTH); sub(/.*=/, "", x); s += x } } END { print s + 0 }'; }
gb="$(gsum count guard)"; ga="$(gsum around guard)"; gall="$(gsum count all)"
expect "--core-report with transcripts: the guard's blocks over the period" 0 any - -- "$cr" --core-report --id "$ID" --since 2026-09-28 --project "$P" --features "$cf"
gt="$(awk -F ' [|] ' '/^[|] Guard reason [|]/ { on = 1; next } on && !/^[|]/ { on = 0 } on && $2 ~ /^[0-9]+$/ { s += $2 } END { print s + 0 }' "$tmp/out")"
{ [ "$gb" -gt 0 ] && grep -qxF "| stability | guard_blocks | $gb |" "$tmp/out" && grep -qxF "| stability | guard_around | $ga |" "$tmp/out" && [ "$gt" = "$gall" ]; } ||
  bad "the guard over the period: guard_blocks $gb, guard_around $ga, the reasons' blocks $gall (got $gt)"
# #679: a critic row is counted under critic (its own row, between verifier and scout), not under other
mkdir -p "$tmp/critic/coordinator" && cp "$here/core-report/coordinator/"* "$tmp/critic/coordinator/"
printf '2026-10-01\t3\tcritic\treview\tsonnet\tmedium\t-\t50\t0.20\tapproved\t2026-10-01T07:50:00Z\t3\t2\n' >> "$tmp/critic/coordinator/RUNS.tsv"
expect "--core-report: a critic row is counted under critic, not other" 0 any - -- "$(winpath "$tmp/critic/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
{ grep -qxF '| critic | 1 |' "$tmp/out" && grep -qxF '| other | 0 |' "$tmp/out" && grep -A2 -x '| verifier | 3 |' "$tmp/out" | tr '\n' ' ' | grep -qxF '| verifier | 3 | | critic | 1 | | scout | 1 | '; } ||
  bad "a critic row: its own row between verifier and scout, other stays 0"
# the checker: the generated body is refused at its first <fill>; a filled body passes; one refusal each
l_fill="$(lineof "$tmp/core.md" "stack class")" || exit 1
expect "--check-core-report refuses the generated body: a <fill> left (line $l_fill)" 1 - "~line $l_fill:" -- --check-core-report "$(winpath "$tmp/core.md")" --features "$cf"
filled="$here/core-report-filled.md"
# #687: every line of the filled body this suite names, found once by its text
l_wk="$(lineof "$filled" "F-WORKERS-01")" || exit 1; l_wk4="$(lineof "$filled" "F-WORK-04")" || exit 1
l_prop="$(lineof "$filled" "| let the guard name the protected branch it saw |")" || exit 1
l_runs="$(lineof "$filled" "## Runs by role")" || exit 1; l_guard="$(lineof "$filled" "## Guard and refusals")" || exit 1
l_stack="$(lineof "$filled" "stack class")" || exit 1; l_team="$(lineof "$filled" "solo or team")" || exit 1
l_strict="$(lineof "$filled" "strictness")" || exit 1; l_spend="$(lineof "$filled" "spend level")" || exit 1
l_mode="$(lineof "$filled" "work mode")" || exit 1; l_os="$(lineof "$filled" "os")" || exit 1
expect "--check-core-report passes a filled body (start-worker.sh and CORE.md in a cell, a cell of 160 characters)" 0 - - -- --check-core-report "$(winpath "$filled")" --features "$cf"
# repl <line> <text> <file>: the filled body with that line replaced; row <text>: F-WORKERS-01's row
# with <text> as its "Decision changed" cell
repl() { R="$2" awk -v n="$1" 'NR == n { $0 = ENVIRON["R"] } { print }' "$filled" > "$tmp/$3"; }
row() { printf '| F-WORKERS-01 | yes | every task | yes | %s | none |' "$1"; }
repl "$l_wk" "$(row 'kept merge-queue.ps1 and ONE-TIME.md as they are')" cr-core.md
expect "--check-core-report passes core file names (merge-queue.ps1, ONE-TIME.md)" 0 - - -- --check-core-report "$(winpath "$tmp/cr-core.md")" --features "$cf"
awk -v a="$l_runs" -v b="$l_guard" 'NR < a || NR >= b' "$filled" > "$tmp/cr-missing.md"
expect "--check-core-report refuses a missing section" 1 - "~Runs by role" -- --check-core-report "$(winpath "$tmp/cr-missing.md")" --features "$cf"
repl "$l_runs" '## Runs per role' cr-renamed.md
expect "--check-core-report refuses a renamed section" 1 - "~line $l_runs:" -- --check-core-report "$(winpath "$tmp/cr-renamed.md")" --features "$cf"
repl "$l_wk" '| F-WORKERS-99 | yes | every task | yes | none | none |' cr-feature.md
expect "--check-core-report refuses a feature row not in FEATURES.md" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-feature.md")" --features "$cf"
repl "$l_wk" "$(row '<fill>')" cr-fill.md
expect "--check-core-report refuses a <fill> left" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-fill.md")" --features "$cf"
repl "$l_wk" "$(row 'see https://example.com/notes for it')" cr-url.md
expect "--check-core-report refuses a URL" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-url.md")" --features "$cf"
repl "$l_wk" "$(row 'asked dev@example.org first')" cr-mail.md
expect "--check-core-report refuses an e-mail" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-mail.md")" --features "$cf"
repl "$l_wk" "$(row 'asked @someone first')" cr-handle.md
expect "--check-core-report refuses an @handle" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-handle.md")" --features "$cf"
repl "$l_wk" "$(row 'kept in D:\dev\app for a week')" cr-win.md
expect "--check-core-report refuses a Windows path" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-win.md")" --features "$cf"
repl "$l_wk" "$(row 'moved under src\cart first')" cr-back.md
expect "--check-core-report refuses a path with a backslash" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-back.md")" --features "$cf"
repl "$l_wk" "$(row 'moved under /srv/app/cart first')" cr-posix.md
expect "--check-core-report refuses a POSIX path" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-posix.md")" --features "$cf"
repl "$l_wk" "$(row 'the cart.ts check broke twice')" cr-file.md
expect "--check-core-report refuses a file name that is not the core's" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-file.md")" --features "$cf"
sed "${l_wk4}s/hard tasks |/hard tasks! |/" "$filled" > "$tmp/cr-long.md"
expect "--check-core-report refuses a free-text cell over 160 characters" 1 - "~line $l_wk4:" -- --check-core-report "$(winpath "$tmp/cr-long.md")" --features "$cf"
# #320: an IPv6 address (:: next to a hex group, or 6 or more colon-separated groups of 1-4 hex digits) and an HTML
# character reference (&#<digits>;, &#x<hex>;, &<letters>;) refused naming the line; a time, a ratio, a:b, a lone &
# and R&D pass; a plain number of 7 or more digits is named as a long number
i=0
for x in '2001:db8::7334 down' 'bound to ::1 only' \
         'the 2001:0db8:85a3:0000:0000:8a2e:0370:7334 host' 'asked dev&#64;acme&#46;org first' \
         'outage at acme&#x2E;com' 'outage at acme&period;com'; do
  i=$((i + 1)); repl "$l_wk" "$(row "$x")" "cr-ref$i.md"
  expect "--check-core-report refuses an IPv6 address or an HTML character reference: $x" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-ref$i.md")" --features "$cf"
done
i=0
for x in 'at 12:30:45 it stopped' 'a 1:2:3 split' 'a:b' 'cost & time' 'R&D work'; do
  i=$((i + 1)); repl "$l_wk" "$(row "$x")" "cr-colon$i.md"
  expect "--check-core-report passes a time, a ratio, a lone & or R&D: $x" 0 - - -- --check-core-report "$(winpath "$tmp/cr-colon$i.md")" --features "$cf"
done
repl "$l_wk" "$(row 'used 2000000 tokens')" cr-num.md
expect "--check-core-report refuses a long number naming it" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-num.md")" --features "$cf" &&
  { grep -qF 'long number' "$tmp/err" || { bad "--check-core-report refuses a long number naming it: stderr lacks long number"; sed 's/^/  got: /' "$tmp/err"; }; }
# round 2 (#303): the Profile holds only vocabulary words - strictness swarm/standard/strict, spend level
# lean/balanced/thorough, work mode by task/batch, os windows/macos/linux, solo or team solo/team, stack class
# RETRO.md §8's list (game engine, web, mobile, CLI, library, data, other); the generator prints a Settings Value's
# leading vocabulary word, else <fill>, and nothing else of it
mkdir -p "$tmp/names/coordinator" && cp "$here/core-report/coordinator/"* "$tmp/names/coordinator/"
sed -e 's/^\(| \*\*Strictness\*\* (CORE §3) | \)standard |/\1strict for Contoso Ltd client work |/' \
    -e 's/^\(| \*\*Spend level\*\* (CORE §7) | \)balanced |/\1balanced, ask Ivan |/' \
    -e 's/^\(| \*\*Work mode\*\* (CORE §4) | \)by task |/\1batch over the ACME-JIRA board |/' \
    "$here/core-report/coordinator/PROJECT.md" > "$tmp/names/coordinator/PROJECT.md"
expect "--core-report: Settings Values with names give only their vocabulary word" 0 any - -- "$(winpath "$tmp/names/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
{ grep -qxF '| strictness | strict |' "$tmp/out" && grep -qxF '| spend level | balanced |' "$tmp/out" && grep -qxF '| work mode | batch |' "$tmp/out"; } ||
  { bad "the Profile: strict, balanced and batch only"; grep '^| \(strictness\|spend level\|work mode\) |' "$tmp/out" | sed 's/^/  got: /'; }
n=$((n + 1)); if grep -qE 'Contoso|Ivan|ACME' "$tmp/out"; then bad "a name from the Settings Values in the body"; grep -nE 'Contoso|Ivan|ACME' "$tmp/out" | sed 's/^/  got: /'; else echo "ok   no name from the Settings Values in the body"; fi
sed -e 's/^\(| \*\*Strictness\*\* (CORE §3) | \)standard |/\1as Contoso wants |/' \
    -e 's/^\(| \*\*Spend level\*\* (CORE §7) | \)balanced |/\1ask Ivan first |/' \
    -e 's/^\(| \*\*Work mode\*\* (CORE §4) | \)by task |/\1per ACME sprint |/' \
    "$here/core-report/coordinator/PROJECT.md" > "$tmp/names/coordinator/PROJECT.md"
expect "--core-report: a Settings Value with no vocabulary word gives <fill>" 0 any - -- "$(winpath "$tmp/names/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
{ grep -qxF '| strictness | <fill> |' "$tmp/out" && grep -qxF '| spend level | <fill> |' "$tmp/out" && grep -qxF '| work mode | <fill> |' "$tmp/out" && ! grep -qE 'Contoso|Ivan|ACME' "$tmp/out"; } ||
  { bad "the Profile: <fill> for a Value with no vocabulary word"; grep '^| \(strictness\|spend level\|work mode\) |' "$tmp/out" | sed 's/^/  got: /'; }
# the checker holds the Profile cells (the Profile rows of the filled body) to the same vocabularies
repl "$l_mode" '| work mode | batch over the ACME board |' cr-mode.md
expect "--check-core-report refuses a work mode outside its vocabulary" 1 - "~line $l_mode:" -- --check-core-report "$(winpath "$tmp/cr-mode.md")" --features "$cf"
repl "$l_strict" '| strictness | strict for Contoso |' cr-strict.md
expect "--check-core-report refuses a strictness outside its vocabulary" 1 - "~line $l_strict:" -- --check-core-report "$(winpath "$tmp/cr-strict.md")" --features "$cf"
repl "$l_spend" '| spend level | balanced, ask Ivan |' cr-spend.md
expect "--check-core-report refuses a spend level outside its vocabulary" 1 - "~line $l_spend:" -- --check-core-report "$(winpath "$tmp/cr-spend.md")" --features "$cf"
repl "$l_stack" '| stack class | the Contoso shop |' cr-stack.md
expect "--check-core-report refuses a stack class outside its vocabulary" 1 - "~line $l_stack:" -- --check-core-report "$(winpath "$tmp/cr-stack.md")" --features "$cf"
repl "$l_team" '| solo or team | team of Ivan |' cr-team.md
expect "--check-core-report refuses a solo or team outside its vocabulary" 1 - "~line $l_team:" -- --check-core-report "$(winpath "$tmp/cr-team.md")" --features "$cf"
repl "$l_os" '| os | windows on the Contoso laptop |' cr-os.md
expect "--check-core-report refuses an os outside its vocabulary" 1 - "~line $l_os:" -- --check-core-report "$(winpath "$tmp/cr-os.md")" --features "$cf"
repl "$l_stack" '| stack class | game engine |' cr-stack-ok.md
expect "--check-core-report passes a stack class from the list (game engine)" 0 - - -- --check-core-report "$(winpath "$tmp/cr-stack-ok.md")" --features "$cf"
# host names and addresses with ordinary punctuation around them, each refused naming its line
i=0
for x in "acme.com's API" 'outage at acme.com—twice' 'see(acme.com) for it' 'acme.com:8080 timed out' 'see [docs](acme.com) first' \
         'server 203.0.113.7 timed out' 'dev[at]example.org asked' 'dev(at)example.org'; do
  i=$((i + 1)); repl "$l_wk" "$(row "$x")" "cr-host$i.md"
  expect "--check-core-report refuses a host or an address: $x" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-host$i.md")" --features "$cf"
done
repl "$l_wk" "$(row "the start-worker.sh's output and CORE.md—§4 were clear")" cr-core-punct.md
expect "--check-core-report passes core file names with punctuation (start-worker.sh's, CORE.md—§4)" 0 - - -- --check-core-report "$(winpath "$tmp/cr-core-punct.md")" --features "$cf"
# --check-core-report <file> [--features <file>] --project <folder> (PS -Project): the folder's name as a whole
# word, in any case; without --project the name is not checked
repl "$l_wk" "$(row 'the Acme-Shop board was slow')" cr-proj.md
expect "--check-core-report --project refuses the project folder's name" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-proj.md")" --features "$cf" --project "$P"
expect "--check-core-report without --project does not check the name" 0 - - -- --check-core-report "$(winpath "$tmp/cr-proj.md")" --features "$cf"
repl "$l_wk" "$(row 'the acme-shopping board was slow')" cr-proj-part.md
expect "--check-core-report --project passes the name inside a longer word" 0 - - -- --check-core-report "$(winpath "$tmp/cr-proj-part.md")" --features "$cf" --project "$P"
expect "--check-core-report --project passes a filled body without the name" 0 - - -- --check-core-report "$(winpath "$filled")" --features "$cf" --project "$P"
# a commit id (a hex token of 7 or more digits) in free text; an HTML comment after line 1
repl "$l_wk" "$(row 'reverted 1ebe968 and moved on')" cr-hex.md
expect "--check-core-report refuses a commit id in free text" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-hex.md")" --features "$cf"
repl "$l_wk" "$(row 'a big brief <!-- the cart --> went through a file')" cr-comment.md
expect "--check-core-report refuses an HTML comment in a cell" 1 - "~line $l_wk:" -- --check-core-report "$(winpath "$tmp/cr-comment.md")" --features "$cf"
repl "$l_prop" '| <!-- let the guard name the branch |' cr-comment2.md
expect "--check-core-report refuses <!-- in a proposal" 1 - "~line $l_prop:" -- --check-core-report "$(winpath "$tmp/cr-comment2.md")" --features "$cf"
# at most 3 proposals
awk -v p="$l_prop" 'NR == p { print; print "| a shorter brief |"; print "| a quieter guard |"; next } { print }' "$filled" > "$tmp/cr-prop3.md"
expect "--check-core-report passes 3 proposals" 0 - - -- --check-core-report "$(winpath "$tmp/cr-prop3.md")" --features "$cf"
awk -v p="$l_prop" 'NR == p { print; print "| a shorter brief |"; print "| a quieter guard |"; print "| a fourth idea |"; next } { print }' "$filled" > "$tmp/cr-prop4.md"
expect "--check-core-report refuses a fourth proposal" 1 - "~line $((l_prop + 3)):" -- --check-core-report "$(winpath "$tmp/cr-prop4.md")" --features "$cf"
# errors
expect "--core-report without --id" 2 any - -- "$cr" --core-report --features "$cf"
expect "--core-report with a --since that is no date" 2 any - -- "$cr" --core-report --id "$ID" --since 2026-13-01 --features "$cf"
expect "--check-core-report of a missing file" 1 - "~retro: cannot read" -- --check-core-report "$(winpath "$tmp/none.md")" --features "$cf"
expect "--core-report: a missing run log" 1 - "~retro: cannot read" -- "$(winpath "$tmp/none.tsv")" --core-report --id "$ID" --features "$cf"
expect "--core-report: an id that is not 12 hex digits" 2 any - -- "$cr" --core-report --id ACME --features "$cf"
expect "a run log without --core-report (the weekly report is gone, #823)" 2 any - -- "$cr" --id "$ID"
# an assistant's runs (#281) in the period: never a task's, the coordinator's or a role's - the core report unchanged
mkdir -p "$tmp/asst/coordinator" && cp "$here/core-report/coordinator/"* "$tmp/asst/coordinator/"
printf '%s\n' "$(printf '2026-10-06\t-\tassistant\tassistant\tsonnet\tmedium\t-\t1000\t1.50\t-\t2026-10-06T07:00:00Z\t600\t30')" \
  "$(printf '2026-10-08\t9\tassistant\tassistant\tsonnet\tmedium\t-\t1000\t0.75\t-\t2026-10-08T07:00:00Z\t600\t30')" >> "$tmp/asst/coordinator/RUNS.tsv"
expect "--core-report: an assistant's rows leave the report unchanged" 0 "$tmp/expected-core-report.md" - -- "$(winpath "$tmp/asst/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
# a session under a folder of PROJECT.md's *Worktree roots* is the project's: its block counts over the period
mkdir -p "$tmp/wt/coordinator" && cp "$here/core-report/coordinator/"* "$tmp/wt/coordinator/"
printf '| Worktree roots | `../acme-shop-wt` | owner, 2026-10-01 | 2026-10-01 | none |\n' >> "$tmp/wt/coordinator/PROJECT.md"
expect "--core-report: a Worktree roots session counts" 0 any - -- "$(winpath "$tmp/wt/coordinator/RUNS.tsv")" --core-report --id "$ID" --since 2026-09-28 --project "$P" --features "$cf"
grep -q '^| delete-protected | ' "$tmp/out" || bad "the sibling worktree root's block (delete-protected) is not in the report"
# a task with no logged estimate after 3 earlier tasks of its kind and model: cost, work and ready rebuilt
mkdir -p "$tmp/rb/coordinator" && cp "$here/core-report/coordinator/"* "$tmp/rb/coordinator/"
printf '2026-10-09\t6\t%s\tordinary\tsonnet\tmedium\t-\t100\t%s\t%s\t2026-10-09T08:00:00Z\t%s\t15\t%s\t-\n' worker 1.20 approved 20 - task - merged 30 10 >> "$tmp/rb/coordinator/RUNS.tsv"
expect "--core-report: rebuilt forecasts" 0 any - -- "$(winpath "$tmp/rb/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
{ grep -qxF '| predictability | cost_rebuilt | 1 |' "$tmp/out" && grep -qxF '| predictability | work_rebuilt | 1 |' "$tmp/out" && grep -qxF '| predictability | ready_forecasts | 1 |' "$tmp/out"; } || bad "rebuilt: $(grep -E 'rebuilt|ready_forecasts' "$tmp/out" | tr '\n' ' ')"
# the project's files with CRLF line ends and a UTF-8 BOM (saved by a Windows editor): the core report unchanged
mkdir -p "$tmp/crlf/coordinator"
for f in "$here/core-report/coordinator/"*; do
  { printf '\357\273\277'; awk '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$f"; } > "$tmp/crlf/coordinator/${f##*/}"
done
expect "--core-report: CRLF line ends and a BOM in every file next to the run log" 0 "$tmp/expected-core-report.md" - -- "$(winpath "$tmp/crlf/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
# #490: `merged` from the project's own git log over the period - first-parent subjects ending (#n); a side commit and a plain subject not counted
g="$tmp/g490"; mkdir -p "$g"; gc() { GIT_COMMITTER_DATE="$1T12:00:00Z" GIT_AUTHOR_DATE="$1T12:00:00Z" git -C "$g" -c user.name=t -c user.email=t@t.invalid "${@:2}"; }
git -C "$g" init -q; gc 2026-10-01 commit -q --allow-empty -m "fix: older (#1)"
git -C "$g" checkout -q -b side; gc 2026-10-06 commit -q --allow-empty -m "fix: a side commit (#9)"; git -C "$g" checkout -q -
gc 2026-10-06 commit -q --allow-empty -m "fix: one (#2)"; gc 2026-10-07 commit -q --allow-empty -m "feat: two (#3) (#4)"; gc 2026-10-08 commit -q --allow-empty -m "docs: no number"
gc 2026-10-08 merge -q --no-ff -m "a merge" side; gc 2026-10-09 commit -q --allow-empty -m "fix: three (#5)"
expect "--core-report: merged by the git log over the period" 0 any - -- "$cr" --core-report --id "$ID" --since 2026-10-05 --project "$(winpath "$g")" --features "$cf" --no-insights
grep -qxF '| cost | merged | 3 |' "$tmp/out" || bad "merged by the git log: $(grep '^| cost | merged ' "$tmp/out")"
# #863: a run log with no task-less row that has a cost - cost:coordinator is the em dash (not 0.00), one `retro:` stderr line says
# what the totals leave out, and the checker passes the dash; with such a row the body as before and nothing on stderr
NC="no coordinator row: cost:coordinator, cost:total and per_merged_task leave out the coordinator's own cost - TOOLKIT runs, one row a day"
mkdir -p "$tmp/nc/coordinator" && cp "$here/core-report/coordinator/"* "$tmp/nc/coordinator/"
awk -F'\t' '$3 != "coordinator"' "$here/core-report/coordinator/RUNS.tsv" > "$tmp/nc/coordinator/RUNS.tsv"
expect "--core-report, no coordinator row: the stderr line says the totals leave its cost out" 0 any "~$NC" -- "$(winpath "$tmp/nc/coordinator/RUNS.tsv")" --core-report --id "$ID" --features "$cf" --no-insights
{ grep -qxF '| cost | coordinator | — |' "$tmp/out" && grep -qxF '| cost | total | 12.65 |' "$tmp/out" && grep -qxF '| cost | per_merged_task | 4.22 |' "$tmp/out" && [ "$(grep '^retro: ' "$tmp/err" | grep -cF -- "$NC")" = 1 ]; } ||
  bad "no coordinator row: $(grep -E '^[|] cost [|] (coordinator|total|per_merged_task) ' "$tmp/out" | tr '\n' ' '); stderr: $(cat "$tmp/err")"
expect "--core-report with a coordinator row: the body as before, nothing on stderr" 0 "$tmp/expected-core-report.md" "" -- "$cr" --core-report --id "$ID" --features "$cf" --no-insights
l_co="$(lineof "$filled" "| cost | coordinator | 3.00 |")" || exit 1; repl "$l_co" '| cost | coordinator | — |' cr-nocoord.md
expect "--check-core-report passes cost:coordinator as the em dash" 0 - - -- --check-core-report "$(winpath "$tmp/cr-nocoord.md")" --features "$cf"
[ "$fail" = 0 ] && echo "retro: $n cases passed" || echo "retro: failures above ($n cases)"
exit "$fail"
