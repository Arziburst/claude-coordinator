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
# #764 (#705 batch 3) adds scripts/retro, session-insights and report-issue, and the same access points:
#   - every parameter of each main `param(...)` block -> its .sh option (report-issue -ErrorText -> --error; else the .sh's own name);
#     retro emits the .sh's order (the run log or --check-* and its file first, --new-id alone), whatever the caller's.
#   - a shim runs the `<name>.sh` in its own folder (a stub .sh beside a copy of it shows the arguments it was given).
# #767 (#705 batch 4) adds scripts/selftest, reset-coordinator and watch-sessions, and the same access points:
#   - selftest: the step is the .sh's first argument whatever the caller's order; every other parameter of the main param
#     block -> --repo, --sandbox, --state-repo, --in, --project, --state, --core, --settings, --session, --expect, --keep,
#     --worker-settings, --own, --edit-root, --model, --timeout; its remaining arguments are passed as given.
#   - watch-sessions: -List ... -Once -> the .sh's options of the same words; positionally -List, then -Interval; each
#     line reaches the caller when the .sh prints it, not at its end.
#   - reset-coordinator: its arguments as given (no param block: --root, --confirm, --core-from), in the RESET.md form too.
# #770 (#705 batch 5) adds scripts/merge-queue, start-worker and cleanup-worker, and the same access points:
#   - start-worker, cleanup-worker: every parameter given -> its .sh option in kebab form (-BriefFile -> --brief-file), nothing for one not given.
#   - merge-queue: the mode first; -Pr a,b -> the positionals a b, in order; -Shared / -Touches a,b -> one --shared / --touches per item (items trimmed).
#   - an argument `--x` (the .sh's own form) goes through unchanged, its value after it, beside PowerShell parameters too.
# #806 adds runs' switch -LaterRound -> --later-round, no value.
# #787 adds scripts/resume-session: -Root -> --root, -Runs -> --runs, the id and the message by position, each as one argument.
# #706 adds scripts/agents-list: -From <file|-> -> --from (`-From:-` reads stdin), -All -> --all; `--from` goes through unchanged.
set -u
case "$#:${1:-}" in 1:powershell|1:pwsh) ;; *) sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 2 ;; esac   # `sh` too, every other set's argument (#921)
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
same "run-stats, its .sh's own --options through the .ps1 (#770)" 0 run-stats "$ra" --task 40 --pr-json "$pj" -- "$ra" --task 40 --pr-json "$pj"
# the colon form -PrJson:- under -File (the JSON on stdin), and the two PIPE cases in-process (#479: a pipeline into the shim reaches the .sh's stdin)
sin="$pj"; same "run-stats -PrJson:- under -File, stdin" 0 run-stats "$ra" -Task 40 -PrJson:- -- "$ra" --task 40 --pr-json -; sin=/dev/null
printf '%s\n' 'param($s, $r, $j, $o)' 'if ($o) { Get-Content -Raw $j | & $s $r --task 40 --pr-json - --append } else { Get-Content -Raw $j | & $s $r -Task 40 -PrJson:- -Append }' 'exit $LASTEXITCODE' > "$tmp/pipe.ps1"
printf '%s\n' 'param($s, $r, $o)' '& $s $r -Task 40 -PrJson:-' 'Set-Content -Path $o -Value $LASTEXITCODE' > "$tmp/nopipe.ps1"
: > "$tmp/empty.json"; cp "$ra" "$tmp/app.tsv"; cp "$ra" "$tmp/app0.tsv"
want="$(bash "$core/scripts/run-stats.sh" "$ra" --task 40 --pr-json "$pj" | cr)"
n=$((n + 1)); "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/pipe.ps1" "$S/run-stats.ps1" "$T/app.tsv" "$pj" > "$tmp/o1" 2> "$tmp/e1" < /dev/null; r=$?
[ "$r" = 0 ] && [ "$(cr < "$tmp/o1")" = "$want" ] && [ "$(tail -n 1 "$tmp/app.tsv" | cr)" = "$want" ] && [ "$(wc -l < "$tmp/app.tsv")" -gt "$(wc -l < "$tmp/app0.tsv")" ] ||
  bad "PIPE, the PR's JSON piped in with -Append: exit $r, got '$(head -c 200 "$tmp/o1")', expected the row '$want' as the file's last line"
cp "$ra" "$tmp/app.tsv"   # the line merge-queue prints after a merge, piped into the .ps1 (#770)
n=$((n + 1)); "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/pipe.ps1" "$S/run-stats.ps1" "$T/app.tsv" "$pj" sh > "$tmp/o1" 2> "$tmp/e1" < /dev/null; r=$?
[ "$r" = 0 ] && [ "$(tail -n 1 "$tmp/app.tsv" | cr)" = "$want" ] || bad "PIPE, --task --pr-json - --append through the .ps1: exit $r, '$(head -c 200 "$tmp/o1")$(head -c 200 "$tmp/e1")'"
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
# the switch -LaterRound -> --later-round, no value (#806): a later round after a row of s1's start, the same row from both
s1s="$(bash "$core/scripts/session-tokens.sh" s1 | cr | awk '$1 == "time" { for (i = 2; i <= NF; i++) if ($i ~ /^start=/) print substr($i, 7) }')"
for x in la4 lb4; do printf '%s\n2026-10-01\t12\tworker\tordinary\topus\thigh\t1\t100\t0.25\tdone\t%s\t20\t3\t\t-\n' "$hd" "$s1s" > "$tmp/$x.tsv"; done
same "runs add -LaterRound" 0 runs add -Log "$T/la4.tsv" -Session s1 -Task 12 -Role worker -Kind ordinary -Model opus -Effort high -Estimate:- -EstimateTime:- \
  -Result done -Date 2026-10-02 -LaterRound -- add --log "$T/lb4.tsv" --session s1 --task 12 --role worker --kind ordinary --model opus --effort high \
  --estimate - --estimate-time - --result done --date 2026-10-02 --later-round
