#!/usr/bin/env bash
# Land approved PRs one at a time, in the order given (CORE §4a): parallel work, serial merging - each PR
# merges main once, when its turn comes, never after every other merge. The implementation on every OS; merge-queue.ps1 is a thin shim over it.
#   scripts/merge-queue.sh land <pr>[@<approved sha>]... [--method squash|merge|rebase] [--shared <glob>]...
#                               [--poll <seconds>] [--timeout <minutes>] [--over-bounds-ok <pr>:<the owner's words>] [--no-verdict-ok <pr>:<the owner's words>] [--runs <log>] [--state <folder>] [--no-wait-main] [--dry-run]
# --runs: the run log (as check-contract takes it, #525) the finished sessions are judged by and the AFTER MERGE run-stats line names; default <state>/RUNS.tsv.
# --state: the coordinator's state folder (#613), default coordinator (the cwd's own): the PR's contract is read from <state>/briefs/ and the run log's default is there,
#   so a second repository of one coordinator lands with no coordinator/ of its own (start-worker takes the same --state); not a folder, or one holding neither RUNS.tsv nor briefs/ (the project's root in place of its coordinator/, #635): a usage error.
#   scripts/merge-queue.sh status [--shared <glob>]... [--touches <path or glob>]...
# land, per PR in order: open and not a draft; its head the approved commit (when @<sha> is given); runs of
# its branch on an older head cancelled; behind its base -> `gh pr update-branch` (GitHub merges the base
# in), and when the base brought changes to files the PR changes too (outside --shared), it stops for a
# re-review of that merge; the checks of the current head waited for (all pass or skipped); a failure
# re-runs the failed runs once, a second failure stops; then `gh pr merge --<method>
# --match-head-commit <head>` and the remote branch deleted (never the local one: the worker's worktree
# stays for cleanup-worker; a branch other open PRs are based on is kept, #229; a fork's PR deletes nothing there, #392), and every open PR that
# changes a file the merged one changed is printed
# as AFFECTED, then the AFTER MERGE lines: the merge row of CORE §4's event table, one thing a line with the PR's values, so its duties have a
# trigger (#242). Main's run (#781): after the last land into the default branch (`git ls-remote --symref origin HEAD`), its merge commit
# (`gh pr view --json mergeCommit`, read again while empty) and EVERY push run on it (`gh run list --commit <sha> --event push`, any workflow) waited
# for, then one line before the summary: `MAIN #<pr>: <sha7> green (<n> runs)` (skipped and neutral pass), `... RED (run <id>: <failed jobs>; ...)`
# (cancelled is RED), `... TIMEOUT ...` (a started run past --timeout) or `... no push run` (none in 5 empty polls, as NO CHECKS: information);
# `MAIN #<pr>: merge commit not read ...`: still empty after those polls. RED, TIMEOUT, not read or gh failing: the next line `MAIN #<pr>: next step - ...` (CORE §4 *A red check*: classify first, no self-update, no tag moved),
# exit 4. Nothing is re-run or reverted. A PR based on another branch (stacked, #229): `MAIN #<pr>: skipped ...`. --no-wait-main, --dry-run: one line each, no wait.
# No runner (#815), only where the default branch's .github/workflows/rerun-no-runner.yml is active (`gh api .../actions/workflows/rerun-no-runner.yml --jq .state`, read once,
# at the first failure; not a PR's fork): when EVERY failed run (land: of the head; main: of the merge commit) is a check-core run, conclusion failure, whose latest attempt's
# jobs not success/skipped are only no-runner macOS shards and their gate - the workflow's own marks, nrrun below - below the cap (attempt 8) it is pending: land neither re-runs it nor
# counts it as its re-run, main prints no RED, both wait (--timeout counts), never merging (CORE §1.7); one line per picture, `waiting #<pr>: run <id> lost macOS runners at
# attempt <n> - the automatic rerun (rerun-no-runner) takes it`. Its attempt not moved after 3 polls and 300 s since the run's updatedAt: `no automatic rerun #<pr>: run <id>
# still at attempt <n> ...`, then as before (land re-runs once; main RED). At the cap or past it: land `FAILED #<pr>: run <id>: no runner at attempt <n>, past the automatic rerun's cap - a rerun
# is a human's choice`, no re-run; main `... RED (run <id>: <jobs>; no runner at attempt <n>, past the automatic rerun's cap)`. Any other failure, a gh failure: as before.
# A failed read of the checks (#846): `gh pr checks` giving no row with a non-zero exit, its output not `no checks reported on the '<branch>' branch` (a head with no check: NO CHECKS after 5 empty polls),
# is read again with `gh pr view <pr> --json statusCheckRollup`, mapped to the same buckets (T_ROLL, A_ROLL below; no row: an empty poll). That failing too, 5 polls in a row (a read between them starts the count again;
# --dry-run: the first): `FAILED #<pr>: gh could not read its checks (<gh's first line>) - read them, never merge over it`. After the merge, a failed `gh pr list --base <branch>`: the branch is kept, the line naming gh's first line.
# gh refused by its API limit (#860, #862): `gh pr merge` or `gh pr update-branch` failing with a `rate limit` message (any case) goes on over REST; any other failure of theirs: as before, no REST call. The merge: the PR is read first
# (`gh api repos/{owner}/{repo}/pulls/<n>`): merged at this head: the MERGED path; open at the proved head, not a draft, its mergeable_state clean, unstable or has_hooks (unknown or empty: read again, 3 reads --poll apart at most): `gh api -X PUT .../pulls/<n>/merge
# -f merge_method=<method> -f sha=<head>`, then `MERGED #<pr>: <sha7> (over REST: gh's API limit)`; any other state (a protection gh would have refused is never passed, an admin's token too), a failed read: MERGE FAILED with both messages; a refused or unanswered PUT: the PR read once more, merged at this head the MERGED path, else MERGE FAILED with both.
# The update: `gh api -X PUT .../pulls/<n>/update-branch -f expected_head_sha=<head>`, then the wait as before; refused with a `conflict` message (any case): CONFLICT; refused otherwise: `UPDATE FAILED #<pr>: <both messages> - queue it again`, never CONFLICT.
# A queued rerun (#860): a failed check ends the PR (`no run of it can be re-run`, `its checks failed twice`) only when a run on the head finished failed or none is unfinished; else it is pending, polled under --timeout (the no-runner wait and cap first).
# After a merge, the open PRs unread: `AFFECTED #<pr>: not read (<gh's first line>) - read the open PRs that touch its files`, the AFTER MERGE lines printed, the queue goes on.
# The queue never resolves a conflict and never merges a commit it was not given or did
# not make itself. --shared: a file the project lets every task append to or regenerate (PROJECT.md
# *Shared files*); a glob, `*` crosses folders, `**/` zero or more (#529). status: each open PR's merge state, the CONFLICTING ones
# (CI does not run on them) and the pairs of open PRs that change the same files outside --shared; with
# --touches (a task's `touches`: a file, a folder or a glob), the open PRs changing anything under them,
# as TOUCHES - the conflict foresight before a task (CORE §4a; start-worker runs it).
# Lines (wrappers read them), each `<TAG> #<pr>: ...`: MERGED, AFFECTED, AFTER MERGE, SKIP, NOT APPROVED,
# NO VERDICT, CONFLICT, UPDATE FAILED, REVIEW, HEAD MOVED, FAILED, NO CHECKS, TIMEOUT, MERGE FAILED, MAIN; status: CONFLICTING, OVERLAP,
# TOUCHES.
# The bounds (#381, #387), land: the contract at <state>/briefs/<head branch, / as ->-contract.md (start-worker saves it there), else by the id its branch starts with (<state>/briefs/<id>-contract.md, the exact name; the id: a prefixed one, `gps-7` of `gps-7-x`, #633; a numeric one the longest first, `426-1` of `426-1-x`, then `426`, #645; the AFTER MERGE lines name it, `gps-7` or the number, else `<n>`),
# scripts/check-bounds on origin/<base>...<head>. OVER on a bound whose glob matches or holds an important glob (#419; check-contract's list, its --important): `OVER BOUNDS <pr> <glob> <added>/<max>`, left; any other OVER: `bounds over, not important: <pr> <glob> <added>/<max>`, it goes on. Its WARN of a file outside touches: `outside touches: <pr> <path>`, never a stop (#909). Its exit 2: `BOUNDS #<pr>: check-bounds ...`, left,
# fail-closed. No contract: `BOUNDS #<pr>: no contract ...`, no stop. --over-bounds-ok passes that PR's stopping OVER, its words printed; one per run, two PRs go in two runs.
# The verdict (#862), land and --dry-run, per PR after its bounds and before anything is written: `gh api "repos/{owner}/{repo}/issues/<n>/comments?per_page=100" --paginate --jq <VJQ>`, then the same of `pulls/<n>/reviews`, every page. A verdict is a comment or a
# COMMENTED review whose first line - CR, the characters * _ ` # and outer blanks removed - starts with `APPROVE <the head whole>` or `REQUEST CHANGES <the head whole>` (a quote, a sha cut short, the token after other words or on a later line: none), or a review
# APPROVED / CHANGES_REQUESTED whose commit_id is the head (DISMISSED, pending: none); only from OWNER, MEMBER or COLLABORATOR (CORE §1.14), any other said: `verdict ignored #<pr>: APPROVE by <login> (<association>)`. The newest decides, by created_at / submitted_at
# (an edit keeps its place; a tie: REQUEST CHANGES). None on the head, and the head the queue's own merge - two parents (git, its branch fetched once a run when the commit is not here), the second in the base (git, else compare/<p2>...<base> behind_by 0), the files it changed from
# its first parent (git diff) none of the PR's outside --shared, as the PR stands (git, #930 below) or as its first parent had them since the two parents' merge base (git), and no file outside --shared that the base changed since then differing from the second parent (a merge by hand
# that kept one side's whole version, #896; a merge base or a diff git cannot give: no step back): the first parent's verdict decides, 5 steps back at most, one line saying so. Else `NO VERDICT #<pr>: no approval of <sha7> is posted on the PR - post the verifier's verdict (first line: APPROVE <full sha>),
# then queue it again` | `... the newest verdict on <sha7> is REQUEST CHANGES` | `... its comments could not be read (<gh's first line>)` (its reviews too), left, fail-closed. --no-verdict-ok passes that PR's NO VERDICT, `VERDICT #<pr>: ... - passed on the owner's words: ...`; one per run.
# The PR's files (#930), for the walk back above and for the re-review after an update: git's, not gh's - `gh pr view --json files` gives the first 100 names of a PR and compare 300, so a file past them was never met. The base is fetched, with it (one fetch) a head that is
# not here from `pull/<n>/head` first (a fork's head is there too), then from the PR's branch, and the files are the names of `origin/<base>...<head>` as vdiff gives them (core.quotePath=false; a rename as its old and its new path: the base touching the old path of
# a file the PR renamed is REVIEW where it passed before, stricter as meant); what an update brought: the names between the old head and the new one, the new head fetched anew whatever was fetched before. Where git cannot give the range (a fork's head that cannot be
# fetched, no origin/<base>) gh's list stays, and 100 names of it (compare's: 300) are no full list: only where that list would decide, the PR is left - the walk meeting none of them: `NO VERDICT #<pr>: no approval of <sha7> is posted on the PR, and no full list of its
# files says its merge left them alone: gh lists only the first 100 files of a PR and git could not give origin/<base>...<sha7> - post the verifier's verdict ...`; the update meeting none: `REVIEW #<pr>: <base> merged in, and no full list says it left this PR's files alone:
# <those words, or: GitHub's compare lists only the first 300 of the files <base> brought and git could not read <new sha7>> - re-review the merge (git diff <old sha7> <new sha7>), then queue <pr>@<new sha7>`. Under 100 names, a verdict on the head itself, no update: as before.
# The open PRs' own lists (status; the OVERLAP, TOUCHES and AFFECTED lines, which inform) stay gh's, their first 100 names.
# The folder (#387), land and --dry-run, checked before any PR merges: the cwd is a repository's root whose origin has each open PR's branch (`git ls-remote`; a fork's PR has no branch there, so only the root holds for it), else a usage error naming the folder,
# exit 1. Origin unreadable: exit 1, a line saying so, never read as a missing branch. A limit: another repository whose origin has a branch of the same name passes. status: no folder check.
# Exit codes: 0 every PR merged (status: always 0); 1 usage error or gh failed; 3 a PR was left (its line
# says why; the queue goes on with the next; with a red main too: 3); 4 main's run RED, timed out or unread (never 2: the shim's no-bash code). gh is called, and git only to read the folder and origin, to fetch the head check-bounds reads, to read a head's parents (#862) and to list the PR's files (#930), and `claude agents` once after a merge for the sessions line.
set -uo pipefail

