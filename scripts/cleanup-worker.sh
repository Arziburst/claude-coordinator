#!/usr/bin/env bash
# Clean up after a merged task (the implementation on every OS; cleanup-worker.ps1 is a thin shim over it): stop and remove the worker session, remove its worktree and branch —
# only if the worktree exists, is clean, every commit is on the remote and a merged PR has exactly the
# pushed head (a reused branch name with newer commits does not count) (CORE §8). Also, with no PR, a
# branch that holds nothing to lose (#257): no commits beyond its base (origin's default branch; with no
# origin the local main or master), never pushed (no upstream, no remote branch of its name) and the
# worktree clean - `EMPTY: <branch> has no commits beyond <base> and was never pushed - removed`. And a never-pushed
# branch a person already applied to that base (#498) - `APPLIED: <branch> has no remote branch; its <n> commits are in <base> (<the proof>) - removed`.
# Otherwise report and change nothing. A lead's notes folder beside the worktree, <worktree>.lead/ (#310),
# is removed with the worktree (one line names it) and kept whenever the worktree is left.
#   scripts/cleanup-worker.sh --worktree <path> [--session <id>] [--dry-run]
# --session: the short job id (`id` in claude agents --json) or the full sessionId (mapped to its job id).
# Exit codes: 0 cleaned (or would be, with --dry-run); 1 usage error or a failed removal;
# 3 a check failed, nothing changed; 4 SESSION KEPT: claude agents --json --all still lists the session
# after claude rm - the worktree and branch are left as is; 5 SESSION FOREIGN: the listing gives the
# session a working folder outside this project (the repository's main checkout, its .claude/worktrees,
# the worktree itself, the folder whose .claude/worktrees holds it) - nothing is stopped, removed or
# changed (CORE §1.17); a session the listing does not have is handled as before; 6 ASSISTANT KEPT: the
# listing names the session `assistant: <name>` (#281) - nothing is stopped, removed or changed, decided before
# any other check: an assistant is removed only on the owner's word; with --session, a listing that fails or
# prints no JSON list is exit 3 (LISTING FAILED, nothing stopped, removed or changed) - it cannot tell an
# assistant.
#   scripts/cleanup-worker.sh --task <id> [--runs <log>] [--state <folder>] [--dry-run]     alone, from the project's root; or with --worktree: after its cleanup
# --task (#621; after a merge by a human, which merge-queue's removal of them never follows): the finished sessions of task <id> in this
# project (the folder it runs in; with --worktree that repository's main checkout), found by merge-queue's rule (#493, #521; kept equal to it by
# hand): the brief kept by the sessionId names a worktree `<id>-...` or a sub-task's `<id>.<k>-...` (#629), else (no brief kept) the name `#<id> ` or `#<id>.`. Each one `runs check`
# (--runs <log>; else <folder>/RUNS.tsv of --state <folder>, the coordinator's state folder as start-worker and merge-queue take it, refused when it is no
# folder or holds neither RUNS.tsv nor briefs/, #635; default coordinator/RUNS.tsv under the project) finds a row for is removed (`claude rm`: the listing only), `removed <id> (<name>)`,
# --dry-run: `[dry-run] claude rm <id> (<name>)`; the others are `MISSING <id> <name>`; then `task <id>: <n> removed, <m> without a run row`. A live
# session (a status field, or a state other than done, stopped, failed) and another project's are never touched. Its exit codes: 0, MISSING
# lines or none; 1 usage; 3 LISTING FAILED or RUNS CHECK FAILED, nothing removed; 4 SESSION KEPT: a claude rm failed, the others still handled.
# The task row (#784, CORE §7), with --task: the run log has a `task` row of <id> (or <id>.<k>) whose result starts `merged` -> `task row: already
# written`; else the merged PR (--worktree: the one the check above matched; alone: the one merged PR among the branches the kept briefs name) is read
# by gh pr view into `run-stats <log> --task <id> --pr-json - --append`: `task row: <the row>` (before `cleaned:`); anything in the way: one line
# `task row: not written (<why>)`, the exit code and the other lines as without it. --dry-run: `[dry-run] task row: <the command>`.
set -euo pipefail

