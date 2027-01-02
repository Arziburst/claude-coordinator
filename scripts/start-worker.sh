#!/usr/bin/env bash
# Start a named worker session in its own git worktree, with the safety settings applied (the implementation on every OS;
# start-worker.ps1 is a thin shim over it).
#   scripts/start-worker.sh --repo <project repo path> --name "#12 worker: Fix login" --branch 12-fix-login \
#       --model opus [--effort high] --brief-file brief.md --safety <worker settings .json> [--mode auto] [--base main]
#       --report-to <coordinator session> [--contract <file>] [--tester-commit <sha> | --tester-tests <path>]
#       [--launch-from <folder>] [--worktree-root <folder>] [--owner-ok <the owner's words>] [--runs <log>] [--state <folder>] [--go <words>] [--dry-run]
# --runs:   the run log (as check-contract takes it, #525) for the round gate and the earlier sessions below; default <state>/RUNS.tsv. A file that does
#           not exist: refused (#633) - a mistyped path would switch the gate off in silence.
# --state:  the coordinator's state folder (#613), default <repo>/coordinator: the run log's default, the contract's copy (<state>/briefs/) and an assistant's
#           folder (<state>/assistants/<name>) come from it, so a second repository of one coordinator needs no coordinator/ of its own (merge-queue takes the
#           same --state); not a folder, or one holding neither RUNS.tsv nor briefs/ (the project's root in place of its coordinator/, #635): refused; a
#           relative one is taken from the current folder and named by its absolute path. What is kept out of the repository's git is still its own coordinator/.
# --repo:   the project repository (the worktree is created there, not where the script runs).
# --safety: a settings file for the worker (from settings.example.json) with the deny rules, the
#           PreToolUse hook at an ABSOLUTE path and "worktree": {"bgIsolation": "none"}. It is passed
#           with --settings, so workers are protected even when the coordinator's files live outside the
#           repository. The hook's self-test must pass, or no worker starts. Launched from the root
#           without env COORD_PROTECTED_ROOT in it: a notice (edit tools can reach the working copy).
# --model is required: the coordinator picks it per task (CORE §7).
# --effort: low, medium, high, xhigh or max, passed as claude --effort (CORE §7, the contract's budget.effort);
# without it the session runs at the user's default effort for its model.
# Default mode auto (the autonomous level, CORE §3); acceptEdits for the cautious level;
# bypassPermissions is refused by this script.
# The session starts in the repository root (--launch-from overrides it), which the owner trusts once:
# Claude Code refuses --bg in a folder nobody trusted; a new worktree was not trusted on 2.1.296, but
# started without a prompt under the root on 2.1.347 (Windows; outside the root and macOS not measured:
# TOOLKIT Directory and trust). The root start worked on both. The brief's first line sends it into its worktree (EnterWorktree).
# --worktree-root puts the worktree elsewhere (default <repo>/.claude/worktrees). Launched from a folder
# that is not the repository's root (the self-test: the state repository's worktrees under the trusted
# project), the brief says to work in the worktree by absolute path instead. A repository without an
# origin, or a --base not on origin yet (a lead's integration branch), starts the branch from the local --base.
# --base origin/<branch> is read as <branch> (#882); where origin is, a base neither on it nor a local branch is refused: a branch name, never a commit.
# The role is read from the name once (#882): `<role>:`, or with a round `<role> r<n>:` / `<role> <n>:` for worker, lead, tester, verifier, critic, researcher
# and scout, each after an optional `#<id> `; any other name has no role and is gated as a worker. A refusal resting on the role ends with the role read and the two forms.
# The critic (#882): a worker's, a lead's or a tester's contract of a kind other than trivial (not a sub-contract), a run log with no row of role critic for its id
# (a part's, #847: or its task's id): one line `WARN ... unless PROJECT.md Settings, Critic, is off`, never a stop. --runs outside --repo's folder without --state: one line naming the --state to add.
# The hook path in --safety uses forward slashes: on Windows hooks run through Git Bash, which drops
# backslashes, and a hook that fails to run blocks nothing.
# The worktrees' folder, a coordinator/ state repository at the root and a lead's .lead/ notes in any
# worktree are kept out of the project's git: one line each in its .git/info/exclude, never .gitignore.
# A lead gets a notes folder beside its worktree, <worktree>.lead/ (made, or an existing one kept), named
# in its launch text (#310); a dry run says it would make it.
# --report-to: the session the worker reports to - the coordinator's name as ListAgents shows it now
# (names change on a restart). It heads the brief; the script's last line says how to watch the new
# session: a `watch:` line with its short id (a dry run, or a launch that printed no id: its name), the
# watch list and the watcher; an assistant, from which no report is awaited, gets the line that subscribes
# to its idle notice instead (CORE section 4, Control; #365). The line's ` $<limit>` (#831, watch-sessions' OVER): the round's
# remainder as the round gate computes it (budget.cost less the task's spend) when above 0, else a quarter of budget.cost; budget.cost
# with a sub-contract or no run log; a tester a quarter of it (#788); no contract or no budget.cost: none. A tester, a worker or a lead: right before it a `board:` line, the issue's number from the name, else <n>; printed only (#466).
# A worker or a lead: before the launch it prints the conflict foresight (CORE §4a) - merge-queue status
# with the brief's `touches` - as `foresight:` lines; informational, never a stop.
# The contract must pass check-contract before it goes out (CORE §4, #267): --contract <file>, or for a
# worker or a lead without it the contract in the brief (a block after a `---` line, to the next one or
# the end, holding any key check-contract requires, CONTRACT.md), is checked before anything is created (--dry-run too). An ERROR refuses
# the start (exit 1) with check-contract's lines; WARNs are printed and the start goes on; a worker or a
# lead with no contract found: one notice line, the start goes on. Other roles' briefs are not searched.
# A worker's or a lead's --contract reaches the session (#504): a brief with no `acceptance:` line gets the contract, whole, at the end of
# the launch text and of the kept brief, one WARN line saying so (--dry-run too). Any other role's --contract is only checked (#331), and with no
# `acceptance:` line in the brief it ends the kept brief alone, whole, its launch text unchanged (#594); one whose text is
# not in the brief (its first `id:` line and its first `title:` line both absent from the brief) prints one
# WARN line, and the start goes on (--dry-run too); the brief file is never changed.
# The tests_first gate (CORE §4 step 3, #276): a worker whose contract says `tests_first: yes` starts only
# with the tester's tests - --tester-commit <sha>, a commit that is the worker's start point or an ancestor
# of it (a reused worktree's HEAD, else the branch, else the base), or --tester-tests <path>, an existing
# file or folder (a lead's case: the tests its tester subagent returned, kept in its notes folder); else it is
# refused (exit 1) before anything is created (--dry-run too). `tests_first` comes from check-contract
# itself (`check-contract.sh --field tests_first`, one parser): its contract block (the front matter, or a
# top-level `contract:`), never the rest of the file. A start with either flag prints one line naming the tester's tests; both flags together are
# refused. A tester start is not gated. A lead's task gets no task-level tester (#289): a lead whose
# contract says `tests_first: yes`, or a lead given --tester-commit / --tester-tests, is refused (exit 1)
# before anything is created (--dry-run too) - a lead's contract has `tests_first: no - the lead runs the
# tester per sub-contract` (roles/lead.md step 3).
# The brief is passed as the session's first prompt argument (reading it from stdin is unconfirmed).
# A launch text (first line + role + brief + an added contract) over 24 000 characters goes through a file instead (#291):
# <config>/coordinator/briefs/launch-<branch>-<time>-<pid>.md, decided before anything is created, the
# first message one short instruction to read it in full with the Read tool; one line names the file.
# A launch that fails names what it created and cleanup-worker, and exits 1.
# An assistant (#281): --name "assistant: <name>" (<name> letters, digits, . _ -, not dots only) and
# --brief-file <state>/assistants/<name>/BRIEF.md (<state>: --state, default <repo>/coordinator) start a persistent session with NO worktree and NO
# branch, in permission mode dontAsk (#563; another --mode refused),
# launched from the repository root, --settings the --safety file, whose env COORD_ASSISTANT_DIR must
# name that same folder. Folders are compared in one way: as on disk (links and junctions resolved, `..` taken), C:/... on Windows (a Git Bash /c/ form
# too), no trailing /, in one letter case where paths ignore it; a folder that does not exist is compared as
# written. --assistant-dir <folder> (an assistant only; the self-test's
# throwaway assistant, `selftest assistant`) puts the folder elsewhere: it must exist, be named <name>, lie in
# a folder named `assistants`, and no git working tree may see it (outside any, or ignored there). The
# --safety file inside the assistant's folder is refused (the guard lets the assistant write there). Its launch
# text's first line names the folder: BRIEF.md read in full, NOTES.md kept as its memory, both re-read after a
# compaction or a restart, writes only inside the folder, questions to --report-to by SendMessage; then
# roles/assistant.md (when the core has it) and the brief. A session of that name already listed (claude agents
# --json --all, any state) is refused, and so is a start whose listing fails or prints no JSON list (it
# cannot tell); --branch, --base, --worktree-root, --launch-from, --contract,
# --tester-commit and --tester-tests are refused; each refusal exits 1 before anything is created. Nothing is
# written into the folder (the coordinator's skill writes BRIEF.md and NOTES.md). After the launch: the attach
# command (`claude attach "assistant: <name>"`, and `claude attach <id>` when the launch printed the id).
# The round and money gate (#381, #886): for a worker or a lead, from the run log (--runs, else <state>/RUNS.tsv) through `scripts/runs task`:
# rounds = the id's worker rounds (its worker rows' distinct starts: a later round's row adds none, #806) + this start; the spend = the task's rows of every role, the critic's, tester's and verifier's own cost
# included (so three times comes sooner than by its worker's rows alone). At three times budget.cost (the given contract's; readable, above 0) or past it, whatever the round, the start
# is refused (`refused: round <n>, task <id>, spent <sum> against estimate <cost>, API list price - three times the estimate needs the owner's word, for this task and up to a named amount: --owner-ok <the owner's words> (CORE §4 step 5)`, exit 1, before
# anything is created) unless --owner-ok <the owner's words>, printed (`- passed on the owner's words: <words>`). Under three times, round 3 or later or at least twice budget.cost goes on with one line,
# `round gate: <the numbers> - the coordinator's own decision (under 3x): journal it`. No estimate (budget.cost missing, unreadable or 0): round 3 or later is refused, `- a third round with no estimate needs the
# owner's word: ...`, unless --owner-ok. A contract's id with no `-<part>` (#793; a part only when the text before its last dash ends in a digit: `613-C`, `gps-7-C`, not a prefixed `gps-7`, #847) ends a refusal with
# ` (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)`. No contract (#616): the id is the name's
# (`#<id> <role>:`, a worker or a lead; letters, digits, _ and -, matched whole: 426 is not 426-2); with worker rows it is gated by the round count alone, the line saying the cost rule
# could not apply (no estimate). No log, no contract and no rows for the name's id, a lead's sub-contract, another
# role or an assistant: one `round gate:` line, no gate. Limits: a round given by a message to a live session passes no
# gate (CORE §6: a third round is always a fresh worker); a running session has no row yet, its spend is not in the sum.
# The lead's go gate (#558): a lead's sub-task - named `#<n>.<m> ...`, or --report-to a `#<n> lead: ...` - starts only on
# the coordinator's go: --go <the coordinator's words>, or a go file, `<the lead's worktree>.lead/go.txt` with a line of
# words (the lead's worktree: the one --base is checked out in, else the folder start-worker runs in); else refused
# (exit 1, before anything is created, --dry-run too) naming roles/lead.md step 2. Passed: one `go gate:` line with
# the words. The coordinator's own starts and an assistant: no gate, no line. Limit: the lead could write either itself.
# The contract's copy (#387): a worker or a lead whose contract (--contract or in the brief) has `bounds:` or `touches: [none]` (#927), where <state>/briefs/ exists (--state, default <repo>/coordinator): just before the launch it is copied to
# <state>/briefs/<branch, / as ->-contract.md for the merge queue, over an older copy, one line naming it (a dry run says so and writes nothing). Never committed; a copy that fails stops the start.
# An existing copy holding a bound glob the new contract lacks (a merge round's own bounds, #864) is kept, nothing written: one line names it, the globs and CONTRACT.md, and the start goes on.
# No <state>/briefs/: the copy goes to <config>/coordinator/briefs/contract-<branch>-<time>-<pid>.md. The launch text's line "The contract as a file ... check-bounds" names the copy (#745).
# Reference script — run it with --dry-run first on a new machine (TOOLKIT.md).
set -euo pipefail

