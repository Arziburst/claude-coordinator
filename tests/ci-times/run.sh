#!/usr/bin/env bash
# #373: the CI shards keep every step, scripts/ci-times, a failing guard case keeps its stderr. Exit 1 if any check fails.
#   tests/ci-times/run.sh sh                  # all three parts: the workflow, ci-times.sh, the guard set's fixture hook
#   (ci-times.ps1 is a shim over the .sh, #705: tests/check-shims/run.sh)
#   tests/ci-times/run.sh parts sh            # #405, by hand, never a CI step (the worker and the verifier on the PR, a CI audit): workers and report-issue, the whole set and every part really run: the counts and the negative controls
# steps-main.txt: `<os> <shell> <step name>`, every step of check-core.yml on main at a4e608f but the checkout and the #need step. fixture-run-main.json:
# cut from main's run 41584645981; fixture-run-shards.json: made up, a sharded run's shape. The access points, implemented as written:
# 1. .github/workflows/check-core.yml. One list of steps: `steps: &steps` in the job shard-ubuntu, the line `steps: *steps` in shard-macos and shard-windows
#    (a YAML anchor: the steps' lines stay where they are). Each of the three: `runs-on: <os>-latest` (#919, macos: the whole line check_wf holds, word for word - `macos-15-intel` from attempt 6 of a pull request's or a push run, else `macos-latest`), `fail-fast: false`, `shell: bash` under its defaults, and
#    exactly the matrix line shard: [<os>-1, <os>-2, ... <os>-N] (#405: at most 20 jobs of shards in all, at most 5 macos, at least 4 windows). The checkout, then the
#    step with `id: need`, have no `if:` (they run in each shard). Every other step has `- name:` and a one-line `if:`, its shards and its #need keys only (no runner.os):
#      if: matrix.shard == 'windows-2'     or     if: matrix.shard == 'ubuntu-1' || matrix.shard == 'macos-1'
#      if: (matrix.shard == 'ubuntu-1' || matrix.shard == 'macos-1') && (steps.need.outputs.guard == 'true' || steps.need.outputs.selftest == 'true')
#    (parentheses only around two or more; one key: no parentheses.) A step's shell is its `shell:`, else bash. New steps only under a name starting `ci-times`, at
#    least one on each OS (this set in CI). Each shard has a step. Jobs check-ubuntu, check-macos, check-windows: `name: check (<os>-latest)`, `needs: shard-<os>`,
#    `if: always()`, holding `needs.shard-<os>.result` and the word success (anything else fails it), `scripts/ci-times` and `::warning::`. No job named check, no
#    `continue-on-error` on a job, no `permissions:`. The `on:` block as on main. The `#need selftest` line holds ^scripts/check-contract\. ^scripts/check-core\.
#    ^scripts/check-scripts\. ^scripts/statusline\.  One concurrency, at the top level above `jobs:`, these three lines:
#      concurrency:
#        group: check-core-${{ github.event.pull_request.number || github.run_id }}
#        cancel-in-progress: ${{ github.event_name == 'pull_request' }}
# 2. scripts/ci-times.sh and .ps1: `[--baseline <file>] <run id|file>`, in either order. All digits: the JSON of `gh run view <id> --json jobs`; else the file, any line
#    ends and spacing. Output, one space between fields, in this order: `wall <seconds>` (the latest finished job's completedAt - the earliest startedAt, of all jobs);
#    `total <os> <seconds>` (the sum of its steps; no counted job: no line); `shard <name> <seconds>` (#555: a `shard-<os> (<name>)` job's completedAt - startedAt, by OS then appearance; not finished: no line); `step <os> <seconds> <name>` (by first appearance, a name in several shards summed);
#    with --baseline `over <os> <seconds> <limit> <name>` in the order of the step lines. <os> ubuntu, macos, windows, in that order. A job counts when named
#    `shard-<os> (...)`, or `check (<os>-latest)` if the file has no shard-<os> job (an old run); others count for wall only. A step counts when completed and not
#    skipped. A time of 0001-01-01 (not started, not finished) is never read. Whole seconds, across midnight and a month's end. Baseline: lines `<os><TAB><seconds><TAB><name>`,
#    `#` lines ignored; limit = max(floor(b * 13 / 10), b + 60); over when seconds > limit (no float). Exit 0, also with over lines. Exit 2: no argument, an unknown flag,
#    --baseline or --jobs with no value, --jobs twice, no run, two runs (#580: --jobs <regex>, a group per matching job, its name with spaces made _). Exit 1, the one line `ci-times: cannot read <run id or file>`: a run or baseline file missing, gh failing. tests/ci-times.tsv: a baseline, a line per row of steps-main.txt.
# 3. tests/safety-guard/run.sh: SG_CASES=<file> reads that file instead of cases.txt and after the cases prints the summary line and exits (no later section runs). A failing
#    case prints the first 20 lines of the hook's stderr, in their order, in the normal and the timed: mode; a passing case none. Same verdicts, one call a case.
# 4. #405, a split set: SG_PART=<k>/<n> (1 <= k <= n) on tests/safety-guard/run.sh; WK_PART on tests/workers/run.sh and RI_PART on tests/report-issue/run.sh the same, if the numbers pay.
#    In the workflow a part is a step named `<its name in steps-main.txt> - part <k>/<n>`, in one shard, every part 1..n there, each `bash <that run.sh>` of its body written `<VAR>=<k>/<n> bash <that run.sh>`,
#    the body otherwise the same in all parts. Split into 2 or more, always: windows' guard step (#564: the one guard, in Git Bash), with a whole line (after `run: ` or alone) `SG_PART=<k>/<n> bash tests/safety-guard/run.sh`
#    + ` bash scripts/hooks/safety-guard.sh`. tests/ci-times.tsv may hold the parts' names for a split row.
#    SG_PART: only that part's cases run, the timed: ones too; a case's part follows from the file alone (not SG_JOBS, no clock); every part holds a case, none over 2 * cases / n + 1. What follows the cases
#    (sessions, the self-test, no-push.sh) runs in exactly one part, never under SG_CASES. A part passes when its own cases pass. Its summary: `safety-guard cases: <count> (<the file's name or path> part <k>/<n>:
#    <its cases run> of <the file's cases>, <jobs> in parallel), all pass|FAILURES`. SG_PART malformed (not <digits>/<digits>, k 0, k > n, n 0): exit 2, no hook started, no summary. Empty or unset: the whole set.
#    SG_LIST=1, before the runner's set-up and not a bash read loop (it is called some 30 times; a loop with a fork a line took 54 s a list, measured): no hook started, one line per case of that part (no SG_PART: of the file), its line number in the file (SG_CASES honoured), exit 0. WK_LIST=1, RI_LIST=1 (`bash <that run.sh> sh`): nothing run, a case's id per line.
# 5. #405, the split of tests/workers/run.sh and tests/report-issue/run.sh. A section is what follows a line starting `# --- ` at column 0 of that run.sh, up to the next such line (more of them is the way to cut a big one; the code above the first one is set-up every part runs); it is that set's case and its id is that line, whole (CR dropped). WK_PART, RI_PART: 1 <= k <= n, malformed
#    (as SG_PART): exit 2, no git started, no summary; empty or unset: the whole set, its summary as today. <VAR>_LIST=1 (<VAR>_PART honoured): that part's id lines only, no git started, exit 0. A new `# --- ` line lands in one part with nothing else edited. Every section's checks run in exactly one part, each check counted once: what a part needs from another section (a bare remote, an option array, a safety file, a brief, a
#    start counter, a function) it gets without counting or printing a check twice. Summary of a part, `worker scripts (<kind> part <k>/<n>): <count> checks ...` / `report-issue (<kind> part <k>/<n>): <count> checks, ...`, exit 1 on a failed check. The ordinary `sh` run reads the lists and runs one small real part, n = 10, the part holding the last section, for its summary. `parts`: those counts sum to the whole set's on this OS and shell; a product script broken in a copy of the tree (`ctl` below, its sed read from
#    the scripts as they are) makes the part holding the check fail, alone. Workflow: exactly 2 macos shards (the owner, 2026-11-03); split into 2 or more: workers' Windows step (Git Bash, #770), each part's line `WK_PART=<k>/<n> bash tests/workers/run.sh sh`; report-issue's Windows step (Git Bash, #764), each part
#    one command and no other, `RI_PART=<k>/<n> bash tests/report-issue/run.sh sh`. The #need citimes line holds ^tests/workers/ ^tests/report-issue/ (the lists read them).
# #774: the #need shims line holds ^settings\.example ^scripts/hooks/ ^tests/selftest/hooks/ (check-shims reads them), and still ^tests/check-shims/ and its script list.
# #777: in tests/workers/run.sh and tests/report-issue/run.sh a helper defined after the first `# --- ` line is called only in its own section (a WK_PART or RI_PART run skips the others).
# #813: under Git Bash on Windows the split section's OS-independent checks print one `SKIP (split)` line and run on ubuntu and macos only; the checks on the real cases.txt (SG.all, the SG pass of the n loop) still run; they are not CRLF coverage: both readers of cases.txt strip CR (the awk here, tests/safety-guard/run.sh:18), only $1 is tested, and it has no blank lines.
set -u
[ $# -gt 0 ] || { sed -n '2,5s/^# \{0,1\}//p' "$0"; exit 2; }; kind="$1"; shift; PS=("$@")
case "$kind" in sh) ;; parts) [ "${PS[*]:-}" = sh ] || { echo "parts needs: sh" >&2; exit 2; } ;; *) echo "unknown kind: $kind" >&2; exit 2 ;; esac
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fail=0; bad() { echo "FAIL ($1) $2"; fail=1; }; m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
check_wf() {   # check_wf <workflow>: one line per thing wrong, none when right
  LC_ALL=C awk '
    function S() { return "matrix\\.shard == \047[a-z]+-[0-9]+\047" }; function N() { return "steps\\.need\\.outputs\\.[a-z]+ == \047true\047" }; function has(x, s, msg) { if (index(x, s) == 0) print msg }
    function count(s, t,   a) { return split(s, a, t) - 1 }
    function part(r, pk,   a, x, y, t) { split(pk, a, "/"); if (a[1] + 0 < 1 || a[1] + 0 > a[2] + 0) print "a part out of range: " r " " pk; if ((r in pn) && pn[r] != a[2]) print "parts of different counts: " r; pn[r] = a[2]; pc[r, a[1] + 0]++
      x = count(body, "bash tests/safety-guard/run\\.sh") + count(body, "bash tests/workers/run\\.sh") + count(body, "bash tests/report-issue/run\\.sh"); y = count(body, "SG_PART=" pk " bash tests/safety-guard/run\\.sh") + count(body, "WK_PART=" pk " bash tests/workers/run\\.sh") + count(body, "RI_PART=" pk " bash tests/report-issue/run\\.sh")
      if (y == 0 || x != y) print "a part whose run: does not hold <VAR>=" pk " on its run.sh: " r; t = body; gsub("[A-Z][A-Z]_PART=" pk " ", "", t); if ((r in pt) && pt[r] != t) print "parts whose run: is not the same text: " r; pt[r] = t }
    function endstep(   t, o, k, r, pk, b0) {
      if (!instep) return; instep = 0; nstep++
      if (uses != "") { if (uses ~ /^actions\/checkout@/ && nstep == 1) co = 1; else print "a step that is not named: " uses; if (cond != "") print "the checkout has an if:"; return }
      if (id == "need") { nd = (nstep == 2); if (cond != "") print "the #need step has an if:, it must run in each shard"; return }
      if (cond == "") { print "in no shard (no if:): " name; return }
      if (cond !~ ("^(" S() "|\\(" S() "( \\|\\| " S() ")+\\))( && (" N() "|\\(" N() "( \\|\\| " N() ")+\\)))?$") && cond !~ ("^" S() "( \\|\\| " S() ")+$")) { print "an if: not in a form of the header: " name ": " cond; return }
      pk = ""; b0 = name; if (match(name, / - part [0-9]+\/[0-9]+$/)) { pk = substr(name, RSTART + 8); b0 = substr(name, 1, RSTART - 1) }
      for (t = cond; match(t, /\047[a-z]+-[0-9]+\047/); t = substr(t, RSTART + RLENGTH)) {
        k = substr(t, RSTART + 1, RLENGTH - 2)
        used[k]++; o = k; sub(/-.*/, "", o); r = o " " shell " " b0; if (pk == "" || !(r in pn)) seen[r]++; if (pk != "") part(r, pk)
        if (name ~ /^ci-times/) ci[o] = 1; else if (!(r in want)) print "not a step of main (name, OS or shell): " r
      }
    }
    BEGIN { RW = "windows bash report-issue against a stub gh (Git Bash)" }
    { sub(/\r$/, "") }; FNR == NR { want[$0] = 1; next }
    /^jobs:/ { injobs = 1; top = top "\n"; next }; !injobs { top = top "\n" $0; next }
    /^  [A-Za-z0-9_-]+:[ ]*$/ { endstep(); job = $1; sub(/:$/, "", job); j[job] = 1; next }
    { b[job] = b[job] "\n" $0 }
    /^        shard: / && job ~ /^shard-/ { l = $0; gsub(/[][,]/, " ", l); c = split(l, f, " "); for (i = 2; i <= c; i++) { valid[f[i]] = 1; o = f[i]; sub(/-.*/, "", o); cnt[o]++; jobs++ } }
    job != "shard-ubuntu" { next }
    /^      - / { endstep(); instep = 1; name = ""; cond = ""; id = ""; uses = ""; shell = "bash"; body = ""
      if ($0 ~ /^      - name: /) { name = $0; sub(/^      - name: /, "", name) } else if ($0 ~ /^      - uses: /) uses = $3; else print "a step that is not named: " $0
      next }
    instep && !/^        if: / { body = body "\n" $0 }
    instep && /^        if: / { cond = $0; sub(/^        if: /, "", cond) }; instep && /^        shell: / { shell = $2 }; instep && /^        id: / { id = $2 }
    END { endstep()
      for (k in used) if (!(k in valid)) print "a shard no matrix holds: " k
      for (r in want) if (seen[r] == 0) print "in no shard: " r; for (r in seen) if (seen[r] > 1) print "in " seen[r] " shards: " r
      if (!co || !nd) print "the first two steps are not the checkout and the #need step (id: need)"; if ("check" in j) print "the job named check is still there"
      for (r in pn) for (k = 1; k <= pn[r]; k++) if (pc[r, k] != 1) print "part " k "/" pn[r] " in " pc[r, k] + 0 " shards: " r
      g["windows bash safety-guard blocks and allows the shared cases (Git Bash, without jq)"] = "bash tests/safety-guard/run.sh bash scripts/hooks/safety-guard.sh"
      g["windows bash start-worker and cleanup-worker against temporary repositories (Git Bash)"] = "bash tests/workers/run.sh sh"
      if (pn[RW] + 0 < 2) print "a long step is not split: " RW; else if (count(pt[RW], "bash tests/report-issue/run\\.sh") != 1 || count(pt[RW] "\n", "\n *(run: )?bash tests/report-issue/run\\.sh sh\n") != 1) print "report-issue on Windows: not exactly one command, sh"
      if (cnt["macos"] != 2) print "not 2 macos shards: " cnt["macos"] + 0
      c = split("tests/workers/ tests/report-issue/", f, " "); for (k = 1; k <= c; k++) if (top !~ ("\n#need citimes [^\n]*\\^" f[k])) print "#405: the #need citimes line lacks ^" f[k]
      sl = match(top, /\n#need shims [^\n]*/) ? substr(top, RSTART + 1, RLENGTH - 1) : ""; sub(/ +# .*/, "", sl); sl = sl " "
      c = split("^settings\\.example ^scripts/hooks/ ^tests/selftest/hooks/", f, " "); for (k = 1; k <= c; k++) has(sl, " " f[k] " ", "#774: the #need shims line lacks " f[k])
      # guard, green on main: what selects the shim step today stays
      has(sl, " ^tests/check-shims/ ", "#774 guard: the #need shims line lacks ^tests/check-shims/"); s = match(sl, / \^scripts\/\(check-\(core\|contract\|bounds\)\|[^ ]*\)\\\. /) ? substr(sl, RSTART, RLENGTH) : ""; sub(/\)\\\. $/, "|", s)
      c = split("run-stats runs session-tokens ci-times cc-formats retro session-insights report-issue selftest reset-coordinator watch-sessions merge-queue start-worker cleanup-worker", f, " "); for (k = 1; k <= c; k++) has(s, "|" f[k] "|", "#774 guard: the #need shims script list lacks " f[k])
      for (r in g) { t = g[r] "\n";if (pn[r] + 0 < 2) print "a long step is not split: " r; else if (index(pt[r] "\n", "\n          " t) == 0 && index(pt[r] "\n", "\n        run: " t) == 0) print "not the command of main: " r }
      if (jobs > 20) print "more than 20 jobs of shards: " jobs; if (cnt["macos"] > 5) print "more than 5 macos shards: " cnt["macos"]; if (cnt["windows"] < 4) print "fewer than 4 windows shards: " cnt["windows"] + 0
      c = split("ubuntu macos windows", f, " "); for (i = 1; i <= c; i++) { o = f[i]; list[o] = ""; for (k = 1; k <= cnt[o]; k++) list[o] = list[o] (k > 1 ? ", " : "") o "-" k }
      for (o in list) { x = b["shard-" o] "\n"; a = b["check-" o] "\n"; p = "shard-" o ": no "; q = "check-" o ": no "
        has(x, "\n        shard: [" list[o] "]\n", p "matrix line shard: [" list[o] "]"); ron = o == "macos" ? "${{ github.run_attempt > 5 && (github.event_name == \047pull_request\047 || github.event_name == \047push\047) && \047macos-15-intel\047 || \047macos-latest\047 }}" : o "-latest"; has(x, "\n    runs-on: " ron "\n", p "runs-on: " ron)
        has(x, "\n      fail-fast: false\n", p "fail-fast: false"); has(x, "\n        shell: bash", p "shell: bash in its defaults"); has(x, "\n    steps: " (o == "ubuntu" ? "&" : "*") "steps\n", p "steps: " (o == "ubuntu" ? "&" : "*") "steps")
        c = split(list[o], f, ", "); for (k = 1; k <= c; k++) if (used[f[k]] == 0) print "a shard with no step: " f[k]
        if (!ci[o]) print "no step named ci-times* on " o
        has(a, "\n    name: check (" o "-latest)\n", q "name: check (" o "-latest)"); has(a, "\n    if: always()\n", q "if: always()"); has(a, "needs.shard-" o ".result", q "needs.shard-" o ".result")
        has(a, "success", q "success"); has(a, "scripts/ci-times", q "scripts/ci-times"); has(a, "::warning::", q "::warning::")
        if (a !~ ("\n    needs: \\[?shard-" o "\\]?\n")) print q "needs: shard-" o
      }
      for (x in b) if (b[x] ~ /\n    continue-on-error:/) print x ": continue-on-error"; if (top ~ /\n *permissions:/) print "permissions: changed"
      has(top, "\non:\n  pull_request:\n  push:\n    branches: [main]\n  schedule:\n    - cron: \04727 2 * * *\047\n  workflow_dispatch:\n", "the on: block is not the one of main")
      has(top, "\nconcurrency:\n  group: check-core-${{ github.event.pull_request.number || github.run_id }}\n  cancel-in-progress: ${{ github.event_name == \047pull_request\047 }}\n", "no concurrency that cancels only a pull request s own runs")
      c = split("check-contract check-core check-scripts statusline", f, " "); for (k = 1; k <= c; k++) if (top !~ ("\n#need selftest [^\n]*\\^scripts/" f[k] "\\\\\\.")) print "#312: the #need selftest line lacks ^scripts/" f[k] "\\."
    }' "$here/steps-main.txt" "$1"
  LC_ALL=C grep -c '^ *concurrency:\|cancel-in-progress: true' "$1" | awk '$1 > 1 { print "more than one concurrency, or a cancel-in-progress: true" }'
}
if [ "$kind" = sh ]; then wf="$core/.github/workflows/check-core.yml"; check_wf "$wf" > "$tmp/wf.out"
  if [ -s "$tmp/wf.out" ]; then head -n 12 "$tmp/wf.out" | sed 's/^/FAIL (workflow) /'; fail=1; echo "FAIL (workflow) $(wc -l < "$tmp/wf.out") lines in all"
  else   # the check itself: each of these changes to a right workflow must be seen
    for mu in "^        if: matrix.shard == .*~        # none" "^        if: matrix.shard == .windows-1. *\$~        if: matrix.shard == 'windows-1' || matrix.shard == 'windows-2'" "^        shell: powershell~        # none" \
      "^        if: matrix.shard == .windows-1. *\$~        if: runner.os == 'Windows' || matrix.shard == 'windows-1'" "^      - name: Which bash~      - name: Which shell" "^    if: always~    # none" \
      "^  cancel-in-progress: .*~  cancel-in-progress: true" "^    name: check [(]windows-latest[)]~    name: check windows" "windows-3, windows-4~windows-3"; do
      tr -d '\r' < "$wf" | awk -v re="${mu%%~*}" -v to="${mu#*~}" '!d && sub(re, to) { d = 1 } { print }' > "$tmp/mut.yml"
      check_wf "$tmp/mut.yml" | grep -q . || bad mutant "not seen: $mu"
    done
    wm() { tr -d '\r' < "$wf" | awk "$2" > "$tmp/mut.yml"; check_wf "$tmp/mut.yml" | grep -qF "$1" || bad split "a workflow not refused for: $1"; }   # wm <what check_wf must print> <awk>: its own reason (#405)
    wm " in 0 shards: " '/^      - name: .* - part 2\// && !d { d = 1; s = 1; next } s && /^      - / { s = 0 } !s'
    wm " in 2 shards: " '/^      - name: .*Git Bash, without jq\) - part 2\// { p = 1 } p && /^        if: / { sub(/matrix\.shard == \047[^\047]*\047/, "(& || matrix.shard == \047windows-1\047)"); p = 0 } 1'
    wm "is not the same text" '/^      - name: .*Git Bash, without jq\) - part 2\// { p = 1 } p && /run\.sh bash/ { sub(/run\.sh bash/, "run.sh sh"); p = 0 } 1'
    wm "does not hold <VAR>" '!d && /^ +(run: )?SG_PART=2\// { sub(/SG_PART=2\//, "SG_PART=1/"); d = 1 } 1'
    wm "not the command of main" '/safety-guard\/run\.sh bash scripts/ { sub(/SG_PART=/, "SG_CASES=x SG_PART=") } 1'
    wm "not the command of main" '/WK_PART=[0-9\/]* bash tests\/workers\/run\.sh sh/ { sub(/run\.sh sh/, "run.sh ps powershell") } 1'
    wm "report-issue on Windows" '/RI_PART=[0-9\/]* bash tests\/report-issue\/run\.sh sh/ { sub(/run\.sh sh/, "run.sh ps powershell") } 1'
    wm "not 2 macos" '/^        shard: \[macos-1/ { $0 = "        shard: [macos-1, macos-2, macos-3]" } 1'
    wm "more than 20 jobs" '/^        shard: \[windows-1/ { sub(/\]/, ", w-a, w-b, w-c, w-d, w-e, w-f, w-g, w-h, w-i, w-j, w-k, w-l, w-m, w-n, w-o, w-p, w-q, w-r, w-s, w-t]") } 1'
    wm "more than 5 macos" '/^        shard: \[macos-1/ { $0 = "        shard: [macos-1, macos-2, macos-3, macos-4, macos-5, macos-6]" } 1'
    wm "no runs-on" '/^  shard-macos:/ { m = 1 } m && /^    runs-on: / { $0 = "    runs-on: ${{ github.run_attempt > 0 && (github.event_name == \047pull_request\047 || github.event_name == \047push\047) && \047macos-15-intel\047 || \047macos-latest\047 }}"; m = 0 } 1'   # #919: the number 0 (Intel at once)
    wm "no runs-on" '/^  shard-macos:/ { m = 1 } m && /^    runs-on: / { $0 = "    runs-on: ${{ github.run_attempt > 7 && (github.event_name == \047pull_request\047 || github.event_name == \047push\047) && \047macos-15-intel\047 || \047macos-latest\047 }}"; m = 0 } 1'   # #919: the number 7 (Intel at the last attempt only)
    wm "no runs-on" '/^  shard-macos:/ { m = 1 } m && /^    runs-on: / { $0 = "    runs-on: ${{ github.run_attempt > 5 && \047macos-15-intel\047 || \047macos-latest\047 }}"; m = 0 } 1'   # #919: no event condition (the nightly on Intel)
    wm "no runs-on" '/^  shard-macos:/ { m = 1 } m && /^    runs-on: / { $0 = "    runs-on: macos-latest"; m = 0 } 1'   # #919: no fallback
  fi
  # #487: each aggregator's own two lines of the workflow over fixture-run-no-runner.json: 0 steps and long, steps over the limit, steps under, no timing, another OS's job
  if ! command -v jq >/dev/null 2>&1; then if [ -n "${CI:-}" ]; then bad aggregator "no jq in CI"; else echo "SKIP (aggregator) no jq"; fi
  else for o in ubuntu macos windows; do
    tr -d '\r' < "$wf" | awk -v j="  check-$o:" '$0 == j { p = 1; next } /^  [a-z]/ { p = 0 } p && /gh run view .* --jq / { print; getline; print }' > "$tmp/agg-$o.sh"
    sed "s/OS/$o/g" "$here/fixture-run-no-runner.json" > "$tmp/agg.json"
    got="$(gh() { jq -r "${@: -1}" "$tmp/agg.json" | tr -d '\r'; }; GITHUB_RUN_ID=1; SHARD_LIMIT=900; . "$tmp/agg-$o.sh" 2>&1)"
    want="shard-$o ($o-1) no runner"$'\n'"::warning::shard-$o ($o-2) took 902 s, over the shard limit of 900"$'\n'"shard-$o ($o-3) took 100 s"
    [ "$got" = "$want" ] || bad aggregator "$o: got: $got"
  done; fi