session="" wt="" dry=0 task="" rlog="" state="" tbr="" prn="" TB="$(printf '\t')"
usage="usage: --worktree <path> [--session <id>] [--task <id> [--runs <log>] [--state <folder>]] [--dry-run], or --task <id> [--runs <log>] [--state <folder>] [--dry-run]"
need() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "missing value for $1; $usage" >&2; exit 1; }
         case "$2" in -*) echo "missing value for $1 (got the flag $2); $usage" >&2; exit 1 ;; esac; }
while [ $# -gt 0 ]; do
  case "$1" in
    --session) need "$@"; session="$2"; shift 2 ;;
    --worktree) need "$@"; wt="$2"; shift 2 ;;
    --task) need "$@"; task="$2"; shift 2 ;;
    --runs) need "$@"; rlog="$2"; shift 2 ;;
    --state) need "$@"; state="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done
{ [ -n "$wt" ] || { [ -n "$task" ] && [ -z "$session" ]; }; } || { echo "$usage" >&2; exit 1; }
case "$task" in *[!A-Za-z0-9._-]*) echo "--task: not a task id: $task; $usage" >&2; exit 1 ;; esac
# --state (#635): the coordinator's state folder, its RUNS.tsv the run log unless --runs names one
if [ -n "$state" ]; then
  [ -d "$state" ] || { echo "--state: $state is not a folder - give the coordinator's state folder (<its repository>/coordinator, #613); $usage" >&2; exit 1; }
  [ -e "$state/RUNS.tsv" ] || [ -d "$state/briefs" ] || { echo "--state: $state holds neither RUNS.tsv nor briefs/ - not a coordinator's state folder, give <its repository>/coordinator, or make briefs/ in a new one (#635); $usage" >&2; exit 1; }
  [ -n "$rlog" ] || rlog="$(cd "$state" && pwd)/RUNS.tsv"
fi
rlog="${rlog:-coordinator/RUNS.tsv}"