usage="usage: land <pr>[@<sha>]... [--method squash|merge|rebase] [--shared <glob>]... [--poll <s>] [--timeout <min>] [--over-bounds-ok <pr>:<words>] [--no-verdict-ok <pr>:<words>] [--runs <log>] [--state <folder>] [--no-wait-main] [--dry-run] | status [--shared <glob>]... [--touches <path>]..."
mode="${1:-}"; [ $# -gt 0 ] && shift
case "$mode" in land|status) ;; *) echo "$usage" >&2; exit 1 ;; esac
method=squash poll=60 timeout=120 dry=0 prs=() shared=() touches=() ook="" nvk="" rlog="" sdir=coordinator nowait=0
need() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "missing value for $1; $usage" >&2; exit 1; }; }
while [ $# -gt 0 ]; do
  case "$1" in
    --method) need "$@"; method="$2"; shift 2 ;;
    --shared) need "$@"; shared+=("$2"); shift 2 ;;
    --touches) need "$@"; touches+=("$2"); shift 2 ;;
    --poll) need "$@"; poll="$2"; shift 2 ;;
    --timeout) need "$@"; timeout="$2"; shift 2 ;;
    --over-bounds-ok) need "$@"; [ -z "$ook" ] || { echo "--over-bounds-ok: one per run, two PRs go in two runs; $usage" >&2; exit 1; }; ook="$2"; shift 2 ;;
    --no-verdict-ok) need "$@"; [ -z "$nvk" ] || { echo "--no-verdict-ok: one per run, two PRs go in two runs; $usage" >&2; exit 1; }; nvk="$2"; shift 2 ;;
    --runs) need "$@"; rlog="$2"; shift 2 ;;
    --state) need "$@"; sdir="$2"; [ -d "$sdir" ] || { echo "--state: $sdir is not a folder - give the coordinator's state folder (#613); $usage" >&2; exit 1; }
      [ -e "$sdir/RUNS.tsv" ] || [ -d "$sdir/briefs" ] || { echo "--state: $sdir holds neither RUNS.tsv nor briefs/ - not a coordinator's state folder, give <its repository>/coordinator, or make briefs/ in a new one (#635); $usage" >&2; exit 1; }; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --no-wait-main) nowait=1; shift ;;
    [0-9]*) [ "$mode" = land ] || { echo "status takes no PR; $usage" >&2; exit 1; }; prs+=("$1"); shift ;;
    *) echo "unknown argument: $1; $usage" >&2; exit 1 ;;
  esac