repo="" name="" branch="" model="" effort="" mode="auto" brief="" safety="" base="main" from="" report="" wtroot="" contract="" tcommit="" ttests="" dry=0 given="" adirx="" owok="" runs="" go="" mgiven="" state=""
need() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "missing value for $1" >&2; exit 1; }
         case "$2" in -*) echo "missing value for $1 (got the flag $2)" >&2; exit 1 ;; esac; }
while [ $# -gt 0 ]; do
  case "$1" in --branch|--base|--worktree-root|--launch-from|--contract|--tester-commit|--tester-tests) given="${given:-$1}" ;; esac
  case "$1" in
    --repo) need "$@"; repo="$2"; shift 2 ;;
    --name) need "$@"; name="$2"; shift 2 ;;
    --branch) need "$@"; branch="$2"; shift 2 ;;
    --model) need "$@"; model="$2"; shift 2 ;;
    --effort) need "$@"; effort="$2"; shift 2 ;;
    --mode) need "$@"; mode="$2"; mgiven=1; shift 2 ;;
    --brief-file) need "$@"; brief="$2"; shift 2 ;;
    --safety) need "$@"; safety="$2"; shift 2 ;;
    --base) need "$@"; base="$2"; shift 2 ;;
    --launch-from) need "$@"; from="$2"; shift 2 ;;
    --worktree-root) need "$@"; wtroot="$2"; shift 2 ;;
    --report-to) need "$@"; report="$2"; shift 2 ;;
    --contract) need "$@"; contract="$2"; shift 2 ;;
    --tester-commit) need "$@"; tcommit="$2"; shift 2 ;;
    --tester-tests) need "$@"; ttests="$2"; shift 2 ;;
    --assistant-dir) need "$@"; adirx="$2"; shift 2 ;;
    --owner-ok) need "$@"; owok="$2"; shift 2 ;;
    --runs) need "$@"; runs="$2"; shift 2 ;;
    --state) need "$@"; state="$2"; shift 2 ;;
    --go) need "$@"; go="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done
case "$owok" in *[![:space:]]*) ;; *) owok="" ;; esac   # words of blanks only are no words (#381)
base="${base#origin/}"   # --base origin/<branch> is <branch> (#882)
# an assistant (#281): a session beside the coordinator, no worktree and no branch - a worker's flags are refused
asst=""; case "$name" in "assistant:"*) asst=1 ;; esac
if [ -n "$asst" ] && [ -n "$given" ]; then
  echo "refused: $given with an assistant ($name) - an assistant has no worktree, branch, base or contract; it starts from the repository root" >&2; exit 1
fi
[ -n "$asst" ] || [ -z "$adirx" ] || { echo "refused: --assistant-dir with $name - it is for an assistant (--name \"assistant: <name>\") only" >&2; exit 1; }
# an assistant runs in permission mode dontAsk (#563): its settings' closed allow list holds it, the guard refuses it in any other
if [ -n "$asst" ]; then
  [ -z "$mgiven" ] || [ "$mode" = dontAsk ] || { echo "refused: --mode $mode with an assistant ($name) - an assistant runs only in permission mode dontAsk (#563)" >&2; exit 1; }
  mode=dontAsk
fi
# a brief that is missing, or empty / blanks only, would start a worker with no task (#226)
if [ -n "$brief" ]; then
  [ -f "$brief" ] || { echo "--brief-file: $brief does not exist" >&2; exit 1; }
  # a UTF-16 brief (what Windows PowerShell 5.1's > writes) would reach the session as a mangled task (#774)
  case "$(head -c 2 "$brief" | od -An -tx1 | tr -d ' \n')" in fffe|feff)
    echo "--brief-file: $brief is UTF-16 (not UTF-8: re-save it as UTF-8)" >&2; exit 1 ;; esac
  grep -q '[^[:space:]]' "$brief" || { echo "--brief-file: $brief is empty - a worker with no task would start" >&2; exit 1; }
fi
[ -n "$repo" ] && [ -n "$name" ] && { [ -n "$branch" ] || [ -n "$asst" ]; } && [ -n "$model" ] && [ -n "$report" ] && [ -f "$brief" ] && [ -f "$safety" ] || {
  echo "usage: --repo <path> --name <session name> --branch <branch> --model <model> [--effort <level>] --brief-file <file> --safety <settings.json> --report-to <session> [--contract <file>] [--tester-commit <sha> | --tester-tests <path>] [--mode auto] [--base main] [--launch-from <folder>] [--worktree-root <folder>] [--owner-ok <the owner's words>] [--runs <log>] [--state <folder>] [--go <the coordinator's words>] [--dry-run]" >&2
  [ -z "$asst" ] || echo "an assistant: --repo <path> --name \"assistant: <name>\" --model <model> [--effort <level>] --brief-file <state>/assistants/<name>/BRIEF.md --safety <settings.json> --report-to <session> [--state <folder>, default <repo>/coordinator] [--assistant-dir <folder>] [--mode dontAsk] [--dry-run]" >&2
  exit 1; }