run() { if [ "$dry" = 1 ]; then echo "[dry-run] $*"; else "$@"; fi; }
stop_here() { echo "$1 - left as is" >&2; exit 3; }
is_uuid() { local re='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'; [[ "$1" =~ $re ]]; }
# objects <claude agents --json output>: one session object per line; field <key> <object>: its string value
objects() { printf '%s' "$1" | tr -d '\r\n' | tr '}' '\n'; echo; }
field() { printf '%s\n' "$2" | sed -n "s/.*\"$1\": *\"\\([^\"]*\\)\".*/\\1/p"; }
# a folder in one form for comparing: / separators (a JSON \\ is one \), none trailing, Git Bash's /c/x
# as c:/x, lower case where letter case in paths is ignored (Windows, macOS)
case "${OSTYPE:-}" in msys*|cygwin*) os=win ;; darwin*) os=mac ;; *) os="" ;; esac
canon() {
  local x
  x="$(printf '%s' "$1" | sed 's#\\\\#/#g' | tr '\\' '/')"
  # also Ü or Д (APFS and NTFS fold them too): macOS tr folds them in a UTF-8 locale; Git Bash's GNU tr
  # folds ASCII only in any locale, its gawk folds them in a UTF-8 one (C.UTF-8 is built into Git Bash)
  if [ "$os" = win ]; then x="$(printf '%s\n' "$x" | LC_ALL=C.UTF-8 awk '{ print tolower($0) }')"
  elif [ -n "$os" ]; then x="$(printf '%s' "$x" | tr '[:upper:]' '[:lower:]')"; fi
  while :; do case "$x" in ?*/) x="${x%/}" ;; *) break ;; esac; done
  if [ "$os" = win ]; then case "$x" in /[a-z]|/[a-z]/*) x="${x:1:1}:${x:2}" ;; esac; fi
  printf '%s' "$x"
}

# task_sessions <project root> (--task, #621): the listing, the finished sessions of this project and the two ways to find the task's are
# merge-queue's after a merge (#493, #521), its awk program as it stands there; only the task's worktree is named by the id, not by a branch
task_sessions() {
  local root="$1" log="$rlog" TAB bd ls tre ms="" got="" rc=0 nr=0 nm=0 xid xsid xnm; TAB="$(printf '\t')"; bd="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/coordinator/briefs"
  tre="$(printf '%s' "$task" | sed 's/\./\\./g')"; case "$log" in /*|[A-Za-z]:*) ;; *) log="$root/$log" ;; esac
  ls="$(claude agents --json --all 2>/dev/null </dev/null)" || { echo "LISTING FAILED: claude agents --json --all failed - no session of task $task removed" >&2; return 3; }
  while IFS="$TAB" read -r xid xsid xnm; do [ -n "$xid" ] || continue
    if [ -f "$bd/$xsid.md" ]; then head -n 1 "$bd/$xsid.md" | grep -E "/$tre(\.[^-/ ]+)?-[^/ ]*[.,] " >/dev/null || continue
      tbr="$tbr $(head -n 1 "$bd/$xsid.md" | sed -nE "s#.*/($tre(\\.[^-/ ]+)?-[^/ ]*)[.,] .*#\\1#p")"   # its branch, for the task row (#784)
    else case "$xnm" in "#$task "*|"#$task."*) ;; *) continue ;; esac; fi
    [ -n "$got" ] || { got=1; ms="$(bash "$(dirname "$0")/runs.sh" check --log "$log" --root "$root" 2>/dev/null </dev/null)" ||
      { echo "RUNS CHECK FAILED: runs check --log $log --root $root failed - no session of task $task removed" >&2; return 3; }; }
    if printf '%s\n' "$ms" | grep -F "MISSING $xid " >/dev/null; then nm=$((nm + 1)); echo "MISSING $xid $xnm"
    elif [ "$dry" = 1 ]; then nr=$((nr + 1)); echo "[dry-run] claude rm $xid ($xnm)"
    elif claude rm "$xid" >/dev/null 2>&1 </dev/null; then nr=$((nr + 1)); echo "removed $xid ($xnm)"
    else rc=4; echo "SESSION KEPT: $xid ($xnm): claude rm failed - remove it by hand (claude rm $xid)" >&2; fi
  done <<< "$(printf '%s' "$ls" | tr -d '\r\n' | tr '}' '\n' | awk -v R="$root|$(cd "$root" 2>/dev/null && pwd -P)|$(cd "$root" 2>/dev/null && pwd -W 2>/dev/null)" '
    function f(k,  m) { if (!match($0, "\"" k "\": *\"[^\"]*\"")) return ""; m = substr($0, RSTART, RLENGTH); sub(/^[^:]*: *"/, "", m); sub(/"$/, "", m); return m }
    function c(s) { gsub(/\\+/, "/", s); return tolower(s) }
    BEGIN { split(R, rt, "|") }
    { st = f("state"); nm = f("name"); cw = c(f("cwd")); ok = 0
      for (i in rt) if (rt[i] != "" && (cw == c(rt[i]) || index(cw, c(rt[i]) "/") == 1)) ok = 1
      if (ok && f("id") != "" && (st == "done" || st == "stopped" || st == "failed") && $0 !~ /"status":/) print f("id") "\t" f("sessionId") "\t" nm }')"
  echo "task $task: $nr $([ "$dry" = 1 ] && echo "would be removed" || echo removed), $nm without a run row"; return $rc
}
# the task row (#784): the log as --task resolves it; trow_done: it has a merged task row of $task (columns by the header, else CORE 7's order)
tlog() { case "$rlog" in /*|[A-Za-z]:*) printf '%s' "$rlog" ;; *) printf '%s' "$1/$rlog" ;; esac; }
tno() { echo "task row: not written ($1)"; }
trow_done() { awk -F'\t' -v T="$task" '{ sub(/\r$/, "") } /^#/ || $0 == "" { next }
  !h++ { for (i = 1; i <= NF; i++) { n = $i; gsub(/[^a-z_]/, "", n); c[n] = i }
    ti = ("task" in c) ? c["task"] : 2; ri = ("role" in c) ? c["role"] : 3; si = ("result" in c) ? c["result"] : 10; if ("role" in c) next }
  { t = $ti; sub(/\..*/, "", t); if ($ri == "task" && t == T && index($si, "merged") == 1) f = 1 } END { exit !f }' "$1"; }