done
# Windows: a --state with backslashes is named with forward slashes, no trailing one (#770)
if command -v cygpath >/dev/null 2>&1; then sdir="${sdir//\\//}"; sdir="${sdir%/}"; fi
rlog="${rlog:-$sdir/RUNS.tsv}"
case "$method" in squash|merge|rebase) ;; *) echo "--method: squash, merge or rebase; $usage" >&2; exit 1 ;; esac
case "$poll$timeout" in *[!0-9]*) echo "--poll and --timeout take whole numbers; $usage" >&2; exit 1 ;; esac
[ "$mode" = status ] || [ ${#prs[@]} -gt 0 ] || { echo "$usage" >&2; exit 1; }
# okform <option> <its value>: <pr>:<the owner's words>, a number and words that are not blank, else a usage error
okform() { local p="${2%%:*}" w="${2#*:}"; [ -z "$2" ] || { [ "$w" != "$2" ] && case "$w" in *[![:space:]]*) true ;; *) false ;; esac && case "$p" in ''|*[!0-9]*) false ;; *) true ;; esac; } || { echo "$1 takes <pr>:<the owner's words>; $usage" >&2; exit 1; }; }
okpr="${ook%%:*}" okw="${ook#*:}" nvpr="${nvk%%:*}" nvw="${nvk#*:}"; okform --over-bounds-ok "$ook"; okform --no-verdict-ok "$nvk"
for item in ${prs[@]+"${prs[@]}"}; do
  case "$item" in *@*) p="${item%%@*}" s="${item#*@}" ;; *) p="$item" s=0 ;; esac
  case "$p" in ''|*[!0-9]*) echo "not a PR number: $item; $usage" >&2; exit 1 ;; esac
  case "$s" in ''|*[!0-9a-fA-F]*) echo "not a commit: $item; $usage" >&2; exit 1 ;; esac
done
command -v gh >/dev/null 2>&1 || { echo "gh: command not found" >&2; exit 1; }

NL='
'; TAB='	'
# gh's --template prints plain lines (no JSON to read); a literal newline or tab, never a quoted "\n", so
# Windows PowerShell 5.1 hands gh the same template
T_PR="{{.state}} {{.isDraft}} {{.headRefOid}} {{.headRefName}} {{.baseRefName}} {{.isCrossRepository}}$NL"
T_REST="{{.state}} {{.merged}} {{.head.sha}} {{.draft}} {{.mergeable_state}}"   # the REST read of a PR (#860): mergeable_state last, it can be empty
T_FILES="{{range .files}}{{.path}}$NL{{end}}"
T_CMPFILES="{{range .files}}{{.filename}}$NL{{end}}"
# a check name can run more than once on one head (a pull_request run and a later workflow_dispatch run):
# only the newest of each name counts, a run not started yet being the newest (#234)
T_CHECKS="{{range .}}{{.name}}$TAB{{.startedAt}}$TAB{{.bucket}}$NL{{end}}" A_NEW='NF >= 3 { t = $2; if (t == "" || t ~ /^0001-/) t = "9999"; if (!($1 in T) || t >= T[$1]) { T[$1] = t; B[$1] = $3 } } END { for (k in B) print B[k] }'
# a failed read of the checks (#846, the header) reads the rollup: T_ROLL's rows `<name | context> <startedAt> <status> <conclusion> <state>`, A_ROLL their bucket as
# `gh pr checks` gives it - a StatusContext's state, else a CheckRun's conclusion once COMPLETED, else its status; empty or unknown: pending, never pass (CORE §1.7)
T_ROLL="{{range .statusCheckRollup}}{{or .name .context}}$TAB{{.startedAt}}$TAB{{with .status}}{{.}}{{end}}$TAB{{with .conclusion}}{{.}}{{end}}$TAB{{with .state}}{{.}}{{end}}$NL{{end}}"
A_ROLL='NF >= 5 { s = $5 != "" ? $5 : ($3 == "COMPLETED" ? $4 : $3); b = "pending"; if (s == "SUCCESS") b = "pass"; else if (s ~ /^(SKIPPED|NEUTRAL)$/) b = "skipping"
  else if (s ~ /^(FAILURE|ERROR|TIMED_OUT|ACTION_REQUIRED|STARTUP_FAILURE)$/) b = "fail"; else if (s == "CANCELLED") b = "cancel"; print $1 "\t" $2 "\t" b }'
l1() { printf '%s\n' "$1" | tr -d '\r' | grep -m 1 . | cut -c1-200; }   # gh's first line
T_RUNS="{{range .}}{{.url}} {{.headSha}} {{.status}} {{.conclusion}} {{.attempt}} {{.updatedAt}} {{.workflowName}}$NL{{end}}" J_RUNS=url,headSha,status,conclusion,attempt,updatedAt,workflowName
T_LIST="{{range .}}{{.number}}$TAB{{.mergeable}}$TAB{{.mergeStateStatus}}$TAB{{.headRefName}}{{range .files}}$TAB{{.path}}{{end}}$NL{{end}}"
# The verdict reads (#862, the header). VJQ, a page of comments or reviews: rows `<time> TAB <verdict> TAB <association> TAB <login>`, the verdict a first line made plain (no CR, * _ ` #, leading blanks) or a review's state and commit_id
VJQ='def v: (. // "") | (split("\n")[0] // "") | explode | map(select(. != 13 and . != 42 and . != 95 and . != 96 and . != 35)) | implode | until((startswith(" ") or startswith("\t")) | not; .[1:]) | .[0:90];
  .[] | (if has("state") then .submitted_at else .created_at end) as $t | select($t != null) | (if .state == "APPROVED" then "APPROVE " + (.commit_id // "") elif .state == "CHANGES_REQUESTED" then "REQUEST CHANGES " + (.commit_id // "")
    elif .state == "DISMISSED" then "" else (.body | v) end) as $v | select(($v | startswith("APPROVE ")) or ($v | startswith("REQUEST CHANGES "))) | [$t, $v, (.author_association // "NONE"), (.user.login // "?")] | @tsv'
# vfor <sha>: vr, the newest verdict on <sha> among $vrows that counts (APPROVE, REQUEST CHANGES, none: empty; a tie: REQUEST CHANGES); one that does not count for its author is said. No process started
vfor() { local t v a l w bt=""; vr=""
  while IFS="$TAB" read -r t v a l; do case "$v" in "APPROVE $1"*) w=APPROVE ;; "REQUEST CHANGES $1"*) w="REQUEST CHANGES" ;; *) continue ;; esac
    case "$a" in OWNER|MEMBER|COLLABORATOR) ;; *) echo "verdict ignored #$pr: $w by $l ($a)"; continue ;; esac
    if [[ "$t" > "$bt" ]] || { [ "$t" = "$bt" ] && [ "$w" != APPROVE ]; }; then bt="$t" vr="$w"; fi; done <<< "$vrows"; }
# vdiff <a> <b>: the files that differ between two commits, a rename as its old and its new path (#896)
vdiff() { git -c core.quotePath=false diff --name-only --no-renames "$@" 2>/dev/null; }
# gethead <sha> [<base>]: the commit here (#930) - fetched from pull/<n>/head first (a fork's head is there too), then from the PR's branch; already here: no fetch of it. <base>: fetched in the same call (one fetch where
# origin has the ref; a ref it lacks fails the whole fetch, so the base goes with the next one, and alone when neither took it)
gethead() { local r b="${2:-}"; for r in "refs/pull/$pr/head" "$branch"; do git cat-file -e "$1^{commit}" 2>/dev/null && break; git fetch -q origin ${b:+"$b"} "$r" >/dev/null 2>&1 && b=""; done
  [ -z "$b" ] || git fetch -q origin "$b" >/dev/null 2>&1; }
# prfiles: files, the PR's files (#930, the header) - git's, else gh's list, and fcut the reason a list of 100 names is no full one
prfiles() { gethead "$head" "$base"; fcut=""; files="$(vdiff "origin/$base...$head")" && return
  files="$(q pr view "$pr" --json files --template "$T_FILES")" || exit 1; [ "$(grep -c . <<< "$files")" -lt 100 ] || fcut="gh lists only the first 100 files of a PR and git could not give origin/$base...${head:0:7}"; }