# session-tokens (a config folder of fixture transcripts): a session, -Session, -CostOnly, an unknown one, -Since, -Prune
same "session-tokens, a session" 0 session-tokens s1 -- s1
same "session-tokens -Session" 0 session-tokens -Session s1 -- s1
same "session-tokens -CostOnly" 0 session-tokens -CostOnly s1 -- --cost-only s1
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
# --- #764 batch 3. retro: the run log and each --check-* first, whatever the caller's order; -id: colon form, -NOINSIGHTS
RT="$core/tests/retro"; rr="$RT/core-report/coordinator/RUNS.tsv"; ff="$RT/core-report/FEATURES.md"; P=C:/work/acme-shop; export CLAUDE_CONFIG_DIR="$RT/claude"
same "retro out of order: -id: <RUNS.tsv> -CoreReport -NOINSIGHTS" 0 retro -id: 3f9a0c1b7e42 "$rr" -CoreReport -Features "$ff" -NOINSIGHTS -- "$rr" --core-report --id 3f9a0c1b7e42 --features "$ff" --no-insights
# the project folder "weekly" is a word of the filled body: a dropped -Project would pass it
same "retro out of order: -Project -CheckCoreReport" 1 retro -Project C:/work/weekly -Features "$ff" -CheckCoreReport "$RT/core-report-filled.md" \
  -- --check-core-report "$RT/core-report-filled.md" --features "$ff" --project C:/work/weekly
# session-insights: a session (-Session, -Detail) and an unknown one
export CLAUDE_CONFIG_DIR="$core/tests/session-insights/claude"
mkdir -p "$tmp/si"; wd="$tmp/si"   # an empty folder: $tmp holds a file e1, which a session id would name
same "session-insights -Detail -Session" 0 session-insights -Detail -Session e1 -- e1 --detail
grep -q '^reread_file' "$tmp/o2" || bad "session-insights -Detail: the fixture session shows no reread_file line"
same "session-insights, an unknown session" 1 session-insights nosuchsession -- nosuchsession
unset CLAUDE_CONFIG_DIR; wd="$tmp"
# report-issue: the signature - a Cyrillic error text, a quoted path with spaces (the words after it stay), a negative exit
et='Не удаётся прочитать "C:\Users\Иван Петров\My Docs\runs.tsv": the update was refused'
same "report-issue signature, Cyrillic and a quoted path" 0 report-issue signature -Source scripts/run-stats.sh -Step "read the run log" -Exit -1073741819 -ErrorText "$et" \
  -- signature --source scripts/run-stats.sh --step "read the run log" --exit -1073741819 --error "$et"
same "report-issue signature without -ErrorText" 1 report-issue signature -Source CORE.md -- signature --source CORE.md
# every parameter by name: a stub .sh beside a copy of the shim prints an option per line with its value, sorted
mkdir -p "$tmp/echo"
printf '%s\n' '#!/usr/bin/env bash' "printf '%s\\n' \"\$@\" | awk '/^--/ { if (l != \"\") print l; l = \$0; next } { l = l == \"\" ? \$0 : l \" \" \$0 } END { print l }' | LC_ALL=C sort" > "$tmp/argv.sh"
for x in retro session-insights report-issue; do cp "$S/$x.ps1" "$tmp/echo/"; cp "$tmp/argv.sh" "$tmp/echo/$x.sh"; done
# argv <script name> <expected lines, any order> <shim args>
argv() { local name="$1" want got; want="$(printf '%s\n' "$2" | LC_ALL=C sort)"; shift 2; n=$((n + 1))
  got="$(cd "$tmp" && "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/echo/$name.ps1" "$@" < /dev/null 2>&1 | cr)"
  [ "$got" = "$want" ] || bad "$name.ps1 parameters: the .sh got '$(printf '%s' "$got" | head -c 500 | tr '\n' '|')', expected '$(printf '%s' "$want" | tr '\n' '|')'"; }
argv retro "$(printf '%s\n' r.tsv '--project p q' '--journal j.md' '--escapes e.tsv' --no-insights '--id 3f9a0c1b7e42' --core-report '--since 2026-10-01' '--features f.md')" \
  r.tsv -Project "p q" -Journal j.md -Escapes e.tsv -NoInsights -Id 3f9a0c1b7e42 -CoreReport -Since 2026-10-01 -Features f.md
argv retro --new-id -NewId
argv session-insights "$(printf '%s\n' '--since 2026-10-05T00:00:00Z' '--until 2026-10-12T00:00:00Z' --skip-tests '--project p q' '--window 200000' --detail)" \
  -Since 2026-10-05T00:00:00Z -Until 2026-10-12T00:00:00Z -SkipTests -Project "p q" -Window 200000 -Detail