trow_write() {   # trow_write <PR number> <folder gh runs in>
  local pv out rs; rs="$(dirname "$0")/run-stats.sh"
  [ "$dry" != 1 ] || { echo "[dry-run] task row: gh pr view $1 --json statusCheckRollup,mergedAt,createdAt | bash $rs $tl --task $task --pr-json - --append"; return 0; }
  pv="$(cd "$2" && gh pr view "$1" --json statusCheckRollup,mergedAt,createdAt 2>/dev/null </dev/null)" || { tno "gh pr view $1 failed"; return 0; }
  out="$(printf '%s\n' "$pv" | bash "$rs" "$tl" --task "$task" --pr-json - --append 2>&1)" ||
    { tno "run-stats failed: $(printf '%s\n' "$out" | grep -vF "$TB" | head -n 1)"; return 0; }
  echo "task row: $(printf '%s\n' "$out" | grep -F "$TB" | head -n 1)"; }
trow_alone() {   # --task alone: the one merged PR among the branches the task's kept briefs name
  local b l prs="" n bs; bs="$(printf '%s\n' $tbr | sort -u | paste -sd' ' -)"
  for b in $bs; do
    l="$(cd "$1" && gh pr list --head "$b" --state merged --json headRefOid,number --jq '.[] | "\(.headRefOid) \(.number)"' 2>/dev/null </dev/null)" ||
      { tno "gh pr list --head $b failed"; return 0; }
    prs="$prs$(printf '%s\n' "$l" | awk '$2 != "" { printf " %s", $2 }')"
  done
  n="$(printf '%s' "$prs" | wc -w | tr -d ' ')"
  if [ "$n" = 1 ]; then trow_write "${prs# }" "$1"
  else tno "$([ "$n" = 0 ] && echo "no merged PR" || echo "$n merged PRs:$prs") on the task's branches (${bs:-none}), run run-stats --task $task --pr-json by hand"; fi; }
[ -n "$wt" ] || { root="$(pwd)"; tl="$(tlog "$root")"; tw="" rc=0
  if [ ! -f "$tl" ]; then tw="no run log $tl"; elif trow_done "$tl"; then tw=done; echo "task row: already written"; fi
  task_sessions "$root" || rc=$?
  if [ -z "$tw" ]; then trow_alone "$root"; elif [ "$tw" != done ]; then tno "$tw"; fi
  exit $rc; }

# an assistant (#281: the listing names the session `assistant: <name>`) is never stopped or removed here,
# whatever the worktree: decided before any other check
if [ -n "$session" ] && command -v claude >/dev/null 2>&1; then
  s0="$session"; case "$s0" in *[!0-9A-Fa-f-]*) ;; *) s0="$(printf '%s' "$s0" | tr 'A-F' 'a-f')" ;; esac
  # fail closed: a listing that fails or prints no JSON list cannot tell an assistant - nothing is touched
  araw="$(claude agents --json --all 2>/dev/null)" && printf '%s' "$araw" | tr -d ' \t\r\n' | grep -q '^\[.*\]$' ||
    stop_here "LISTING FAILED: claude agents --json --all failed or printed no JSON list, so session $session may be an assistant: nothing stopped or removed"
  aline="$(objects "$araw" | while IFS= read -r o; do
    { [ "$(field id "$o")" = "$s0" ] || [ "$(field sessionId "$o")" = "$s0" ]; } && { printf '%s\t%s\n' "$(field id "$o")" "$(field name "$o")"; break; }
  done || true)"
  case "${aline#*	}" in "assistant:"*)
    an="${aline#*	}"; an="${an#assistant:}"; an="${an#"${an%%[! ]*}"}"; aid="${aline%%	*}"
    echo "ASSISTANT KEPT: $an (${aid:-$s0}) - an assistant is removed only on the owner's word" >&2
    exit 6 ;;
  esac
fi

# The main repository is found from the worktree itself, so this runs from any folder.
[ -d "$wt" ] || stop_here "NO WORKTREE: $wt does not exist (check the path)"
common="$(git -C "$wt" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" ||
  stop_here "NOT A WORKTREE: $wt is not a git working copy"
