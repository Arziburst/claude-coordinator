#!/usr/bin/env bash
# #705 batch 1: scripts/check-core.ps1, check-contract.ps1 and check-bounds.ps1 are thin shims over their .sh. Each runs
# the .sh beside it with the same arguments and gives the same output and exit code; a mapped parameter; an in-process
# capture; closed with one line when no bash can be found; at most 60 lines each. Exit 1 if any case fails.
#   tests/check-shims/run.sh powershell      (Windows PowerShell 5.1; Windows only)
#   tests/check-shims/run.sh pwsh            (PowerShell 7)
# The access points (named in the contract, implemented as written):
#   - `scripts/check-core.ps1 [-Root <dir> | <dir>]`           -> `check-core.sh [<dir>]`
#   - `scripts/check-contract.ps1 <contract>... [-Runs <tsv>] [-Kind <k>]`, `-Field <key> <contract>`, `-Important`
#     (a name matched in any letter case, `-field:` too) -> `check-contract.sh <contract>... [--runs <tsv>] [--kind <k>]`,
#     `--field <key> <contract>`, `--important`;  `scripts/check-bounds.ps1 <contract> <range>`, positional only.
#   - the shim's output is the .sh's lines (UTF-8, the same text, CR aside) on the PowerShell output stream, so
#     `$x = @(& check-contract.ps1 -Field id <c>)` holds the id as one element; the console encoding is the caller's again after it;
#     its exit code is the .sh's.
#   - with no bash findable (no CLAUDE_CODE_GIT_BASH_PATH, no Git, no bash on PATH): exit 2 and exactly ONE line of
#     output, on stdout or stderr, naming bash.
# #759 (#705 batch 2) adds scripts/run-stats, runs, session-tokens, ci-times and cc-formats (.ps1 shim over .sh), and the same access points:
#   - every parameter the .ps1 had on main -> its .sh option (-Kind -> --kind, -PerRun -> --per-run, -EstimateTime -> --estimate-time,
#     -IfChanged -> --if-changed, -Spend5h -> --spend-5h ...; -File -> the first argument, -Session -> the argument; ci-times: its arguments as given,
#     `--baseline <file>` included); options in any order and any letter case, the shim emits the .sh's order (run-stats: `--limits` first,
#     `F --task N`, `F --kind K --model M`, `F --ratio --model M`).
#   - the colon form `-Estimate:-`, `-EstimateTime:-`, `-PrJson:-`, `-Spend5h:-` under -File and in-process (a typed param block).
#   - stdin: a pipeline into a shim reaches the .sh's stdin (`... | run-stats.ps1 F -Task N -PrJson:- -Append`); an empty one is refused as the .sh
#     refuses it; with no pipeline bash never waits on the console. In-process capture as start-worker.ps1 calls runs.ps1: stderr through
#     [Console]::Error (it follows [Console]::SetError), `2>&1` lines, `$LASTEXITCODE`.
#   - #758: the `#need` lines of check-core.yml (mergequeue, workers, shims) hold the patterns of the scripts the steps call.
set -u
[ $# -eq 1 ] || { sed -n '2,4s/^# \{0,1\}//p' "$0"; exit 2; }
ps="$1"; here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
unset COORD_PROTECTED_ROOT COORD_PROTECTED_BRANCHES COORD_ASSISTANT_DIR COORD_NO_PUSH CLAUDE_CODE_GIT_BASH_PATH
m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
psbin="$(command -v "$ps")" || { echo "no $ps on PATH"; exit 2; }
core="$(m "$core")"; S="$core/scripts"; T="$(m "$tmp")"
fail=0; n=0; bad() { echo "FAIL ($ps) $1"; fail=1; }
cr() { tr -d '\r'; }
# run the shim `<name>.ps1 <args>` in $wd; its stdout, stderr and exit code in $tmp/o1 e1, $r1
shim() { local name="$1"; shift; (cd "$wd" && "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$S/$name.ps1" "$@") < "${sin:-/dev/null}" > "$tmp/o1" 2> "$tmp/e1"; r1=$?; cr < "$tmp/o1" > "$tmp/o1c"; cr < "$tmp/e1" > "$tmp/e1c"; }
wd="$tmp"
# same <what> <expected exit> <script name> <shim args> -- <.sh args>: the shim and the .sh give the same lines and exit code
same() { local w="$1" x="$2" name="$3" t; shift 3; local a=() b=() into=a
  for t in "$@"; do if [ "$t" = -- ]; then into=b; elif [ "$into" = a ]; then a+=("$t"); else b+=("$t"); fi; done
  n=$((n + 1)); shim "$name" ${a[@]+"${a[@]}"}
  (cd "$wd" && bash "$core/scripts/$name.sh" ${b[@]+"${b[@]}"}) < "${sin:-/dev/null}" > "$tmp/o2" 2> "$tmp/e2"; r2=$?
  [ "$r2" = "$x" ] || { bad "$w: the fixture is wrong, the .sh ends in $r2, expected $x: $(head -c 300 "$tmp/o2")"; return; }
  [ "$r1" = "$x" ] || bad "$w: exit $r1 through the shim, $r2 from the .sh"
  cmp -s "$tmp/o1c" "$tmp/o2" && cmp -s "$tmp/e1c" "$tmp/e2" || bad "$w: the output differs: shim '$(head -c 300 "$tmp/o1c")$(head -c 200 "$tmp/e1c")' / sh '$(head -c 300 "$tmp/o2")$(head -c 200 "$tmp/e2")'"
}
# --- check-core: the real core passes (-Root), a root with a broken link to a non-ASCII name fails (positional)
same "check-core, the core, -Root" 0 check-core -Root "$core" -- "$core"
bad_root="$tmp/Üд core"; mkdir -p "$bad_root"; git -C "$core" archive HEAD | tar -x -C "$bad_root"; printf '\nsee [x](ü-ж.md)\n' >> "$bad_root/CORE.md"
same "check-core, a broken link, positional root" 1 check-core "$(m "$bad_root")" -- "$(m "$bad_root")"
# --- check-contract: the example contract of CONTRACT.md passes, a contract without id and title fails
awk '/^```yaml$/ {on = 1; next} on && /^```/ {exit} on' "$core/CONTRACT.md" > "$tmp/example.md"
[ -s "$tmp/example.md" ] || bad "no example contract in CONTRACT.md"
ex="$T/example.md"; ef="$core/tests/check-contract/empty-id-title.md"; rt="$core/tests/check-contract/runs.tsv"
same "check-contract, a passing contract" 0 check-contract "$ex" -- "$ex"
same "check-contract, a failing contract" 1 check-contract "$ef" -- "$ef"
want="$(awk '$1 == "id:" { print $2; exit }' "$tmp/example.md" | tr -d "\"'\r")"
same "check-contract -Field id" 0 check-contract -Field id "$ex" -- --field id "$ex"
same "check-contract -FIELD (letter case)" 0 check-contract -FIELD id "$ex" -- --field id "$ex"
same "check-contract -field: id" 0 check-contract -field: id "$ex" -- --field id "$ex"
same "check-contract -Field on a failing contract" 1 check-contract -Field id "$ef" -- --field id "$ef"
same "check-contract -Runs -Kind" 0 check-contract "$ex" -Runs "$rt" -Kind ordinary -- "$ex" --runs "$rt" --kind ordinary
same "check-contract -Important" 0 check-contract -Important -- --important
# --- check-bounds: a throwaway repository, one OK contract and one OVER, positional
g() { git -C "$tmp/repo" -c user.email=t@t -c user.name=t "$@"; }
git init -q -b main "$tmp/repo"; g config core.autocrlf false; mkdir -p "$tmp/repo/src" "$tmp/c"; echo base > "$tmp/repo/base.txt"; g add -A; g commit -q -m base
g checkout -q -b work; printf 'a\nb\nc\n' > "$tmp/repo/src/three.txt"; g add -A; g commit -q -m work
mk() { printf -- '---\nid: 1\ntitle: t\nbounds:\n  - %s\nwall: only a test\n---\n' "$2" > "$tmp/c/$1.md"; }
mk ok 'src/* 10'; mk over 'src/* 2'; wd="$tmp/repo"
same "check-bounds, within the bound" 0 check-bounds "$T/c/ok.md" main...work -- "$T/c/ok.md" main...work
same "check-bounds, over the bound" 1 check-bounds "$T/c/over.md" main...work -- "$T/c/over.md" main...work
wd="$tmp"
# --- an in-process capture: `$x = @(& check-contract.ps1 -Field id <c>)` holds the id, as one string; the console encoding comes back
cap="$tmp/cap.ps1"
printf '%s\n' 'param($s, $c)' 'function E { try { [Console]::OutputEncoding.CodePage } catch { 0 } }' \
  '$e0 = E; $x = @(& $s -Field id $c); $e1 = E' '"$($x.Count)|$($x[0])|$($x[0].GetType().Name)|$($e0 -eq $e1)"' > "$cap"