argv report-issue "$(printf '%s\n' file '--repo o/r' '--title a title' '--body-file none.md' '--signature s: x' '--keywords two words' '--checked 1,2' '--comment-file c.md' --regression --dry-run)" \
  file -Repo o/r -Title "a title" -BodyFile none.md -Signature "s: x" -Keywords "two words" -Checked 1,2 -CommentFile c.md -Regression -DryRun
# --- #767 batch 4. selftest: a passing and a failing settings file, the step given after its option, a stray word
gs="$core/tests/selftest/hooks/good.json"; bs="$core/tests/selftest/hooks/shell.json"
same "selftest hooks, a passing settings file" 0 selftest hooks -Settings "$gs" -- hooks --settings "$gs"
same "selftest hooks, a failing settings file" 1 selftest hooks -Settings "$bs" -- hooks --settings "$bs"
same "selftest out of order: -SETTINGS: <file> hooks" 0 selftest -SETTINGS: "$gs" hooks -- hooks --settings "$gs"
same "selftest, a stray word" 2 selftest hooks stray -- hooks stray
# every parameter by name (an unknown step `zz`: nothing is run, whoever reads the arguments)
for x in selftest reset-coordinator watch-sessions; do cp "$S/$x.ps1" "$tmp/echo/"; cp "$tmp/argv.sh" "$tmp/echo/$x.sh"; done
argv selftest "$(printf '%s\n' zz '--repo o/r' '--sandbox s d' '--state-repo o/s' '--in i' '--project p q' '--state st' '--core c0' '--settings set.json' '--session s1' '--expect edit' --keep '--worker-settings w.json' --own '--edit-root e' '--model haiku' '--timeout 5')" \
  zz -Repo o/r -Sandbox "s d" -StateRepo o/s -In i -Project "p q" -State st -Core c0 -Settings set.json -Session s1 -Expect edit -Keep -WorkerSettings w.json -Own -EditRoot e -Model haiku -Timeout 5
argv selftest "$(printf '%s\n' zz '--repo o/r')" zz -repo: o/r
argv watch-sessions "$(printf '%s\n' '--list p q' '--interval 1' '--quiet-minutes 2' '--quiet-seconds 3' '--long-minutes 4' '--long-seconds 5' '--empty-minutes 6' '--empty-seconds 7' '--agents-timeout 8' --once)" \
  -List "p q" -Interval 1 -QuietMinutes 2 -QuietSeconds 3 -LongMinutes 4 -LongSeconds 5 -EmptyMinutes 6 -EmptySeconds 7 -AgentsTimeout 8 -Once
argv watch-sessions "$(printf '%s\n' '--list w.txt' '--interval 5')" w.txt 5
argv watch-sessions "$(printf '%s\n' '--list a b.txt' '--list c,d.txt' '--list e.txt' --once)" -List "a b.txt|c,d.txt|e.txt" -Once   # several lists in one -List (#861)
argv reset-coordinator "$(printf '%s\n' '--root nowhere' '--confirm a b' '--core-from c d')" --root nowhere --confirm "a b" --core-from "c d"
# watch-sessions against a stub claude: a session claude does not list (GONE, a Cyrillic name, a relative list file), claude failing
mkdir -p "$tmp/wbin" "$tmp/w"; printf '%s\n' '#!/usr/bin/env bash' '[ -z "${W_FAIL:-}" ] || { echo "$W_FAIL" >&2; exit 1; }' 'echo "[]"' > "$tmp/wbin/claude"; chmod +x "$tmp/wbin/claude"
command -v cygpath >/dev/null 2>&1 && cp "$tmp/ccbin/claude.ps1" "$tmp/wbin/"   # PowerShell finds no extensionless stub: never the real claude
printf '%s\n' '#13 worker: Нет такого' > "$tmp/w/list.txt";path0="$PATH"; export PATH="$tmp/wbin:$PATH"; wd="$tmp/w"
if [ "$(command -v claude)" != "$tmp/wbin/claude" ]; then bad "the stub claude is not first on PATH: the watch-sessions cases are not run"; else
  same "watch-sessions -List -Once, GONE" 0 watch-sessions -List list.txt -Once -- --list list.txt --once
  export W_FAIL="no such thing"; same "watch-sessions -List -Once, claude fails: ERROR" 1 watch-sessions -List list.txt -Once -- --list list.txt --once; unset W_FAIL
fi
export PATH="$path0"; wd="$tmp"
# --- #706 agents-list: a file (a path with a space), stdin, both parameters by name; calling the stub claude, which answers, then fails
mkdir -p "$tmp/al dir"; cp "$F/agents.json" "$tmp/al dir/l.json"; al="$T/al dir/l.json"
same "agents-list -From <file>" 0 agents-list -From "$al" -- --from "$al"
grep -q fixture "$tmp/o2" || bad "agents-list -From: the fixture's row is not printed: $(head -c 200 "$tmp/o2")"
same "agents-list, its .sh's --from through the .ps1" 0 agents-list --from "$al" -- --from "$al"
sin="$al"; same "agents-list -From:- under -File, stdin" 0 agents-list -From:- -- --from -; sin=/dev/null
export STUB_DIR="$tmp/ccs"; PATH="$tmp/ccbin:$PATH"
if [ "$(command -v claude)" != "$tmp/ccbin/claude" ]; then bad "the stub claude is not first on PATH: agents-list -All is not run"; else
  same "agents-list -All" 0 agents-list -All -- --all; fi