gitdir="$(git -C "$wt" rev-parse --path-format=absolute --git-dir)"
[ "$gitdir" = "$common" ] && stop_here "MAIN CHECKOUT: $wt is the repository itself, not a worker worktree"
root="$(dirname "$common")"
[ -n "$(git -C "$wt" status --porcelain)" ] && stop_here "NOT CLEAN: $wt has uncommitted changes"
branch="$(git -C "$wt" rev-parse --abbrev-ref HEAD)"
git -C "$wt" fetch -q || stop_here "FETCH FAILED: cannot confirm $branch is on the remote"
# its remote branch: the upstream, or origin/<branch> when it was pushed without -u; none when it was
# deleted after the merge and a fetch pruned it (fetch.prune) - then only a merged PR's head can show
# that every commit is on the remote
u=""
if git -C "$wt" rev-parse -q --verify '@{u}' >/dev/null; then u='@{u}'
elif git -C "$wt" rev-parse -q --verify "refs/remotes/origin/$branch" >/dev/null; then u="origin/$branch"; fi
# nothing to lose (#257): no remote branch (of any remote: refs/remotes/*/<branch>), no upstream configured
# (not even one whose remote branch is gone), on a branch (not detached), no commits beyond the base and no remote branch of its name on origin
# itself (ls-remote) - the clean worktree was checked above. The base: origin's default branch
# (origin/HEAD, else origin/main, else origin/master); with no origin the local main, else master - never
# the branch itself. Anything else (a commit, a push, no base found, origin unreadable) keeps the PR checks.
empty="" base="" applied="" how=""
lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
if [ -z "$u" ] && [ "$branch" != HEAD ] &&
   [ -z "$(git -C "$wt" config --get "branch.$branch.merge" || true)$(git -C "$wt" config --get "branch.$branch.remote" || true)" ] &&
   [ -z "$(git -C "$wt" for-each-ref --format='%(refname)' "refs/remotes/*/$branch")" ]; then
  if git -C "$wt" remote get-url origin >/dev/null 2>&1; then
    o=1; cands="$(git -C "$wt" symbolic-ref -q refs/remotes/origin/HEAD || true) refs/remotes/origin/main refs/remotes/origin/master"
  else o=""; cands="refs/heads/main refs/heads/master"; fi
  for b in $cands; do
    [ "$(lc "$b")" != "$(lc "refs/heads/$branch")" ] || continue
    git -C "$wt" rev-parse -q --verify "$b^{commit}" >/dev/null && { base="$b"; break; }
  done
  cnt=""; [ -z "$base" ] || cnt="$(git -C "$wt" rev-list --count "$base..HEAD" 2>/dev/null || true)"
  # applied (#498: a project where nobody pushes and a person commits the diff): the commits beyond the base are in it as equal patches under
  # other shas, so removed as an empty branch is. Two proofs, both git's own patch ids: `git cherry <base> HEAD` has a '-' line for every commit
  # beyond the base (a merge commit it does not list: its branch is never applied by this proof); or the whole diff from the merge base, not
  # empty, is one commit of the base - `git cherry` of a commit made of that diff (commit-tree: an object no ref names, written in a dry run too).
  # A '+' line, a person's commit that holds more, a diff not yet in the base: not applied, the checks below as before.
  ck() { git -C "$wt" cherry "$base" "$1" 2>/dev/null | grep -c '^- ' || true; }
  if [ "${cnt:-0}" != 0 ]; then
    if [ "$(ck HEAD)" = "$cnt" ]; then applied="$cnt" how="git cherry"
    elif mb="$(git -C "$wt" merge-base --all "$base" HEAD 2>/dev/null)" && { git -C "$wt" diff-tree --quiet "$mb" HEAD >/dev/null 2>&1; [ $? = 1 ]; } &&
         sq="$(git -C "$wt" -c user.name=cleanup-worker -c user.email=cleanup-worker@localhost commit-tree 'HEAD^{tree}' -p "$mb" -m squash 2>/dev/null </dev/null)" &&
         [ "$(ck "$sq")" = 1 ]; then applied="$cnt" how="the whole diff as one commit, git cherry"; fi
  fi
  # A patch id is not the content (git's ignores blanks; one commit of the base answers for two equal ones of the branch), so for either proof merging the
  # branch into the base must change nothing: `git merge-tree --write-tree` (git 2.38 or later; an older git: not applied) with no conflict and the base's own tree.
  [ -z "$applied" ] || { mt="$(git -C "$wt" -c merge.renormalize=false merge-tree --write-tree "$base" HEAD 2>/dev/null)" && [ -n "$mt" ] && [ "$mt" = "$(git -C "$wt" rev-parse "$base^{tree}" 2>/dev/null)" ]; } || applied=""
  if [ "$cnt" = 0 ] || [ -n "$applied" ]; then
    if [ -z "$o" ]; then empty=1
    elif rh="$(git -C "$wt" ls-remote --heads origin "refs/heads/$branch" 2>/dev/null)" && [ -z "$rh" ]; then empty=1; fi
  fi
  base="${base#refs/remotes/}"; base="${base#refs/heads/}"
fi
if [ -n "$u" ]; then
  [ -n "$(git -C "$wt" log --oneline "$u..")" ] && stop_here "UNPUSHED: $branch has commits not on its remote"
  up="$(git -C "$wt" rev-parse "$u")"
else up="$(git -C "$wt" rev-parse HEAD)"; fi
if [ -z "$empty" ]; then
  command -v gh >/dev/null 2>&1 || stop_here "NO gh: cannot verify the PR for $branch is merged"
  prs="$(cd "$wt" && gh pr list --head "$branch" --state merged --json headRefOid,number --jq '.[] | "\(.headRefOid) \(.number)"' 2>/dev/null)" ||
    stop_here "UNKNOWN: could not check the PR for $branch"
  heads="$(printf '%s\n' "$prs" | awk 'NF { print $1 }')"; m="$up"   # `<head> <number>` lines, the head first (#784)
  if [ -z "$heads" ]; then
    [ -n "$u" ] && stop_here "NOT MERGED: no merged PR for $branch"
    stop_here "NO UPSTREAM: $branch was never pushed"
  fi
  if ! printf '%s\n' "$heads" | grep -qx "$up"; then
    # a server-side commit on top of the pushed head (gh pr update-branch merges the base into the PR):
    # the merged PR's head then has the pushed head as an ancestor; a reused name with newer commits does not
    found=""
    for h in $heads; do
      git -C "$wt" cat-file -e "$h^{commit}" 2>/dev/null || git -C "$wt" fetch -q origin "$h" 2>/dev/null || true
      if git -C "$wt" merge-base --is-ancestor "$up" "$h" 2>/dev/null; then found="$h"; break; fi
    done
    if [ -z "$found" ]; then
      [ -n "$u" ] && stop_here "NOT MERGED: no merged PR for $branch has its pushed head ${up:0:7} (branch name reused?)"
      stop_here "UNPUSHED: $branch is on no remote branch, and no merged PR for it contains its head ${up:0:7}"
    fi
    echo "merged as ${found:0:7}: the PR's head has a server-side commit on top of the pushed head ${up:0:7}"; m="$found"
  fi
  [ -n "$u" ] || echo "its remote branch is gone (deleted after the merge): the merged PR's head contains ${up:0:7}"
  prn="$(printf '%s\n' "$prs" | awk -v m="$m" '$1 == m { print $2; exit }')"
fi
if [ -n "$task" ]; then tl="$(tlog "$root")"   # the task row (#784), before anything is removed
  if [ ! -f "$tl" ]; then tno "no run log $tl"; elif trow_done "$tl"; then echo "task row: already written"
  elif [ -n "$empty" ]; then tno "no merged PR"; elif [ -z "$prn" ]; then tno "no PR number"; else trow_write "$prn" "$wt"; fi
fi

id=""
if [ -n "$session" ]; then
  # stop / rm take the short job id (`id` in claude agents --json); they refuse a full sessionId ("No job
  # matching", 2.1.296), so a full one is mapped through the listing, else to its first 8 characters
  # ids are lower-case hex in the listing: a sessionId or job id typed in upper case is the same session
  case "$session" in *[!0-9A-Fa-f-]*) ;; *) session="$(printf '%s' "$session" | tr 'A-F' 'a-f')" ;; esac
  id="$session"
  # no claude on PATH: nothing can be stopped or removed - the session is reported kept (exit 4)
  has_claude=1; command -v claude >/dev/null 2>&1 || has_claude=""
  raw=""; [ -n "$has_claude" ] && { raw="$(claude agents --json --all 2>/dev/null)" || raw=""; }
  if is_uuid "$session"; then
    id="$(objects "$raw" | while IFS= read -r o; do [ "$(field sessionId "$o")" = "$session" ] && { field id "$o"; break; }; done || true)"
    [ -n "$id" ] || id="$(printf '%s' "$session" | cut -c1-8)"
    echo "session $session: job id $id"
  fi
  # only this project's sessions (CORE §1.17): a listed session whose working folder is outside the
  # repository's main checkout (its .claude/worktrees included) and the worktree (with the folder whose
  # .claude/worktrees holds it) is left alone
  scwd="$(objects "$raw" | while IFS= read -r o; do [ "$(field id "$o")" = "$id" ] && { field cwd "$o"; break; }; done || true)"
  if [ -n "$scwd" ]; then
    # each folder also as it lies on disk (links resolved; on Windows an 8.3 name in its long form)
    pw=-P; [ "$os" = win ] && pw=-W
    phys() { (cd -P -- "$1" 2>/dev/null && pwd $pw) || true; }
    sc="$(printf '%s' "$scwd" | sed 's#\\\\#\\#g')"
    top="$(git -C "$wt" rev-parse --path-format=absolute --show-toplevel 2>/dev/null)" || top=""
    own="" dirs=()
    for d in "$root" "$root/.claude/worktrees" "$top" "$wt" "$(phys "$root")" "$(phys "$wt")"; do
      [ -n "$d" ] || continue
      d="$(canon "$d")"; dirs+=("$d")
      # the folder whose .claude/worktrees holds the worktree (a state repository's worktree started
      # from the project root, as the self-test does)
      case "$d/" in ?*/.claude/worktrees/?*) dirs+=("${d%%/.claude/worktrees/*}") ;; esac
    done
    for c in "$sc" "$(phys "$sc")"; do
      [ -n "$c" ] || continue
      c="$(canon "$c")"
      for d in "${dirs[@]}"; do case "$c/" in "$d/"*) own=1; break 2 ;; esac; done
    done
    if [ -z "$own" ]; then
      echo "SESSION FOREIGN: $id ($sc): not this project's session - nothing done" >&2
      exit 5
    fi
  fi
  # a session stopped already (the order in TOOLKIT *Usage*) may refuse the stop: that is fine
  [ -n "$has_claude" ] && { run claude stop "$id" || true; }
  if [ "$dry" = 1 ]; then echo "[dry-run] claude rm $id"
  else
    if [ -n "$has_claude" ]; then rc=0; out="$(claude rm "$id" 2>&1)" || rc=$?
    else rc=127; out="claude: command not found"; fi
    [ -z "$out" ] || printf '%s\n' "$out"
    # removed only when the listing no longer has it; no listing at all: the rm's exit code decides
    lrc=127; [ -n "$has_claude" ] && { lrc=0; raw="$(claude agents --json --all 2>/dev/null)" || lrc=$?; }
    kept=""
    if [ "$lrc" = 0 ]; then
      kept="$(objects "$raw" | while IFS= read -r o; do [ "$(field id "$o")" = "$id" ] && { echo y; break; }; done || true)"
    elif [ "$rc" != 0 ]; then kept=y; fi
    if [ -n "$kept" ]; then
      if [ "$rc" = 0 ]; then why="it exited 0, the session is still listed"
      else why="$(printf '%s\n' "$out" | tr -d '\r' | sed '/^[[:space:]]*$/d' | head -n 1)"; why="${why:-exit $rc}"; fi
      echo "SESSION KEPT: $id (claude rm failed: $why)" >&2
      echo "worktree $wt and branch $branch left as is: remove the session (claude rm $id), then run this again" >&2
      exit 4
    fi
  fi