n=$((n + 1)); got="$("$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/cap.ps1" "$S/check-contract.ps1" "$ex" 2>&1 | cr)"
[ "$got" = "1|$want|String|True" ] || bad "in-process capture: got '$got', expected '1|$want|String|True'"
# --- #759 batch 2. run-stats: a pass, a failure, -File and the pair mapped, then the options in the CALLER's order, not the .sh's
R="$core/tests/run-stats"; RL="$R/limits"; C="$core/tests/ci-times"; now=1791872400; ra="$R/task/runs.tsv"; pj="$R/task/pr-late.json"
same "run-stats, per kind and model" 0 run-stats "$R/runs.tsv" -- "$R/runs.tsv"
same "run-stats, no such file" 1 run-stats "$T/none.tsv" -- "$T/none.tsv"
same "run-stats -File -PerRun" 0 run-stats -PerRun -File "$R/runs.tsv" -- "$R/runs.tsv" --per-run
same "run-stats -Kind -Model" 0 run-stats "$R/runs.tsv" -Kind ordinary -Model sonnet -- "$R/runs.tsv" --kind ordinary --model sonnet
same "run-stats out of order: -Model -Kind -File" 0 run-stats -Model sonnet -Kind ordinary -File "$R/runs.tsv" -- "$R/runs.tsv" --kind ordinary --model sonnet
same "run-stats out of order: -Ratio -Model -File" 0 run-stats -Ratio -Model sonnet -File "$R/ratio.tsv" -- "$R/ratio.tsv" --ratio --model sonnet
same "run-stats out of order: -PrJson -Task -File" 0 run-stats -PrJson "$pj" -Task 40 -File "$ra" -- "$ra" --task 40 --pr-json "$pj"
same "run-stats out of order: the options of -Limits, then -Limits last" 0 run-stats -Now $now -Block 20 -CapWeek 90 -Cap5h 95 -Prices "$RL/prices.txt" \
  -SpendWeek "$RL/spend-week.txt" -Spend5h "$RL/spend-5h.txt" -Status "$RL/status-trusted.json" -Limits -- --limits --status "$RL/status-trusted.json" \
  --spend-5h "$RL/spend-5h.txt" --spend-week "$RL/spend-week.txt" --prices "$RL/prices.txt" --cap-5h 95 --cap-week 90 --block 20 --now $now