PATH="$tmp/wbin:$path0"
if [ "$(command -v claude)" != "$tmp/wbin/claude" ]; then bad "the stub claude is not first on PATH: agents-list, claude fails, is not run"; else
  export W_FAIL="no such thing"; same "agents-list, claude fails" 4 agents-list --; unset W_FAIL; fi
export PATH="$path0"; unset STUB_DIR
cp "$S/agents-list.ps1" "$tmp/echo/"; cp "$tmp/argv.sh" "$tmp/echo/agents-list.sh"
argv agents-list "$(printf '%s\n' '--from f x' --all)" -From "f x" -All
# a line reaches the caller while the .sh still runs: the stub prints one, then waits (30 s at most) for the flag this test makes on reading it
mkdir -p "$tmp/stream"; cp "$S/watch-sessions.ps1" "$tmp/stream/"
printf '%s\n' '#!/usr/bin/env bash' 'echo first' 'i=0; while [ ! -f "$2" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i + 1)); done' '[ -f "$2" ] || exit 7' 'echo last; exit 5' > "$tmp/stream/watch-sessions.sh"
n=$((n + 1)); "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/stream/watch-sessions.ps1" -List "$T/go" < /dev/null > "$tmp/os" 2>&1 & sp=$!
i=0; seen=""; while [ $i -lt 250 ]; do grep -q '^first' "$tmp/os" && { seen=1; break; }; kill -0 $sp 2>/dev/null || break; sleep 0.1; i=$((i + 1)); done
: > "$tmp/go"; wait $sp; r=$?
[ -n "$seen" ] && [ "$r" = 5 ] && [ "$(cr < "$tmp/os")" = "$(printf 'first\nlast')" ] ||
  bad "watch-sessions.ps1, a line before the .sh ends: ${seen:+seen}${seen:-not seen} while it ran, exit $r (expected 5), got '$(head -c 300 "$tmp/os")'"
# merge-queue land waits for CI up to two hours: its lines reach the caller as they come too (#770)
cp "$S/merge-queue.ps1" "$tmp/stream/"; sed 's/"\$2"/"$GO"/g' "$tmp/stream/watch-sessions.sh" > "$tmp/stream/merge-queue.sh"
n=$((n + 1)); GO="$T/go-mq" "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/stream/merge-queue.ps1" land -Pr 7 < /dev/null > "$tmp/os" 2>&1 & sp=$!
i=0; seen=""; while [ $i -lt 250 ]; do grep -q '^first' "$tmp/os" && { seen=1; break; }; kill -0 $sp 2>/dev/null || break; sleep 0.1; i=$((i + 1)); done
: > "$tmp/go-mq"; wait $sp; r=$?
[ -n "$seen" ] && [ "$r" = 5 ] && [ "$(cr < "$tmp/os")" = "$(printf 'first\nlast')" ] ||
  bad "merge-queue.ps1, a line before the .sh ends: ${seen:+seen}${seen:-not seen} while it ran, exit $r (expected 5), got '$(head -c 300 "$tmp/os")'"