fi
# the empty path deletes the branch before the worktree: a failed removal puts it back at the same
# commit (on the worktree again while git still has it), so a re-run finds it as before
ra=""
reattach() {
  [ -n "$empty" ] && [ "$dry" != 1 ] || return 0
  if { [ -e "$wt/.git" ] && git -C "$wt" checkout -q -b "$branch"; } ||
     { [ ! -e "$wt/.git" ] && git -C "$root" branch "$branch" "$up"; }; then
    ra="; branch $branch put back at ${up:0:7}"
  else ra="; branch $branch NOT put back: git branch $branch $up"; fi
}
if [ -n "$empty" ]; then
  # a session stopped just now may have committed or changed files after the checks: decided again here,
  # the worktree still clean, on the branch and at the commit checked
  { [ -z "$(git -C "$wt" status --porcelain)" ] && [ "$(git -C "$wt" rev-parse HEAD)" = "$up" ] &&
    [ "$(git -C "$wt" symbolic-ref -q HEAD || true)" = "refs/heads/$branch" ]; } ||
    stop_here "CHANGED: $wt moved since the checks"
  # an empty branch is deleted from its own worktree, detached at the same commit: `git branch -d` then
  # checks it against that commit, not the main checkout's HEAD (which may be behind the base or on
  # another branch); no file changes. A refused delete re-attaches the branch and changes nothing.
  run git -C "$wt" checkout -q --detach || { echo "REMOVE FAILED: git checkout --detach in $wt - left as is" >&2; exit 1; }
  if ! run git -C "$wt" branch -d "$branch"; then
    git -C "$wt" checkout -q "$branch" || true
    echo "REMOVE FAILED: git branch -d $branch - left as is" >&2; exit 1
  fi