[ -z "$contract" ] || [ -f "$contract" ] || { echo "--contract: $contract does not exist" >&2; exit 1; }
[ -z "$state" ] || [ -d "$state" ] || { echo "--state: $state is not a folder - give the coordinator's state folder (<its repository>/coordinator, #613)" >&2; exit 1; }
[ -z "$state" ] || [ -e "$state/RUNS.tsv" ] || [ -d "$state/briefs" ] || { echo "--state: $state holds neither RUNS.tsv nor briefs/ - not a coordinator's state folder, give <its repository>/coordinator, or make briefs/ in a new one (#635)" >&2; exit 1; }
[ -z "$runs" ] || [ -f "$runs" ] || { echo "--runs: $runs does not exist - the round gate reads it, a mistyped path would switch the gate off: give the run log (<state>/RUNS.tsv, #633)" >&2; exit 1; }
# a --state is named by its absolute path (#635), C:/... on Windows
[ -z "$state" ] || { state="$(cd "$state" && pwd)"; ! command -v cygpath >/dev/null 2>&1 || state="$(cygpath -m "$state")"; }
[ -z "$tcommit" ] || [ -z "$ttests" ] || { echo "--tester-commit and --tester-tests are alternatives: give one - the tester's commit, or (a lead's case) the path of the tests its tester returned (CORE §4 step 3)" >&2; exit 1; }
[ "$(printf '%s' "$mode" | tr '[:upper:]' '[:lower:]')" = "bypasspermissions" ] && { echo "refusing bypassPermissions for a worker (TOOLKIT.md Safety: only the owner's own explicit setup)" >&2; exit 1; }
case "$effort" in ""|low|medium|high|xhigh|max) ;; *) echo "--effort: low, medium, high, xhigh or max (got $effort)" >&2; exit 1 ;; esac
eff=(); [ -z "$effort" ] || eff=(--effort "$effort")
# Windows: a path the session (a native program) is given is C:/..., not /c/... or with backslashes (#770)
winp() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
# Absolute paths: both files are used after "cd" into the worktree.
abs() { winp "$(cd "$(dirname "$1")" && printf '%s/%s' "$(pwd)" "$(basename "$1")")"; }
safety="$(abs "$safety")"; brief="$(abs "$brief")"
# a relative --worktree-root is taken from the current folder (git would resolve it against the repository)
case "$wtroot" in ""|/*|[A-Za-z]:[/\\]*) ;; '\\'*) command -v cygpath >/dev/null 2>&1 || wtroot="$(pwd)/$wtroot" ;; *) wtroot="$(pwd)/$wtroot" ;; esac
[ -z "$wtroot" ] || ! command -v cygpath >/dev/null 2>&1 || { wtroot="$(winp "$wtroot")"; wtroot="${wtroot%/}"; }
# the same folder in another letter case is the same folder on Windows and (by default) macOS
fold() { case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*|Darwin) printf '%s' "$1" | tr '[:upper:]' '[:lower:]' ;; *) printf '%s' "$1" ;; esac; }

root="$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null)" || { echo "not a git repository: $repo" >&2; exit 1; }
sdir="${state:-$root/coordinator}"   # the coordinator's state folder (#613, the header)
# an assistant's name and folder: <state>/assistants/<name>/, its brief BRIEF.md there
aname="" adir=""
if [ -n "$asst" ]; then
  aname="${name#assistant: }"
  { [ "assistant: $aname" = "$name" ] && [[ "$aname" =~ ^[A-Za-z0-9._-]+$ ]] && case "$aname" in *[!.]*) true ;; *) false ;; esac; } ||
    { echo "refused: the assistant name \"${name#assistant:}\" in --name \"$name\" - write \"assistant: <name>\", <name> letters, digits, . _ - (not dots only)" >&2; exit 1; }
  adir="$sdir/assistants/$aname"
  # the one comparison of folders (M1): a folder as it lies
  # on disk (links resolved), C:/... on Windows, no trailing /, in one letter case where paths ignore it; one
  # that does not exist as written
  fcanon() { local q; q="$( (cd -P -- "$1" 2>/dev/null && pwd -P) || true)"; [ -n "$q" ] || q="$1"
    command -v cygpath >/dev/null 2>&1 && q="$(cygpath -m "$q")"
    while :; do case "$q" in ?*/) q="${q%/}" ;; *) break ;; esac; done
    case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*|Darwin) printf '%s' "$q" | tr '[:upper:]' '[:lower:]' ;; *) printf '%s' "$q" ;; esac; }
  # --assistant-dir: the folder elsewhere (the self-test's throwaway assistant), seen by no git working tree
  if [ -n "$adirx" ]; then
    adirx="$(printf '%s' "$adirx" | tr '\\' '/')"
    [ -d "$adirx" ] || { echo "refused: --assistant-dir $adirx is not a folder" >&2; exit 1; }
    adirx="$(cd "$adirx" && pwd)"; command -v cygpath >/dev/null 2>&1 && adirx="$(cygpath -m "$adirx")"
    [ "$(basename "$adirx")" = "$aname" ] && [ "$(basename "$(dirname "$adirx")")" = assistants ] ||
      { echo "refused: --assistant-dir $adirx - it must be <folder>/assistants/$aname" >&2; exit 1; }
    if git -C "$adirx" rev-parse --show-toplevel >/dev/null 2>&1 && ! git -C "$adirx" check-ignore -q -- "$adirx/BRIEF.md" 2>/dev/null; then
      echo "refused: --assistant-dir $adirx lies in a git working tree ($(git -C "$adirx" rev-parse --show-toplevel)) that sees it - it must be outside every one, or ignored there" >&2; exit 1
    fi
    adir="$adirx"
  fi
  [ "$(basename "$brief")" = BRIEF.md ] && [ "$(fcanon "$(dirname "$brief")")" = "$(fcanon "$adir")" ] ||
    { echo "refused: an assistant's brief is $adir/BRIEF.md (its folder in <state>/assistants/: --state, default <repo>/coordinator), got $brief" >&2; exit 1; }
  # COORD_ASSISTANT_DIR in the safety file's env: the guard keeps the assistant's writes inside that folder
  aenv="$(sed -n 's/.*"COORD_ASSISTANT_DIR"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$safety" | head -n 1 | sed 's#\\\\#/#g' | tr '\\' '/')"
  [ -n "$aenv" ] || { echo "refused: no COORD_ASSISTANT_DIR in the env of $safety - it must name the assistant's folder $adir" >&2; exit 1; }
  [ "$(fcanon "$aenv")" = "$(fcanon "$adir")" ] ||
    { echo "refused: COORD_ASSISTANT_DIR in $safety is $aenv - it must name the assistant's folder $adir" >&2; exit 1; }
  # the settings outside the folder: the guard lets the assistant write inside it, so it could edit them there
  case "$(fcanon "$(dirname "$safety")")/" in "$(fcanon "$adir")/"*)
    echo "refused: the --safety file $safety lies in the assistant's folder $adir - the assistant could edit its own settings; keep it outside the folder (coordinator/assistant-settings/$aname.json)" >&2; exit 1 ;; esac
  # settings from before #563 (the guard's retired assistant mode) are moved first: their allow list is not closed
  grep -Eq '"defaultMode"[[:space:]]*:[[:space:]]*"dontAsk"' "$safety" ||
    { echo "refused: $safety has no \"defaultMode\": \"dontAsk\" - an assistant's settings are filled from settings.example.assistant(.windows).json since #563 (the coord-assistant skill moves older ones, on the owner's yes)" >&2; exit 1; }
  from="$root"
fi
wt="${wtroot:-$root/.claude/worktrees}/$branch"
from="${from:-$root}"
[ -d "$from" ] || { echo "no folder to launch from: $from" >&2; exit 1; }
# the branch exactly as named: on a case-insensitive file system a branch that differs only in letter
# case is the same branch file and the same worktree folder (show-ref and [ -d ] would say it exists);
# with packed refs git lets both exist, so another one in another letter case is refused even then
heads="$(git -C "$root" for-each-ref --format='%(refname)' refs/heads | sed 's#^refs/heads/##')"
# no pipe into grep -q (#930): on a list longer than a pipe holds, grep leaving at its first match killed the writer, the
# pipeline failed under pipefail and the existing branch was taken as new. The list is folded once, not per branch (minutes on a long one)
has_branch=0; grep -qxF -- "$branch" <<<"$heads" && has_branch=1
other="" fb="$(fold "$branch")"
while IFS= read -r b <&3 && IFS= read -r f <&4; do
  if [ "$b" != "$branch" ] && [ "$f" = "$fb" ]; then other="$b"; break; fi
done 3<<<"$heads" 4<<<"$(fold "$heads")"
[ -z "$other" ] || { echo "branch $branch differs only in letter case from the existing $other: on this file system they are one branch - pick another name" >&2; exit 1; }

# Safety settings: the hook path inside the file must exist and pass its self-test.
if grep 'safety-guard\.' "$safety" | sed 's/\\"//g' | grep -q '\\'; then
  echo "safety settings: write the hook path with forward slashes (C:/...): hooks run through Git Bash on Windows, which drops backslashes, and a hook that fails to run blocks nothing" >&2; exit 1
fi
# the guard's PreToolUse line (the SessionStart self-test line carries --self-test / -SelfTest)
n="$(grep -n 'safety-guard\.' "$safety" | grep -v -i -E 'safety-guard\.(sh|ps1).{0,2}[[:space:]]+(-SelfTest|--self-test)' | head -n 1 | cut -d: -f1 || true)"
if [ -z "$n" ]; then
  # the self-test filter drops a line that holds the hook beside the self-test one: say so (#774)
  hint=""; ! grep -i -E 'safety-guard\.(sh|ps1).{0,2}[[:space:]]+(-SelfTest|--self-test)' "$safety" | grep -E 'safety-guard\..*safety-guard\.|PreToolUse' >/dev/null ||
    hint=" - keep one hook entry per line, as the settings examples do"
  echo "safety settings: no PreToolUse safety-guard hook in $safety$hint" >&2; exit 1
fi
# a PowerShell shell around the hook turns its exit 2 (block) into 1 (a non-blocking error), unless the
# command passes the code through; the shell field sits in the same hook object, between its braces
if awk -v n="$n" '{ l[NR] = $0 } END { s = n; while (s > 1 && l[s] !~ /[{]/) s--; e = n; while (e < NR && l[e] !~ /[}]/) e++
       for (i = s; i <= e; i++) if (l[i] ~ /"shell"[ \t]*:[ \t]*"powershell"/) exit 0; exit 1 }' "$safety" &&
   ! sed -n "${n}p" "$safety" | grep -q 'exit \$LASTEXITCODE'; then
  echo "safety settings: the hook runs under a PowerShell shell without \"; exit \$LASTEXITCODE\": its block (exit 2) would reach Claude Code as a non-blocking error (1)" >&2; exit 1