# the colon form -PrJson:- under -File (the JSON on stdin), and the two PIPE cases in-process (#479: a pipeline into the shim reaches the .sh's stdin)
sin="$pj"; same "run-stats -PrJson:- under -File, stdin" 0 run-stats "$ra" -Task 40 -PrJson:- -- "$ra" --task 40 --pr-json -; sin=/dev/null
printf '%s\n' 'param($s, $r, $j)' 'Get-Content -Raw $j | & $s $r -Task 40 -PrJson:- -Append' 'exit $LASTEXITCODE' > "$tmp/pipe.ps1"
printf '%s\n' 'param($s, $r, $o)' '& $s $r -Task 40 -PrJson:-' 'Set-Content -Path $o -Value $LASTEXITCODE' > "$tmp/nopipe.ps1"
: > "$tmp/empty.json"; cp "$ra" "$tmp/app.tsv"; cp "$ra" "$tmp/app0.tsv"
want="$(bash "$core/scripts/run-stats.sh" "$ra" --task 40 --pr-json "$pj" | cr)"
n=$((n + 1)); "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/pipe.ps1" "$S/run-stats.ps1" "$T/app.tsv" "$pj" > "$tmp/o1" 2> "$tmp/e1" < /dev/null; r=$?
[ "$r" = 0 ] && [ "$(cr < "$tmp/o1")" = "$want" ] && [ "$(tail -n 1 "$tmp/app.tsv" | cr)" = "$want" ] && [ "$(wc -l < "$tmp/app.tsv")" -gt "$(wc -l < "$tmp/app0.tsv")" ] ||
  bad "PIPE, the PR's JSON piped in with -Append: exit $r, got '$(head -c 200 "$tmp/o1")', expected the row '$want' as the file's last line"