fi
if [ "$dry" = 1 ]; then run git -C "$root" worktree remove "$wt"
else
  # a just-stopped session's processes may hold the folder for a moment (#238): retry for about 10 s;
  # once git has unregistered the worktree (no .git in it), a folder left behind is removed only if empty
  n=0
  until git -C "$root" worktree remove "$wt"; do
    [ -e "$wt/.git" ] || break
    n=$((n + 1)); [ "$n" -lt 5 ] || { reattach; echo "REMOVE FAILED: git worktree remove $wt$ra" >&2; exit 1; }
    sleep 2
  done
  if [ -d "$wt" ]; then
    rmdir "$wt" 2>/dev/null || { reattach; echo "REMOVE FAILED: $wt is no longer a worktree but not empty - left as is$ra" >&2; exit 1; }
    echo "removed the empty folder git left: $wt"
  fi
fi
if [ -n "$empty" ] && [ -n "$applied" ]; then
  echo "APPLIED: $branch has no remote branch; its $applied commits are in $base ($how) - $([ "$dry" = 1 ] && echo "would be removed" || echo removed)"
elif [ -n "$empty" ]; then
  if [ "$dry" = 1 ]; then echo "EMPTY: $branch has no commits beyond $base and was never pushed - would be removed"
  else echo "EMPTY: $branch has no commits beyond $base and was never pushed - removed"; fi