fi
# the guard's path in one line of the file: quoted ("..." is \"...\" inside the JSON string, or '...'),
# so it may hold a space, or else the word without spaces
hookpath() {
  local p
  p="$(printf '%s\n' "$1" | sed -nE 's/.*\\"([^"]*safety-guard\.(sh|ps1))\\".*/\1/p')"
  [ -n "$p" ] || p="$(printf '%s\n' "$1" | sed -nE "s/.*'([^']*safety-guard\.(sh|ps1))'.*/\1/p")"
  [ -n "$p" ] || p="$(printf '%s\n' "$1" | grep -oE '[^" ]*safety-guard\.(sh|ps1)' | head -n 1)"
  printf '%s' "$p"
}
# every guard path in the file must exist; the self-test runs the PreToolUse hook itself
while IFS= read -r l; do
  p="$(hookpath "$l")"
  [ -f "$p" ] || { echo "safety settings: hook not found at '$p' (use an absolute path; quote a path with a space)" >&2; exit 1; }
done <<EOF
$(grep 'safety-guard\.' "$safety")
EOF
hook="$(hookpath "$(sed -n "${n}p" "$safety")")"
# a safety-guard.ps1 hook (an older settings file, TOOLKIT *Guard*) runs on Windows only, where it is accepted (#770)
case "$hook" in *.sh) ;; *) command -v cygpath >/dev/null 2>&1 || hook="" ;; esac
[ -n "$hook" ] || { echo "safety settings: the PreToolUse guard is not safety-guard.sh - a PowerShell hook runs on Windows only: fill the file from settings.example.json" >&2; exit 1; }
grep -q 'bgIsolation' "$safety" || { echo "safety settings: add \"worktree\": {\"bgIsolation\": \"none\"}" >&2; exit 1; }
# the self-test runs with the safety file's env block (#613), as the session's guard will: a root list with an entry
# that protects nothing is refused here, before any worktree (the block's string values, JSON escapes taken out)
senv=(); while IFS= read -r l; do [ -z "$l" ] || senv+=("$l"); done <<EOF
$(tr -d '\r\n' < "$safety" | sed -nE 's/.*"env"[[:space:]]*:[[:space:]]*\{([^{}]*)\}.*/\1/p' | { grep -oE '"[A-Za-z_][A-Za-z0-9_]*"[[:space:]]*:[[:space:]]*"([^"\\]|\\.)*"' || true; } | sed -E 's/^"([^"]*)"[[:space:]]*:[[:space:]]*"(.*)"$/\1=\2/; s/\\(.)/\1/g')
EOF
case "$hook" in
  *.ps1)   # the way the hook runs: the PowerShell its command names (pwsh, else Windows PowerShell)
    psx=powershell; case "$(sed -n "${n}p" "$safety")" in *pwsh*) psx=pwsh ;; esac
    selftest=$(env ${senv[@]+"${senv[@]}"} "$psx" -NoProfile -ExecutionPolicy Bypass -File "$hook" -SelfTest </dev/null | tr -d '\r' || true) ;;
  *) selftest=$(env ${senv[@]+"${senv[@]}"} bash "$hook" --self-test || true) ;;
esac
[ -n "$selftest" ] || { echo "safety settings: the hook's self-test printed nothing ($hook)" >&2; exit 1; }
[ "$selftest" = "safety-guard: OK" ] || { echo "$selftest" >&2; exit 1; }
# an assistant is one session per name: one already listed (running or stopped) is refused, never a second
# (fail closed: a listing that fails or prints no JSON list cannot tell, so the start is refused)
if [ -n "$asst" ] && command -v claude >/dev/null 2>&1; then
  # the rows of agents-list.sh (#706): id sessionId status state name cwd kind, `-` for an absent field
  al="$(claude agents --json --all 2>/dev/null)" && arows="$(printf '%s' "$al" | bash "$(dirname "$0")/agents-list.sh" --from - 2>/dev/null)" ||
    { echo "refused: the listing of sessions (claude agents --json --all) failed or printed no JSON list - cannot tell whether \"$name\" exists already" >&2; exit 1; }
  ex="$(printf '%s\n' "$arows" | N="$name" awk -F'\t' '$5 == ENVIRON["N"] { for (i = 1; i <= 7; i++) if ($i == "-") $i = ""; print $1 "\t" $2 "\t" $4; exit }' || true)"
  if [ -n "$ex" ]; then
    xid="$(printf '%s\n' "$ex" | cut -f1)"
    [ -n "$xid" ] || xid="$(printf '%s\n' "$ex" | cut -f2)"
    xst="$(printf '%s\n' "$ex" | cut -f3)"
    echo "refused: the session \"$name\" exists already (${xid:-no id}${xst:+, $xst}) - wake it (SendMessage, claude attach), or remove it on the owner's word first" >&2; exit 1
  fi
fi

# The contract passes check-contract before it goes out (CORE §4, #267), checked before anything is
# created: --contract <file>, or for a worker or a lead (the role from the name, as the foresight below)
# the first block after a `---` line of the brief - up to the next `---` or the brief's end - that holds
# any key check-contract requires at its top level but title (id, intent, acceptance, non_goals,
# do_not_decide, tests_first; title is common in quoted front matter, #267): a contract missing some of them is still checked, never "none found"
crole="$(printf '%s' "$name" | sed -nE -e 's/^(#[^ ]* )?([a-z]*):.*/\2/p' -e 's/^(#[^ ]* )?(worker|lead|tester|verifier|critic|researcher|scout) r?[0-9]+:.*/\2/p')"   # #882: the one reader of the role
rwho="role $crole read from the name"; [ -n "$crole" ] || rwho="no role read from the name, so the session is taken for a worker"
rwho=" - $rwho (a role is written \`<role>:\` or \`<role> r<n>:\`, after an optional \`#<id> \`)"   # #882: the last part of a refusal that rests on the role
cfile="$contract" clabel="$contract" ctmp=""
if [ -z "$contract" ]; then case "$crole" in worker|lead|"")
  ctmp="$(mktemp "${TMPDIR:-/tmp}/start-worker-contract.XXXXXX")"
  # the temporary file goes on any way out, a kill included (the traps are lifted after the check)
  trap 'rm -f "$ctmp"' EXIT; trap 'exit 1' HUP INT TERM
  # each `---` line ends a candidate block and opens the next (a rule above the contract is no contract)
  B="$(printf '\357\273\277')" awk 'BEGIN { B = ENVIRON["B"] }
    { sub(/\r$/, ""); if (NR == 1 && index($0, B) == 1) $0 = substr($0, length(B) + 1) }
    /^---[ \t]*$/ { if (on && k) { printf "---\n%s---\n", buf; done = 1; exit } on = 1; buf = ""; k = 0; next }
    on { buf = buf $0 "\n"; if ($0 ~ /^(id|intent|acceptance|non_goals|do_not_decide|tests_first):/) k = 1 }
    END { if (!done && on && k) printf "---\n%s---\n", buf }' "$brief" > "$ctmp"
  if [ -s "$ctmp" ]; then cfile="$ctmp" clabel="contract in the brief"
  else echo "contract: none found in the brief - check-contract not run (CORE §4); this session starts without a contract"; fi ;;
esac; fi
if [ -n "$cfile" ]; then
  crc=0; cout="$(bash "$(dirname "$0")/check-contract.sh" "$cfile" 2>&1)" || crc=$?
  # its lines name the file it read: the brief's contract by that name, not by the temporary file
  printf '%s\n' "$cout" | F="$cfile" L="$clabel" awk 'BEGIN { F = ENVIRON["F"] ": "; L = ENVIRON["L"] ": " }
    index($0, F) == 1 { $0 = L substr($0, length(F) + 1) } { print }'
  [ "$crc" = 0 ] || { echo "refused: the contract fails check-contract - fix the ERROR lines above before it goes out (CORE §4)" >&2; exit 1; }
fi
# a worker's or a lead's --contract its brief does not hold goes into the launch text, whole (#504)
# any other role's goes into the kept brief only, whole: its launch text is unchanged (#594)
cadd="" kadd=""; if [ -n "$contract" ] && ! grep -Eq '^[[:space:]]*acceptance:' "$brief"; then case "$crole" in worker|lead|"") cadd=1 ;; *) kadd=1 ;; esac; fi
if [ -n "$cadd" ]; then
  echo "WARN: --contract: the brief holds no acceptance: block - the contract goes into the launch text, whole (#504)"