# reset-coordinator on scratch projects only (HOME and both roots under $tmp, stub gh and claude): the RESET.md form - from the
# project's root, the script in coordinator/core/scripts, --root . - through the shim in one project, the .sh in its twin
(
  export HOME="$T/rhome" USERPROFILE="$T/rhome" PATH="$tmp/rbin:$PATH"; unset CLAUDE_CONFIG_DIR GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_CONFIG_GLOBAL XDG_CONFIG_HOME
  mkdir -p "$tmp/rhome" "$tmp/rbin" "$tmp/up/scripts"
  printf '[user]\n\tname = t\n\temail = t@t\n[init]\n\tdefaultBranch = main\n[core]\n\tautocrlf = false\n' > "$tmp/rhome/.gitconfig"
  printf '%s\n' '#!/usr/bin/env bash' 'echo "[]"' > "$tmp/rbin/gh"; cp "$tmp/rbin/gh" "$tmp/rbin/claude"; chmod +x "$tmp/rbin/gh" "$tmp/rbin/claude"
  if command -v cygpath >/dev/null 2>&1; then for c in gh claude; do printf '& bash (Join-Path $PSScriptRoot '"'"'%s'"'"') @args\nexit $LASTEXITCODE\n' "$c" > "$tmp/rbin/$c.ps1"; done; fi
  [ "$(command -v gh)" = "$tmp/rbin/gh" ] && [ "$(command -v claude)" = "$tmp/rbin/claude" ] || { bad "the stubs are not first on PATH: the reset cases are not run"; exit 1; }
  echo upstream > "$tmp/up/CORE.md"; echo check > "$tmp/up/scripts/check-core.sh"
  git init -q "$tmp/up"; git -C "$tmp/up" add -A; git -C "$tmp/up" commit -q -m up
  from="$T/up"; command -v cygpath >/dev/null 2>&1 && from="$(cygpath -w "$tmp/up")"
  for k in r1 r2; do r="$tmp/$k/proj"; mkdir -p "$r/coordinator/core/scripts"; git init -q "$r"; echo 'coordinator/' > "$r/.gitignore"; git -C "$r" add -A; git -C "$r" commit -q -m app
    cp "$S/reset-coordinator.ps1" "$S/reset-coordinator.sh" "$r/coordinator/core/scripts/"; echo rules > "$r/coordinator/PROJECT.md"
    git init -q "$r/coordinator"; git -C "$r/coordinator" add -A; git -C "$r/coordinator" commit -q -m state; done
  wd="$tmp/r1/proj"
  same "reset-coordinator --confirm with another name, refused" 1 reset-coordinator --root . --confirm other --core-from "$from" -- --root . --confirm other --core-from "$from"
  (cd "$tmp/r1/proj" && "$psbin" -NoProfile -ExecutionPolicy Bypass -File coordinator/core/scripts/reset-coordinator.ps1 --root . --confirm proj --core-from "$from") < /dev/null > "$tmp/o1" 2>&1; a=$?
  (cd "$tmp/r2/proj" && bash coordinator/core/scripts/reset-coordinator.sh --root . --confirm proj --core-from "$from") < /dev/null > "$tmp/o2" 2>&1; b=$?
  [ "$b" = 0 ] || bad "reset-coordinator, the RESET.md form: the fixture is wrong, the .sh ends in $b: $(head -c 300 "$tmp/o2")"
  [ "$a" = 0 ] && [ "$(cr < "$tmp/o1")" = "$(cr < "$tmp/o2")" ] || bad "reset-coordinator, the RESET.md form: exit $a, shim '$(head -c 300 "$tmp/o1")' / sh '$(head -c 300 "$tmp/o2")'"
  [ "$(LC_ALL=C ls -A "$tmp/r1/proj/coordinator" | tr '\n' ' ')" = ".git core " ] && [ "$(cr < "$tmp/r1/proj/coordinator/core/CORE.md")" = upstream ] ||
    bad "reset-coordinator, the RESET.md form: coordinator/ holds '$(ls -A "$tmp/r1/proj/coordinator" | tr '\n' ' ')', expected .git and the core copy"
  exit $fail
) || fail=1
n=$((n + 2))   # the two reset cases counted outside the subshell
# --- #770 batch 5. merge-queue, start-worker, cleanup-worker against stub gh and claude, first on PATH (never the real ones)
(
  mkdir -p "$tmp/b5/bin" "$tmp/b5/gh" "$tmp/b5/st/briefs"; export STUB_D="$T/b5/gh" CLAUDE_CONFIG_DIR="$T/b5/cfg" PATH="$tmp/b5/bin:$PATH"
  cat > "$tmp/b5/bin/gh" <<'EOF'
#!/usr/bin/env bash
D="$STUB_D"
case "$1 $2" in
  "pr view") case " $* " in *" files "*) cat "$D/files-$3" 2>/dev/null ;; *" mergeCommit "*) printf 'ee%05d%033d\n' "$3" 0 ;; *) cat "$D/pr-$3" ;; esac ;;
  "run list") case " $* " in *" --event push "*) echo "https://github.com/o/r/actions/runs/900 $4 completed $(cat "$D/main" 2>/dev/null || echo success)" ;; esac ;;   # main's run (#781)
  "run view") printf 'failure\tlint\n' ;;
  "pr checks") printf 'c1\t2026-01-01T00:00:00Z\tpass\n' ;;
  "pr merge") echo merged ;;
  "pr list") case " $* " in *" --head "*) cat "$D/heads" 2>/dev/null ;; *" --base "*) ;; *) cat "$D/prlist" 2>/dev/null ;; esac ;;
  api\ *) case "$*" in *behind_by*) echo 0 ;; */issues/*/comments*) n="${2#*/issues/}"; read -r _ _ h _ < "$D/pr-${n%%/*}"; printf '2026-01-01T00:00:00Z\tAPPROVE %s\tOWNER\towner\n' "$h" ;; esac ;;   # #862: the head's approval, as the .sh's --jq prints a row
esac
exit 0
EOF
  printf '%s\n' '#!/usr/bin/env bash' 'echo "[]"' > "$tmp/b5/bin/claude"; chmod +x "$tmp/b5/bin/gh" "$tmp/b5/bin/claude"
  if command -v cygpath >/dev/null 2>&1; then for c in gh claude; do printf '& bash (Join-Path $PSScriptRoot '"'"'%s'"'"') @args\nexit $LASTEXITCODE\n' "$c" > "$tmp/b5/bin/$c.ps1"; done
    # `gh pr list --head` in PowerShell itself: a .ps1's `--jq .[].headRefOid` handed on to bash does not survive
    sed -i '1i if ($args -contains "--head") { Get-Content "$env:STUB_D/heads"; exit 0 }' "$tmp/b5/bin/gh.ps1"; fi
  [ "$(command -v gh)" = "$tmp/b5/bin/gh" ] && [ "$(command -v claude)" = "$tmp/b5/bin/claude" ] || { bad "the stubs are not first on PATH: the #770 cases are not run"; exit 1; }
  R="$T/b5/repo"; git init -q --bare "$tmp/b5/origin.git"; git init -q -b main "$R"; git -C "$R" config core.autocrlf false
  git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m base; git -C "$R" branch 7-a; git -C "$R" branch 8-b
  git -C "$R" remote add origin "$T/b5/origin.git"; git -C "$R" push -q origin main 7-a 8-b 2>/dev/null; git -C "$tmp/b5/origin.git" symbolic-ref HEAD refs/heads/main
  h7=a111111111111111111111111111111111111111 h8=b222222222222222222222222222222222222222
  echo "OPEN false $h7 7-a main false" > "$tmp/b5/gh/pr-7"; echo "OPEN false $h8 8-b main false" > "$tmp/b5/gh/pr-8"; echo "OPEN true $h7 7-a main false" > "$tmp/b5/gh/pr-9"
  printf '1\tMERGEABLE\tCLEAN\t7-a\ta.txt\tb.txt\tx.txt\tc/1\n2\tMERGEABLE\tCLEAN\t8-b\ta.txt\tb.txt\tx.txt\td.txt\n' > "$tmp/b5/gh/prlist"
  # merge-queue: status; -Shared and -Touches as comma lists against repeated options; land -Pr (the TOOLKIT command), a PR left
  wd="$R"
  same "merge-queue status" 0 merge-queue status -- status
  same "merge-queue status -Shared a,b -Touches c,d" 0 merge-queue status -Shared a.txt,b.txt -Touches c/,d.txt -- status --shared a.txt --shared b.txt --touches c/ --touches d.txt
  grep -q '^OVERLAP #1 #2: x\.txt$' "$tmp/o2" && [ "$(grep -c '^TOUCHES ' "$tmp/o2")" = 2 ] || bad "merge-queue status: the fixture does not depend on every list item: $(cat "$tmp/o2")"
  same "merge-queue land -Pr <pr>@<sha>,<pr>@<sha> -Method" 0 merge-queue land -Pr "7@$h7,8@$h8" -Method squash -Poll 1 -Timeout 1 -- land "7@$h7" "8@$h8" --method squash --poll 1 --timeout 1
  [ "$(grep -c '^MERGED ' "$tmp/o2")" = 2 ] || bad "merge-queue land: the fixture merges not both PRs: $(head -c 300 "$tmp/o2")"
  same "merge-queue land -Pr, a draft left" 3 merge-queue land -Pr 9 -DryRun -- land 9 --dry-run
  echo failure > "$tmp/b5/gh/main"; same "merge-queue land -Pr, main RED after the merge (#781)" 4 merge-queue land -Pr 7 -Poll 1 -- land 7 --poll 1; rm -f "$tmp/b5/gh/main"
  grep -q '^MAIN #7: ee00007 RED (run 900: lint)$' "$tmp/o2" || bad "merge-queue land, main RED: no MAIN line: $(grep '^MAIN' "$tmp/o2" | head -c 300)"
  # cleanup-worker: a merged branch (a dry run), a dirty one; the .sh's own --options through the .ps1
  W="$T/b5/repo/.claude/worktrees/12-done"; W2="$T/b5/repo/.claude/worktrees/13-pass"
  for w in "$W" "$W2"; do git -C "$R" worktree add -q -b "${w##*/}" "$w" main; git -C "$w" push -q -u origin "${w##*/}" 2>/dev/null; done; git -C "$W" rev-parse HEAD > "$tmp/b5/gh/heads"
  same "cleanup-worker -DryRun -Worktree" 0 cleanup-worker -DryRun -Worktree "$W" -- --worktree "$W" --dry-run
  same "cleanup-worker --worktree <p> --dry-run through the .ps1" 0 cleanup-worker --worktree "$W2" --dry-run -- --worktree "$W2" --dry-run
  [ -d "$W2" ] || bad "cleanup-worker --worktree <p> --dry-run through the .ps1: the dry run removed the worktree $W2"
  same "cleanup-worker, no such worktree" 3 cleanup-worker -Worktree "$T/b5/none" -DryRun -- --worktree "$T/b5/none" --dry-run
  # start-worker: the contract of CONTRACT.md's example with no tester gate, and one check-contract refuses (dry runs)
  sed 's/^tests_first: yes.*/tests_first: no - a test/' "$ex" > "$tmp/b5/c.md"; printf 'Do it.\n' > "$tmp/b5/brief.md"; mkdir -p "$R/coordinator/briefs"
  sed "s#/ABSOLUTE/PATH#$core#g; s#/ABSOLUTE/PROJECT#$R#" "$core/settings.example.json" > "$tmp/b5/safety.json"
  sa=(-Repo "$R" -Name "#12 worker: Fix" -Branch 12-fix -Model opus -ReportTo "Core lead" -DryRun); sf=(-BriefFile "$T/b5/brief.md" -Safety "$T/b5/safety.json")
  sb=(--repo "$R" --name "#12 worker: Fix" --branch 12-fix --model opus --report-to "Core lead" --dry-run); sg=(--brief-file "$T/b5/brief.md" --safety "$T/b5/safety.json")
  same "start-worker -DryRun -Contract" 0 start-worker "${sa[@]}" "${sf[@]}" -Contract "$T/b5/c.md" -- "${sb[@]}" "${sg[@]}" --contract "$T/b5/c.md"
  same "start-worker -DryRun -Contract, refused" 1 start-worker "${sa[@]}" "${sf[@]}" -Contract "$ef" -- "${sb[@]}" "${sg[@]}" --contract "$ef"
  # a real start whose claude leaves a process running (its background service): the shim ends without waiting for it (#770)
  mkdir -p "$tmp/b5/hold"; printf '%s\n' '#!/usr/bin/env bash' 'if [ "$1" = --bg ]; then sleep 120 & echo $! > "$STUB_D/held"; echo "backgrounded · ab12 · x"; echo "a note" >&2' \
    'else echo "[{\"id\":\"ab12\",\"name\":\"#31 worker: Hold\",\"sessionId\":\"5e550000-0000-4000-8000-000000000031\",\"state\":\"working\"}]"; fi' > "$tmp/b5/hold/claude"; chmod +x "$tmp/b5/hold/claude"
  n=$((n + 1)); PATH="$tmp/b5/hold:$PATH" shim start-worker -Repo "$R" -Name "#31 worker: Hold" -Branch 31-hold -Model opus -ReportTo x "${sf[@]}"
  if kill "$(cat "$tmp/b5/gh/held" 2>/dev/null)" 2>/dev/null; then :; else bad "start-worker, a process claude left running: the shim waited for it (or claude was not called)"; fi
  { [ "$r1" = 0 ] && grep -q '^watch: .*: ab12$' "$tmp/o1c" && grep -qx 'a note' "$tmp/e1c"; } || bad "start-worker, a real start on the stub: exit $r1, '$(tail -c 400 "$tmp/o1c")$(head -c 200 "$tmp/e1c")'"
  # Windows: one backslash-path case per shim, and a `bash` first on PATH that answers nothing, as the WSL launcher (#465)
  if command -v cygpath >/dev/null 2>&1; then
    ww="$(cygpath -w "$W")"; bb="$(cygpath -w "$tmp/b5/brief.md")"; bs="$(cygpath -w "$tmp/b5/safety.json")"; bt="$(cygpath -w "$tmp/b5/st")"
    same "cleanup-worker -Worktree with backslashes" 0 cleanup-worker -Worktree "$ww" -DryRun -- --worktree "$ww" --dry-run
    same "merge-queue -State with backslashes" 3 merge-queue land -Pr 7 -DryRun -State "$bt" -- land 7 --dry-run --state "$bt"
    same "start-worker paths with backslashes" 0 start-worker "${sa[@]}" -BriefFile "$bb" -Safety "$bs" -WorktreeRoot "$(cygpath -w "$tmp/b5/wt")" \
      -- "${sb[@]}" --brief-file "$bb" --safety "$bs" --worktree-root "$(cygpath -w "$tmp/b5/wt")"
    grep -qF "working copy $T/b5/wt/12-fix," "$tmp/o2" || bad "start-worker --worktree-root with backslashes: the .sh's dry run does not name $T/b5/wt/12-fix with forward slashes: $(grep -F 'working copy' "$tmp/o2" | head -c 300)"
    mkdir -p "$tmp/b5/wsl"; printf '#!/bin/sh\nexit 1\n' > "$tmp/b5/wsl/bash"; chmod +x "$tmp/b5/wsl/bash"; printf '@exit /b 1\r\n' > "$tmp/b5/wsl/bash.cmd"
    n=$((n + 1)); PATH="$tmp/b5/wsl:$PATH" shim start-worker "${sa[@]}" "${sf[@]}" -Contract "$T/b5/c.md"
    { [ "$r1" = 0 ] && grep -q '^\[dry-run\] (cd ' "$tmp/o1c"; } || bad "start-worker, the WSL launcher first on PATH: exit $r1, '$(head -c 300 "$tmp/o1c")$(head -c 200 "$tmp/e1c")'"
  fi
  # every parameter by name (stub .sh beside a copy of each shim); positionals in order; the .sh's --options mixed with parameters
  for x in start-worker cleanup-worker; do cp "$S/$x.ps1" "$tmp/echo/"; cp "$tmp/argv.sh" "$tmp/echo/$x.sh"; done
  cp "$S/merge-queue.ps1" "$tmp/echo/"   # its stub: the mode first, the PRs in the order given wherever they stand, an option per line
  printf '%s\n' '#!/usr/bin/env bash' "printf '%s\\n' \"\$@\" | awk 'NR == 1 { print \"mode \" \$0; next } /^--(dry-run|no-wait-main)\$/ { print; next } /^--/ { o = \$0; getline v; print o \" \" v; next } { p = p \" \" \$0 } END { print \"prs\" p }' | LC_ALL=C sort" > "$tmp/echo/merge-queue.sh"
  argv start-worker "$(printf '%s\n' '--repo r' '--name n m' '--branch b' '--model mo' '--brief-file bf' '--safety s' '--mode acceptEdits' '--base ba' '--launch-from lf' '--report-to rt u' '--worktree-root wr' --dry-run '--effort high' '--contract c' '--tester-commit tc' '--tester-tests tt' '--assistant-dir ad' '--owner-ok the words' '--runs ru' '--go go on' '--state st')" \
    -Repo r -Name "n m" -Branch b -Model mo -BriefFile bf -Safety s -Mode acceptEdits -Base ba -LaunchFrom lf -ReportTo "rt u" -WorktreeRoot wr -DryRun -Effort high -Contract c -TesterCommit tc -TesterTests tt -AssistantDir ad -OwnerOk "the words" -Runs ru -Go "go on" -State st
  argv start-worker "$(printf '%s\n' '--repo r' '--name n')" r n
  argv start-worker "$(printf '%s\n' '--repo r' '--owner-ok the words')" -repo: r --owner-ok "the words"
  argv merge-queue "$(printf '%s\n' 'mode land' 'prs 7@a1 8' '--method rebase' '--shared a' '--shared b' '--touches c' '--touches d' '--poll 5' '--timeout 6' '--over-bounds-ok 7:the words' '--no-verdict-ok 8:other words' '--runs ru' '--state st' --dry-run)" \
    land -Pr "7@a1, 8" -Method rebase -Shared "a,b" -Touches "c,d" -Poll 5 -Timeout 6 -OverBoundsOk "7:the words" -NoVerdictOk "8:other words" -Runs ru -State st -DryRun   # -NoVerdictOk: #862
  argv merge-queue "$(printf '%s\n' 'mode land' 'prs 7' '--over-bounds-ok 7:the words' --dry-run)" land -pr: 7 --over-bounds-ok "7:the words" -DRYRUN
  argv merge-queue "$(printf '%s\n' 'mode land' 'prs 7' --no-wait-main)" land -Pr 7 -NoWaitMain   # #781
  argv cleanup-worker "$(printf '%s\n' '--worktree w' '--session s' --dry-run '--task t' '--runs ru' '--state st')" -Worktree w -Session s -DryRun -Task t -Runs ru -State st
  argv cleanup-worker "$(printf '%s\n' '--worktree w' '--session s')" w s
  # #787: its stub prints an option per line with its value, the positionals in one line in the order given
  cp "$S/resume-session.ps1" "$tmp/echo/"
  printf '%s\n' '#!/usr/bin/env bash' "printf '%s\\n' \"\$@\" | awk '/^--/ { o = \$0; getline v; print o \" \" v; next } { p = p \" [\" \$0 \"]\" } END { print \"args\" p }' | LC_ALL=C sort" > "$tmp/echo/resume-session.sh"
  argv resume-session "$(printf '%s\n' 'args [f018818b] [report, then continue]' '--root r o' '--runs ru')" f018818b "report, then continue" -Root "r o" -Runs ru
  echo "$n $fail" > "$tmp/b5/n"
) || fail=1
if [ -f "$tmp/b5/n" ]; then read -r n f5 < "$tmp/b5/n"; [ "$f5" = 0 ] || fail=1; else bad "#770: the section did not reach its end"; fi
# #758: the #need lines name the scripts their steps call, and the five new shims
nl() { grep "^#need $1 " "$core/.github/workflows/check-core.yml" | head -n 1 | sed 's/ *# .*//'; }
for x in mergequeue:check-bounds mergequeue:check-contract mergequeue:runs mergequeue:session-tokens workers:runs workers:session-tokens; do
  n=$((n + 1)); nl "${x%%:*}" | grep -qF -- "^scripts/${x#*:}"'\.' || bad "#need ${x%%:*} lacks ^scripts/${x#*:}\\."; done