# q <gh args>: gh's output; a failed gh stops the run (exit 1), called as `x="$(q ...)" || exit 1`
q() { local out; out="$(gh "$@" 2>&1)" || { printf 'gh %s %s failed%s: %s\n' "$1" "$2" "${here:+ (folder $here)}" "$out" >&2; return 1; }; printf '%s\n' "$out"; }
pr_view() { q pr view "$1" --json state,isDraft,headRefOid,headRefName,baseRefName,isCrossRepository --template "$T_PR"; }
behind() { q api "repos/{owner}/{repo}/compare/$1...$2" --template "{{.behind_by}}"; }
open_prs() { q pr list --state open --limit 200 --json number,mergeable,mergeStateStatus,headRefName,files --template "$T_LIST"; }
# globmatch <path> <glob> [<from>]: the glob matches the path; each `**/` from <from> on: none, or `*/` (one or more folders) (#529)
globmatch() { local f="${3:-0}" r a; r="${2:$f}"; case "$r" in *'**/'*) a="${2:0:$f}${r%%'**/'*}"; r="${r#*'**/'}"
  globmatch "$1" "$a$r" ${#a} || globmatch "$1" "$a*/$r" $((${#a} + 2)) ;; *) case "$1" in $2) return 0 ;; esac; return 1 ;; esac; }
is_shared() { local g; for g in ${shared[@]+"${shared[@]}"}; do globmatch "$1" "$g" && return 0; done; return 1; }
# meet <lines a> <lines b> [all]: the lines of a also in b (outside --shared unless "all"), joined by ", "; b by a here-string: over 64 KB in a pipe, grep -q leaving early fails the printf (pipefail) and a match reads as none (#896)
meet() { local f out=""; while IFS= read -r f; do [ -n "$f" ] || continue; [ -z "${3:-}" ] && is_shared "$f" && continue
           grep -qxF -- "$f" <<< "$2" && out="${out:+$out, }$f"; done <<< "$1"; printf '%s' "$out"; }
# under <file>: inside one of --touches - the path itself, a file below it, or a match of it as a glob
under() { local t; for t in ${touches[@]+"${touches[@]}"}; do case "$1" in "${t%/}"|"${t%/}"/*) return 0 ;; esac
            globmatch "$1" "$t" && return 0; done; return 1; }
pr_files() { printf '%s\n' "$1" | cut -f5- | tr '\t' '\n'; }

if [ "$mode" = status ]; then
  list="$(open_prs)" || exit 1
  n=0 nc=0 np=0
  while IFS="$TAB" read -r num mg ms br _; do
    [ -n "$num" ] || continue; n=$((n + 1)); echo "#$num $ms $br"
    [ "$mg" = CONFLICTING ] && { nc=$((nc + 1)); echo "CONFLICTING #$num: $br - its worker merges main by hand, CI does not run on it"; }
  done <<< "$list"
  i=0; while IFS= read -r a; do i=$((i + 1)); [ -n "$a" ] || continue; j=0
    while IFS= read -r b; do j=$((j + 1)); [ $j -gt $i ] && [ -n "$b" ] || continue
      both="$(meet "$(pr_files "$a")" "$(pr_files "$b")")"
      [ -n "$both" ] && { np=$((np + 1)); echo "OVERLAP #${a%%"$TAB"*} #${b%%"$TAB"*}: $both"; }
    done <<< "$list"
  done <<< "$list"
  nt=0; if [ ${#touches[@]} -gt 0 ]; then
    while IFS= read -r a; do [ -n "$a" ] || continue; hit=""
      while IFS= read -r f; do [ -n "$f" ] && under "$f" && hit="${hit:+$hit, }$f"; done <<< "$(pr_files "$a")"
      [ -n "$hit" ] && { nt=$((nt + 1)); echo "TOUCHES #${a%%"$TAB"*}: $(printf '%s\n' "$a" | cut -f4) - $hit"; }
    done <<< "$list"
  fi
  echo "merge-queue status: $n open, $nc conflicting, $np overlapping pairs${touches[0]+, $nt touching the task}"
  exit 0
fi

here="$(pwd -W 2>/dev/null || pwd)"; rp="$(git rev-parse --show-prefix 2>/dev/null)" && [ -z "$rp" ] || { echo "land: folder $here is not the root of a repository (a subfolder, or no repository) - land runs from the root of the repository holding the PR's branch; $usage" >&2; exit 1; }
for item in "${prs[@]}"; do pr="${item%%@*}"; v="$(pr_view "$pr")" || exit 1; read -r state _ _ branch _ fork <<< "$v"; [ "$state" = OPEN ] && [ "$fork" != true ] || continue
  e="$(git ls-remote -q --exit-code origin "refs/heads/$branch" 2>&1 >/dev/null)"; lrc=$?
  [ "$lrc" != 2 ] || { echo "land: folder $here - its origin has no branch $branch of #$pr: land runs from the root of the repository holding the PR's branch; $usage" >&2; exit 1; }
  [ "$lrc" = 0 ] || { echo "land: origin could not be read from folder $here for #$pr's branch $branch: $(printf '%s\n' "$e" | tr -d '\r' | head -n 1)" >&2; exit 1; }
done; here=""
merged=0 left="" last="" ml="" mrc=0 def=""   # main's run (#781, the header): the default branch; unread, every PR counts as based on it
[ "$nowait" = 1 ] || def="$(git ls-remote --symref origin HEAD 2>/dev/null | tr -d '\r' | sed -n 's|^ref: refs/heads/\(.*\)[[:space:]]HEAD$|\1|p' | head -n 1)"
leave() { echo "$2 #$1: $3"; left="${left:+$left, }#$1 ($2)"; }
mark() { if [ -z "$def" ] || [ "$base" = "$def" ]; then last="$pr"; elif [ "$nowait" = 0 ]; then
  echo "MAIN #$pr: skipped - based on $base, not the default branch $def (stacked, #229): main's run is read after the merge into $def"; fi; }
gfail() { ml="MAIN #$last: $1 failed ($(printf '%s' "$2" | tr '\r\n' '  ' | cut -c1-200)) - main's run not read: gh run list --commit <its merge commit> --event push"; mrc=4; }
# No runner (#815, the header). nrwf: the automatic rerun is active on the default branch - one gh call per run of this script, at the first failure
NRCAP=8
NRWF="" nrkey="" nrpolls=0
nrwf() { [ -n "$NRWF" ] || { NRWF=absent; [ "$(gh api "repos/{owner}/{repo}/actions/workflows/rerun-no-runner.yml" --jq .state 2>/dev/null | tr -d '\r\n')" = active ] && NRWF=active; }; [ "$NRWF" = active ]; }
# nrrun <run id> <attempt>: wait | cap | moving (a job of another attempt or not completed) | no. The marks are .github/workflows/rerun-no-runner.yml's, its
# reference: a job not success/skipped is either a no-runner shard - named `shard-macos (`, cancelled, no steps, an empty runner_name, 840 s or more from started_at
# to completed_at - or the gate `check (macos-latest)`; any other job, no shard of that kind, an unread or partial job list (total_count): no
NRJQ='def secs: ((.completed_at // "" | fromdateiso8601? // 0) - (.started_at // "" | fromdateiso8601? // 0)); if (.jobs | type) == "array" and (.jobs | length) > 0 and .total_count == (.jobs | length) then .jobs[] | [.run_attempt, .status, (.conclusion // ""), ((.steps // []) | length), (if (.runner_name // "") == "" then "yes" else "no" end), secs, (.name // "")] | @tsv else "partial" end'
nrrun() { local x ja js jc jn jr s nm k=0; x="$(gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100&filter=latest" --jq "$NRJQ" 2>/dev/null | tr -d '\r')" && [ -n "$x" ] && [ "$x" != partial ] || { echo no; return; }
  while IFS="$TAB" read -r ja js jc jn jr s nm; do [ "$js" = completed ] && [ "$ja" = "$2" ] || { echo moving; return; }; case "$s" in ''|*[!0-9]*) s=0 ;; esac
    case "$jc:$nm" in success:*|skipped:*) ;; "cancelled:shard-macos ("*) [ "$jn" = 0 ] && [ "$jr" = yes ] && [ "$s" -ge 840 ] || { echo no; return; }; k=$((k + 1)) ;;
      *":check (macos-latest)") ;; *) echo no; return ;; esac; done <<< "$x"
  if [ $k = 0 ]; then echo no; elif [ "$2" -ge "$NRCAP" ]; then echo cap; else echo wait; fi; }
# isoage <yyyy-mm-ddThh:mm:ss...>: seconds since then (UTC; no `date -d`, BSD's date lacks it); unreadable: 999999
isoage() { local re='^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})' y m d e; [[ "$1" =~ $re ]] || { echo 999999; return; }
  y=$((10#${BASH_REMATCH[1]})) m=$((10#${BASH_REMATCH[2]})) d=$((10#${BASH_REMATCH[3]})); [ $m -gt 2 ] || y=$((y - 1)); e=$((y / 400)); y=$((y - e * 400))
  echo $(( $(date -u +%s) - (e * 146097 + y * 365 + y / 4 - y / 100 + (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1 - 719468) * 86400 - 10#${BASH_REMATCH[4]} * 3600 - 10#${BASH_REMATCH[5]} * 60 - 10#${BASH_REMATCH[6]} )); }
# nrjudge <T_RUNS lines> <pr>: nr wait | cap | "" (as before), over every failed run (not success, skipped, neutral); nrids, nra (the highest attempt); a line once a picture
nrjudge() { local u st c a up wf v k="" n=0 cap="" age=999999 e; nr="" nrids="" nra=0
  while read -r u _ st c a up wf; do [ -n "$u" ] && [ "$st" = completed ] || continue; case "$c" in success|skipped|neutral) continue ;; esac
    nrwf && [ "$wf" = check-core ] && [ "$c" = failure ] || return 0; case "$a" in ''|*[!0-9]*) return 0 ;; esac
    u="${u##*/}"; v="$(nrrun "$u" "$a")"; case "$v" in no) return 0 ;; cap) cap=1 ;; moving) k=moving ;; esac
    n=$((n + 1)) nrids="${nrids:+$nrids, }$u"; [ "$a" -le "$nra" ] || nra=$a; [ "$k" = moving ] || k="$k $u:$a"; e="$(isoage "$up")"; [ "$e" -ge "$age" ] || age=$e
  done <<< "$1"
  [ $n -gt 0 ] || return 0; [ -z "$cap" ] || { nr=cap; return 0; }
  [ "$k" != moving ] || { nrkey="" nr=wait; return 0; }   # a new attempt is starting: pending, the grace starts again
  [ "$k" = "$nrkey" ] || { nrkey="$k" nrpolls=0; echo "waiting #$2: run $nrids lost macOS runners at attempt $nra - the automatic rerun (rerun-no-runner) takes it"; }
  nrpolls=$((nrpolls + 1)); if [ $nrpolls -le 3 ] || [ "$age" -lt 300 ]; then nr=wait
  elif [ $nrpolls = 4 ]; then echo "no automatic rerun #$2: run $nrids still at attempt $nra after 3 polls, $age s since it ended - as without it"; fi; }