elif [ -n "$contract" ]; then
  # the contract's first `id:` and `title:` lines against the brief's lines, all trimmed
  cin="$(B="$(printf '\357\273\277')" awk 'BEGIN { B = ENVIRON["B"] } FNR == 1 { f++; if (index($0, B) == 1) $0 = substr($0, length(B) + 1) }
    { sub(/\r$/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
    f == 1 && /^(id|title):/ { k = substr($0, 1, index($0, ":")); if (!(k in want)) want[k] = $0; next }
    f == 2 { have[$0] = 1 }
    END { n = 0; for (k in want) { n++; if (want[k] in have) { print "yes"; exit } } print (n ? "no" : "yes") }' "$contract" "$brief")"
  [ "$cin" = yes ] || echo "WARN: --contract only checks the contract - the session will not see it: its text (its id: and title: lines) is not in the brief; put the contract into the brief file (#331)"
fi
# the tests_first gate (CORE §4 step 3, #276): a worker's contract with `tests_first: yes` needs the
# tester's tests; a lead runs its own tester, a tester writes them
# - its value as check-contract itself reads it (its --field option: one parser, so the two never
# disagree), asked once the contract has passed it. A lead's task gets no task-level tester (#289): the
# lead runs the tester per sub-contract (roles/lead.md step 3), so a lead whose contract says yes, or a
# lead given --tester-commit / --tester-tests, is refused
tfyes=0
if [ -n "$cfile" ]; then case "$crole" in worker|lead|"")
  tfv="$(bash "$(dirname "$0")/check-contract.sh" --field tests_first "$cfile" 2>&1)" ||
    { printf '%s\n' "$tfv" >&2; echo "refused: check-contract could not read tests_first (CORE §4 step 3)" >&2; exit 1; }
  printf '%s\n' "$tfv" | tr -d '\r' | tr '[:upper:]' '[:lower:]' | grep -Eq '^yes([[:space:],:;(]|$)' && tfyes=1 ;; esac; fi
# the round and money gate (#381, the header): the numbers from scripts/runs, the id and the cost from check-contract
rl="${runs:-$sdir/RUNS.tsv}" rid="" rno="" sd="$(dirname "$0")" okt=""; [ -z "$owok" ] || okt=" (the owner's words: $owok)"
[ -z "$cfile" ] || rid="$(bash "$sd/check-contract.sh" --field id "$cfile" 2>/dev/null | tr -d '\r' || true)"
rnc=""   # no contract (#616): the id from the name `#<id> <role>:`, gated by the round count when it has worker rows
[ -n "$rid" ] || [ -n "$asst" ] || case "$crole" in worker|lead) rid="$(printf '%s' "$name" | sed -n 's/^#\([A-Za-z0-9_-]\{1,\}\) .*/\1/p')"; rnc="${rid:+1}" ;; esac
if [ -n "$asst" ]; then rno="an assistant"
elif ! case "$crole" in worker|lead|"") true ;; *) false ;; esac; then rno="a $crole"
elif [ -z "$rid" ]; then rno="no contract"
elif [ ! -f "$rl" ]; then rno="no run log"
else case "$rid" in *.*) rno="a sub-contract" ;; esac; fi
if [ -n "$rno" ]; then echo "round gate: $rno, no gate$okt"
else
  rs="$(bash "$sd/runs.sh" task --log "$rl" --task "$rid" 2>&1 | tr -d '\r')" || { echo "refused: the run log cannot be read, the round gate cannot tell: $rs" >&2; exit 1; }
  rn=$((${rs%% *} + 1)) rsp="${rs#* }" rest=""; [ -n "$rnc" ] || rest="$(bash "$sd/check-contract.sh" --field budget.cost "$cfile" 2>/dev/null | tr -d '\r' || true)"
  rline="round $rn, task $rid, spent $rsp against estimate ${rest:-none}, API list price"
  [ -z "$rnc" ] || rline="round $rn, task $rid, spent $rsp, no contract so no estimate: the cost rule could not apply, the round count only, API list price"
  if [ -n "$rnc" ] && [ "$rn" = 1 ]; then echo "round gate: no contract, no gate$okt"
  # #886, rk: 3 at three times a readable estimate above 0 (the owner's, whatever the round), 2 under it in round 3 or later or at twice (the coordinator's own), 0 a third round with no estimate
  elif rk="$(awk -v s="$rsp" -v e="${rest#\$}" -v n="$rn" 'BEGIN { s += 0; e += 0; print (e > 0 ? (s + 1e-9 >= 3 * e ? 3 : (n >= 3 || s >= 2 * e ? 2 : "")) : (n >= 3 ? 0 : "")) }')"; [ "$rk" = 2 ] && [ -z "$owok" ]; then
    echo "round gate: $rline - the coordinator's own decision (under 3x): journal it"
  elif [ -n "$rk" ]; then
    rpt=""; [ -n "$rnc" ] || case "${rid%-*}" in "$rid"|*[!0-9]) rpt=" (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)" ;; esac
    rwhy="a third round with no estimate needs the owner's word"; [ "$rk" = 0 ] || rwhy="three times the estimate needs the owner's word, for this task and up to a named amount"
    [ -n "$owok" ] || { echo "refused: $rline - $rwhy: --owner-ok <the owner's words> (CORE §4 step 5)$rpt$rwho" >&2; exit 1; }
    echo "round gate: $rline - passed on the owner's words: $owok"
  else echo "round gate: $rline$okt"; fi
fi
# the critic (#882, the header): one WARN, never a stop; a part (the round gate's rule, #847) also by its task's id
if [ -n "$cfile" ] && [ -n "$rid" ] && [ -f "$rl" ] && case "$crole" in worker|lead|tester|"") true ;; *) false ;; esac; then case "$rid" in *.*) ;; *)
  rp="${rid%-*}"; case "$rp" in *[!0-9]) rp="$rid" ;; esac
  [ "$(bash "$sd/check-contract.sh" --field kind "$cfile" 2>/dev/null | tr -d '\r' || true)" = trivial ] || LC_ALL=C awk -F'\t' -v a="$rid" -v b="$rp" '
    { sub(/\r$/, "") } NR == 1 { sub(/^\357\273\277/, ""); t = 2; r = 3; for (i = 1; i <= NF; i++) { if ($i == "task") ht = i; if ($i == "role") hr = i; if ($i == "date") hd = i }
      if (hr && hd) { t = ht; r = hr; next } } t && $r == "critic" && ($t == a || $t == b) { f = 1 } END { exit !f }' "$rl" ||
    echo "WARN: no row of role critic for task $rid${rp:+$([ "$rp" = "$rid" ] || echo " or $rp")} in $rl - a contract goes to the critic before the tester or the worker starts (CORE §4 step 2), unless PROJECT.md Settings, Critic, is off" ;; esac; fi
# the watch line's cost limit (#831, the header): the round's remainder, else a quarter; budget.cost where none was computed; a tester's quarter
wlim="" wc=""
case "$rno" in "a tester"|"a sub-contract"|"no run log"|"") [ -z "$cfile" ] || [ -n "$rnc" ] ||
  wc="${rest:-$(bash "$sd/check-contract.sh" --field budget.cost "$cfile" 2>/dev/null | tr -d '\r' || true)}" ;; esac
[ -z "$wc" ] || wlim="$(awk -v c="${wc#\$}" -v s="${rsp:-0}" -v k="$rno" 'BEGIN { if (c !~ /^[0-9]*[.]?[0-9]+$/ || c + 0 <= 0) exit
  v = (k == "a tester") ? c / 4 : (k != "") ? c : c - s; if (v <= 0) v = c / 4; printf "%.2f", v }')"
# the lead's go gate (#558, the header): a lead's sub-task starts only after the coordinator's go
gsub="" gw="" gt="" n0="${name%% *}"; case "$n0" in "#"*.*) gsub="named $n0" ;; esac
[ -n "$gsub" ] || case "$report" in "#"*" lead:"*) gsub="reporting to $report" ;; *) ! printf '%s' "$report" | grep -Eq '^#[^ ]* lead r?[0-9]+:' || gsub="reporting to $report" ;; esac
if [ -n "$gsub" ] && [ -z "$asst" ]; then
  case "$go" in *[![:space:]]*) gw="the coordinator's words: $go" ;; esac
  gt="$(git -C "$root" worktree list --porcelain 2>/dev/null | B="branch refs/heads/$base" awk '/^worktree / { w = substr($0, 10) } $0 == ENVIRON["B"] && !f { print w; f = 1 }' || true)"
  gc="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$gw" ] || for gf in ${gt:+"$gt.lead/go.txt"} ${gc:+"$gc.lead/go.txt"}; do
    gl1="$( { grep -m 1 '[^[:space:]]' "$gf" 2>/dev/null || true; } | tr -d '\r')"; [ -z "$gl1" ] || { gw="$gf: $gl1"; break; }
  done
  [ -n "$gw" ] || { echo "refused: a lead's sub-task ($gsub) starts only after the coordinator's go - send the plan, wait for go: its go file ${gt:-<the lead worktree>}.lead/go.txt, or --go \"<the coordinator's words>\" (roles/lead.md step 2)" >&2; exit 1; }
  echo "go gate: $gsub - passed on $gw"
fi
if [ "$crole" = lead ] && { [ -n "$tcommit" ] || [ -n "$ttests" ]; }; then
  echo "refused: a lead's task gets no task-level tester - start the lead without --tester-commit / --tester-tests; its contract has \`tests_first: no - the lead runs the tester per sub-contract\` (roles/lead.md step 3)$rwho" >&2; exit 1
fi
if [ "$crole" = lead ] && [ "$tfyes" = 1 ]; then
  echo "refused: $clabel has tests_first: yes, but a lead's task gets no task-level tester - a lead's contract has \`tests_first: no - the lead runs the tester per sub-contract\`, yes belongs only in its sub-contracts (roles/lead.md step 3)$rwho" >&2; exit 1
fi
if [ "$tfyes" = 1 ] && [ -z "$tcommit" ] && [ -z "$ttests" ]; then
  echo "refused: $clabel has tests_first: yes - start the worker with the tester's tests: --tester-commit <sha> or --tester-tests <path> (CORE §4 step 3)$rwho" >&2; exit 1
fi
if [ -n "$ttests" ]; then
  [ -e "$ttests" ] || { echo "--tester-tests: $ttests does not exist - give the tester's tests file or folder (CORE §4 step 3)" >&2; exit 1; }
  echo "tester's tests: $ttests"
fi
tfull=""
if [ -n "$tcommit" ]; then
  tfull="$(git -C "$root" rev-parse -q --verify "$tcommit^{commit}" 2>/dev/null)" ||
    { echo "--tester-commit: $tcommit is not a commit in $root - give the sha of the tester's commit (CORE §4 step 3)" >&2; exit 1; }
fi

run() { if [ "$dry" = 1 ]; then echo "[dry-run] $*"; else "$@" || { echo "$1 failed" >&2; exit 1; }; fi; }