for x in run-stats runs session-tokens ci-times cc-formats retro session-insights report-issue selftest reset-coordinator watch-sessions merge-queue start-worker cleanup-worker resume-session agents-list; do n=$((n + 1)); nl shims | grep -qE "[(|]$x[|)]|\^scripts/$x\\\\\." || bad "#need shims names no $x"; done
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
export CLAUDE_CONFIG_DIR="$core/tests/session-insights/claude"
nobash retro -NewId; nobash session-insights b1; nobash report-issue signature -Source CORE.md -ErrorText x; unset CLAUDE_CONFIG_DIR
# #767 (a --root that is no folder: whatever runs, nothing is reset)
nobash selftest hooks -Settings "$gs"; nobash watch-sessions -List "$T/none.txt" -Once; nobash reset-coordinator --root "$T/nowhere" --confirm nope --core-from "$T/nowhere"
# #770 (a repository and a worktree that do not exist: whatever runs, nothing is started or removed)
nobash merge-queue status; nobash cleanup-worker -Worktree "$T/nowhere" -DryRun
nobash start-worker -Repo "$T/nowhere" -Name "#1 worker: x" -Branch 1-x -Model opus -BriefFile "$T/nowhere" -Safety "$T/nowhere" -ReportTo x -DryRun
nobash resume-session f018818b continue -Root "$T/nowhere"   # #787
nobash agents-list -From "$T/none.json"   # #706
# --- thin: at most 60 lines each, naming the .sh beside it in the header
for name in check-core check-contract check-bounds run-stats runs session-tokens ci-times cc-formats retro session-insights report-issue selftest reset-coordinator watch-sessions merge-queue start-worker cleanup-worker resume-session agents-list; do
  n=$((n + 1)); f="$core/scripts/$name.ps1"; l="$(wc -l < "$f" | tr -d ' ')"
  [ "$l" -le 60 ] || bad "$name.ps1 has $l lines, at most 60 (a thin shim)"
  head -n 8 "$f" | grep -q "$name\.sh" || bad "$name.ps1's header does not name $name.sh"
done
echo "check-shims ($ps): $n checks, $( [ $fail = 0 ] && echo all pass || echo FAILURES )"
exit $fail