# wait_main <pr>: ml, the MAIN line of main's push runs on <pr>'s merge commit; mrc 4 on RED, TIMEOUT, not read or gh failing
wait_main() { local sha="" x r m j c u red="" empty=0 t0=""
  while :; do
    if [ -z "$sha" ]; then x="$(gh pr view "$1" --json mergeCommit --template '{{if .mergeCommit}}{{.mergeCommit.oid}}{{end}}' 2>&1)" || { gfail "gh pr view $1" "$x"; return; }; sha="$(printf '%s' "$x" | tr -d '\r\n ')"; fi
    r=""; if [ -n "$sha" ]; then x="$(gh run list --commit "$sha" --event push --limit 50 --json "$J_RUNS" --template "$T_RUNS" 2>&1)" || { gfail "gh run list" "$x"; return; }
      r="$(printf '%s\n' "$x" | tr -d '\r' | awk -v s="$sha" '$2 == s')"; fi
    m="MAIN #$1: ${sha:0:7}"
    if [ -z "$r" ]; then empty=$((empty + 1)); [ $empty -lt 5 ] || { if [ -n "$sha" ]; then ml="$m no push run"; else mrc=4
          ml="MAIN #$1: merge commit not read - main's run not read: gh run list --commit <its merge commit> --event push"; fi; return; }
    elif printf '%s\n' "$r" | awk '$3 != "completed" { f = 1 } END { exit !f }'; then t0="${t0:-$(date +%s)}"
      [ $(( $(date +%s) - t0 )) -lt $((timeout * 60)) ] || { mrc=4
        ml="$m TIMEOUT - run $(printf '%s\n' "$r" | awk '$3 != "completed" { n = split($1, p, "/"); printf "%s%s", s, p[n]; s = ", " }') not over after $timeout min"; return; }
    elif nrjudge "$r" "$1"; [ "$nr" = wait ]; then t0="${t0:-$(date +%s)}"   # no runner (#815): pending, never RED; t0 set once
      [ $(( $(date +%s) - t0 )) -lt $((timeout * 60)) ] || { mrc=4; ml="$m TIMEOUT - run $nrids lost macOS runners, the automatic rerun not over after $timeout min"; return; }
    else
      while read -r u _ _ c _; do case "$c" in success|skipped|neutral) continue ;; esac; u="${u##*/}"
        x="$(gh run view "$u" --json jobs --template "{{range .jobs}}{{.conclusion}}$TAB{{.name}}$NL{{end}}" 2>&1)" || { gfail "gh run view $u" "$x"; return; }
        j="$(printf '%s\n' "$x" | tr -d '\r' | awk -F"$TAB" 'NF >= 2 && $1 !~ /^(success|skipped|neutral)$/ { printf "%s%s", s, $2; s = ", " }')"
        red="${red:+$red; }run $u: ${j:-$c}"
      done <<< "$r"; [ "$nr" != cap ] || red="$red; no runner at attempt $nra, past the automatic rerun's cap"
      if [ -n "$red" ]; then ml="$m RED ($red)"; mrc=4; else ml="$m green ($(printf '%s\n' "$r" | grep -c .) runs)"; fi; return
    fi
    sleep "$poll"
  done; }