cp "$ra" "$tmp/app.tsv"
n=$((n + 1)); "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/pipe.ps1" "$S/run-stats.ps1" "$T/app.tsv" "$T/empty.json" > "$tmp/o1" 2> "$tmp/e1" < /dev/null; r=$?
[ "$r" = 1 ] && grep -q "the PR's JSON on stdin is empty" "$tmp/o1" "$tmp/e1" && cmp -s "$tmp/app.tsv" "$tmp/app0.tsv" ||
  bad "PIPE, an empty pipeline: exit $r (expected 1, the .sh's refusal, no row written): $(head -c 200 "$tmp/o1" "$tmp/e1")"
# no pipeline at all while the console's stdin stays open: bash must not wait on it (the .sh gets an empty stdin and refuses)
rm -f "$tmp/r9"; ( sleep 30 | "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/nopipe.ps1" "$S/run-stats.ps1" "$ra" "$T/r9" > "$tmp/o9" 2>&1 ) & bgp=$!
i=0; while [ ! -s "$tmp/r9" ] && [ $i -lt 250 ]; do sleep 0.1; i=$((i + 1)); done; kill $bgp 2>/dev/null
n=$((n + 1)); [ "$(cat "$tmp/r9" 2>/dev/null | cr)" = 1 ] && grep -q "the PR's JSON on stdin is empty" "$tmp/o9" ||
  bad "no pipeline: not refused as empty within 25 s (bash waiting on the console?): exit '$(cat "$tmp/r9" 2>/dev/null | cr)' $(head -c 200 "$tmp/o9")"
# runs: task (read-only) a pass and a failure; add with -EstimateTime and the colon forms -Estimate:- -EstimateTime:- (under -File, in-process: separate logs, the row must not name one)
export CLAUDE_CONFIG_DIR="$core/tests/session-tokens/claude"
LG="$T/RUNS.tsv"; hd="$(printf 'date\ttask\trole\tkind\tmodel\teffort\testimate\ttokens\tcost\tresult\tstart\twall\tactive\twait\testimate_time')"
printf '%s\n%s\n' "$hd" "$(printf '2026-10-01\t12\tworker\tordinary\topus\thigh\t1\t100\t0.25\tdone\t2026-10-01T10:00:00Z\t20\t3\t\t-')" > "$tmp/RUNS.tsv"
for x in 1 2 3 4; do printf '%s\n' "$hd" > "$tmp/la$x.tsv"; printf '%s\n' "$hd" > "$tmp/lb$x.tsv"; done
same "runs task" 0 runs task -Log "$LG" -Task 12 -- task --log "$LG" --task 12
same "runs task, no such log" 1 runs task -Log "$T/none.tsv" -Task 12 -- task --log "$T/none.tsv" --task 12
same "runs add -Estimate -EstimateTime" 0 runs add -Log "$T/la1.tsv" -Session s1 -Task 12 -Role worker -Kind ordinary -Model opus -Effort high -Estimate 2.5 \
  -EstimateTime 30 -Result done -Date 2026-10-02 -- add --log "$T/lb1.tsv" --session s1 --task 12 --role worker --kind ordinary --model opus --effort high \
  --estimate 2.5 --estimate-time 30 --result done --date 2026-10-02
same "runs add -Estimate:- -EstimateTime:- under -File" 0 runs add -Log "$T/la2.tsv" -Session s1 -Task 12 -Role worker -Kind ordinary -Model opus -Effort high \
  -Estimate:- -EstimateTime:- -Result done -Date 2026-10-02 -- add --log "$T/lb2.tsv" --session s1 --task 12 --role worker --kind ordinary --model opus \
  --effort high --estimate - --estimate-time - --result done --date 2026-10-02