fi
pl() { env "$1_PART=$3" "$1_LIST=1" bash "$2" sh </dev/null 2>/dev/null | tr -d '\r'; }   # pl <VAR> <run.sh> <part>: its section lines
if [ "$kind" = parts ]; then   # #405: nothing lost, not vacuous: the whole set and each part, really run, on this OS and shell; under sh a part alone fails when what it checks is broken
  wf="$core/.github/workflows/check-core.yml"; c="$tmp/c"; mkdir -p "$c/tests"; ( cd "$core" && cp -R ./*.md procedures roles scripts skills settings.example*.json "$c/" && cp -R tests/workers tests/report-issue tests/check-contract "$c/tests/" ) || exit 1
  cr() {   # cr <VAR> <run.sh> <a fixed string on the check's line> <its FAIL text> <what is broken>: the part holding that line's section, alone, exits 1 with the text
    local mk k=1; mk="$(tr -d '\r' < "$2" | awk -v a="$3" '/^# --- / { m = $0 } index($0, a) { print m; exit }')"; [ -n "$mk" ] || { bad control "no section holds: $3"; return; }
    while [ "$k" -le "$n" ] && ! pl "$1" "$2" "$k/$n" | grep -qxF -- "$mk"; do k=$((k + 1)); done; [ "$k" -le "$n" ] || { bad control "in no part: $mk"; return; }
    out="$(env "$1_PART=$k/$n" bash "$2" sh </dev/null 2>&1)"; rc=$?; { [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -qF -- "$4"; } || bad control "part $k/$n alone, $5: exit $rc and no line: $4 (it passed with what it checks broken: a precondition skipped?)"; }
  ctl() {   # ctl <VAR> <script> <sed -E on it> <a fixed string on the check's line> <its FAIL text>: only that script broken, in the copy
    local f="$c/$2"; cp "$f" "$f.ok"; sed -E "$3" "$f.ok" > "$f"; if cmp -s "$f" "$f.ok"; then bad control "the change no longer applies to $2: $3"; else cr "$1" "$c/$dir/run.sh" "$4" "$5" "$2 broken: $3"; fi; mv "$f.ok" "$f"; }
  for e in "WK:tests/workers:worker scripts" "RI:tests/report-issue:report-issue"; do v="${e%%:*}"; x="${e#*:}"; dir="${x%%:*}"; lab="${x#*:}"; rs="$core/$dir/run.sh"; k0="${PS[0]}"; t0=$SECONDS
    grep -q "${v}_LIST" "$rs" || { bad split "no ${v}_LIST=1, ${v}_PART on $dir/run.sh (the header, 5)"; continue; }
    n="$(tr -d '\r' < "$wf" | sed -n "s/.*${v}_PART=[0-9]*\/\([0-9]*\) .*/\1/p" | sort -n | tail -n 1)"; n="${n:-3}"
    out="$(bash "$rs" "${PS[@]}" </dev/null 2>&1)"; rc=$?; w="$(printf '%s\n' "$out" | tr -d '\r' | sed -n "s/^$lab ($k0): \([0-9]*\) checks.*/\1/p")"; { [ "$rc" = 0 ] && [ -n "$w" ]; } || { printf '%s\n' "$out" | tail -n 5; bad split "$v whole set: exit $rc, count [$w]"; }
    sum=0; l=""; k=1; while [ "$k" -le "$n" ]; do out="$(env "${v}_PART=$k/$n" bash "$rs" "${PS[@]}" </dev/null 2>&1)"; rc=$?; x="$(printf '%s\n' "$out" | tr -d '\r' | sed -n "s/^$lab ($k0 part $k\/$n): \([0-9]*\) checks.*/\1/p")"
      { [ "$rc" = 0 ] && [ -n "$x" ]; } || { printf '%s\n' "$out" | tail -n 5; bad split "$v part $k/$n: exit $rc, no summary naming its part with a count"; }; sum=$((sum + ${x:-0})); l="$l ${x:-?}"; k=$((k + 1)); done
    [ "$sum" = "$w" ] || bad split "$v (${PS[*]}): the parts' checks sum to $sum ($l), the whole set holds $w"; echo "parts $v (${PS[*]}): whole $w, parts$l, $((SECONDS - t0)) s"
    t0=$SECONDS; f="$c/$dir/run.sh"; cp "$f" "$f.ok"; tr -d '\r' < "$f.ok" | awk -v m="$v" 'FNR == NR { if (/^# --- /) e = FNR; next } FNR == e { print "# --- ci-times a new section ---"; print (m == "WK" ? "echo \"FAIL: ci-times new section\"; fail=1" : "out=x; fresh ci-new; bad \"ci-times new section\"") } { print }' "$f.ok" - > "$f"; cr "$v" "$f" "# --- ci-times a new section ---" "ci-times new section" "a new failing section"; mv "$f.ok" "$f"
    if [ "$v" = WK ]; then   # exit-only and absence checks: the kinds that pass by themselves when a part lost its bare remote, array, safety file or brief
      ctl WK scripts/start-worker.sh 's/\[ -n "\$owok" \] \|\| \{ echo "refused: \$rline/true || { echo "refused: $rline/' 'check 1 "gate: three times the estimate is refused"' 'FAIL (gate: three times the estimate is refused): expected exit 1, got 0'
      ctl WK scripts/start-worker.sh 's/^if \[ "\$tfyes" = 1 \] && \[ -z "\$tcommit" \] && \[ -z "\$ttests" \]; then/if false; then/' 'check 1 "start: tests_first yes by --contract, no tester flag"' 'FAIL (start: tests_first yes by --contract, no tester flag): expected exit 1, got 0'
      ctl WK scripts/cleanup-worker.sh 's/until git -C "\$root" worktree remove "\$wt"; do/until true; do/' 'FAIL: the worktree is still there' 'FAIL: the worktree is still there'
      ctl WK scripts/cleanup-worker.sh 's/^      exit 5/      :/' 'check 5 "cleanup: a session in $f"' 'FAIL (cleanup: a session in other): expected exit 5, got'
    else
      ctl RI scripts/report-issue.sh 's/\\342\\201\[\\240-\\244\\246-\\257\]\|//' 'fresh "CHECK: format characters' 'the character \342\201\240 is in a printed title'
      ctl RI scripts/report-issue.sh 's/\? "\\001" x "\\002" : "_"/? "\\001" x "\\002" : x/' "word 'build 1.2.3 failed for u123456'" 'unexpected: 123456'
    fi; echo "controls $v: $((SECONDS - t0)) s"; done
  [ "$fail" = 0 ] && echo "ci-times (parts ${PS[*]}): all pass" || echo "ci-times (parts ${PS[*]}): FAILURES"; exit "$fail"
fi
ct() { bash "$core/scripts/ci-times.sh" "$@"; }
same() {   # same <what> <expected exit> <expected output, or -> <arguments>
  local what="$1" rc="$2" want="$3" out got; shift 3; out="$(ct "$@" 2>&1)"; got=$?; out="$(printf '%s' "$out" | tr -d '\r')"
  [ "$got" = "$rc" ] || bad ci-times "$what: expected exit $rc, got $got: $(printf '%s' "$out" | head -n 3)"
  [ "$want" = - ] || [ "$out" = "$want" ] || { bad ci-times "$what: the output differs:"; printf '%s\n' "--- expected" "$want" "--- got" "$out"; }
}
script="$core/scripts/ci-times.sh"
if [ ! -f "$script" ]; then bad ci-times "no $script"
else
  e() { tr -d '\r' < "$here/fixture-expected-$1.txt"; }; real="$(e real)"; shards="$(e shards)"; over="$shards"$'\n'"$(e over)"; r="$(m "$here/fixture-run-main.json")"; s="$(m "$here/fixture-run-shards.json")"; b="$(m "$here/fixture-baseline.tsv")"
  same "a real run" 0 "$real" "$r"; same "shards summed, a shard line each (#555), the aggregator and what has not finished left out, a month's end" 0 "$shards" "$s"
  awk '{ gsub(/,"/, ",\r\n  \""); print }' "$here/fixture-run-main.json" > "$tmp/pretty.json"; same "other line ends and spacing" 0 "$real" "$(m "$tmp/pretty.json")"
  same "--baseline: a line per step over, none at the line, exit 0" 0 "$over" --baseline "$b" "$s"; same "the same, the run first" 0 "$over" "$s" --baseline "$b"
  mkdir "$tmp/bin"; printf '%s\n' '#!/usr/bin/env bash' '[ "$*" = "run view 123 --json jobs" ] || exit 1' 'cat "$CT_RUN"' > "$tmp/bin/gh"; chmod +x "$tmp/bin/gh"
  oldpath="$PATH"; export PATH="$tmp/bin:$PATH" CT_RUN="$here/fixture-run-main.json"; same "a run id, through gh" 0 "$real" 123; same "gh failing" 1 "ci-times: cannot read 999" 999; PATH="$oldpath"
  same "a missing file" 1 "ci-times: cannot read no-such-file.json" no-such-file.json; same "a missing baseline" 1 "ci-times: cannot read no-such-file.tsv" --baseline no-such-file.tsv "$s"
  jr="$(m "$here/fixture-run-jobs.json")"; jb="$(m "$here/fixture-baseline-jobs.tsv")"; jobs="$(e jobs)"   # #580: --jobs <regex>, a group per job name, spaces made _, by first appearance
  same "--jobs: the matching jobs only, lint left out, wall over all" 0 "$jobs" --jobs 'tests \(' "$jr"; same "--jobs and --baseline: an over line keyed by the group" 0 "$jobs"$'\n'"over tests_(unit) 260 160 Run tests" "$jr" --baseline "$jb" --jobs 'tests \('
  same "--jobs: ^, $, | and a group" 0 "$jobs" --jobs '^tests \((unit|ui)\)$' "$jr"; same "--jobs is case-sensitive" 0 "wall 540"$'\n'"ci-times: no job matches Tests \(" --jobs 'Tests \(' "$jr"
  same "--jobs matching nothing" 0 "wall 540"$'\n'"ci-times: no job matches ^lint.*x" --jobs '^lint.*x' "$jr"; same "no --jobs: those jobs count for wall only" 0 "wall 540" "$jr"
  same "--jobs with no value" 2 - "$jr" --jobs; same "--jobs twice" 2 - --jobs lint --jobs lint "$jr"
  same "no argument" 2 -; same "--baseline with no value" 2 - --baseline; same "--baseline and no run" 2 - --baseline "$b"; same "an unknown flag" 2 - --nope "$s"; same "two runs" 2 - "$s" "$r"
  tsv="$core/tests/ci-times.tsv"; if [ ! -f "$tsv" ]; then bad ci-times "no tests/ci-times.tsv"
  else same "the committed baseline reads" 0 - --baseline "$(m "$tsv")" "$r"
    miss="$(tr -d '\r' < "$tsv" | awk -F '\t' 'FNR == NR { if ($0 !~ /^#/ && $2 ~ /^[0-9]+$/) { x = $3; sub(/ - part [0-9]+\/[0-9]+$/, "", x); h[$1 " " x] = 1 }; next } { sub(/\r$/, ""); o = $0; sub(/ [^ ]+ /, " ", o); if (!(o in h)) print $0 }' - "$here/steps-main.txt" | head -n 5)"
    [ -z "$miss" ] || bad ci-times "tests/ci-times.tsv has no line for: $miss"; fi
fi
[ "$kind" = sh ] && if ! grep -q SG_CASES "$core/tests/safety-guard/run.sh"; then bad guard "tests/safety-guard/run.sh has no SG_CASES (and a failing case prints no stderr)"
else
  printf '%s\n' '#!/usr/bin/env bash' 'in="$(cat)"; echo call >> "$SG_FIX_LOG"; w="$(printf "%s" "$in" | sed "s/.*\"command\":\"echo \([a-z-]*\)\".*/\1/")"' 'i=1; while [ $i -le 25 ]; do echo "fixture-stderr $w line $i" >&2; i=$((i + 1)); done' '[ "$w" = block-me ] && exit 2; exit 134' > "$tmp/hook.sh"
  printf 'block\twork\techo normal\nallow\twork\techo normal-passes\nblock\twork\techo block-me\nblock\twork\techo assistant\t-\t-\t-\tx\nblock\ttimed:work\techo timed\nallow\ttimed:work\techo timed-passes\n' > "$tmp/cases.txt"; : > "$tmp/calls"
  out="$(SG_FIX_LOG="$tmp/calls" SG_CASES="$tmp/cases.txt" SG_JOBS=2 bash "$core/tests/safety-guard/run.sh" bash "$(m "$tmp/hook.sh")" 2>&1)"; rc=$?
  [ "$rc" = 1 ] || bad guard "expected exit 1, got $rc"; [ "$(wc -l < "$tmp/calls")" -eq 6 ] || bad guard "6 cases, one call each: $(wc -l < "$tmp/calls") calls (a retry?)"
  printf '%s\n' "$out" | grep -qx "safety-guard cases: [0-9]* (cases.txt: 6 of 6, 2 in parallel), FAILURES" || bad guard "the summary line: $(printf '%s\n' "$out" | tail -n 1)"
  for c in normal assistant timed; do
    printf '%s\n' "$out" | grep -qF "expected block, got allow (exit 134): echo $c" || bad guard "the verdict of $c changed"; got="$(printf '%s\n' "$out" | sed -n "s/.*fixture-stderr $c line \([0-9]*\)\$/\1/p" | tr '\n' ' ')"
    [ "$got" = "1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 " ] || bad guard "$c failed: expected its first 20 stderr lines in order, got: [$got]"
  done
  for c in normal-passes block-me timed-passes; do printf '%s\n' "$out" | grep -q "fixture-stderr $c line\|FAIL.*echo $c\$" && bad guard "$c passes, and printed something"; done
fi
if [ "$kind" = sh ]; then   # #405: the split guard set, through a fixture hook that logs its case's word and blocks block-*; `wrong` fails its verdict, in one part only
  d="$tmp/split"; mkdir -p "$d/t"; sg="$core/tests/safety-guard/run.sh"; h="$(m "$d/hook.sh")"; wf="$core/.github/workflows/check-core.yml"
  printf '%s\n' '#!/usr/bin/env bash' 'in="$(cat)"; printf "%s\n" "$in" | sed "s/.*\"command\":\"echo \([a-z-]*\)\".*/\1/" >> "$SG_FIX_LOG"; case "$in" in *block-*) exit 2 ;; esac; exit 0' > "$d/hook.sh"
  win=0; case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) win=1; echo "SKIP (split): Windows - the OS-independent split checks run on ubuntu and macos (#813)" ;; esac; lok=1   # #813: Windows keeps only the checks on the real cases.txt (SG.all, the SG pass of the n loop); not CRLF coverage, see the header
  if [ "$win" = 0 ]; then
  printf 'block\twork\techo block-a\nallow\twork\techo a\n# a comment\tx\n\nallow\twork\techo a\nallow\twork\techo b\t-\t-\t-\tx\nblock\ttimed:work\techo block-t\nallow\ttimed:work\techo t\nallow\twork\techo c\nblock\twork\techo block-d\nblock\twork\techo wrong\nallow\twork\techo e\n' > "$d/cases.txt"
  printf '%s\n' a a b block-a block-d block-t c e t wrong | sort > "$d/want"; sum=0; okp=0
  rp() { : > "$1"; out="$(SG_FIX_LOG="$1" SG_CASES="$2" SG_PART="$3" SG_JOBS="${4:-2}" bash "$sg" bash "$h" </dev/null 2>&1)"; rc=$?; }   # rp <log> <cases> <SG_PART> [SG_JOBS]: $out, $rc
  for k in 1 2 3; do rp "$d/l.$k" "$d/cases.txt" "$k/3"
    line="$(printf '%s\n' "$out" | grep -E "^safety-guard cases: [0-9]+ \(.*cases\.txt part $k/3: [0-9]+ of 10, 2 in parallel\), (all pass|FAILURES)$")" || bad split "the summary of part $k/3 names no part: $(printf '%s\n' "$out" | tail -n 1)"
    r="$(printf '%s' "$line" | sed -n 's/.* part [0-9]*\/3: \([0-9]*\) of .*/\1/p')"; sum=$((sum + ${r:-0}))
    if grep -qx wrong "$d/l.$k"; then { [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q "expected block, got allow.*echo wrong"; } || bad split "part $k/3 holds the wrong verdict: exit $rc and no FAIL line"
    elif [ "$rc" = 0 ] && printf '%s\n' "$out" | grep -q 'all pass$'; then okp=$((okp + 1)); else bad split "part $k/3 holds only passing cases: exit $rc: $(printf '%s\n' "$out" | tail -n 1)"; fi; done
  [ "$okp" = 2 ] || bad split "of 3 parts one holds the wrong verdict and 2 must pass: $okp passed"; [ "$sum" = 10 ] || bad split "the parts' summaries sum to $sum, the file holds 10 cases"; cat "$d"/l.[123] | sort > "$d/got"; x="$(comm -23 "$d/want" "$d/got" | tr '\n' ' ')"; [ -z "$x" ] || bad split "a case in no part: $x"; x="$(comm -13 "$d/want" "$d/got" | sort -u | tr '\n' ' ')"; [ -z "$x" ] || bad split "a case in two parts: $x"
  for p in 0/3 4/3 3 a/b 2/0 1/3/5; do rp "$d/bad" "$d/cases.txt" "$p"; { [ "$rc" = 2 ] && [ ! -s "$d/bad" ] && ! printf '%s\n' "$out" | grep -q '^safety-guard cases:'; } || bad split "SG_PART=$p: expected exit 2 and no hook, got exit $rc, $(wc -l < "$d/bad") calls"; done
  tr -d '\r' < "$sg" > "$d/t/run.sh"; printf 'allow\twork\techo a\nallow\twork\techo b\nallow\twork\techo c\n' > "$d/t/cases.txt"; printf '%s\n' '#!/usr/bin/env bash' 'echo run >> "$SG_FIX_NP"' > "$d/t/no-push.sh"; : > "$d/np"; c=0   # what follows the cases, in a copy of the runner with its own cases: in exactly one part
  for k in 1 2; do : > "$d/l.t"; SG_FIX_NP="$d/np" SG_FIX_LOG="$d/l.t" SG_PART="$k/2" SG_JOBS=2 bash "$d/t/run.sh" bash "$h" </dev/null >/dev/null 2>&1; [ "$(grep -c tool_name "$d/l.t")" -gt 0 ] && c=$((c + 1)); done
  [ "$(wc -l < "$d/np")" -eq 1 ] || bad split "no-push.sh ran in $(wc -l < "$d/np") parts of 2"; [ "$c" = 1 ] || bad split "the sections after the cases ran in $c parts of 2"
  fi
  mkdir -p "$d/glog"; printf '%s\n' '#!/usr/bin/env bash' 'echo git >> "$SG_FIX_LOG"; exit 1' > "$d/glog/git"; chmod +x "$d/glog/git"
  lp() { local a=(bash "$h"); [ "$1" = SG ] || a=(sh); env "$1_PART=$3" "$1_LIST=1" SG_FIX_LOG="$d/ln" PATH="$d/glog:$PATH" bash "$2" "${a[@]}" </dev/null 2>/dev/null | tr -d '\r'; }   # the real lists, data only: the guard set at n = 3, 20 and each n of the workflow; any other set the workflow splits, at its n
  stray() {   # stray <file> <name>: #777, a line per call of a helper from outside its section; the file is read twice (the definitions, then the calls)
    LC_ALL=C awk -v f="$2" '
      FNR == 1 { sec = 0 }
      { sub(/\r$/, "") } /^# --- / { sec = FNR } /^[ \t]*#/ { next }
      NR == FNR { s = $0; while (match(s, /(^|;)[ \t]*(function[ \t]+[A-Za-z_][A-Za-z0-9_]*|[A-Za-z_][A-Za-z0-9_]*[ \t]*\(\))/)) {
          n = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH); sub(/^;?[ \t]*(function[ \t]+)?/, "", n); sub(/[ \t]*\(\)$/, "", n); def[n, sec] = 1; if (!(n in at)) at[n] = sec }; next }
      { l = $0; if (match(l, /[ \t]#[ \t][^"\047]*$/)) l = substr(l, 1, RSTART - 1); s = l
        while (match(s, /[A-Za-z_][A-Za-z0-9_]*/)) {
          n = substr(s, RSTART, RLENGTH); p = substr(l, 1, length(l) - length(s) + RSTART - 1); s = substr(s, RSTART + RLENGTH)
          if (!(n in at) || ((n, 0) in def) || ((n, sec) in def) || s !~ /^($|[ \t;&|<>)}])/) continue
          while (sub(/[A-Za-z_][A-Za-z0-9_]*=[^ \t;()"\047]*[ \t]+$/, "", p)) { }
          if (p !~ /(^|[;&|]|(^|[^(])\(|(^|[^$])\{|(^|[ \t;])(--|then|do|else|if|elif|while|until|!)[ \t])[ \t]*$/) continue
          if (s ~ /^(\|[^ \t()|;&]+)*\)/ && p ~ /(^[ \t]*|;;[ \t]*|\||[ \t]in[ \t]+)$/) continue   # a case pattern
          print "FAIL (split) " f ": " n " defined in the section at line " at[n] ", called at line " FNR " - define it in the set-up (#777)" } }' "$1" "$1"
  }
  if [ "$win" = 0 ]; then
  printf '%s\n' 'up() { :; }' '# --- one' 'kept() { :; }; up; kept' '# --- two' 'echo "kept" kept; echo kept > f; [ x = kept ]; echo "${kept}"   # then; kept' 'case $x in kept) ;; a|kept) ;; esac' '# -- kept' > "$d/quiet.sh"
  x="$(stray "$d/quiet.sh" q)"; [ -z "$x" ] || bad split "#777: not a call, or used where it is defined, yet flagged: $x"
  printf '%s\r\n' '# --- one' 'x=1; put() { :; }' 'function kept { :; }' '# --- two' 'check 0 "a" -- put' 'y="$(A=1 kept)"' > "$d/loud.sh"
  x="$(stray "$d/loud.sh" l | sed 's/.*: \([a-z]*\) defined .* line \([0-9]*\), called at line \([0-9]*\) .*/\1 \2 \3/' | tr '\n' ,)"; [ "$x" = "put 1 5,kept 1 6," ] || bad split "#777: a call from another section: $x"
  : > "$d/ln"; x="$(SG_CASES="$d/cases.txt" lp SG "$sg" 1/3)"; if [ -s "$d/ln" ] || ! printf '%s\n' "$x" | grep -qE '^[0-9]+$' || printf '%s\n' "$x" | grep -qvE '^[0-9]+$'; then bad split "no SG_LIST=1: line numbers and no hook started, as in the header"; lok=0
  else for k in 1 2 3; do SG_CASES="$d/cases.txt" lp SG "$sg" "$k/3" > "$d/p"; awk -F '\t' 'FNR == NR { w[$1]; next } FNR in w { sub(/^echo /, "", $3); print $3 }' "$d/p" "$d/cases.txt" | sort > "$d/pw"; sort "$d/l.$k" | cmp -s - "$d/pw" || bad split "part $k/3: what SG_LIST lists is not what ran"; done
    { cat "$d/cases.txt"; printf 'allow\twork\techo new-end\n'; } > "$d/more.txt"; e="$(wc -l < "$d/more.txt" | tr -d ' ')"; c=0; for k in 1 2 3; do SG_CASES="$d/more.txt" lp SG "$sg" "$k/3" | grep -qx "$e" && c=$((c + 1)); done; [ "$c" = 1 ] || bad split "a case added at the end is in $c parts of 3"
    SG_JOBS=1 lp SG "$sg" 2/3 | sort > "$d/s1"; SG_JOBS=3 lp SG "$sg" 2/3 | sort > "$d/s2"; cmp -s "$d/s1" "$d/s2" || bad split "part 2/3 holds other cases on a second run (SG_JOBS 1, then 3)"; fi; fi
  if [ "$lok" = 1 ]; then sets="SG:tests/safety-guard WK:tests/workers RI:tests/report-issue"; [ "$win" = 1 ] && sets=SG:tests/safety-guard
    awk -F '\t' '{ sub(/\r$/, "") } $1 != "" && $1 !~ /^#/ { print FNR }' "$core/tests/safety-guard/cases.txt" | sort > "$d/SG.all"
    for e in $sets; do v="${e%%:*}"; rs="$core/${e#*:}/run.sh"; ns="$(tr -d '\r' < "$wf" | sed -n "s/.*${v}_PART=[0-9]*\/\([0-9]*\) .*/\1/p" | sort -un | tr '\n' ' ')"
      if [ "$v" = SG ]; then ns="3 20 $ns"; else grep -q "${v}_LIST" "$rs" || { bad split "no ${v}_LIST=1, ${v}_PART on ${e#*:}/run.sh (the header, 5)"; continue; }; ns="2 3 $ns"; tr -d '\r' < "$rs" | grep '^# --- ' | sort > "$d/$v.all"; : > "$d/ln"; lp "$v" "$rs" "" | sort | cmp -s - "$d/$v.all" || bad split "${v}_LIST=1 with no part: not the file's section lines"; [ ! -s "$d/ln" ] || bad split "${v}_LIST=1 started git"
        lp "$v" "$rs" 1/3 > "$d/s1"; lp "$v" "$rs" 1/3 | cmp -s - "$d/s1" || bad split "$v part 1/3 holds other sections on a second list"; for p in 0/3 4/3 3 a/b 2/0 1/3/5; do : > "$d/ln"; out="$(env "${v}_PART=$p" SG_FIX_LOG="$d/ln" PATH="$d/glog:$PATH" bash "$rs" sh </dev/null 2>&1)"; rc=$?; { [ "$rc" = 2 ] && [ ! -s "$d/ln" ] && ! printf '%s\n' "$out" | grep -q ' checks'; } || bad split "${v}_PART=$p: expected exit 2, no git, no summary, got exit $rc, $(wc -l < "$d/ln") git calls"; done
        mkdir -p "$d/$v"; awk 'FNR == NR { sub(/\r$/, ""); if (/^# --- /) e = FNR; next } FNR == e { print "# --- ci-times a new section ---" } { print }' "$rs" "$rs" > "$d/$v/run.sh"; c=0; for k in 1 2 3; do lp "$v" "$d/$v/run.sh" "$k/3" | grep -qxF "# --- ci-times a new section ---" && c=$((c + 1)); done; [ "$c" = 1 ] || bad split "$v: a new section is in $c parts of 3"
        lab="worker scripts"; [ "$v" = RI ] && lab=report-issue; mk="$(tr -d '\r' < "$rs" | grep '^# --- ' | tail -n 1)"; k=1; while [ "$k" -le 10 ] && ! lp "$v" "$rs" "$k/10" | grep -qxF -- "$mk"; do k=$((k + 1)); done; out="$(env "${v}_PART=$k/10" bash "$rs" sh </dev/null 2>&1)"; rc=$?; { [ "$rc" = 0 ] && printf '%s\n' "$out" | tr -d '\r' | grep -qE "^$lab \(sh part $k/10\): [1-9][0-9]* checks"; } || bad split "$v part $k/10: exit $rc, no summary naming its part with a count: $(printf '%s\n' "$out" | tail -n 1)"; fi; ns="$(printf '%s\n' $ns | sort -un | tr '\n' ' ')"; N="$(wc -l < "$d/$v.all")"
      if [ "$v" != SG ]; then x="$(stray "$rs" "${e#*:}/run.sh")"; [ -z "$x" ] || { printf '%s\n' "$x"; fail=1; }; fi
      if [ "$v" = WK ]; then   # #777, the #774 bug again: in_dir moved from the set-up into the last section, called from an earlier one
        awk 'FNR == NR { if (/^# --- /) e = FNR; if (/^in_dir\(\)/) h = $0; next } !/^in_dir\(\)/ { print } FNR == e { print h }' "$rs" "$rs" > "$d/$v/run.sh"
        cmp -s "$rs" "$d/$v/run.sh" && bad split "#777: the in_dir mutation did not apply"
        # the lines calling in_dir outside the last section, counted from the file (#882: a new last section left the #770 call outside it too)
        w="$(tr -d '\r' < "$rs" | awk '/^# --- / { c = 0 } !/^in_dir\(\)/ && !/^[ \t]*#/ && /(^|[^A-Za-z0-9_])in_dir([^A-Za-z0-9_]|$)/ { c++; t++ } END { print t - c }')"
        x="$(stray "$d/$v/run.sh" mutant)"; { [ "$w" -ge 1 ] && [ "$(printf '%s\n' "$x" | grep -c .)" = "$w" ] && ! printf '%s\n' "$x" | grep -qv ': in_dir defined in the section at line [0-9]*, called at line [0-9]* '; } || bad split "#777: in_dir moved: expected $w lines, one per call outside the last section, each naming it, got: $x"; fi
      for n in $ns; do : > "$d/u"; k=1; while [ "$k" -le "$n" ]; do lp "$v" "$rs" "$k/$n" > "$d/p"; c="$(grep -c . "$d/p")"; [ "$c" -gt 0 ] || bad split "$v part $k/$n holds no case"; [ "$c" -le $((2 * N / n + 1)) ] || bad split "$v part $k/$n holds $c of $N cases"; cat "$d/p" >> "$d/u"; k=$((k + 1)); done
        sort "$d/u" > "$d/us"; x="$(uniq -d "$d/us" | head -n 3 | tr '\n' ' ')"; [ -z "$x" ] || bad split "$v at n=$n: a case in two parts: $x"; x="$(comm -23 "$d/$v.all" "$d/us" | head -n 3 | tr '\n' ' ')"; [ -z "$x" ] || bad split "$v at n=$n: a case in no part: $x"; x="$(comm -13 "$d/$v.all" "$d/us" | sort -u | head -n 3 | tr '\n' ' ')"; [ -z "$x" ] || bad split "$v at n=$n: not a case: $x"; done; done; fi
fi
[ "$fail" = 0 ] && echo "ci-times ($kind): all pass" || echo "ci-times ($kind): FAILURES"; exit "$fail"