else run git -C "$root" branch -d "$branch" || echo "branch $branch kept (not fully merged locally)"; fi
# a lead's notes folder beside its worktree (#310) goes with the worktree, never before it
# (a trailing / or \ dropped); a git working copy there (a registered worktree, or a
# folder holding a .git entry) is never removed
nd="$wt"; while :; do case "$nd" in ?*/|?*\\) nd="${nd%?}" ;; *) break ;; esac; done; nd="$nd.lead"
if [ -d "$nd" ]; then
  nwc=""; [ -e "$nd/.git" ] && nwc=1
  pw=-P; [ "$os" = win ] && pw=-W
  nc="$(canon "$nd")" np="$(canon "$( (cd -P -- "$nd" 2>/dev/null && pwd $pw) || true)")"
  while IFS= read -r l; do
    case "$l" in "worktree "*) x="$(canon "${l#worktree }")"
      { [ "$x" = "$nc" ] || { [ -n "$np" ] && [ "$x" = "$np" ]; }; } && nwc=1 ;; esac
  done <<EOF
$(git -C "$root" worktree list --porcelain 2>/dev/null | tr -d '\r')
EOF
  if [ -n "$nwc" ]; then echo "notes path $nd left as is: it is a git working copy (a worktree or a folder holding .git), never a notes folder to remove"
  elif [ "$dry" = 1 ]; then echo "[dry-run] remove the notes folder $nd"
  else
    rm -r -- "$nd" || { echo "REMOVE FAILED: the notes folder $nd - the worktree is removed, but part of the notes folder may be left: remove it by hand (a re-run stops at NO WORKTREE)" >&2; exit 1; }
    echo "removed the notes folder $nd"
  fi
fi
echo "cleaned: ${id:-no session} ${wt}"
[ -z "$task" ] || task_sessions "$root" || exit $?