for item in "${prs[@]}"; do
  pr="${item%%@*}" want=""; [ "$item" != "$pr" ] && want="$(printf '%s' "${item#*@}" | tr 'A-F' 'a-f')"
  v="$(pr_view "$pr")" || exit 1; read -r state draft head branch base fork <<< "$v"
  [ "$state" = OPEN ] || { leave "$pr" SKIP "$state, not open"; continue; }
  [ "$draft" = true ] && { leave "$pr" SKIP "a draft"; continue; }
  if [ -n "$want" ]; then case "$head" in "$want"*) ;; *)
    leave "$pr" "NOT APPROVED" "its head ${head:0:7} is not the approved ${want:0:7} - verify the new commit, then queue $pr@${head:0:7}"; continue ;; esac; fi
  # the contract's bounds (#381, the header)
  # the task id, one reading (#633, #645): prefixed, gps-7 of gps-7-x (tid, bid); numeric, 426-1 of 426-1-x (bl) before 426 (tid, bid); none: tid <n>
  bid="${branch%%-*}" bl="" tid='<n>' bre='^([A-Za-z0-9_]+-[0-9]+)(-|$)'; [[ "$branch" =~ $bre ]] && bl="${BASH_REMATCH[1]}"
  case "$bid" in *[!0-9]*) [ -z "$bl" ] || bid="$bl" tid="$bl"; bl="" ;; ?*) tid="$bid" ;; esac
  bc="$sdir/briefs/$(printf '%s' "$branch" | tr / -)-contract.md"; [ -e "$bc" ] || [ -z "$bl" ] || bc="$sdir/briefs/$bl-contract.md"; [ -e "$bc" ] || bc="$sdir/briefs/$bid-contract.md"
  rt="$tid"; [ ! -f "$bc" ] || { ri="$(sed -n 's/^id:[[:space:]]*//p' "$bc" | head -n 1 | tr -d "\r\"' ")"; [ -z "$ri" ] || rt="$ri"; }   # the rows' task: the found copy's own id: (426-1, 613-C), else the branch's; the issue stays the branch's
  if [ ! -e "$bc" ]; then echo "BOUNDS #$pr: no contract at $bc - not checked"
  else git fetch -q origin "$base" >/dev/null 2>&1; git fetch -q origin "$branch" >/dev/null 2>&1
    bo="$(bash "$(dirname "$0")/check-bounds.sh" "$bc" "origin/$base...$head" 2>&1 | LC_ALL=C tr -d '\r')"; brc=$?   # C: a path that is no UTF-8 stops BSD tr and sed
    bover="$(printf '%s\n' "$bo" | LC_ALL=C sed -n 's/^check-bounds: OVER //p')"
    printf '%s\n' "$bo" | LC_ALL=C sed -n "s/^check-bounds: WARN \(.*\) is outside touches\$/outside touches: $pr \1/p"   # #909
    if [ "$brc" = 1 ]; then   # which OVER stops (#419, the header); the list unreadable: every OVER stops
      bimp="$(bash "$(dirname "$0")/check-contract.sh" --important | tr -d '\r')" || bimp=""; bstop=""; bnl=$'\n'
      while IFS= read -r bl; do bg="${bl% *}"; bs=""; [ -n "$bimp" ] || bs=1
        while IFS= read -r bi; do globmatch "$bi" "$bg" && bs=1; globmatch "$bg" "$bi" && bs=1; done <<<"$bimp"
        if [ -n "$bs" ]; then bstop="$bstop${bstop:+$bnl}$bl"; else echo "bounds over, not important: $pr $bl"; fi; done <<<"$bover"
      bover="$bstop"; [ -n "$bover" ] || brc=0
    fi
    if [ "$brc" = 1 ] && [ "$okpr" = "$pr" ]; then echo "BOUNDS #$pr: over its bounds ($(printf '%s\n' "$bover" | tr '\n' ' ' | sed 's/ $//')) - passed on the owner's words: $okw"
    elif [ "$brc" = 1 ]; then printf '%s\n' "$bover" | sed "s/^/OVER BOUNDS $pr /"; left="${left:+$left, }#$pr (OVER BOUNDS)"; continue
    elif [ "$brc" != 0 ]; then leave "$pr" BOUNDS "check-bounds exit $brc: $(printf '%s\n' "$bo" | head -n 1)"; continue; fi
  fi
  # the verdict (#862, the header): read before anything is written; vs the commit the verdict is on, vn the steps back over the queue's own merges
  vs="$head" vn=0 vf="" vr="" vno="" cr=$'\r'
  if ! vrows="$(gh api "repos/{owner}/{repo}/issues/$pr/comments?per_page=100" --paginate --jq "$VJQ" 2>&1)"; then vno="its comments could not be read ($(l1 "$vrows"))"
  elif ! x="$(gh api "repos/{owner}/{repo}/pulls/$pr/reviews?per_page=100" --paginate --jq "$VJQ" 2>&1)"; then vno="its reviews could not be read ($(l1 "$x"))"
  else vrows="${vrows//$cr/}$NL${x//$cr/}"; vfor "$head"
    # none on the head: its first-parent chain with each commit's parents, one git call for the 5 steps (a head that is not here: its branch fetched, once a run)
    [ -n "$vr" ] || x="$(git rev-list --parents --first-parent -n 5 "$head" 2>/dev/null)" || case " ${vfd:-} " in *" $branch "*) ;; *) vfd="${vfd:-} $branch"; git fetch -q origin "$branch" >/dev/null 2>&1; x="$(git rev-list --parents --first-parent -n 5 "$head" 2>/dev/null)" ;; esac
    while [ -z "$vr" ] && read -r -u 3 _ vp1 vp2 vp3 && [ -n "$vp2" ] && [ -z "$vp3" ]; do
      git merge-base --is-ancestor "$vp2" "origin/$base" 2>/dev/null || [ "$(behind "$vp2" "$base" 2>/dev/null)" = 0 ] || break   # a stale origin/<base> holding it: the base holds it too
      # this step's own lists (#896): v1 and v2, what the first parent and the base changed since their merge base; vd and v3, what the merge changed from each
      vb="$(git merge-base "$vp1" "$vp2" 2>/dev/null)" && v1="$(vdiff "$vb" "$vp1")" && v2="$(vdiff "$vb" "$vp2")" && vd="$(vdiff "$vp1" "$vs")" && v3="$(vdiff "$vp2" "$vs")" || break
      [ -z "$(meet "$v3" "$v2")" ] || break   # a file the base changed is not the base's here
      if [ -n "$vd" ]; then [ -n "$vf" ] || { prfiles; vf=1; }; [ -z "$(meet "$vd" "$files$NL$v1")" ] || break
        [ -z "$fcut" ] || { vno="no approval of ${head:0:7} is posted on the PR, and no full list of its files says its merge left them alone: $fcut - post the verifier's verdict (first line: APPROVE $head), then queue it again"; break; }; fi
      vs="$vp1" vn=$((vn + 1)); vfor "$vs"
    done 3<<< "$x"
    if [ "$vr" = APPROVE ]; then [ $vn = 0 ] || echo "verdict #$pr: the approval of ${vs:0:7} holds - ${head:0:7} is the queue's own merge of $base on it, the PR's files untouched"
    elif [ -n "$vr" ]; then vno="the newest verdict on ${vs:0:7} is REQUEST CHANGES"
    elif [ -z "$vno" ]; then vno="no approval of ${head:0:7} is posted on the PR - post the verifier's verdict (first line: APPROVE $head), then queue it again"; fi
  fi
  if [ -n "$vno" ] && [ "$nvpr" = "$pr" ]; then echo "VERDICT #$pr: ${vno%% - post the*} - passed on the owner's words: $nvw"
  elif [ -n "$vno" ]; then leave "$pr" "NO VERDICT" "$vno"; continue; fi
  [ -n "$vf" ] || prfiles
  runs="$(q run list --branch "$branch" --limit 50 --json "$J_RUNS" --template "$T_RUNS")" || exit 1
  # runs of this branch on an older head: superseded, they only hold the runners. A run's id is the end of
  # its url: gh's template prints the numeric databaseId as a float (3.88e+10)
  while read -r id sha st _; do
    id="${id##*/}"; [ -n "$id" ] && [ "$st" != completed ] && [ "$sha" != "$head" ] || continue
    if [ "$dry" = 1 ]; then echo "[dry-run] gh run cancel $id"; else gh run cancel "$id" >/dev/null 2>&1; echo "cancelled run $id (${sha:0:7}, superseded)"; fi
  done <<< "$runs"
  k="$(behind "$base" "$head")" || exit 1
  if [ "${k:-0}" != 0 ]; then
    [ "$dry" = 1 ] && { echo "[dry-run] gh pr update-branch $pr"; leave "$pr" SKIP "dry run - $k behind $base, would update its branch and wait for its checks"; continue; }
    out="$(gh pr update-branch "$pr" 2>&1)"; urc=$?
    if [ $urc != 0 ] && printf '%s' "$out" | grep -qi 'rate limit'; then   # gh refused by its API limit (#860, the header): over REST; gh's body is on stdout, its message on stderr
      x="$(gh api -X PUT "repos/{owner}/{repo}/pulls/$pr/update-branch" -f "expected_head_sha=$head" 2>&1 >/dev/null)" && urc=0 || { printf '%s' "$x" | grep -qi conflict && out="$(l1 "$x")" ||
        { leave "$pr" "UPDATE FAILED" "$(l1 "$out"); over REST: $(l1 "$x") - queue it again"; continue; }; }
    fi
    [ $urc = 0 ] ||
      { leave "$pr" CONFLICT "$branch - $base did not merge in ($(printf '%s' "$out" | tr '\n' ' ')); its worker merges $base by hand, runs its checks and pushes, then queue it again"; continue; }
    # GitHub answers before the PR shows its new head: read it again until it moves (about 90 s)
    new="$head" n=0
    while [ "$new" = "$head" ] && [ $n -lt 18 ]; do
      [ $n -gt 0 ] && sleep $(( poll < 5 ? poll : 5 )); n=$((n + 1))
      v="$(pr_view "$pr")" || exit 1; read -r _ _ new _ _ <<< "$v"
    done
    [ "$new" != "$head" ] || { leave "$pr" TIMEOUT "its branch was updated, but its head did not move within 90 s - queue it again"; continue; }
    k="$(behind "$base" "$new")" || exit 1
    if [ "${k:-0}" != 0 ]; then
      leave "$pr" CONFLICT "$branch - $base did not merge in; its worker merges $base by hand, runs its checks and pushes, then queue it again"; continue
    fi
    # what the update brought (#930): git's, the new head fetched anew; else compare's list, 300 names of it no full one
    gethead "$new"; came="$(vdiff "$head" "$new")" || { came="$(q api "repos/{owner}/{repo}/compare/$head...$new" --template "$T_CMPFILES")" || exit 1
      [ "$(grep -c . <<< "$came")" -lt 300 ] || [ -n "$fcut" ] || fcut="GitHub's compare lists only the first 300 of the files $base brought and git could not read ${new:0:7}"; }
    both="$(meet "$files" "$came")"
    [ -n "$both" ] || [ -z "$fcut" ] || { leave "$pr" REVIEW "$base merged in, and no full list says it left this PR's files alone: $fcut - re-review the merge (git diff ${head:0:7} ${new:0:7}), then queue $pr@${new:0:7}"; continue; }
    if [ -n "$both" ]; then
      leave "$pr" REVIEW "$base changed files this PR changes too: $both - re-review the merge (git diff ${head:0:7} ${new:0:7}), then queue $pr@${new:0:7}"; continue
    fi
    echo "updated #$pr: ${head:0:7} -> ${new:0:7}, $base merged in without touching the PR's files"; head="$new"
  fi
  # the checks of the current head: all pass or skipped -> green; a failure re-runs the failed runs once;
  # after the re-run a failure counts again once a check went pending (or after three polls)
  start=$(date +%s) retried=0 seen=0 rpoll=0 empty=0 rfail=0 result=""
  while :; do
    v="$(pr_view "$pr")" || exit 1; read -r _ _ now _ _ <<< "$v"
    [ "$now" = "$head" ] || { result="HEAD MOVED|${head:0:7} -> ${now:0:7} while it waited - verify the new commit, then queue $pr@${now:0:7}"; break; }
    x="$(gh pr checks "$pr" --json name,startedAt,bucket --template "$T_CHECKS" 2>&1)"; xrc=$?; b="$(printf '%s\n' "$x" | awk -F"$TAB" "$A_NEW")" rbad=0
    # a failed read (#846): no row, a non-zero exit and not gh's own answer for a head with no check (a red or a pending check exits non-zero too, with rows) -> the rollup
    if [ -z "$b" ] && [ $xrc != 0 ] && ! printf '%s\n' "$x" | grep -q "^no checks reported on the '"; then
      x="$(gh pr view "$pr" --json statusCheckRollup --template "$T_ROLL" 2>&1)" && b="$(printf '%s\n' "$x" | tr -d '\r' | awk -F"$TAB" "$A_ROLL" | awk -F"$TAB" "$A_NEW")" || rbad=1; fi
    if [ $rbad = 1 ]; then rfail=$((rfail + 1))   # the rollup failed too: five such polls in a row end it (a dry run: the first), never NO CHECKS
      [ $rfail -lt 5 ] && [ "$dry" = 0 ] || { result="FAILED|gh could not read its checks ($(l1 "$x")) - read them, never merge over it"; break; }
    elif rfail=0; [ -z "$b" ]; then
      empty=$((empty + 1)); [ $empty -ge 5 ] && { result="NO CHECKS|no check ran on ${head:0:7}"; break; }
    elif printf '%s\n' "$b" | grep -qx pending; then seen=1
    elif printf '%s\n' "$b" | grep -qxE 'fail|cancel'; then
      nr=""; if [ "$fork" != true ] && nrwf; then   # no runner (#815, the header): pending never touches b and never reaches green (CORE 1.7)
        x="$(gh run list --commit "$head" --limit 50 --json "$J_RUNS" --template "$T_RUNS" 2>/dev/null)" && nrjudge "$(printf '%s\n' "$x" | tr -d '\r')" "$pr"; fi
      if [ "$nr" = wait ]; then :
      elif [ "$nr" = cap ]; then result="FAILED|run $nrids: no runner at attempt $nra, past the automatic rerun's cap - a rerun is a human's choice; classify it from its log (CORE §4 step 4), never merge over it"; break
      elif [ $retried = 1 ] && [ $seen = 0 ] && [ $rpoll -lt 3 ]; then rpoll=$((rpoll + 1))
      elif r="$(q run list --commit "$head" --limit 50 --json "$J_RUNS" --template "$T_RUNS")" || exit 1
        ids="$(printf '%s\n' "$r" | awk '$4 ~ /^(failure|cancelled|timed_out|startup_failure)$/ { n = split($1, p, "/"); print p[n] }')"
        # a queued rerun (#860, the header): no run on the head finished failed and one is not over yet -> pending, neither exit below counts
        [ -z "$ids" ] && printf '%s\n' "$r" | awk 'NF >= 3 && $3 != "completed" { f = 1 } END { exit !f }'; then :
      elif [ $retried = 0 ]; then
        [ -n "$ids" ] || { result="FAILED|a check failed on ${head:0:7} and no run of it can be re-run - classify it from its log (CORE §4 step 4), never merge over it"; break; }
        if [ "$dry" = 1 ]; then for id in $ids; do echo "[dry-run] gh run rerun $id --failed"; done
          result="SKIP|dry run - a check failed, would re-run it once"; break; fi
        for id in $ids; do gh run rerun "$id" --failed >/dev/null 2>&1; done
        echo "re-ran #$pr's failed runs once:" $ids; retried=1 seen=0 rpoll=0
      else
        result="FAILED|its checks failed twice on ${head:0:7} - read the log before anything else: the queue re-ran them once, so a flake is a flake bug; classify it (CORE §4 step 4), never merge over it"; break; fi
    else result=green; break; fi
    [ "$dry" = 1 ] && { result="SKIP|dry run - its checks are pending"; break; }
    [ $(( $(date +%s) - start )) -ge $((timeout * 60)) ] && { result="TIMEOUT|its checks still pending after $timeout min"; break; }
    sleep "$poll"
  done
  [ "$result" = green ] || { leave "$pr" "${result%%|*}" "${result#*|}"; continue; }
  if [ "$dry" = 1 ]; then echo "[dry-run] gh pr merge $pr --$method --match-head-commit $head"; mark
    leave "$pr" SKIP "dry run - green, would merge"; continue; fi
  # no --delete-branch: gh would also delete the local branch and with it the worker's worktree, past
  # cleanup-worker's checks (CORE §8); only the remote branch goes, cleanup-worker removes the rest
  out="$(gh pr merge "$pr" "--$method" --match-head-commit "$head" 2>&1)"; mrg=$? via="" rn=0 pf=""
  # gh refused by its API limit (#860, the header): the PR read over REST, merged there only when open at the proved head, not a draft, and clean, unstable or has_hooks; pf: the PUT was refused, the one read after it (#862)
  while [ $mrg != 0 ] && printf '%s' "$out" | grep -qi 'rate limit'; do rn=$((rn + 1)); o="$(l1 "$out")"
    x="$(gh api "repos/{owner}/{repo}/pulls/$pr" --template "$T_REST" 2>&1)" || { out="$o; ${pf:-the REST read of it failed: $(l1 "$x")}"; break; }
    read -r rs rmg rh rd rg <<< "$(printf '%s' "$x" | tr -d '\r')"
    if [ "$rmg" = true ] && [ "$rh" = "$head" ]; then mrg=0 via=" (already merged, read over REST: gh's API limit)"; break; fi
    [ -z "$pf" ] || { out="$o; $pf"; break; }
    ro=0; [ "$rs" != open ] || [ "$rh" != "$head" ] || [ "$rd" = true ] || ro=1; [ "$rd" != true ] || rs="$rs, a draft"
    case "$ro$rg" in 1|1unknown) [ $rn -ge 3 ] || { sleep "$poll"; continue; } ;;
      1clean|1unstable|1has_hooks) x="$(gh api -X PUT "repos/{owner}/{repo}/pulls/$pr/merge" -f "merge_method=$method" -f "sha=$head" 2>&1 >/dev/null)" && { mrg=0 via=" (over REST: gh's API limit)"; break; }; pf="over REST: $(l1 "$x")"; continue ;; esac
    out="$o; over REST it is $rs, merged $rmg, at ${rh:0:7}, mergeable_state ${rg:-unknown} - not merged: it lands only open, not a draft, at the proved ${head:0:7} and clean, unstable or has_hooks"; break
  done
  [ $mrg = 0 ] || { leave "$pr" "MERGE FAILED" "$(printf '%s' "$out" | tr '\n' ' ')"; continue; }
  merged=$((merged + 1)); echo "MERGED #$pr: ${head:0:7}$via"
  # a branch other open PRs are based on stays: GitHub closes a PR whose base is deleted (#229)
  deps="$(gh pr list --state open --base "$branch" --json number --template "{{range .}}#{{.number}} {{end}}" 2>&1)"; drc=$?
  # a fork's PR: its branch is not on origin, and that name there may be someone else's branch (#392)
  if [ "$fork" = true ]; then echo "left the fork's branch $branch: #$pr is a fork's PR, nothing deleted on origin"
  elif [ $drc != 0 ]; then echo "kept the remote branch $branch: gh could not list the open PRs based on it ($(l1 "$deps")) - read them (gh pr list --base $branch), delete it only when none is (#846)"
  elif [ -n "$deps" ]; then echo "kept the remote branch $branch: ${deps% } use it as their base"
  else gh api -X DELETE "repos/{owner}/{repo}/git/refs/heads/$branch" >/dev/null 2>&1 && echo "deleted the remote branch $branch"; fi
  # the open PRs that change a file this one changed (shared ones too): their workers merge main now
  list="$(open_prs 2>&1)" || { echo "AFFECTED #$pr: not read ($(l1 "${list#gh pr list failed: }")) - read the open PRs that touch its files"; list=""; }   # the merge is done: the queue goes on (#860)
  while IFS= read -r l; do [ -n "$l" ] || continue
    num="${l%%"$TAB"*}"; [ "$num" = "$pr" ] && continue
    both="$(meet "$(pr_files "$l")" "$files" all)"
    [ -n "$both" ] && echo "AFFECTED #$num: $(printf '%s\n' "$l" | cut -f4) - merge $base now: $both"
  done <<< "$list"
  # the merge row of CORE §4's event table, one thing a line, filled in; printed only, nothing here runs a duty (#242, #466)
  n="$tid" cw=" --task $rt --runs $rlog"; [ "$rt" != '<n>' ] || cw=""   # one cleanup-worker call writes the task row before the worktree goes (#879); no task id: the line as before
  # the task's finished sessions of this project (#493, #521): listed with their launch folder only (measured), so the brief kept by the sessionId
  # names the task's worktree (any id) or a sub-task's `<n>.<k>-...` (n: the contract's id or the branch's, #629), else (no brief kept) the name `#<n> ` or `#<n>.`; with a run row (runs check) removed, the rest named with
  # their rm; a failing listing or none found: no line
  bd="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/coordinator/briefs" fin="" rmd="" ms="" sre="$(printf '%s|%s' "$rt" "$tid" | sed 's/[].[^$*+?(){}\\]/\\&/g')"
  while IFS="$TAB" read -r xid xsid xnm; do [ -n "$xid" ] || continue
    if [ -f "$bd/$xsid.md" ]; then head -n 1 "$bd/$xsid.md" | grep -F -e "/$branch. " -e "/$branch, " >/dev/null || head -n 1 "$bd/$xsid.md" | grep -E "/($sre)\.[^-/ ]+-[^/ ]*[.,] " >/dev/null || continue
    else case "$xnm" in "#$n "*|"#$n."*) [ "$n" != '<n>' ] || continue ;; *) continue ;; esac; fi
    [ -n "$ms" ] || ms="$(bash "$(dirname "$0")/runs.sh" check --log "$rlog" --root "$(pwd)" 2>/dev/null </dev/null)" || ms=-
    if [ "$ms" != - ] && ! printf '%s\n' "$ms" | grep -F "MISSING $xid " >/dev/null && claude rm "$xid" >/dev/null 2>&1 </dev/null; then rmd="${rmd:+$rmd; }$xid ($xnm)"
    else fin="${fin:+$fin; }claude rm $xid ($xnm)"; fi
  done <<< "$(claude agents --json --all 2>/dev/null </dev/null | bash "$(dirname "$0")/agents-list.sh" --from - 2>/dev/null | awk -F'\t' -v R="$(pwd)|$(pwd -P)|$(pwd -W 2>/dev/null)" '
    function c(s) { gsub(/\\+/, "/", s); return tolower(s) }
    BEGIN { split(R, rt, "|") }
    { for (i = 1; i <= 7; i++) if ($i == "-") $i = ""
      st = $4; nm = $5; cw = c($6); ok = 0
      for (i in rt) if (rt[i] != "" && (cw == c(rt[i]) || index(cw, c(rt[i]) "/") == 1)) ok = 1
      if (ok && $1 != "" && (st == "done" || st == "stopped" || st == "failed") && $3 == "") print $1 "\t" $2 "\t" nm }')"
  while IFS= read -r l; do [ -z "$l" ] || echo "AFTER MERGE #$pr: $l"; done <<EOF