# no origin (a local-only repository, e.g. a state repository without a remote): the local base branch;
# a base not on origin yet (a lead's integration branch before its first push): the local one too
if [ -n "$asst" ]; then start=""   # no branch, so no base
elif [ -n "$(git -C "$root" config --get remote.origin.url)" ]; then
  # git's first error line goes into the message; a failure other than "no such branch" (2) is retried
  # once: a transient DNS or network error should not stop a start
  lsr() { err="$(git -C "$root" ls-remote -q --exit-code --heads origin "$base" 2>&1 >/dev/null)"; }
  rc=0; lsr || rc=$?
  if [ "$rc" -ne 0 ] && [ "$rc" -ne 2 ]; then
    echo "origin did not answer: retrying once in 3 s"; sleep 3; rc=0; lsr || rc=$?
  fi
  if [ "$rc" -eq 0 ]; then run git -C "$root" fetch -q origin "$base"; start="origin/$base"
  elif [ "$rc" -eq 2 ] && git -C "$root" show-ref -q --verify "refs/heads/$base"; then
    echo "base $base is not on origin yet: the branch starts from the local $base"; start="$base"
  elif [ "$rc" -eq 2 ]; then echo "base $base: not on origin and no local branch - --base takes a branch name (\`main\` or \`origin/main\`), never a commit" >&2; exit 1
  else
    err="$(printf '%s\n' "$err" | tr -d '\r' | grep -v '^ *$' | head -n 1)"
    echo "cannot reach origin to read the base $base: $err" >&2; exit 1
  fi
else start="$base"; fi
# the tester's commit is on the worker's start point (it or an ancestor of it): a reused worktree's HEAD,
# else the existing branch, else the base - still before anything is created
if [ -n "$tfull" ]; then
  if [ -e "$wt/.git" ]; then sp="$(git -C "$wt" rev-parse -q --verify HEAD 2>/dev/null || true)" spl="the worktree's HEAD"
  elif [ "$has_branch" = 1 ]; then sp="refs/heads/$branch" spl="the branch $branch"
  else sp="$start" spl="the base $start"; fi
  tshort="$(printf '%s' "$tfull" | cut -c1-7)"
  [ -n "$sp" ] && git -C "$root" merge-base --is-ancestor "$tfull" "$sp" 2>/dev/null ||
    { echo "--tester-commit: $tcommit is not on the worker's start point ($spl): neither it nor an ancestor of it - the tester's commit goes on the task branch or its base (CORE §4 step 3)" >&2; exit 1; }
  echo "tester's tests: commit $tshort, on $spl"
fi

# The launch text (the first line, the role, the brief) and the way it goes, decided before anything is
# created (#291): up to 24 000 characters on the command line; above it - Windows cuts a command line at
# 32 767, after the worktree and branch exist - in a file beside the kept briefs (pruned with them), and
# the session's first message is a short instruction to read that file
notice=""
if [ -n "$asst" ]; then
  # an assistant: its folder is its memory - it lives on across compactions and restarts from the files there
  first="YOUR FOLDER is $adir/ - you are the assistant \"$aname\": no worktree, no branch. Read $adir/BRIEF.md in full before anything else and keep $adir/NOTES.md as your memory; re-read both after every compaction (a summary loses rules) and after a restart. Write only inside $adir/; never change, commit, push or open a PR in the project."
  grep -Eq '"COORD_PROTECTED_ROOT"[[:space:]]*:[[:space:]]*"[^"]' "$safety" ||
    notice="notice: COORD_PROTECTED_ROOT is not set in $safety: edit tools can reach the working copy (TOOLKIT Safety)"
elif [ "$(fold "$(cd "$from" && pwd -P)")" = "$(fold "$(cd "$root" && pwd -P)")" ]; then
  first="FIRST ACTION, before anything else: use the EnterWorktree tool with path = $wt. Work only inside it; never change files outside it."
  # it starts in the owner's working copy: the guard keeps the edit tools out of it only with
  # COORD_PROTECTED_ROOT in the safety file's env (a notice, not a failure)
  grep -Eq '"COORD_PROTECTED_ROOT"[[:space:]]*:[[:space:]]*"[^"]' "$safety" ||
    notice="notice: COORD_PROTECTED_ROOT is not set in $safety: edit tools can reach the working copy (TOOLKIT Safety)"
else
  # launched outside the repository (its root not trusted): EnterWorktree into another repository's
  # worktree asks for permission and the session would wait, so it works there by absolute path
  first="YOUR WORKING COPY is $wt, a worktree of $root. Work in it by absolute path (git -C $wt ..., files under $wt); do not use EnterWorktree; never change files outside it."
fi
if [ -n "$asst" ]; then first="$first
Questions to: the session named \"$report\" (SendMessage) - only what your folder, the run log and the journal do not hold; if SendMessage is deferred, load it first with ToolSearch (select:SendMessage)."
else first="$first
Report to: the session named \"$report\" (SendMessage) - your report and your questions; if SendMessage is deferred, load it first with ToolSearch (select:SendMessage)."; fi
# the role from the name (#<task> <role>: <title>): a session is not a subagent, so its role file's body
# heads the brief (TOOLKIT Roles) - from this core's roles/, unless the brief already carries it
role="$crole"
rolef="$(dirname "$0")/../roles/$role.md" roletext="" rolemsg=""
if [ -n "$role" ] && [ -f "$rolef" ]; then
  body="$(awk 'NR == 1 && /^---/ { f = 1; next } f && /^---/ { f = 0; next } !f' "$rolef")"
  key="$(printf '%s\n' "$body" | grep -m 1 . || true)"
  if [ -n "$key" ] && tr -d '\r' < "$brief" | grep -F -- "$key" >/dev/null; then rolemsg="role $role: already in the brief"   # no -q: grep reads the whole brief (#930, as the branch list)
  else roletext="$body"; rolemsg="role $role: roles/$role.md heads the brief"; fi
fi
# a lead's notes (sub-contracts, briefs, run notes, the tester's test copies, evidence) live beside its
# worktree, in <worktree>.lead/, where the project's own checks (test runners, linters) never read them (#310)
notes=""
if [ "$role" = lead ]; then
  notes="$wt.lead"
  # never a git working copy (a registered worktree, or a folder holding a .git entry): its files would be
  # mixed with the notes and lost at the cleanup - refused before anything is created
  nwc=""
  [ -e "$notes/.git" ] && nwc=1
  nc="$(fold "$notes")" np=""
  [ -d "$notes" ] && np="$(cd -P -- "$notes" 2>/dev/null && pwd -P)"
  command -v cygpath >/dev/null 2>&1 && { nc="$(fold "$(cygpath -m "$notes")")"; [ -z "$np" ] || np="$(cygpath -m "$np")"; }
  [ -z "$np" ] || np="$(fold "$np")"
  while IFS= read -r l; do
    case "$l" in "worktree "*) x="$(fold "${l#worktree }")"
      { [ "$x" = "$nc" ] || { [ -n "$np" ] && [ "$x" = "$np" ]; }; } && nwc=1 ;; esac
  done <<EOF
$(git -C "$root" worktree list --porcelain 2>/dev/null | tr -d '\r')
EOF
  [ -z "$nwc" ] || { echo "refused: the lead's notes path $notes is a git working copy (a worktree or a folder holding .git) - a notes folder never is one; move that worktree away or start the lead on another branch" >&2; exit 1; }
  # the one exception to "never change files outside it", right after the first line
  nl='
'
  first="${first%%"$nl"*}
Your notes folder: $notes - the one exception to \"never change files outside it\": beside your worktree, never inside it; your sub-contracts, briefs, run notes, the tester's test copies and evidence go there, each composed with the Write tool under your job temp folder and placed by a plain cp or mv, one line appended by printf; never Write, Edit or NotebookEdit into it: the worktree isolation refuses them outside the worktree, and a heredoc may be refused when its text holds a git command (roles/lead.md step 2).
${first#*"$nl"}"
fi
# the contract as a file for the session's check-bounds (#745): the queue's copy (#387), else one in <config>/coordinator/briefs/
bd="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/coordinator/briefs"
bd="$(winp "$bd")"
cto="" cdo="copy the contract to" cdid="contract copied for the merge queue:"
if [ -n "$cfile" ] && case "$crole" in worker|lead|"") [ -n "$(bash "$sd/check-contract.sh" --field bounds "$cfile" 2>/dev/null | tr -d '\r')" ] ||
    [ "$(bash "$sd/check-bounds.sh" --parse "$cfile" 2>/dev/null | tr -d '\r' | sed -n 's#^//t ##p')" = none ] ;; *) false ;; esac; then   # #927: `touches: [none]`, in any spelling
  cto="$sdir/briefs/$(printf '%s' "$branch" | tr / -)-contract.md"
  [ -d "$sdir/briefs" ] || { cto="$bd/contract-$(printf '%s' "$branch" | tr -c 'A-Za-z0-9._-' '-')-$(date +%Y%m%d-%H%M%S)-$$.md"; cdo="write the contract for check-bounds to" cdid="contract written for check-bounds:"; }
  first="$first
The contract as a file - run check-bounds on it, write no copy of your own: $cto"
fi
full="$first

${roletext:+$roletext

}$(LC_ALL=C sed "1s/^$(printf '\357\273\277')//" "$brief")"
ctext=""; [ -z "$cadd$kadd" ] || ctext="

The contract of this task, whole (start-worker added it: your brief does not hold it):