printf '%s\n' 'param($s, $l, $m, $t)' 'if ($m -eq "add") { $x = @(& $s add -Log $l -Session s1 -Task 12 -Role worker -Kind ordinary -Model opus -Effort high -Estimate:- -EstimateTime:- -Result done -Date 2026-10-02); "$($x.Count)|$($x[0])|$LASTEXITCODE" }' \
  'else { $e0 = [Console]::Error; $w = New-Object IO.StringWriter; [Console]::SetError($w)' \
  '  try { $x = @(& { $ErrorActionPreference = "Continue"; & $s task -Log $l -Task 12 2>&1 } | ForEach-Object { "$_" }); $rc = $LASTEXITCODE } finally { [Console]::SetError($e0) }' \
  '  "$($x.Count)|$($x[0])|$rc|$("$w".Trim())" }' > "$tmp/runscap.ps1"
# the in-process capture as start-worker.ps1 calls runs.ps1: the line, the exit code and the refusal through [Console]::SetError
rc_cap() { n=$((n + 1)); got="$("$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/runscap.ps1" "$S/runs.ps1" "$1" "$2" 2>&1 < /dev/null | cr)"
  [ "$got" = "$3" ] || bad "runs.ps1 in-process, $2 $(basename "$1"): got '$got', expected '$3'"; }
o="$(bash "$core/scripts/runs.sh" task --log "$LG" --task 12 | cr)"; rc_cap "$LG" task "1|$o|0|"
o="$(bash "$core/scripts/runs.sh" task --log "$T/none.tsv" --task 12 2>&1 >/dev/null | cr)"; rc_cap "$T/none.tsv" task "0||1|$o"
o="$(bash "$core/scripts/runs.sh" add --log "$T/lb3.tsv" --session s1 --task 12 --role worker --kind ordinary --model opus --effort high --estimate - --estimate-time - --result done --date 2026-10-02 | cr)"
rc_cap "$T/la3.tsv" add "1|$o|0"
# session-tokens (a config folder of fixture transcripts): a session, -Session, an unknown one, -Since, -Prune
same "session-tokens, a session" 0 session-tokens s1 -- s1
same "session-tokens -Session" 0 session-tokens -Session s1 -- s1
same "session-tokens, an unknown session" 1 session-tokens nosuchsession -- nosuchsession
same "session-tokens -Since" 0 session-tokens -Since 2026-10-05T17:00:00Z -- --since 2026-10-05T17:00:00Z
mkdir -p "$tmp/pcfg"; export CLAUDE_CONFIG_DIR="$T/pcfg"; same "session-tokens -Prune" 0 session-tokens -Prune -- --prune; unset CLAUDE_CONFIG_DIR
# ci-times: its arguments as given (--baseline <file> <run file>)
same "ci-times, a run file" 0 ci-times "$C/fixture-run-main.json" -- "$C/fixture-run-main.json"
same "ci-times, no such run" 1 ci-times "$T/none.json" -- "$T/none.json"
same "ci-times --baseline" 0 ci-times --baseline "$C/fixture-baseline.tsv" "$C/fixture-run-main.json" -- --baseline "$C/fixture-baseline.tsv" "$C/fixture-run-main.json"
# cc-formats against a stub claude (as tests/cc-formats does): every field read, one field gone, -IfChanged, -Payload and -Transcript
F="$core/tests/cc-formats"; mkdir -p "$tmp/ccbin" "$tmp/ccs" "$tmp/cccfg/projects/p" "$tmp/cccfg/coordinator"; cp "$F/agents.json" "$tmp/ccs/"; cp "$F/statusline.json" "$tmp/cccfg/coordinator/"
printf '%s\n' '#!/usr/bin/env bash' 'case "$1" in --version) echo "2.1.300 (Claude Code)" ;; agents) cat "$STUB_DIR/agents.json" ;; esac' > "$tmp/ccbin/claude"; chmod +x "$tmp/ccbin/claude"
command -v cygpath >/dev/null 2>&1 && printf '%s\n' "& bash (Join-Path \$PSScriptRoot 'claude') @args" 'exit $LASTEXITCODE' > "$tmp/ccbin/claude.ps1"
path0="$PATH"; export PATH="$tmp/ccbin:$PATH" CLAUDE_CONFIG_DIR="$T/cccfg" STUB_DIR="$tmp/ccs"; cct="$tmp/cccfg/projects/p/s.jsonl"
sed 's/"timestamp":/"time":/g' "$F/transcript.jsonl" > "$cct"
same "cc-formats, a field gone (transcript timestamp)" 1 cc-formats --
cp "$F/transcript.jsonl" "$cct"
same "cc-formats, every field read" 0 cc-formats --
same "cc-formats -IfChanged (the version is recorded)" 0 cc-formats -IfChanged -- --if-changed
same "cc-formats -Payload" 0 cc-formats -Payload "$F/hook.json" -- --payload "$F/hook.json"
same "cc-formats -Transcript" 0 cc-formats -Transcript "$F/transcript.jsonl" -- --transcript "$F/transcript.jsonl"
export PATH="$path0"; unset CLAUDE_CONFIG_DIR STUB_DIR
# #758: the #need lines name the scripts their steps call, and the five new shims
nl() { grep "^#need $1 " "$core/.github/workflows/check-core.yml" | head -n 1 | sed 's/ *# .*//'; }
for x in mergequeue:check-bounds mergequeue:check-contract mergequeue:runs mergequeue:session-tokens workers:runs workers:session-tokens; do
  n=$((n + 1)); nl "${x%%:*}" | grep -qF -- "^scripts/${x#*:}"'\.' || bad "#need ${x%%:*} lacks ^scripts/${x#*:}\\."; done