cleanup-worker --worktree .claude/worktrees/$branch$cw (CORE §8)
the run rows of task $rt (branch $branch), then runs check, and the journal line (CORE §7)
${rmd:+removed the finished sessions of this task whose run rows are written: $rmd}
${fin:+other finished sessions of task $n are still listed; claude rm only after the run rows above: $fin}
close issue #$n and move it on the board, by the project's words (PROJECT.md) where it has none
the task row, from the product repository: gh pr view $pr --json statusCheckRollup,mergedAt,createdAt | run-stats $rlog --task $rt --pr-json - --append
tell each AFFECTED PR's session to merge $base (CORE §4a)
did a rule or number in the project's own files move? did a core rule or check fail us, the verifier's core_findings too (CORE §10)? an escape (CORE §12)?
the project's own after-merge duties (PROJECT.md)
EOF
  mark
done
if [ -z "$last" ]; then :
elif [ "$nowait" = 1 ]; then echo "MAIN #$last: not waited for (--no-wait-main) - read main's push run on its merge commit before anything else"
elif [ "$dry" = 1 ]; then echo "[dry-run] after the last merge into ${def:-the default branch} (#$last): gh pr view $last --json mergeCommit, then gh run list --commit <it> --event push until every run is over"
else wait_main "$last"; echo "$ml"
  [ "$mrc" = 0 ] || echo "MAIN #$last: next step - classify main's red from its log before anything else (CORE §4 *A red check*); no self-update of the core and no tag moved onto it until it is classified"; fi
echo "merge-queue: $merged merged${left:+, left: $left}"
[ -z "$left" ] || exit 3
exit "$mrc"