$(LC_ALL=C sed "1s/^$(printf '\357\273\277')//" "$contract" | tr -d '\r')"
[ -z "$cadd" ] || full="$full$ctext"
# characters, not bytes, in any locale: UTF-8 continuation bytes are not counted
nchars="$(printf '%s' "$full" | LC_ALL=C tr -d '\200-\277' | wc -c | tr -d ' ')"
lfile=""
[ "$nchars" -le 24000 ] || lfile="$bd/launch-$(printf '%s' "${branch:-assistant-$aname}" | tr -c 'A-Za-z0-9._-' '-')-$(date +%Y%m%d-%H%M%S)-$$.md"

# The worktrees' folder stays out of its repository's git, like coordinator/ (INIT 3.4): a line in the
# local .git/info/exclude, never .gitignore - nothing the project's history, its team or a client sees.
wroot="${wtroot:-$root/.claude/worktrees}"
if [ -n "$asst" ]; then :   # an assistant creates nothing: no worktree, no exclude line
elif [ "$dry" = 1 ]; then
  echo "[dry-run] keep $wroot out of its repository's git (.git/info/exclude)"
else
  mkdir -p "$wroot"
  if prefix="$(git -C "$wroot" rev-parse --show-prefix 2>/dev/null)" && [ -n "$prefix" ] &&
     ! git -C "$wroot" check-ignore -q x; then
    common="$(git -C "$wroot" rev-parse --path-format=absolute --git-common-dir)"
    ex="$common/info/exclude"; mkdir -p "$common/info"
    # a file without a final newline would glue the new line to its last one (e.g. coordinator/)
    [ -s "$ex" ] && [ -n "$(tail -c 1 "$ex")" ] && printf '\n' >> "$ex"
    printf '/%s\n' "$prefix" >> "$ex" &&
      echo "added /$prefix to the repository's .git/info/exclude"
  fi
fi
# The coordinator's own state repository (<root>/coordinator, INIT 3.4) never shows in the project's git
# either: a project that got `git init` after coordinator/ existed has no line for it yet
if [ -z "$asst" ] && [ -e "$root/coordinator/.git" ] && ! git -C "$root" check-ignore -q coordinator/; then
  if [ "$dry" = 1 ]; then echo "[dry-run] add /coordinator/ to the repository's .git/info/exclude"
  else
    common="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)"
    ex="$common/info/exclude"; mkdir -p "$common/info"
    [ -s "$ex" ] && [ -n "$(tail -c 1 "$ex")" ] && printf '\n' >> "$ex"
    printf '/coordinator/\n' >> "$ex" &&
      echo "added /coordinator/ to the repository's .git/info/exclude"
  fi
fi
# An older lead kept its sub-contracts, briefs and run notes in <its worktree>/.lead/ (now beside it, #310),
# never committed: one line, which info/exclude applies to every worktree of the repository
if [ -z "$asst" ] && ! git -C "$root" check-ignore -q .lead/x; then
  if [ "$dry" = 1 ]; then echo "[dry-run] add /.lead/ to the repository's .git/info/exclude"
  else
    common="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)"
    ex="$common/info/exclude"; mkdir -p "$common/info"
    [ -s "$ex" ] && [ -n "$(tail -c 1 "$ex")" ] && printf '\n' >> "$ex"
    printf '/.lead/\n' >> "$ex" &&
      echo "added /.lead/ to the repository's .git/info/exclude"
  fi
fi

if [ -n "$asst" ]; then made="nothing (an assistant has no worktree or branch)"
elif [ -d "$wt" ]; then
  # only a worktree of this repository is reused; a stale folder there is refused, never entered
  wtop="$(git -C "$wt" rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$wtop" ] && [ "$(fold "$(cd "$wtop" && pwd -P)")" = "$(fold "$(cd "$wt" && pwd -P)")" ] &&
    [ "$(git -C "$wt" rev-parse --path-format=absolute --git-common-dir)" = "$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)" ] ||
    { echo "$wt exists but is not a worktree of $root: remove or rename it first" >&2; exit 1; }
  # and only with this branch checked out (a folder in another letter case is the same folder)
  cur="$(git -C "$wt" symbolic-ref --short -q HEAD || true)"
  [ "$cur" = "$branch" ] || { echo "$wt has ${cur:-a detached HEAD} checked out, not $branch" >&2; exit 1; }
  echo "reusing worktree $wt"
  made="nothing new (the worktree $wt was reused)"
else
  if [ "$has_branch" = 1 ]; then made="the worktree $wt (on the existing branch $branch)"
  else made="the worktree $wt and the branch $branch"; fi
  # with a tester's commit, git's own "HEAD is now at <sha>" is left out: the line above names the commit
  wq=(); [ -z "$tfull" ] || wq=(-q)
  if [ "$has_branch" = 1 ]; then run git -C "$root" worktree add ${wq[@]+"${wq[@]}"} "$wt" "$branch"
  else run git -C "$root" worktree add ${wq[@]+"${wq[@]}"} --no-track -b "$branch" "$wt" "$start"; fi
fi

# the lead's notes folder beside its worktree: made once, an existing one kept as it is
if [ -n "$notes" ]; then
  if [ "$dry" = 1 ]; then echo "[dry-run] create the notes folder $notes"
  elif [ -d "$notes" ]; then echo "notes folder: $notes (kept)"
  else
    mkdir -p "$notes" ||
      { echo "cannot create the notes folder $notes. Created: $made - clean it with cleanup-worker (--worktree $wt), or start again with the same branch" >&2; exit 1; }
    echo "notes folder: $notes"
  fi
fi
# the contract's copy, named above (#387, #745, the header)
if [ -n "$cto" ]; then
  # #864: the globs of the copy's bounds (every `bounds:` block) that the new contract lacks: a round's own bounds never replace the whole PR's (CONTRACT.md, #840)
  clack=""; [ ! -f "$cto" ] || clack="$(awk '{ sub(/\r$/, "") } FNR == 1 { on = 0 } /^[ \t]*[a-z_]+:/ { on = /^[ \t]*bounds:/; next }
    on && $1 == "-" && $3 ~ /^[0-9]+$/ { g = $2; gsub(/^["\047]|["\047]$/, "", g); if (FNR == NR) have[g] = 1; else if (!(g in have) && !said[g]++) printf " %s", g }' "$cfile" "$cto")"
  if [ -n "$clack" ]; then echo "$([ "$dry" != 1 ] || echo '[dry-run] ')contract copy kept for the merge queue: $cto - the new contract lacks its bound globs$clack, and a later contract states the whole PR's bounds (CONTRACT.md): nothing written; the queue and check-bounds read the kept copy; to replace it on purpose, edit or remove the copy first"
  elif [ "$dry" = 1 ]; then echo "[dry-run] $cdo $cto"
  else
    # read first: --contract may be the copy itself, in any spelling (the x keeps the last line breaks through $(...))
    cbytes="$(cat "$cfile" && printf x)" && mkdir -p "$(dirname "$cto")" && printf '%s' "${cbytes%x}" > "$cto" ||
      { echo "cannot copy the contract to $cto. Created: $made - clean it with cleanup-worker (--worktree $wt), or start again with the same branch" >&2; exit 1; }
    echo "$cdid $cto"
  fi
fi
[ -z "$ctmp" ] || { rm -f "$ctmp"; trap - EXIT HUP INT TERM; }
[ -z "$notice" ] || echo "$notice"
if [ -n "$runs" ] && [ -z "$state" ]; then rd="$(winp "$(cd "$(dirname "$runs")" && pwd -P)")"   # #882: a run log outside --repo's folder (real paths, one form)
  case "$(fold "$rd")/" in "$(fold "$(winp "$(cd "$root" && pwd -P)")")/"*) ;; *) echo "another repository of one project: add --state $rd, and use it in merge-queue and cleanup-worker too (TOOLKIT, several repositories)" ;; esac; fi