for x in run-stats runs session-tokens ci-times cc-formats; do n=$((n + 1)); nl shims | grep -qE "[(|]$x[|)]|\^scripts/$x\\\\\." || bad "#need shims names no $x"; done
# --- no bash findable: exit 2 and one line. Windows: no Git, no bash on PATH (System32 keeps WSL's bash.exe, never taken);
# elsewhere: a PATH with the PowerShell binary only (a folder of its own when its folder holds a bash)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) nb="$(dirname "$psbin"):$(cygpath -u "${SYSTEMROOT:-C:/Windows}")/System32" ;;
  *) psd="$(dirname "$psbin")"; if [ -e "$psd/bash" ]; then mkdir -p "$tmp/nobash"; ln -s "$psbin" "$tmp/nobash/$(basename "$psbin")"; psd="$tmp/nobash"; fi; nb="$psd" ;;
esac
for name in check-core check-contract check-bounds; do
  case $name in check-core) a1="$core"; a2="" ;; check-contract) a1="$ex"; a2="" ;; *) a1="$ex"; a2="main...work" ;; esac
  n=$((n + 1)); (cd "$tmp" && PATH="$nb" "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$S/$name.ps1" "$a1" $a2) > "$tmp/o1" 2>&1 < /dev/null; r=$?
  out="$(cr < "$tmp/o1")"; lines="$(printf '%s\n' "$out" | grep -c .)"
  [ "$r" = 2 ] && [ "$lines" = 1 ] && printf '%s' "$out" | grep -qi bash || bad "no bash, $name: exit $r, $lines line(s): $(printf '%s' "$out" | head -c 300)"
done
# the five of batch 2 (#759), valid arguments each: the shim never starts without bash
nobash() { local name="$1"; shift; n=$((n + 1)); (cd "$tmp" && PATH="$nb" "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$S/$name.ps1" "$@") > "$tmp/o1" 2>&1 < /dev/null; r=$?
  out="$(cr < "$tmp/o1")"; lines="$(printf '%s\n' "$out" | grep -c .)"
  [ "$r" = 2 ] && [ "$lines" = 1 ] && printf '%s' "$out" | grep -qi bash || bad "no bash, $name: exit $r, $lines line(s): $(printf '%s' "$out" | head -c 300)"; }
nobash run-stats "$R/runs.tsv"; nobash run-stats -Limits -Status "$RL/status-trusted.json"; nobash runs task -Log "$LG" -Task 12; nobash session-tokens s1
nobash ci-times "$C/fixture-run-main.json"; nobash cc-formats; nobash cc-formats -IfChanged
# --- thin: at most 60 lines each, naming the .sh beside it in the header
for name in check-core check-contract check-bounds run-stats runs session-tokens ci-times cc-formats; do
  n=$((n + 1)); f="$core/scripts/$name.ps1"; l="$(wc -l < "$f" | tr -d ' ')"
  [ "$l" -le 60 ] || bad "$name.ps1 has $l lines, at most 60 (a thin shim)"
  head -n 8 "$f" | grep -q "$name\.sh" || bad "$name.ps1's header does not name $name.sh"
done
echo "check-shims ($ps): $n checks, $( [ $fail = 0 ] && echo all pass || echo FAILURES )"
exit $fail