[ -z "$rolemsg" ] || echo "$rolemsg"
# conflict foresight (CORE §4a, #242): the open PRs changing what the brief's `touches` names (none: --contract's, #514) - inline
# `touches: [a, b]` or a block list (`touches:` then one `- a` per line, as check-contract takes it, #258) -,
# printed for the coordinator, never a stop - for a worker or a lead (gh missing or failing: a notice)
case "$role" in worker|lead|"")
  # a comment needs a blank before it (docs/c#.md is a path); blank and comment lines inside the list are skipped
  tch() { tr -d '\r' < "$1" | awk '
    !on && /^[ \t]*touches:/ { s = $0; sub(/^[ \t]*touches:[ \t]*/, "", s); sub(/[ \t]+#.*$/, "", s); sub(/^#.*$/, "", s)
      # only the outer pair goes: [ ] inside an item stay (#747)
      if (sub(/^\[/, "", s)) { t = s; u = s; if (gsub(/\]/, "", t) > gsub(/\[/, "", u)) sub(/\][^]]*$/, "", s); print s; exit }
      if (s == "") { on = 1; next }
      exit }
    on && /^[ \t]*(#.*)?$/ { next }
    on && /^[ \t]*-[ \t]/ { s = $0; sub(/^[ \t]*-[ \t]*/, "", s); sub(/[ \t]+#.*$/, "", s); out = out (out == "" ? "" : ",") s; next }
    on { exit }
    END { if (on) print out }'; }
  tl="$(tch "$brief")"; [ -n "$(printf '%s' "$tl" | tr -d ' ,')" ] || [ -z "$contract" ] || tl="$(tch "$contract")"
  if [ -z "$(printf '%s' "$tl" | tr -d ' ,')" ]; then
    echo "foresight: no touches in the brief - check the open PRs against the task yourself (CORE §4a)"
  else
    ta=(); set -f; oifs="$IFS"; IFS=','
    for t in $tl; do t="$(printf '%s' "$t" | sed "s/^[[:space:]\"']*//; s/[[:space:]\"']*\$//")"; [ -z "$t" ] || ta+=(--touches "$t"); done
    IFS="$oifs"; set +f
    mq="$(cd "$(dirname "$0")" && pwd)/merge-queue.sh"
    if fo="$(cd "$root" && bash "$mq" status ${ta[@]+"${ta[@]}"} 2>&1)"; then
      printf '%s\n' "$fo" | grep -E '^(TOUCHES|merge-queue status:)' | sed 's/^/foresight: /' || true
    # gh cannot read the origin's PRs (not on GitHub, gh missing or failing, #673): one line, not gh's error
    elif printf '%s\n' "$fo" | head -n 1 | grep -q '^gh[ :]'; then
      echo "foresight: merge-queue status skipped - gh cannot read this origin's pull requests; check the open PRs by hand (CORE §4a)"
    else echo "foresight: merge-queue status failed - check the open PRs against the task yourself (CORE §4a): $(printf '%s\n' "$fo" | head -n 1)"; fi
  fi ;;
esac
# the task's earlier finished sessions (#521): a finished one is listed with its launch folder only (measured), so it is
# the task's when the brief kept by its sessionId names this worktree, else (no brief kept) by its name `#<id> ` or `#<id>.`;
# removed only with its run row (runs check), never another project's, a running or waiting one; a failure: one line
case "$role" in tester|worker|lead) tid="$(printf '%s' "$name" | sed -n 's/^#\([^ .]*\).*/\1/p')"
  if [ "$dry" = 1 ]; then echo "[dry-run] the task's earlier finished sessions with a run row would be removed (claude rm)"
  elif ! al="$(claude agents --json --all 2>/dev/null </dev/null)"; then echo "earlier sessions: the listing failed - none removed"
  else rts="$(cd "$root" && pwd -P; pwd -W 2>/dev/null || true)" ms=""
    while IFS="$(printf '\t')" read -r xid xsid xcwd xnm; do
      xc="$(printf '%s' "$xcwd" | sed 's|\\\\*|/|g; s|/*$||')" in=""; [ ! -d "$xc" ] || xc="$(cd "$xc" && pwd -P)"; xc="$(printf '%s' "$xc" | tr 'A-Z' 'a-z')"
      while IFS= read -r r; do r="$(printf '%s' "$r" | tr 'A-Z' 'a-z')"; case "$xc" in "$r"|"$r"/*) in=1 ;; esac; done <<< "$(printf '%s\n%s' "$root" "$rts")"
      [ -n "$in" ] || continue
      if [ -f "$bd/$xsid.md" ]; then head -n 1 "$bd/$xsid.md" | grep -F -e "/$branch. " -e "/$branch, " >/dev/null || continue
      else case "$xnm" in "#$tid "*|"#$tid."*) [ -n "$tid" ] || continue ;; *) continue ;; esac; fi
      [ -n "$ms" ] || ms="$(bash "$sd/runs.sh" check --log "$rl" --root "$root" 2>&1 </dev/null)" ||
        { echo "earlier sessions: runs check failed - none removed: $(printf '%s\n' "$ms" | head -n 1)"; break; }
      if printf '%s\n' "$ms" | grep -F "MISSING $xid " >/dev/null; then echo "earlier session $xid ($xnm) kept: no run row - write it first (scripts/runs add --log $rl --session $xid ..., CORE §7), then claude rm $xid"
      elif claude rm "$xid" >/dev/null 2>&1 </dev/null; then echo "removed the earlier session $xid ($xnm): finished, its run row written"
      else echo "earlier session $xid ($xnm): claude rm failed - remove it by hand"; fi
    done <<< "$(printf '%s' "$al" | bash "$sd/agents-list.sh" --from - 2>/dev/null | awk -F'\t' '{ for (i = 1; i <= 7; i++) if ($i == "-") $i = "" }
      $1 != "" && ($4 == "done" || $4 == "stopped" || $4 == "failed") && $3 == "" { print $1 "\t" $2 "\t" $6 "\t" $5 }')"
  fi ;;
esac
bgid=""
if [ "$dry" = 1 ]; then
  [ -z "$lfile" ] || echo "[dry-run] brief through a file: $nchars characters of launch text, over 24000 - it would go to $lfile and the first message would point to it"
  if [ -n "$asst" ]; then where="the folder $adir/, questions to \"$report\""; else where="working copy $wt, report to \"$report\""; fi
  echo "[dry-run] (cd $from && claude --bg --name \"$name\" --model $model${effort:+ --effort $effort} --permission-mode $mode --settings $safety <$where, ${roletext:+the role, }then the brief>)"
else
  msg="$full"
  if [ -n "$lfile" ]; then
    mkdir -p "$bd" && printf '%s\n' "$full" > "$lfile" ||
      { echo "launch not started: cannot write the brief file $lfile. Created: $made - clean it with cleanup-worker (--worktree $wt), or start again with the same branch" >&2; exit 1; }
    msg="Your brief is too long for the command line ($nchars characters), so it is in the file \"$lfile\". Before anything else, read that whole file with the Read tool (in parts with offset and limit if a read is cut short), then follow it as your brief: it holds your first action, your report address, your role and your task."
    echo "brief through a file: $nchars characters of launch text, over 24000 - the session's first message points to $lfile"
  fi
  # a launch that fails leaves the worktree and branch: say so, and how to clean them
  # the launch output is read for its id (`backgrounded · <id> · <name>`), then printed as it came
  # (its stderr through a file too: a process it leaves running must not hold the pipe start-worker.ps1 reads, #770)
  bgo="$(mktemp "${TMPDIR:-/tmp}/start-worker-bg.XXXXXX")"
  lrc=0; ( cd "$from" && claude --bg --name "$name" --model "$model" ${eff[@]+"${eff[@]}"} --permission-mode "$mode" --settings "$safety" "$msg" ) > "$bgo" 2> "$bgo.err" || lrc=$?
  # #864: claude refused the folder as not trusted (TOOLKIT *Directory and trust*): one more line after launch failed names the owner's step; trust is never automated (CORE §1.9)
  ntr=""; ! grep -qi 'not trusted' "$bgo" "$bgo.err" || ntr=$'\n'"the folder $from is not trusted: the owner opens claude there once (cd \"$from\" && claude), accepts the trust prompt and exits it; then start again"
  cat "$bgo"; cat "$bgo.err" >&2; bgid="$(tr -d '\r' < "$bgo" | sed -n 's/.*backgrounded[^0-9A-Za-z]*\([0-9A-Za-z][0-9A-Za-z-]*\).*/\1/p' | head -n 1)"; rm -f "$bgo" "$bgo.err"
  [ "$lrc" = 0 ] ||
    { [ -z "$lfile" ] || rm -f "$lfile"
      if [ -n "$asst" ]; then echo "launch failed: claude --bg did not start the session. Created: $made - start again$ntr" >&2; exit 1; fi
      echo "launch failed: claude --bg did not start the session. Created: $made - clean it with cleanup-worker (--worktree $wt), or start again with the same branch$ntr" >&2; exit 1; }
  # wait (up to 20 s) until the new session is listed, so the next step does not race it
  i=0
  # the listing as agents-list.sh reads it (#706): the name unescaped in its fifth column; named() its sessions of this name
  named() { bash "$sd/agents-list.sh" 2>/dev/null | N="$name" awk -F'\t' '$5 == ENVIRON["N"]'; }
  while [ "$i" -lt 20 ]; do
    [ -z "$(named)" ] || break
    i=$((i + 1)); sleep 1
  done
  [ "$i" -lt 20 ] || echo "not listed after 20 s: if the next step does not find the session, retry it in a few seconds" >&2
  # the brief as sent, kept by the session's id: hooks/after-compact.sh points the session back to it after
  # a compaction (a summary loses rules); briefs older than 14 days are pruned
  sid="$(named | awk -F'\t' '$2 ~ /^[0-9a-fA-F-]+$/ { s = $2 } END { print s }')" || sid=""   # a session never listed: none found, the start goes on (#370)
  if [ -n "$sid" ]; then
    mkdir -p "$bd" && printf '%s\n' "$full${kadd:+$ctext}" > "$bd/$sid.md" && echo "brief kept for after a compaction: $bd/$sid.md"
    find "$bd" -name '*.md' -type f -mtime +14 -exec rm -f {} + 2>/dev/null || true
  else echo "no sessionId in the listing: the brief is not kept for after a compaction" >&2; fi
  if [ -n "$asst" ]; then
    echo "attach: claude attach \"$name\""
    [ -z "$bgid" ] || echo "attach: claude attach $bgid"
  fi
fi
if [ -n "$asst" ]; then echo "subscribe: SendMessage(to: \"$name\", notify_when_idle: true)"
else
  lead=""; [ "$role" != lead ] || lead=1   # a lead's entry is `<id> @120` (CORE section 4, Control; roles/lead.md)
  case "$role" in tester|worker|lead)
    bn="$(printf '%s' "$name" | sed -n 's/^#\([0-9][0-9]*\).*/\1/p')"
    echo "board: move issue #${bn:-<n>} to In Progress on the board, by the project's words (PROJECT.md) where it has none" ;;
  esac
  echo "watch: keep one scripts/watch-sessions running on coordinator/watch.txt (a lead: its notes folder's watch.txt; CORE section 4, Control) and add this one line to the list: ${bgid:-$name}${lead:+ @120}${wlim:+ \$$wlim}"; fi
