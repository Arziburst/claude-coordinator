#!/usr/bin/env bash
# Checks of start-worker and cleanup-worker against temporary repositories, with stub `claude` and `gh`
# commands on PATH (the real claude is never called).
#   tests/workers/run.sh sh                    # the .sh scripts, with the bash running this file (Git Bash on Windows)
# start-worker.ps1 and cleanup-worker.ps1 are thin shims over them (#705): tests/check-shims/run.sh.
# Exit 1 if any check fails.
# Access point of the `watch:` checks (#365): a started session's short id is the one the launch prints,
# `backgrounded · <id> · <name>` (the stub below prints it; start-worker already reads that line); a dry run
# has no id yet, so its line holds the session's name.
# Access points of the round and money gate (#381): --owner-ok <the owner's words>; the log
# is <repo>/coordinator/RUNS.tsv, columns by its header. For the contract's id (--contract, or the contract in the
# brief): rounds = its worker rows + the session starting; today's numbers are `round <n>`, `task <id>`, `spent <sum, two decimals>
# against estimate <budget.cost as written>` and `API list price`. Its rows of every role (a subagent's own_cost too) summing to at least
# three times budget.cost: refused whatever the round, exit 1, before the [dry-run] lines, one line `refused: <today's numbers> - three
# times the estimate needs the owner's word, for this task and up to a named amount: --owner-ok <the owner's words> (CORE §4 step 5)`,
# then the clause on a new part and the role tail. Under three times, round 3 or later or at least twice budget.cost (#886): the start
# goes on, one line `round gate: <today's numbers> - the coordinator's own decision (under 3x): journal it`. No estimate (no contract,
# no budget.cost): round 3 or later is refused, `... - a third round with no estimate needs the owner's word: --owner-ok <the owner's
# words> (CORE §4 step 5)`. A cell without a number (`in <parent>`) adds nothing; another task's rows (5010 is not 501) neither.
# Words of blanks only are no words: refused the same. With --owner-ok the start goes on and one line holds the words, `round gate: <today's numbers> - passed on the owner's words: <words>`. No log, a lead's sub-contract (an id `<task>.<n>`,
# roles/lead.md step 2) or an assistant: no gate, exactly one line starting `round gate: `.
# Access point of the contract's copy (#387): a start of a worker or a lead whose contract (--contract or in the brief) has `bounds:`, or `touches: [none]` in any spelling (#927), leaves
# <repo>/coordinator/briefs/<branch, / as ->-contract.md; exactly one output line names that file name, a dry run's too (which writes nothing).
# Access point of the state folder (#613): --state <folder>, start-worker and merge-queue alike - the coordinator's state folder, default
# <repo>/coordinator: the run log's default is <state>/RUNS.tsv, the contract's copy goes to and is read from <state>/briefs/, an assistant's folder is
# <state>/assistants/<name>; a --state that is not a folder: exit 1, one line naming it. Without it: as before.
# WK_PART=<k>/<n> (#405): the k-th of n parts of the sections (a section: from a line starting `# --- ` to the next; section i in part
# (i - 1) mod n + 1, so a new section lands in one part by itself); the set-up above the first section runs in every part, the summary
# names the part. WK_LIST=1: that part's section lines, nothing run. What a section needs from another one is made in the set-up.
set -u
[ $# -eq 1 ] && [ "$1" = sh ] || { sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 2; }
kind=sh; shift
pk=1; pn=1
case "${WK_PART:-}" in '') ;; [0-9]*/[0-9]*) case "$WK_PART" in *[!0-9/]*|*/*/*) pk=0 ;; *) pk="${WK_PART%/*}"; pn="${WK_PART#*/}" ;; esac ;; *) pk=0 ;; esac
{ [ "$pk" -ge 1 ] && [ "$pn" -ge "$pk" ]; } 2>/dev/null || { echo "WK_PART: expected <k>/<n> with 1 <= k <= n, got ${WK_PART:-}" >&2; exit 2; }
[ "${WK_LIST:-}" != 1 ] || { LC_ALL=C awk -v k="$pk" -v n="$pn" '{ sub(/\r$/, "") } /^# --- / { if (i++ % n == k - 1) print }' "$0"; exit; }
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
command -v cygpath >/dev/null 2>&1 && core="$(cygpath -m "$core")"

# stubs: claude logs its arguments; gh prints $STUB_HEADS (merged PR heads) or fails with $STUB_GH_RC
# gh for the task row (#784): $STUB_PRS, a file of `<branch> <sha> <n>` lines, answers `pr list --head <branch> --state merged` per branch in place
# of $STUB_HEADS; a line `<sha> <n>` is cut as the --json fields ask; $STUB_PRVIEW, a file, answers `pr view`; $STUB_PRLIST_RC / $STUB_PRVIEW_RC fail them
mkdir -p "$tmp/bin"
cat > "$tmp/bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_LOG"
# --bg: remember the folder and the session name; agents --json: list the names started so far, then
# the sessions of $STUB_LOG.sessions (`<id> <sessionId> <state> <name>` per line, pretty-printed as the
# real listing; a `done` one with --all only), each with the working folder $STUB_LOG.sessions.cwd gives
# it (`<id><tab><cwd>` per line; none: no cwd field)
S="$STUB_LOG.sessions"
if [ "${1:-}" = --bg ]; then printf 'cwd %s\n' "$(pwd -P)" >> "$STUB_LOG"; printf '%s\n' "$3" >> "$STUB_LOG.names"
  # the session's first message (the last argument) as received, alone; $STUB_BG_RC: the launch fails (#291), its error text $STUB_BG_ERR (#864)
  printf '%s' "${!#}" > "$STUB_LOG.arg"
  # $STUB_BG_OUT: a line of the failed launch on stdout; $STUB_BG_NOISE: that many more lines on stderr, after the error text (#864, round 2)
  [ "${STUB_BG_RC:-0}" = 0 ] || { [ -z "${STUB_BG_OUT:-}" ] || echo "$STUB_BG_OUT"; echo "${STUB_BG_ERR:-stub claude: launch failed}" >&2
    [ -z "${STUB_BG_NOISE:-}" ] || awk -v n="$STUB_BG_NOISE" 'BEGIN { for (i = 0; i < n; i++) print "stub claude noise: a line of the failed launch that says nothing of the folder ......" }' >&2; exit "$STUB_BG_RC"; }
  # the launch's line with the short id, one per start (stub_id below gives the last one)
  printf 'backgrounded · b9%06d · %s\n' "$(wc -l < "$STUB_LOG.names" | tr -d ' ')" "$3"
fi
if [ "${1:-}" = agents ]; then
  [ -z "${STUB_NOLIST:-}" ] || { echo '[]'; exit 0; }   # $STUB_NOLIST: the listing never has the started session (#370)
  [ -z "${STUB_LIST_FAIL:-}" ] || [ "${3:-}" != --all ] || { echo "stub claude: listing failed" >&2; exit 1; }   # #521: only the --all listing fails
  all=""; case " $* " in *" --all "*) all=1 ;; esac
  a="$(sed 's/\\/\\\\/g; s/"/\\"/g' "$STUB_LOG.names" 2>/dev/null | awk '{ printf "{\"name\":\"%s\",\"sessionId\":\"5e550000-0000-4000-8000-%012d\"}\n", $0, NR }' | paste -sd, -)"
  [ -f "$S" ] || : > "$S"; [ -f "$S.cwd" ] || : > "$S.cwd"
  b="$(awk -v all="$all" 'FILENAME == ARGV[1] { k = index($0, "\t"); if (k) cw[substr($0, 1, k - 1)] = substr($0, k + 1); next }
    $3 != "done" || all { n = $0; sub(/^[^ ]+ [^ ]+ [^ ]+ /, "", n); w = cw[$1]; gsub(/\\/, "\\\\", w)
    st = $3; x = sub(/\+status$/, "", st) ? ",\n    \"status\": \"busy\"" : ""   # #621: a state `<state>+status` is listed with a status field (a live session)
    printf "%s{\n    \"id\": \"%s\",\n%s    \"sessionId\": \"%s\",\n    \"name\": \"%s\",\n    \"state\": \"%s\"%s\n  }", (m++ ? ",\n  " : ""), $1, (w == "" ? "" : "    \"cwd\": \"" w "\",\n"), $2, n, st, x }' "$S.cwd" "$S" 2>/dev/null)"
  printf '[%s%s%s]\n' "$a" "$([ -n "$a" ] && [ -n "$b" ] && echo ,)" "$b"
fi
# stop / rm: as Claude Code 2.1.296 - the short job id only, a full sessionId is no job; rm fails with
# $STUB_RM_FAIL and keeps the session listed; a stopped (done) session refuses the stop
if [ "${1:-}" = stop ] || [ "${1:-}" = rm ]; then
  st="$(awk -v i="$2" '$1 == i { print $3; exit }' "$S" 2>/dev/null)"
  [ -n "$st" ] || { echo "No job matching '$2'. Run claude agents to list jobs." >&2; exit 1; }
  if [ "$1" = stop ]; then
    [ "$st" = done ] && { echo "$2 is not running" >&2; exit 1; }
    awk -v i="$2" '$1 == i { $3 = "done" } { print }' "$S" > "$S.new" && mv "$S.new" "$S"; echo "stopped $2"
    # $STUB_STOP_COMMIT: the stopping session makes one last commit in that worktree (#257)
    [ -z "${STUB_STOP_COMMIT:-}" ] || git -C "$STUB_STOP_COMMIT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m late
  else
    [ -n "${STUB_RM_FAIL:-}" ] && { echo "$STUB_RM_FAIL" >&2; exit 1; }
    awk -v i="$2" '$1 != i' "$S" > "$S.new" && mv "$S.new" "$S"; echo "removed $2"
  fi
fi
exit 0
EOF
cat > "$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ -z "${STUB_GH_LOG:-}" ] || echo "$*" >> "$STUB_GH_LOG"
[ "${STUB_GH_RC:-0}" = 0 ] || { [ -z "${STUB_GH_ERR:-}" ] || echo "$STUB_GH_ERR" >&2; exit "$STUB_GH_RC"; }
if [ "${1:-} ${2:-}" = "pr view" ] && [ -n "${STUB_PRVIEW:-}" ]; then
  [ "${STUB_PRVIEW_RC:-0}" = 0 ] || { echo "stub gh: pr view failed" >&2; exit "$STUB_PRVIEW_RC"; }
  cat "$STUB_PRVIEW"; exit 0
fi
out="${STUB_HEADS:-}"
if [ "${1:-} ${2:-}" = "pr list" ]; then
  [ "${STUB_PRLIST_RC:-0}" = 0 ] || { echo "stub gh: pr list failed" >&2; exit "$STUB_PRLIST_RC"; }
  if [ -n "${STUB_PRS:-}" ]; then
    b=""; prev=""; for a in "$@"; do [ "$prev" != --head ] || b="$a"; prev="$a"; done
    out=""; case " $* " in *" --state merged "*) out="$(awk -v b="$b" '$1 == b { print $2, $3 }' "$STUB_PRS")" ;; esac
  fi
  case " $* " in
    *" --json headRefOid "*) out="$(printf '%s\n' "$out" | awk '{ print $1 }')" ;;
    *" --json number "*) out="$(printf '%s\n' "$out" | awk '{ print $NF }')" ;;
  esac
fi
[ -n "$out" ] && printf '%s\n' "$out"
exit 0
EOF
chmod +x "$tmp/bin/claude" "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH" STUB_LOG="$tmp/claude.log" CLAUDE_CONFIG_DIR="$tmp/cfg"   # start-worker keeps briefs under it
: > "$STUB_LOG"

g() { git -c user.email=t@t -c user.name=t "$@"; }
git init -q --bare "$tmp/remote.git"
git init -q -b main "$tmp/repo" && g -C "$tmp/repo" commit -q --allow-empty -m init
git -C "$tmp/repo" remote add origin "$tmp/remote.git" && git -C "$tmp/repo" push -q origin main 2>/dev/null
printf 'Fix the thing.\nSecond line "quoted".\n' > "$tmp/brief.md"
sed "s#/ABSOLUTE/PATH#$core#g" "$core/settings.example.json" > "$tmp/safety.json"
grep -q "$core/scripts/hooks/safety-guard" "$tmp/safety.json" || { echo "FAIL: could not point the safety settings at $core"; exit 1; }
# #613: start-worker runs the guard's self-test with the file's env, so its protected root is a folder here: the test repository
proot="$(cygpath -m "$tmp/repo" 2>/dev/null || printf '%s' "$tmp/repo")"
sed "s#/ABSOLUTE/PROJECT#$proot#" "$tmp/safety.json" > "$tmp/safety.fill" && mv "$tmp/safety.fill" "$tmp/safety.json"

start() { bash "$core/scripts/start-worker.sh" "$@"; }
cleanup() { bash "$core/scripts/cleanup-worker.sh" "$@"; }
in_dir() { local d="$1"; shift; (cd "$d" && "$@"); }
fail=0; n=0
check() {   # check <expected exit> <description> -- command...
  local want="$1" what="$2" out rc; shift 3
  n=$((n + 1))
  out="$("$@" 2>&1)"; rc=$?
  [ "$rc" = "$want" ] || { echo "FAIL ($what): expected exit $want, got $rc"; printf '%s\n' "$out" | sed 's/^/    /'; fail=1; }
  LAST="$out"; LRC=$rc
}
expect_in() { case "$LAST" in *"$1"*) ;; *) echo "FAIL: output lacks '$1'"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac; }
S=(--repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/brief.md" --safety "$tmp/safety.json" --report-to "Core lead")
stub_id() { printf 'b9%06d' "$(wc -l < "$STUB_LOG.names" | tr -d ' ')"; }   # the short id the stub printed last
# expect_watch <what the line holds>: the output ends with the one `watch:` line, which holds that, the list and
# the watcher, and has no `subscribe:` line (#365, CORE section 4, Control)
expect_watch() {
  local o l x; o="$(printf '%s\n' "$LAST" | tr -d '\r')"; l="$(printf '%s\n' "$o" | sed -n '$p')"
  case "$l" in watch:*) ;; *) echo "FAIL: the output does not end with a watch: line"; printf '%s\n' "$o" | sed 's/^/    /'; fail=1 ;; esac
  [ "$(printf '%s\n' "$o" | grep -c '^watch:')" = 1 ] || { echo "FAIL: not exactly one watch: line"; printf '%s\n' "$o" | sed 's/^/    /'; fail=1; }
  for x in "$1" coordinator/watch.txt scripts/watch-sessions; do
    case "$l" in *"$x"*) ;; *) echo "FAIL: the watch: line lacks '$x': $l"; fail=1 ;; esac
  done
  case "$o" in *subscribe:*) echo "FAIL: a subscribe: line beside the watch list"; printf '%s\n' "$o" | sed 's/^/    /'; fail=1 ;; esac
}
# expect_no_line <prefix>: no line of the output begins with it
expect_no_line() { printf '%s\n' "$LAST" | grep -q "^$1" && { echo "FAIL: a $1 line in the output"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }; }
# shared by the sections below (#405: a part runs this set-up, then its own sections only): what more than one section needs - folders,
# arrays, fixture contracts and briefs, repositories, the start counter of the agreement guard, functions - is made here, once
mkdir -p "$tmp/launch" "$tmp/other" "$tmp/repo-old"
mtmp="$(cygpath -m "$tmp" 2>/dev/null || printf '%s' "$tmp")"
# core_copy <from>... <to>/: a copy of the core's folders as real files (-L): a layout whose scripts/ or roles/ is a symlink would give a link,
# and a fixture's write would go through it into the linked worktree (#876)
core_copy() { cp -RL "$@"; }
W=(--model opus --brief-file "$tmp/brief.md" --report-to "Core lead")
F=(--repo "$tmp/repo" --model opus --safety "$tmp/safety.json" --report-to x)
cc="$core/tests/check-contract"
# the worker cases that check check-contract itself: their contracts say `tests_first: no - <reason>`, so the tests_first gate (#276)
# does not stand in their way
tfno() { sed 's/^tests_first: yes$/tests_first: no - tests\/sort.sh exists already/' "$1"; }
tfno "$cc/budget-time-ok.md" > "$tmp/budget-time-ok.md"
cp "$cc/budget-time-ok.md" "$tmp/c276-yes.md"; tfno "$cc/budget-time-ok.md" > "$tmp/c276-no.md"
# a worker's dry-run start without a tester flag that the agreement guard (the re-proving section) would repeat - the same
# contract by --contract, or a brief of the same bytes - is kept: the guard checks its exit and output instead of starting it
# again (#287). A start by --contract matches on the contract's path alone: --contract takes precedence over the brief's own
# contract (the "--contract that passes" start, given brief-cerr.md, asserts that), so its brief does not change what the guard checks
mkdir -p "$tmp/kept"; : > "$tmp/kept/index"; kn=0 nr=0
keep_start() {   # keep_start <contract | brief> <file>: the last start, by --contract <file> or --brief-file <file>
  kn=$((kn + 1)); printf '%s\n' "$LAST" > "$tmp/kept/$kn.out"; echo "$LRC" > "$tmp/kept/$kn.rc"
  printf '%s\t%s\t%s\n' "$1" "$2" "$kn" >> "$tmp/kept/index"
}
{ printf 'Do it.\n\n'; cat "$cc/budget-time-ok.md"; } > "$tmp/brief-tfyes.md"
{ printf 'Do it.\n\n'; tfno "$cc/budget-time-ok.md"; } > "$tmp/brief-tfno.md"
# elsewhere <contract or brief file>: in a part without the contract section, a start that section keeps is run by the guard again
# and counted as kept, not as a check, as the whole set counts it (the parts' checks sum to the whole set's)
elsewhere() { [ -n "${WK_PART:-}" ] || return 0
  case "$1" in "$tmp/c276-yes.md"|"$tmp/c276-no.md"|"$tmp/budget-time-ok.md"|"$tmp/c276-cblock-yes.md"|"$tmp/c276-cblock-no.md"|"$tmp/c276-body-yes.md") ;;
    *) cmp -s "$1" "$tmp/brief-tfyes.md" || cmp -s "$1" "$tmp/brief-tfno.md" || cmp -s "$1" "$tmp/brief-body-yes.md" || return 0 ;; esac
  n=$((n - 1)); nr=$((nr + 1)); }
expect_gate() {   # expect_gate <contract label>: the refusal's content, not its wording
  printf '%s\n' "$LAST" | grep -F -- "$1" | grep -q tests_first ||
    { echo "FAIL: no line names the contract ($1) and tests_first"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
  case "$LAST" in *--tester-commit*|*-TesterCommit*|*--tester-tests*|*-TesterTests*) ;;
    *) echo "FAIL: the refusal does not name the missing flag (--tester-commit / --tester-tests)"; fail=1 ;; esac
  expect_in "§4 step 3"
}
nothing_made() {   # nothing_made <branch>: no worktree, no branch, no claude, no launch line
  [ -d "$tmp/repo/.claude/worktrees/$1" ] && { echo "FAIL: a worktree was created ($1)"; fail=1; }
  git -C "$tmp/repo" show-ref -q --verify "refs/heads/$1" && { echo "FAIL: a branch was created ($1)"; fail=1; }
  grep -q -- '--bg' "$STUB_LOG" && { echo "FAIL: claude was started ($1)"; fail=1; }
  case "$LAST" in *"[dry-run] (cd "*) echo "FAIL: the dry run went on to the launch ($1)"; fail=1 ;; esac
}
cbody() { sed '1d;$d' "$1" | sed 's/^/  /'; }   # the front matter's lines, indented two spaces
{ printf 'contract:\n'; cbody "$cc/budget-time-ok.md"; } > "$tmp/c276-cblock-yes.md"
{ printf 'contract:\n'; cbody "$tmp/c276-no.md"; } > "$tmp/c276-cblock-no.md"
{ tfno "$cc/budget-time-ok.md"; printf '\n## An example\n\ntests_first: yes\n'; } > "$tmp/c276-body-yes.md"
{ printf 'Do it.\n\n'; cat "$tmp/c276-body-yes.md"; } > "$tmp/brief-body-yes.md"
grep -q '^  tests_first: yes$' "$tmp/c276-cblock-yes.md" && grep -q '^  tests_first: no - ' "$tmp/c276-cblock-no.md" &&
  grep -q '^tests_first: no - ' "$tmp/c276-body-yes.md" && [ "$(grep -c '^tests_first: yes$' "$tmp/c276-body-yes.md")" = 1 ] ||
  { echo "FAIL: could not write the round-2 contracts"; fail=1; }
awk 'BEGIN { for (i = 1; i <= 800; i++) printf "Строка %04d брифа: проверка — ü ✓ \"quoted\" and plain ASCII text\n", i }' > "$tmp/brief-big.md"
# the file a first message names: absolute, under <config>/coordinator/briefs/
argfile() { local p
  p="$(printf '%s' "$1" | grep -oE "[^ \"'<>()]*coordinator[/\\\\]briefs[/\\\\][^ \"'<>()]*" | head -n 1 | sed 's/[.,;:]*$//')"
  case "$p" in /*|[A-Za-z]:[/\\]*) ;; *) return 1 ;; esac
  command -v cygpath >/dev/null 2>&1 && p="$(cygpath -u "$p")"
  printf '%s' "$p"; }
ar="$tmp/arepo"; mar="$mtmp/arepo"   # the assistants' repository (#281)
git init -q -b main "$ar" && g -C "$ar" commit -q --allow-empty -m init
mkas() {   # mkas <name> [<env folder>]: <repo>/coordinator/assistants/<name> with BRIEF.md and NOTES.md (as the
  # coordinator's skill writes them) in $ad; a settings file whose COORD_ASSISTANT_DIR names <env folder> (default
  # that folder) in $asf
  ad="$ar/coordinator/assistants/$1"; mkdir -p "$ad"
  printf 'Log the hours (the fixture brief of %s).\n' "$1" > "$ad/BRIEF.md"; printf '# Notes\n' > "$ad/NOTES.md"
  asf="$tmp/as-$(printf '%s' "$1" | tr -c 'A-Za-z0-9' '_').json"
  awk -v d="${2-$mar/coordinator/assistants/$1}" '/"COORD_PROTECTED_ROOT"/ { print "    \"COORD_ASSISTANT_DIR\": \"" d "\"," } /"permissions": [{]/ { print; print "    \"defaultMode\": \"dontAsk\","; next } { print }' "$tmp/safety.json" > "$asf"
  grep -q '"COORD_ASSISTANT_DIR"' "$asf" || { echo "FAIL: could not write the assistant settings $asf"; fail=1; }
}
A=(--repo "$ar" --model sonnet --report-to "Core lead")
says() {   # says <what> <text>...: one output line holds every text (\ read as /)
  local w="$1" l; shift; l="$(printf '%s\n' "$LAST" | tr -d '\r' | tr '\\' '/')"
  while [ $# -gt 0 ]; do l="$(printf '%s\n' "$l" | grep -F -- "$1")"; shift; done
  [ -n "$l" ] || { echo "FAIL ($w): no output line names all it should"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
}
rgc() { tfno "$cc/budget-time-ok.md" | tr -d '\r' | sed -e "s/^id: .*/id: $1/" -e "s/^  cost: .*/  cost: $2/"; }   # rgc <id> <budget.cost>
mk() {   # mk <branch>: a worktree with one commit, pushed with -u; its path in $w, its head in $h
  w="$tmp/repo/.claude/worktrees/$1"
  git -C "$tmp/repo" worktree add -q -b "$1" "$w" main && g -C "$w" commit -q --allow-empty -m "$1" &&
    git -C "$w" push -q -u origin "$1" 2>/dev/null
  h="$(git -C "$w" rev-parse HEAD)"
}
SS="$STUB_LOG.sessions"
native() { (cd -P -- "$1" && case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) pwd -W | tr '/' '\\' ;; *) pwd -P ;; esac); }
rp="$(native "$tmp/repo")"
sep=/; case "$rp" in *\\*) sep='\' ;; esac   # (no case inside $(...): bash 3.2 cannot parse it)
# a git that unregisters a worktree but leaves its folder (#238), for the cleanup cases that ask for it with $tmp/leave-folder
realgit="$(command -v git)"; gitw="$tmp/gitwrap"; mkdir -p "$gitw"
cat > "$gitw/git" <<EOF
#!/usr/bin/env bash
if [ "\$3 \$4" = "worktree remove" ] && [ -f "$tmp/leave-folder" ]; then
  rm -f "$tmp/leave-folder"; "$realgit" "\$@"; mkdir -p "\$5"; [ -z "\${LEAVE_FILE:-}" ] || : > "\$5/held"; exit 1
fi
exec "$realgit" "\$@"
EOF
chmod +x "$gitw/git"
wtg="$tmp/repo/.claude/worktrees/77-gate"   # the tests_first gate's reused worktree: made in the contract section, removed after the round-3 section
me() {   # me <branch> [<start>]: a worktree on a new branch with no commits of its own, not pushed
  w="$tmp/repo/.claude/worktrees/$1"
  git -C "$tmp/repo" worktree add -q --no-track -b "$1" "$w" "${2:-main}"
}
# a part (#405): its sections and the summary, cut from this file, run in place of the whole; the whole set goes straight on
[ -z "${WK_PART:-}" ] || { LC_ALL=C awk -v k="$pk" -v n="$pn" '{ sub(/\r$/, "") } /^# --- / { s++; p = ((s - 1) % n == k - 1) } /^echo "worker scripts \(/ { p = 1 } s && p' "$0" > "$tmp/part.sh"; . "$tmp/part.sh"; exit "$fail"; }

# --- start-worker ---
check 1 "start: --model without a value" -- start --repo "$tmp/repo" --model
check 1 "start: bypassPermissions refused" -- start "${S[@]}" --mode bypassPermissions
expect_in "only the owner's own explicit setup"
check 1 "start: not a git repository" -- start --repo "$tmp" --name x --branch 12-fix --model opus --brief-file "$tmp/brief.md" --safety "$tmp/safety.json" --report-to x
check 1 "start: no report address" -- start --repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/brief.md" --safety "$tmp/safety.json"
expect_in "<session>"
expect_no_line "watch:"; expect_no_line "subscribe:"   # refused: neither line (#365)
# a brief that is missing, empty or blanks only is refused by name, before any worktree (#226)
: > "$tmp/empty-brief.md"; printf '  \r\n\t\n' > "$tmp/blank-brief.md"
for b in empty-brief blank-brief; do
  check 1 "start: an $b" -- start --repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/$b.md" --safety "$tmp/safety.json" --report-to x --dry-run
  expect_in "is empty - a worker with no task would start"
done
check 1 "start: a brief file that does not exist" -- start --repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/nope.md" --safety "$tmp/safety.json" --report-to x --dry-run
expect_in "nope.md does not exist"
# a UTF-16 brief (what PowerShell 5.1's > writes) is refused by its BOM, both byte orders, before anything (#774)
printf '\377\376D\000o\000\n\000' > "$tmp/brief-u16le.md"; printf '\376\377\000D\000o\000\n' > "$tmp/brief-u16be.md"
for b in brief-u16le brief-u16be; do
  check 1 "start: a $b" -- start --repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/$b.md" --safety "$tmp/safety.json" --report-to x --dry-run
  expect_in "is UTF-16 (not UTF-8: re-save it as UTF-8)"; expect_no_line '\[dry-run\]'
done
check 0 "start: dry run" -- start "${S[@]}" --dry-run
expect_in "[dry-run]"
expect_watch "#12 worker: Fix"   # no id exists yet: the session's name
expect_in "keep "
grep -q 'worktrees' "$tmp/repo/.git/info/exclude" 2>/dev/null && { echo "FAIL: the dry run wrote info/exclude"; fail=1; }
expect_in "[dry-run] add /.lead/ to the repository's .git/info/exclude"
grep -q '^/.lead/' "$tmp/repo/.git/info/exclude" 2>/dev/null && { echo "FAIL: the dry run wrote /.lead/ to info/exclude"; fail=1; }
[ -d "$tmp/repo/.claude/worktrees/12-fix" ] && { echo "FAIL: the dry run created the worktree"; fail=1; }
[ -s "$STUB_LOG" ] && { echo "FAIL: the dry run called claude"; fail=1; }
check 0 "start: real start with the stub claude" -- start "${S[@]}"
expect_watch "$(stub_id)"
expect_in "added /.lead/ to the repository's .git/info/exclude"
# it waited until the new session was listed before printing its last line (no race)
grep -qx "agents --json" "$STUB_LOG" || { echo "FAIL: start-worker did not wait for the session to be listed"; fail=1; }
case "$LAST" in *"not listed after"*) echo "FAIL: the started session was not found in claude agents"; fail=1 ;; esac
[ -d "$tmp/repo/.claude/worktrees/12-fix" ] || { echo "FAIL: no worktree after start"; fail=1; }
grep -q -- "--bg --name #12 worker: Fix --model opus --permission-mode auto --settings" "$STUB_LOG" ||
  { echo "FAIL: claude got unexpected arguments:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
grep -q 'Second line "quoted".' "$STUB_LOG" || { echo "FAIL: the brief did not reach claude intact"; fail=1; }
# the brief as sent is kept by the session's id, for the after-compact hook
kb="$tmp/cfg/coordinator/briefs/5e550000-0000-4000-8000-000000000001.md"
grep -q 'Second line "quoted".' "$kb" 2>/dev/null && grep -q '^You implement one contract' "$kb" ||
  { echo "FAIL: the brief was not kept for after a compaction ($kb)"; fail=1; }
# launched from the repository root (trusted), the brief's first action entering the worktree
grep -qx "cwd $(cd "$tmp/repo" && pwd -P)" "$STUB_LOG" || { echo "FAIL: not launched from the repository root:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
grep -q 'Report to: the session named "Core lead"' "$STUB_LOG" || { echo "FAIL: the brief does not name the report address"; fail=1; }
grep -q "FIRST ACTION, before anything else: use the EnterWorktree tool with path = .*/.claude/worktrees/12-fix\." "$STUB_LOG" ||
  { echo "FAIL: the brief does not start with entering the worktree"; fail=1; }
# the long text is sized from what the role and the short brief already make (the start above), to land near 21000
# characters, under the 24000 route, whatever the role's size (#485: a role that grows is no delivery failure; never cut it for this)
base=$(wc -c < "$STUB_LOG.arg"); nl=$(( (21000 - base) / 100 ))
if [ "$nl" -lt 20 ]; then echo "note: the role and the short brief already make $base characters, near start-worker's 24000 route - the long-brief case has no room under it and is skipped"
else
awk -v n="$nl" 'BEGIN { for (i = 1; i <= n; i++) printf "line %03d %090d\n", i, i; print "LAST LINE OF THE LONG BRIEF" }' > "$tmp/brief-long.md"
SL=("${S[@]}"); for ((i = 0; i < ${#SL[@]}; i++)); do [ "${SL[i]}" = --brief-file ] && SL[i+1]="$tmp/brief-long.md"; done
check 0 "start: a long launch text (over 8186, under start-worker's 24000)" -- start "${SL[@]}"
{ grep -q 'LAST LINE OF THE LONG BRIEF' "$STUB_LOG.arg" && [ "$(wc -c < "$STUB_LOG.arg")" -gt 20000 ]; } || { echo "FAIL: the long brief did not reach claude intact ($(wc -c < "$STUB_LOG.arg") characters; start-worker sends a text over 24000 through a file instead)"; fail=1; }
fi
: > "$STUB_LOG"
check 0 "start: --launch-from another folder" -- start "${S[@]}" --launch-from "$tmp/launch"
grep -qx "cwd $(cd "$tmp/launch" && pwd -P)" "$STUB_LOG" || { echo "FAIL: --launch-from ignored:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
case "$LAST" in *"/.lead/"*) echo "FAIL: /.lead/ added on a second start"; fail=1 ;; esac
# the self-test's shape: a repository without an origin (a local state repository), its worktree under
# another folder, launched from that folder - the branch starts from the local base, the brief says to
# work by absolute path instead of EnterWorktree
git init -q -b state "$tmp/state" && g -C "$tmp/state" commit -q --allow-empty -m state && git -C "$tmp/state" branch selftest-base
mkdir -p "$tmp/project"
: > "$STUB_LOG"
check 0 "start: a local repository, worktree elsewhere" -- start --repo "$tmp/state" --name "#st1 lead: selftest" --branch st1 \
  --base selftest-base --model haiku --brief-file "$tmp/brief.md" --safety "$tmp/safety.json" --report-to "Core lead" \
  --launch-from "$tmp/project" --worktree-root "$tmp/project/.claude/worktrees"
[ -d "$tmp/project/.claude/worktrees/st1" ] || { echo "FAIL: no worktree under --worktree-root"; fail=1; }
[ "$(git -C "$tmp/state" rev-parse st1)" = "$(git -C "$tmp/state" rev-parse selftest-base)" ] || { echo "FAIL: st1 did not start from the local base"; fail=1; }
grep -q "YOUR WORKING COPY is .*/project/.claude/worktrees/st1, a worktree of " "$STUB_LOG" ||
  { echo "FAIL: the brief does not send it to the worktree by absolute path:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
grep -q "EnterWorktree tool with path" "$STUB_LOG" && { echo "FAIL: EnterWorktree asked for another repository's worktree"; fail=1; }
git -C "$tmp/state" worktree remove "$tmp/project/.claude/worktrees/st1"
# the worker copies stay out of the project's git: one local info/exclude line, however many starts
[ -z "$(git -C "$tmp/repo" status --porcelain)" ] || { echo "FAIL: the project's git sees the worktrees:"; git -C "$tmp/repo" status --short | sed 's/^/    /'; fail=1; }
[ "$(grep -c '^/.claude/worktrees/$' "$tmp/repo/.git/info/exclude")" = 1 ] || { echo "FAIL: /.claude/worktrees/ is not in info/exclude exactly once"; fail=1; }
grep -q '^/.claude/worktrees/$' "$tmp/repo/.gitignore" 2>/dev/null && { echo "FAIL: .gitignore was written"; fail=1; }
# a lead's notes in <its worktree>/.lead/ are never committed: one line, however many starts
lw="$tmp/repo/.claude/worktrees/12-fix"
[ "$(grep -c '^/.lead/$' "$tmp/repo/.git/info/exclude")" = 1 ] || { echo "FAIL: /.lead/ is not in info/exclude exactly once"; fail=1; }
mkdir -p "$lw/.lead" && echo notes > "$lw/.lead/x"
[ -z "$(git -C "$lw" status --porcelain)" ] || { echo "FAIL: the worktree's git sees .lead/:"; git -C "$lw" status --short | sed 's/^/    /'; fail=1; }
rm "$lw/.lead/x" && rmdir "$lw/.lead"
# a lead's integration branch, created locally and not pushed yet: the worker starts from the local one
git -C "$tmp/repo" branch 20-lead main
W1=(--repo "$tmp/repo" --name "#20.1 worker: Part" --model opus --brief-file "$tmp/brief.md" --safety "$tmp/safety.json" --report-to "#20 lead: Big" --go "go")
check 0 "start: a base not on origin yet" -- start "${W1[@]}" --branch 20.1-part --base 20-lead
expect_in "not on origin yet"
[ "$(git -C "$tmp/repo" rev-parse 20.1-part)" = "$(git -C "$tmp/repo" rev-parse 20-lead)" ] || { echo "FAIL: 20.1-part did not start from the local base"; fail=1; }
git -C "$tmp/repo" worktree remove "$tmp/repo/.claude/worktrees/20.1-part"
check 1 "start: a base nowhere" -- start "${W1[@]}" --branch 21.1-part --base no-such-branch
expect_in "not on origin and no local branch"
# a PowerShell shell around the hook: its exit 2 would reach Claude Code as a non-blocking 1
awk '/safety-guard\./ && !/-SelfTest/ && !/--self-test/ { print "            \"shell\": \"powershell\"," } { print }' "$tmp/safety.json" > "$tmp/safety-shell.json"
check 1 "start: the hook under a PowerShell shell" -- start --repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/brief.md" --safety "$tmp/safety-shell.json" --report-to x
expect_in "PowerShell shell"
# a hook path with backslashes: Git Bash drops them on Windows and the hook never runs
sed 's#/scripts/hooks/#\\\\scripts\\\\hooks\\\\#g' "$tmp/safety.json" > "$tmp/safety-bs.json"
check 1 "start: a hook path with backslashes" -- start --repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/brief.md" --safety "$tmp/safety-bs.json" --report-to x
expect_in "forward slashes"
# launched from the working copy (EnterWorktree) with no COORD_PROTECTED_ROOT in the safety file's env:
# a notice, not a failure; none with it set, and none when launched from another folder
grep -v '"COORD_PROTECTED_ROOT"' "$tmp/safety.json" > "$tmp/safety-noprot.json"
P=(--repo "$tmp/repo" --name "#12 worker: Fix" --branch 12-fix --model opus --brief-file "$tmp/brief.md" --report-to x --dry-run)
check 0 "start: from the root, COORD_PROTECTED_ROOT set" -- start "${P[@]}" --safety "$tmp/safety.json"
case "$LAST" in *"notice: COORD_PROTECTED_ROOT"*) echo "FAIL: a notice although COORD_PROTECTED_ROOT is set"; fail=1 ;; esac
check 0 "start: from the root, no COORD_PROTECTED_ROOT" -- start "${P[@]}" --safety "$tmp/safety-noprot.json"
expect_in "notice: COORD_PROTECTED_ROOT is not set in "
expect_in "safety-noprot.json: edit tools can reach the working copy (TOOLKIT Safety)"

# --- findings of a tester session (tests/FEATURE-TEST.md, group WORKERS): the PreToolUse guard (wrong path, none, one whose self-test prints nothing, a folder named -selftest), a flag where a value belongs, a stale worktree folder, a relative --worktree-root, an exclude file without a final newline, coordinator/ kept out of git (a dry run, ignored already), an unreachable origin, the role heading the brief ---
# the PreToolUse guard path must exist, not only the self-test's
gl="$(grep -n 'safety-guard\.' "$tmp/safety.json" | grep -v -e '-SelfTest' -e '--self-test' | head -n 1 | cut -d: -f1)"
sed "${gl}s#scripts/hooks/#WRONG/hooks/#" "$tmp/safety.json" > "$tmp/safety-wrong.json"
check 1 "start: a wrong PreToolUse guard path" -- start --repo "$tmp/repo" --name "#30 worker: a" --branch 30-a "${W[@]}" --safety "$tmp/safety-wrong.json"
expect_in "hook not found"
# a "shell" field four lines above the command is in the same hook object
awk -v n="$gl" 'NR == n { print "            \"shell\": \"powershell\","; print "            \"async\": false,"; print "            \"statusMessage\": \"guard\","; print "            \"x\": 1," } { print }' "$tmp/safety.json" > "$tmp/safety-shell4.json"
check 1 "start: a PowerShell shell further up the hook object" -- start --repo "$tmp/repo" --name "#31 worker: a" --branch 31-a "${W[@]}" --safety "$tmp/safety-shell4.json"
expect_in "PowerShell shell"
# no PreToolUse guard at all, and a guard whose self-test prints nothing: a message, not silence
sed "${gl}s#safety-guard\.#other-tool.#" "$tmp/safety.json" > "$tmp/safety-none.json"
check 1 "start: no PreToolUse guard" -- start --repo "$tmp/repo" --name "#32 worker: a" --branch 32-a "${W[@]}" --safety "$tmp/safety-none.json"
expect_in "no PreToolUse safety-guard hook"
case "$LAST" in *"per line"*) echo "FAIL: the one-line hint for a file with no hook"; fail=1 ;; esac
tr -d '\r\n' < "$tmp/safety.json" > "$tmp/safety-oneline.json"   # the hook there, on one line with the others (#774)
: > "$STUB_LOG"
check 1 "start: a one-line safety JSON" -- start --repo "$tmp/repo" --name "#32 worker: b" --branch 32-b "${W[@]}" --safety "$tmp/safety-oneline.json"
expect_in "no PreToolUse safety-guard hook"; expect_in "keep one hook entry per line, as the settings examples do"
nothing_made 32-b
# a guard, green before the fix too: a UTF-8 brief with a BOM starts, the BOM not in its launch text
{ printf '\357\273\277'; cat "$tmp/brief.md"; } > "$tmp/brief-bom8.md"
check 0 "start: a UTF-8 brief with a BOM" -- start --repo "$tmp/repo" --name "#32 worker: c" --branch 32-bom "${W[@]}" --brief-file "$tmp/brief-bom8.md" --safety "$tmp/safety.json"
LC_ALL=C grep -q "$(printf '\357\273\277')" "$STUB_LOG.arg" && { echo "FAIL: the brief's BOM is in the launch text"; fail=1; }
mkdir -p "$tmp/silent"; printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/silent/safety-guard.sh"   # every settings example names the .sh (#564)
sed "s#$core/scripts/hooks/#$mtmp/silent/#g" "$tmp/safety.json" > "$tmp/safety-silent.json"
check 1 "start: a guard whose self-test prints nothing" -- start --repo "$tmp/repo" --name "#33 worker: a" --branch 33-a "${W[@]}" --safety "$tmp/safety-silent.json"
expect_in "printed nothing"
# #344: the guard's self-test entry is told by its argument, not by the path: a core under a folder whose name holds
# -selftest / --self-test (any case) finds its guard hook and starts as anywhere else (dry run, not refused)
for d in x-selftest; do
  mkdir -p "$tmp/$d"; cp "$core"/scripts/hooks/safety-guard.* "$tmp/$d/"
  sed "s#$core/scripts/hooks/#$mtmp/$d/#g" "$tmp/safety.json" > "$tmp/safety-$d.json"
  check 0 "start: the guard under a folder named $d" -- start --repo "$tmp/repo" --name "#34 worker: a" --branch 34-a "${W[@]}" --safety "$tmp/safety-$d.json" --dry-run
  expect_in "[dry-run]"
done
check 1 "start: --model followed by a flag" -- start --repo "$tmp/repo" --name "#34 worker: a" --branch 34-a --model --dry-run --brief-file "$tmp/brief.md" --safety "$tmp/safety.json" --report-to x
expect_in "missing value for"
git -C "$tmp/repo" show-ref -q --verify refs/heads/34-a && { echo "FAIL: --model --dry-run created a branch"; fail=1; }
# a stale folder where the worktree goes is refused, never entered
mkdir -p "$tmp/repo/.claude/worktrees/35-a" && echo junk > "$tmp/repo/.claude/worktrees/35-a/old.txt"
check 1 "start: a stale folder at the worktree path" -- start --repo "$tmp/repo" --name "#35 worker: a" --branch 35-a "${W[@]}" --safety "$tmp/safety.json"
expect_in "is not a worktree of"
# a relative --worktree-root is taken from the current folder
mkdir -p "$tmp/elsewhere"
check 0 "start: a relative --worktree-root" -- in_dir "$tmp/elsewhere" start --repo "$tmp/repo" --name "#36 worker: a" --branch 36-a "${W[@]}" --safety "$tmp/safety.json" --worktree-root wt
[ "$(git -C "$tmp/elsewhere/wt/36-a" rev-parse --abbrev-ref HEAD 2>/dev/null)" = 36-a ] || { echo "FAIL: the worktree is not under the current folder"; fail=1; }
[ -e "$tmp/repo/wt" ] && { echo "FAIL: the worktree went into the repository"; fail=1; }
git -C "$tmp/repo" worktree remove "$tmp/elsewhere/wt/36-a" 2>/dev/null
# an exclude file without a final newline: the new line is not glued to its last one
git init -q -b main "$tmp/repo3" && g -C "$tmp/repo3" commit -q --allow-empty -m init
mkdir -p "$tmp/repo3/coordinator" && echo x > "$tmp/repo3/coordinator/PROJECT.md"
printf 'coordinator/' > "$tmp/repo3/.git/info/exclude"
check 0 "start: an exclude file without a final newline" -- start --repo "$tmp/repo3" --name "#37 worker: a" --branch 37-a "${W[@]}" --safety "$tmp/safety.json"
grep -qx 'coordinator/' "$tmp/repo3/.git/info/exclude" && grep -qx '/.claude/worktrees/' "$tmp/repo3/.git/info/exclude" &&
  [ -z "$(git -C "$tmp/repo3" status --porcelain)" ] || { echo "FAIL: the exclude file was corrupted:"; sed 's/^/    /' "$tmp/repo3/.git/info/exclude"; fail=1; }
# a coordinator/ state repository in a project that got `git init` after it: kept out of the project's
# git with one info/exclude line (the common dir's), written by a real start only
git init -q -b main "$tmp/repo5" && g -C "$tmp/repo5" commit -q --allow-empty -m init
git init -q -b state "$tmp/repo5/coordinator" && echo x > "$tmp/repo5/coordinator/PROJECT.md"
check 0 "start: a dry run, coordinator/ not ignored" -- start --repo "$tmp/repo5" --name "#42 worker: a" --branch 42-a "${W[@]}" --safety "$tmp/safety.json" --dry-run
expect_in "[dry-run] add /coordinator/ to the repository's .git/info/exclude"
grep -q 'coordinator' "$tmp/repo5/.git/info/exclude" && { echo "FAIL: the dry run wrote /coordinator/ to info/exclude"; fail=1; }
check 0 "start: coordinator/ not ignored" -- start --repo "$tmp/repo5" --name "#42 worker: a" --branch 42-a "${W[@]}" --safety "$tmp/safety.json"
expect_in "added /coordinator/ to the repository's .git/info/exclude"
check 0 "start: coordinator/ ignored already" -- start --repo "$tmp/repo5" --name "#43 worker: a" --branch 43-a "${W[@]}" --safety "$tmp/safety.json"
case "$LAST" in *"/coordinator/ to the repository"*) echo "FAIL: /coordinator/ added a second time"; fail=1 ;; esac
[ "$(grep -c '^/coordinator/$' "$tmp/repo5/.git/info/exclude")" = 1 ] && [ -z "$(git -C "$tmp/repo5" status --porcelain)" ] ||
  { echo "FAIL: the project's git sees coordinator/:"; git -C "$tmp/repo5" status --short | sed 's/^/    /'; sed 's/^/    /' "$tmp/repo5/.git/info/exclude"; fail=1; }
# an unreachable origin: the script's own message (Windows PowerShell 5.1 included)
git init -q -b main "$tmp/repo4" && g -C "$tmp/repo4" commit -q --allow-empty -m init && git -C "$tmp/repo4" remote add origin "$mtmp/no-such-remote.git"
check 1 "start: an unreachable origin" -- start --repo "$tmp/repo4" --name "#38 worker: a" --branch 38-a "${W[@]}" --safety "$tmp/safety.json" --dry-run
expect_in "cannot reach origin"
# ... retried once, and git's own error is in the message (a transient DNS error is told apart)
expect_in "retrying once"
expect_in "does not appear to be a git repository"
# the role file heads the brief of a session, once
: > "$STUB_LOG"
check 0 "start: the role heads the brief" -- start --repo "$tmp/repo" --name "#39 worker: a" --branch 39-a "${W[@]}" --safety "$tmp/safety.json"
expect_in "role worker: roles/worker.md heads the brief"
grep -q "^You implement one contract" "$STUB_LOG" || { echo "FAIL: the worker role is not in the brief"; fail=1; }
{ sed -n '/^You implement one contract/,$p' "$core/roles/worker.md"; cat "$tmp/brief.md"; } > "$tmp/brief-role.md"
check 0 "start: the role already in the brief" -- start --repo "$tmp/repo" --name "#40 worker: a" --branch 40-a --model opus --brief-file "$tmp/brief-role.md" --report-to x --safety "$tmp/safety.json"
expect_in "already in the brief"
git -C "$tmp/repo" worktree remove "$tmp/repo/.claude/worktrees/39-a"; git -C "$tmp/repo" worktree remove "$tmp/repo/.claude/worktrees/40-a"

# --- findings of a macOS tester session (group WORKERS): a guard path with a space (quoted, unquoted), a branch differing only in letter case, an existing branch checked out into its worktree, a worktree root through a symlink, names the JSON listing escapes ---
# a quoted guard path with a space is accepted (selftest hooks accepts it); an unquoted one is refused
mkdir -p "$tmp/core copy" && core_copy "$core/scripts" "$tmp/core copy/"
# core_copy from a symlinked layout (#876): a write and a removal in the copy leave the linked-to files as they were
lk="$tmp/linked"; mkdir -p "$lk/real/scripts" "$lk/real/roles" "$lk/core" "$lk/copy"; echo kept > "$lk/real/scripts/a.sh"; echo kept > "$lk/real/roles/a.md"
ln -s "$lk/real/scripts" "$lk/real/roles" "$lk/core/"; core_copy "$lk/core/scripts" "$lk/core/roles" "$lk/copy/"
echo written > "$lk/copy/scripts/a.sh"; rm -f "$lk/copy/roles/a.md"; n=$((n + 1))
[ "$(cat "$lk/copy/scripts/a.sh" "$lk/real/scripts/a.sh" "$lk/real/roles/a.md" 2>&1)" = "$(printf 'written\nkept\nkept')" ] ||
  { echo "FAIL (#876): a copy of the core from a symlinked layout is a link: a write in it changed the linked-to files"; fail=1; }
sed -E "s#$core/scripts/hooks/(safety-guard\.(sh|ps1))#\\\\\"$mtmp/core copy/scripts/hooks/\\1\\\\\"#g" "$tmp/safety.json" > "$tmp/safety-space.json"
grep -q 'core copy/scripts/hooks/safety-guard' "$tmp/safety-space.json" || { echo "FAIL: could not write the quoted guard path"; fail=1; }
check 0 "start: a quoted guard path with a space" -- start --repo "$tmp/repo" --name "#44 worker: a" --branch 44-a "${W[@]}" --safety "$tmp/safety-space.json" --dry-run
sed 's#\\"##g' "$tmp/safety-space.json" > "$tmp/safety-space-bare.json"
check 1 "start: an unquoted guard path with a space" -- start --repo "$tmp/repo" --name "#44 worker: a" --branch 44-a "${W[@]}" --safety "$tmp/safety-space-bare.json" --dry-run
expect_in "quote a path with a space"
# a branch that differs from an existing one only in letter case (Windows, macOS: one branch file and
# one worktree folder) is refused, with the worktree there and without it
case "$(uname -s)" in Darwin|MINGW*|MSYS*|CYGWIN*)
  check 0 "start: a branch for the letter-case checks" -- start --repo "$tmp/repo" --name "#45 worker: a" --branch 45-case "${W[@]}" --safety "$tmp/safety.json"
  check 1 "start: a branch in another letter case, its worktree there" -- start --repo "$tmp/repo" --name "#45 worker: b" --branch 45-CASE "${W[@]}" --safety "$tmp/safety.json"
  expect_in "differs only in letter case"
  git -C "$tmp/repo" branch 46-case main
  check 1 "start: a branch in another letter case, no worktree" -- start --repo "$tmp/repo" --name "#46 worker: a" --branch 46-Case "${W[@]}" --safety "$tmp/safety.json" --worktree-root "$tmp/wt46"
  expect_in "differs only in letter case"
  [ -e "$tmp/wt46/46-Case" ] && { echo "FAIL: a worktree was added for a branch in another letter case"; fail=1; }
  git -C "$tmp/repo" worktree remove "$tmp/repo/.claude/worktrees/45-case" ;;
esac
# an existing branch in the same letter case is still checked out into its worktree
git -C "$tmp/repo" branch 47-a main
check 0 "start: an existing branch without a worktree" -- start --repo "$tmp/repo" --name "#47 worker: a" --branch 47-a "${W[@]}" --safety "$tmp/safety.json" --worktree-root "$tmp/wt47"
[ "$(git -C "$tmp/wt47/47-a" rev-parse --abbrev-ref HEAD 2>/dev/null)" = 47-a ] || { echo "FAIL: 47-a was not checked out into its worktree"; fail=1; }
git -C "$tmp/repo" worktree remove "$tmp/wt47/47-a" 2>/dev/null
# a branch list over 100 KB (#930 point 4): the existing branch, first in the list, is found (its writer, killed when grep left at
# the first match, failed the pipeline, and the branch was taken as new); a missing one is new; the list is folded once, so both
# in seconds (folded per branch: minutes on Windows and macOS)
awk -v s="$(git -C "$tmp/repo" rev-parse main)" 'BEGIN { for (i = 1; i <= 1100; i++) printf "create refs/heads/z930/%090d-%04d %s\n", 0, i, s }' > "$tmp/refs930"
git -C "$tmp/repo" update-ref --stdin < "$tmp/refs930" && git -C "$tmp/repo" branch 0-930 main
l930="$(git -C "$tmp/repo" for-each-ref --format='%(refname)' refs/heads | sed 's#^refs/heads/##')"; n=$((n + 1))
[ "${#l930}" -gt 100000 ] && [ "${l930%%$'\n'*}" = 0-930 ] || { echo "FAIL (#930): could not make a branch list over 100 KB with 0-930 first"; fail=1; }
t930=$SECONDS
check 0 "start: an existing branch, first in a list over 100 KB" -- start --repo "$tmp/repo" --name "#930 worker: a" --branch 0-930 "${W[@]}" --safety "$tmp/safety.json" --worktree-root "$tmp/wt930" --dry-run
expect_in "/wt930/0-930 0-930"
check 0 "start: a missing branch in a list over 100 KB" -- start --repo "$tmp/repo" --name "#930 worker: b" --branch 0-931 "${W[@]}" --safety "$tmp/safety.json" --worktree-root "$tmp/wt930" --dry-run
expect_in "worktree add --no-track -b 0-931 "
[ $((SECONDS - t930)) -le 60 ] || { echo "FAIL (#930): two dry runs on a branch list over 100 KB took $((SECONDS - t930)) s, over 60"; fail=1; }
sed 's/^create \(.*\) .*/delete \1/' "$tmp/refs930" | git -C "$tmp/repo" update-ref --stdin; git -C "$tmp/repo" branch -q -D 0-930
# a --worktree-root through a symlink (macOS: /tmp and /var are links): the second start reuses it
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *)
  mkdir -p "$tmp/real48" && ln -s "$tmp/real48" "$tmp/link48"
  check 0 "start: a worktree root through a symlink" -- start --repo "$tmp/repo" --name "#48 worker: a" --branch 48-a "${W[@]}" --safety "$tmp/safety.json" --worktree-root "$tmp/link48"
  check 0 "start: the same worktree root through a symlink again" -- start --repo "$tmp/repo" --name "#48 worker: a" --branch 48-a "${W[@]}" --safety "$tmp/safety.json" --worktree-root "$tmp/link48"
  expect_in "reusing worktree"
  git -C "$tmp/repo" worktree remove "$tmp/real48/48-a" 2>/dev/null ;;
esac
# a name that the JSON listing escapes is found at once, not after the 20 s wait; it reaches claude
# intact (Windows PowerShell 5.1 drops a " from a native argument unless it is escaped)
for nm in '#49 worker: a\b' '#50 worker: say "hi"'; do
  br="$(printf '%s' "$nm" | cut -c2-3)-a"
  : > "$STUB_LOG"
  check 0 "start: the name $nm in the listing" -- start --repo "$tmp/repo" --name "$nm" --branch "$br" "${W[@]}" --safety "$tmp/safety.json"
  case "$LAST" in *"not listed after"*) echo "FAIL: the name $nm was not found in the listing"; fail=1 ;; esac
  grep -qF -- "--bg --name $nm --model" "$STUB_LOG" || { echo "FAIL: the name $nm did not reach claude intact:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
  git -C "$tmp/repo" worktree remove "$tmp/repo/.claude/worktrees/$br" 2>/dev/null
done
# --- findings of re-proving on Windows (start-worker) ---
# a worktree folder is reused only with the requested branch checked out
git -C "$tmp/repo" worktree add -q -b 52-other "$tmp/repo/.claude/worktrees/52-a" main
check 1 "start: a worktree folder with another branch checked out" -- start --repo "$tmp/repo" --name "#52 worker: a" --branch 52-a "${W[@]}" --safety "$tmp/safety.json"
expect_in "has 52-other checked out, not 52-a"
git -C "$tmp/repo" worktree remove "$tmp/repo/.claude/worktrees/52-a"
# with packed refs git creates a branch beside one that differs only in letter case (Windows, macOS):
# start-worker refuses it although the exact name exists, and never enters the other branch's worktree
case "$(uname -s)" in Darwin|MINGW*|MSYS*|CYGWIN*)
  check 0 "start: a branch for the packed-refs check" -- start --repo "$tmp/repo" --name "#53 worker: a" --branch 53-case "${W[@]}" --safety "$tmp/safety.json"
  git -C "$tmp/repo" pack-refs --all
  if git -C "$tmp/repo" branch 53-CASE main 2>/dev/null; then
    check 1 "start: a branch beside another in another letter case (packed refs)" -- start --repo "$tmp/repo" --name "#53 worker: b" --branch 53-CASE "${W[@]}" --safety "$tmp/safety.json"
    expect_in "differs only in letter case from the existing 53-case"
    git -C "$tmp/repo" update-ref -d refs/heads/53-CASE
  else echo "FAIL: git did not create 53-CASE beside the packed 53-case"; fail=1; fi
  git -C "$tmp/repo" worktree remove "$tmp/repo/.claude/worktrees/53-case" ;;
esac
# the effort reaches claude as --effort (#211): it was dropped, every worker ran at the user's default
check 1 "start: an effort outside the five levels" -- start "${S[@]}" --effort turbo
expect_in "low, medium, high, xhigh or max"
check 0 "start: --effort in the dry run" -- start "${S[@]}" --effort xhigh --dry-run
expect_in "--model opus --effort xhigh --permission-mode auto"
# the conflict foresight before a worker's launch (#242): merge-queue status with the brief's touches
# (the stub gh prints $STUB_HEADS as the open PRs' list); informational, never a stop
expect_in "foresight: no touches in the brief - check the open PRs against the task yourself (CORE §4a)"
printf 'Do it.\ntouches: [src/a.ts, "docs/"]   # what it changes\n' > "$tmp/brief-touches.md"
T=(--repo "$tmp/repo" --branch 12-fix --model opus --brief-file "$tmp/brief-touches.md" --safety "$tmp/safety.json" --report-to x --dry-run)
STUB_HEADS="$(printf '31\tMERGEABLE\tCLEAN\t31-a\tsrc/a.ts\tlib/b.ts')" check 0 "start: the conflict foresight" -- start --name "#12 worker: Fix" "${T[@]}"
expect_in "foresight: TOUCHES #31: 31-a - src/a.ts"
expect_in "foresight: merge-queue status: 1 open, 0 conflicting, 0 overlapping pairs, 1 touching the task"
# gh failing as on an origin not on GitHub (#673): one line, nothing of gh's error, the start goes on; merge-queue failing without gh: today's "failed" line
mkdir -p "$tmp/ngh" && cp "$tmp/bin/gh" "$tmp/ngh/"
for gp in "$tmp/bin" "$tmp/ngh"; do
PATH="$gp:$PATH" STUB_GH_RC=1 STUB_GH_ERR="none of the git remotes configured for this repository point to a known GitHub host" check 0 "start: the conflict foresight, gh failing (${gp##*/})" -- start --name "#12 lead: Fix" "${T[@]}"
expect_in "foresight: merge-queue status skipped - gh cannot read this origin's pull requests; check the open PRs by hand (CORE §4a)"
expect_in "[dry-run]"
case "$LAST" in *"known GitHub host"*|*"gh pr list"*) echo "FAIL (#673): gh's error printed by the foresight"; fail=1 ;; esac
done
mkdir -p "$tmp/mqf" && core_copy "$core/scripts" "$core/roles" "$tmp/mqf/" && printf 'echo "merge-queue: broken" >&2; exit 1\n' > "$tmp/mqf/scripts/merge-queue.sh"
core="$tmp/mqf" check 0 "start: the conflict foresight, merge-queue failing without gh" -- start --name "#12 worker: Fix" "${T[@]}"
expect_in "foresight: merge-queue status failed - check the open PRs against the task yourself (CORE §4a): merge-queue: broken"
check 0 "start: no conflict foresight for a verifier" -- start --name "#12 verifier: Fix" "${T[@]}"
case "$LAST" in *foresight*) echo "FAIL: a verifier start printed the conflict foresight"; fail=1 ;; esac
# touches as a YAML block list, which check-contract takes too (#258): one `- path` per line, a comment
# after the key and after an item, a quoted item; the list ends at the first line that is no item
printf 'Do it.\ntouches:   # what it changes\n  - lib/b.ts   # the helper\n  - "docs/"\ndepends_on: [31]\n' > "$tmp/brief-block.md"
STUB_HEADS="$(printf '31\tMERGEABLE\tCLEAN\t31-a\tsrc/a.ts\tlib/b.ts')" check 0 "start: the conflict foresight from a block list" -- \
  start --name "#12 worker: Fix" --repo "$tmp/repo" --branch 12-fix --model opus --brief-file "$tmp/brief-block.md" --safety "$tmp/safety.json" --report-to x --dry-run
expect_in "foresight: TOUCHES #31: 31-a - lib/b.ts"
expect_in "foresight: merge-queue status: 1 open, 0 conflicting, 0 overlapping pairs, 1 touching the task"
case "$LAST" in *"no touches"*|*"src/a.ts"*) echo "FAIL: the block list was not read as lib/b.ts and docs/"; fail=1 ;; esac
# the key in its own letter case (a `Touches:` line in the prose is not it); a comment line before the
# first item and a blank line between items do not end the list; a `#` inside a path is no comment
B=(--name "#12 worker: Fix" --repo "$tmp/repo" --branch 12-fix --model opus --safety "$tmp/safety.json" --report-to x --dry-run)
printf 'Do it.\nTouches: the cart\ntouches: [lib/b.ts]\n' > "$tmp/brief-tcase.md"
printf 'Do it.\ntouches:\n  # the main change\n  - lib/b.ts\n' > "$tmp/brief-tcomment.md"
printf 'Do it.\ntouches:\n  - docs/\n\n  - lib/b.ts\nThe rest.\n' > "$tmp/brief-tblank.md"
for b in tcase tcomment tblank; do
  STUB_HEADS="$(printf '31\tMERGEABLE\tCLEAN\t31-a\tsrc/a.ts\tlib/b.ts')" check 0 "start: the conflict foresight, brief-$b" -- start "${B[@]}" --brief-file "$tmp/brief-$b.md"
  expect_in "foresight: TOUCHES #31: 31-a - lib/b.ts"
done
printf 'Do it.\ntouches: [docs/c#.md]   # the page\n' > "$tmp/brief-thash.md"
STUB_HEADS="$(printf '31\tMERGEABLE\tCLEAN\t31-a\tdocs/c#.md')" check 0 "start: the conflict foresight, a # in a path" -- start "${B[@]}" --brief-file "$tmp/brief-thash.md"
expect_in "foresight: TOUCHES #31: 31-a - docs/c#.md"
printf 'Do it.\ntouches: [src/app/[id]/page.tsx, lib/b.ts]\n' > "$tmp/brief-tbr.md"   # #747: [ ] in a path does not end the inline list
STUB_HEADS="$(printf '31\tMERGEABLE\tCLEAN\t31-a\tlib/b.ts\n32\tMERGEABLE\tCLEAN\t32-a\tsrc/app/[id]/page.tsx')" check 0 "start: the conflict foresight, [ ] in touches (#747)" -- start "${B[@]}" --brief-file "$tmp/brief-tbr.md"
expect_in "foresight: TOUCHES #31: 31-a - lib/b.ts"; expect_in "foresight: TOUCHES #32: 32-a - src/app/[id]/page.tsx"
# a brief with no touches takes them from --contract (#514); the brief's own come first
STUB_HEADS="$(printf '31\tMERGEABLE\tCLEAN\t31-a\tsort.sh\tlib/b.ts')" check 0 "start: the conflict foresight from --contract (#514)" -- start "${B[@]}" --brief-file "$tmp/brief.md" --contract "$tmp/budget-time-ok.md"
expect_in "foresight: TOUCHES #31: 31-a - sort.sh"; case "$LAST" in *"no touches"*) echo "FAIL (#514): --contract's touches not read"; fail=1 ;; esac
STUB_HEADS="$(printf '31\tMERGEABLE\tCLEAN\t31-a\tsort.sh\tlib/b.ts')" check 0 "start: the brief's touches before --contract's (#514)" -- start "${B[@]}" --brief-file "$tmp/brief-tcase.md" --contract "$tmp/budget-time-ok.md"
expect_in "foresight: TOUCHES #31: 31-a - lib/b.ts"; case "$LAST" in *"- sort.sh"*) echo "FAIL (#514): --contract's touches over the brief's"; fail=1 ;; esac
# --- the contract passes check-contract before a worker or a lead starts (CORE §4, #267): the one in the brief
# (a block after a `---` line holding any key check-contract requires; a rule above it is no contract) or
# --contract; the temporary copy of the brief's contract is removed (TMPDIR) ---
ct="$tmp/ct"; mkdir -p "$ct"; ctw="$ct"; command -v cygpath >/dev/null 2>&1 && ctw="$(cygpath -m "$ct")"
{ printf 'Do it.\n---\nnot a contract\n'; tfno "$cc/budget-time.md"; printf '\nThe rest of the brief.\n'; } > "$tmp/brief-cwarn.md"
{ printf 'Do it.\n\n'; cat "$cc/tests-first-missing.md"; } > "$tmp/brief-cerr.md"
C=(--repo "$tmp/repo" --branch 67-check --model opus --safety "$tmp/safety.json" --report-to x)
TMPDIR="$ct" TMP="$ctw" TEMP="$ctw" check 0 "start: a contract in the brief with a WARN starts" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief-cwarn.md" --dry-run
expect_in "contract in the brief: WARN  budget.time (about an hour) is not minutes"
expect_in "contract in the brief: OK (0 errors, 1 warnings)"
expect_in "[dry-run] (cd "
: > "$STUB_LOG"
TMPDIR="$ct" TMP="$ctw" TEMP="$ctw" check 1 "start: a contract in the brief with an ERROR is refused" -- start --name "#67 lead: C" "${C[@]}" --brief-file "$tmp/brief-cerr.md"
expect_in "contract in the brief: ERROR missing \`tests_first\`"
expect_in "contract in the brief: FAIL (1 errors, 0 warnings)"
expect_in "refused: the contract fails check-contract - fix the ERROR lines above before it goes out"
[ -d "$tmp/repo/.claude/worktrees/67-check" ] && { echo "FAIL: a worktree was created for a contract with an ERROR"; fail=1; }
git -C "$tmp/repo" show-ref -q --verify refs/heads/67-check && { echo "FAIL: a branch was created for a contract with an ERROR"; fail=1; }
[ -s "$STUB_LOG" ] && { echo "FAIL: claude was called for a contract with an ERROR"; fail=1; }
[ -z "$(ls -A "$ct")" ] || { echo "FAIL: the contract's temporary file was left behind:"; ls -A "$ct" | sed 's/^/    /'; fail=1; }
# a contract missing `id:`, and one left open at the brief's end, are still checked (never "none found");
# a `---` block holding none of the contract's keys is no contract
{ printf 'Do it.\n\n'; tfno "$cc/budget-time-ok.md" | sed '/^id:/d'; } > "$tmp/brief-cnoid.md"
{ printf 'Do it.\n\n'; sed '$d' "$cc/tests-first-missing.md"; } > "$tmp/brief-copen.md"
printf 'Do it.\n---\nNotes: keep it short.\nsee: the docs\n---\nThe rest.\n' > "$tmp/brief-crule.md"
check 1 "start: a contract in the brief without id is refused" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief-cnoid.md" --dry-run
expect_in "contract in the brief: ERROR missing \`id\`"
expect_in "refused: the contract fails check-contract"
check 1 "start: an unclosed contract in the brief with an ERROR is refused" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief-copen.md" --dry-run
expect_in "contract in the brief: ERROR missing \`tests_first\`"
expect_in "refused: the contract fails check-contract"
check 0 "start: a --- block that is no contract" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief-crule.md" --dry-run
expect_in "contract: none found in the brief - check-contract not run (CORE §4)"
expect_in "[dry-run] (cd "
# quoted Markdown front matter (title: is common there) is no contract either (#267)
printf 'Make docs/p.md with:\n---\ntitle: My page\nlayout: post\n---\nBody.\n' > "$tmp/brief-cfront.md"
check 0 "start: quoted front matter with title: is no contract" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief-cfront.md" --dry-run
expect_in "contract: none found in the brief - check-contract not run (CORE §4)"
check 1 "start: --contract with an ERROR is refused" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief.md" --contract "$cc/tests-first-missing.md" --dry-run
expect_in "tests-first-missing.md: ERROR missing \`tests_first\`"
expect_in "refused: the contract fails check-contract"
case "$LAST" in *"[dry-run]"*) echo "FAIL: the dry run went on after the contract's ERROR"; fail=1 ;; esac
check 0 "start: --contract that passes" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief-cerr.md" --contract "$tmp/budget-time-ok.md" --dry-run
keep_start contract "$tmp/budget-time-ok.md"
expect_in "budget-time-ok.md: OK (0 errors, 0 warnings)"
case "$LAST" in *"contract in the brief"*) echo "FAIL: --contract given, the brief's contract was checked too"; fail=1 ;; esac
check 0 "start: a brief without a contract" -- start --name "#67 worker: C" "${C[@]}" --brief-file "$tmp/brief.md" --dry-run
expect_in "contract: none found in the brief - check-contract not run (CORE §4)"
check 0 "start: no contract check for a verifier" -- start --name "#67 verifier: C" "${C[@]}" --brief-file "$tmp/brief-cerr.md" --dry-run
case "$LAST" in *"check-contract"*|*"contract in the brief"*) echo "FAIL: a verifier start checked the contract"; fail=1 ;; esac
# the tests_first gate (#276): a worker whose contract (in the brief, or --contract) says `tests_first: yes`
# starts only with the tester's tests - --tester-commit <sha> (a commit that is the start point or an
# ancestor of it: a reused worktree's HEAD, else the base) or --tester-tests <path> (an existing file or
# folder, a lead's case); a refusal names the contract, the missing flag and CORE §4 step 3, and comes
# before anything is created (--dry-run too). Access points: the flags --tester-commit / -TesterCommit and
# --tester-tests / -TesterTests; a start with either prints one line naming the commit or the path.
grep -q '^tests_first: yes$' "$tmp/brief-tfyes.md" && grep -q '^tests_first: no - ' "$tmp/brief-tfno.md" ||
  { echo "FAIL: could not write the tests_first briefs"; fail=1; }
one_line() {   # one_line <text>: exactly one output line names the tester's tests
  [ "$(printf '%s\n' "$LAST" | grep -cF -- "$1")" = 1 ] ||
    { echo "FAIL: not exactly one line names the tester's tests ($1)"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
}
: > "$STUB_LOG"
check 1 "start: tests_first yes in the brief, no tester flag, dry run" -- start --name "#76 worker: G" "${F[@]}" --branch 76-gate --brief-file "$tmp/brief-tfyes.md" --dry-run
keep_start brief "$tmp/brief-tfyes.md"; expect_gate "contract in the brief"; nothing_made 76-gate
check 1 "start: tests_first yes by --contract, no tester flag, dry run" -- start --name "#76 worker: G" "${F[@]}" --branch 76-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-yes.md" --dry-run
keep_start contract "$tmp/c276-yes.md"; expect_gate "c276-yes.md"; nothing_made 76-gate
check 1 "start: tests_first yes by --contract, no tester flag" -- start --name "#76 worker: G" "${F[@]}" --branch 76-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-yes.md"
expect_gate "c276-yes.md"; nothing_made 76-gate
check 1 "start: tests_first yes in the brief, no tester flag" -- start --name "#76 worker: G" "${F[@]}" --branch 76-gate --brief-file "$tmp/brief-tfyes.md"
expect_gate "contract in the brief"; nothing_made 76-gate
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/76-gate" 2>/dev/null; git -C "$tmp/repo" branch -q -D 76-gate 2>/dev/null
# a valid --tester-commit: the reused worktree's HEAD (the tester's commit on the task branch), then an
# ancestor of it; on a new branch, a commit of the base
git -C "$tmp/repo" worktree add -q -b 77-gate "$wtg" main && g -C "$wtg" commit -q --allow-empty -m "test: t8 (tester)"
tc="$(git -C "$wtg" rev-parse HEAD)"; tcs="$(printf '%s' "$tc" | cut -c1-7)"
: > "$STUB_LOG"
check 0 "start: tests_first yes, --tester-commit the worktree's HEAD" -- start --name "#77 worker: G" "${F[@]}" --branch 77-gate --brief-file "$tmp/brief-tfyes.md" --tester-commit "$tc"
expect_in "reusing worktree"; one_line "$tcs"
grep -qF -- "--bg --name #77 worker: G" "$STUB_LOG" || { echo "FAIL: the worker with --tester-commit was not started"; fail=1; }
g -C "$wtg" commit -q --allow-empty -m "work on top"
: > "$STUB_LOG"
check 0 "start: tests_first yes, --tester-commit an ancestor of the worktree's HEAD" -- start --name "#77 worker: G" "${F[@]}" --branch 77-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-yes.md" --tester-commit "$tc"
one_line "$tcs"
grep -qF -- "--bg --name #77 worker: G" "$STUB_LOG" || { echo "FAIL: the worker with an ancestor --tester-commit was not started"; fail=1; }
bc="$(git -C "$tmp/repo" rev-parse main)"; bcs="$(printf '%s' "$bc" | cut -c1-7)"
: > "$STUB_LOG"
check 0 "start: tests_first yes, --tester-commit on the base, a new branch" -- start --name "#78 worker: G" "${F[@]}" --branch 78-gate --brief-file "$tmp/brief-tfyes.md" --tester-commit "$bc"
one_line "$bcs"
[ -d "$tmp/repo/.claude/worktrees/78-gate" ] || { echo "FAIL: no worktree for a valid --tester-commit on the base"; fail=1; }
grep -qF -- "--bg --name #78 worker: G" "$STUB_LOG" || { echo "FAIL: the worker with a base --tester-commit was not started"; fail=1; }
# --tester-tests: the tests a lead's tester subagent returned, a folder or a file (kept in .lead/)
mkdir -p "$tmp/lead276/.lead/tt276" && echo 'exit 1' > "$tmp/lead276/.lead/tt276/t276-red.sh"
check 0 "start: tests_first yes, --tester-tests a folder" -- start --name "#79 worker: G" "${F[@]}" --branch 79-gate --brief-file "$tmp/brief-tfyes.md" --tester-tests "$tmp/lead276/.lead/tt276" --dry-run
expect_in "[dry-run] (cd "; one_line "tt276"
check 0 "start: tests_first yes, --tester-tests a file" -- start --name "#79 worker: G" "${F[@]}" --branch 79-gate --brief-file "$tmp/brief-tfyes.md" --tester-tests "$tmp/lead276/.lead/tt276/t276-red.sh" --dry-run
expect_in "[dry-run] (cd "; one_line "t276-red.sh"
: > "$STUB_LOG"
check 1 "start: tests_first yes, --tester-tests that does not exist" -- start --name "#79 worker: G" "${F[@]}" --branch 79-gate --brief-file "$tmp/brief-tfyes.md" --tester-tests "$tmp/lead276/no-tt276"
expect_in "no-tt276"; nothing_made 79-gate
# a --tester-commit that does not exist, and one that is not on the start point: each its own message
nx=0123456789abcdef0123456789abcdef01234567
off="$(g -C "$tmp/repo" commit-tree -p main -m "off the start point" "main^{tree}")"; offs="$(printf '%s' "$off" | cut -c1-7)"
: > "$STUB_LOG"
check 1 "start: a --tester-commit that does not exist" -- start --name "#80 worker: G" "${F[@]}" --branch 80-gate --brief-file "$tmp/brief-tfyes.md" --tester-commit "$nx"
expect_in "0123456"; nothing_made 80-gate
m1="$(printf '%s\n' "$LAST" | sed "s/0123456[0-9a-f]*/SHA/g")"
check 1 "start: a --tester-commit not on the start point" -- start --name "#80 worker: G" "${F[@]}" --branch 80-gate --brief-file "$tmp/brief-tfyes.md" --tester-commit "$off"
expect_in "$offs"; nothing_made 80-gate
m2="$(printf '%s\n' "$LAST" | sed "s/$offs[0-9a-f]*/SHA/g")"
[ "$m1" != "$m2" ] || { echo "FAIL: the same message for a commit that does not exist and one not on the start point"; fail=1; }
# unchanged starts, no new flag: tests_first no - <reason> (brief, --contract), a lead, a tester
# (a brief with no contract: "start: a brief without a contract" above)
for v in "#81 worker: G|--brief-file|$tmp/brief-tfno.md" "#81 worker: G|--contract|$tmp/c276-no.md" "#81 lead: G|--brief-file|$tmp/brief-tfno.md" "#81 tester: G|--brief-file|$tmp/brief-tfyes.md"; do
  vn="${v%%|*}"; vr="${v#*|}"; vf="${vr%%|*}"; vp="${vr#*|}"
  if [ "$vf" = --contract ]; then va=(--brief-file "$tmp/brief.md" --contract "$vp"); else va=(--brief-file "$vp"); fi
  check 0 "start: unchanged, $vn $vf $(basename "$vp")" -- start --name "$vn" "${F[@]}" --branch 81-gate "${va[@]}" --dry-run
  case "$vn" in *worker*) if [ "$vf" = --contract ]; then keep_start contract "$vp"; else keep_start brief "$vp"; fi ;; esac
  expect_in "[dry-run] (cd "
  case "$vn" in *tester*) ;; *) case "$LAST" in *--tester*|*-Tester*|*"tester's"*) echo "FAIL: $vn names a tester at an unchanged start"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac ;; esac
done
# round 2 (#276, the review of PR #286): the gate reads the contract block as check-contract does - the
# front matter, or the body of a top-level `contract:` (check-contract.sh line 5) - and only that block
# (the cblock and body contracts: the set-up)
: > "$STUB_LOG"
check 1 "start: tests_first yes in a contract: block, no tester flag, dry run" -- start --name "#82 worker: G" "${F[@]}" --branch 82-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-cblock-yes.md" --dry-run
keep_start contract "$tmp/c276-cblock-yes.md"; expect_in "c276-cblock-yes.md: OK"; expect_gate "c276-cblock-yes.md"; nothing_made 82-gate
for v in "--contract|$tmp/c276-cblock-no.md" "--contract|$tmp/c276-body-yes.md" "--brief-file|$tmp/brief-body-yes.md"; do
  vf="${v%%|*}"; vp="${v#*|}"
  if [ "$vf" = --contract ]; then va=(--brief-file "$tmp/brief.md" --contract "$vp"); else va=(--brief-file "$vp"); fi
  check 0 "start: unchanged, #83 worker: G $vf $(basename "$vp")" -- start --name "#83 worker: G" "${F[@]}" --branch 83-gate "${va[@]}" --dry-run
  if [ "$vf" = --contract ]; then keep_start contract "$vp"; else keep_start brief "$vp"; fi
  expect_in "[dry-run] (cd "
  case "$LAST" in *--tester*|*-Tester*|*"tester's"*) echo "FAIL: $(basename "$vp") names a tester at an unchanged start"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac
done
# the existing-branch start point: the task branch is there, its worktree removed; the tester's commit is
# the branch's tip, then an ancestor of it (a regression guard: the worker starts, one line names it)
wtb="$tmp/repo/.claude/worktrees/84-gate"
git -C "$tmp/repo" worktree add -q -b 84-gate "$wtb" main && g -C "$wtb" commit -q --allow-empty -m "test: t8 (tester)"
tb="$(git -C "$wtb" rev-parse HEAD)"; tbs="$(printf '%s' "$tb" | cut -c1-7)"
git -C "$tmp/repo" worktree remove --force "$wtb"
[ -d "$wtb" ] && { echo "FAIL: could not remove the 84-gate worktree"; fail=1; }
: > "$STUB_LOG"
check 0 "start: tests_first yes, --tester-commit the existing branch's tip, no worktree" -- start --name "#84 worker: G" "${F[@]}" --branch 84-gate --brief-file "$tmp/brief-tfyes.md" --tester-commit "$tb"
one_line "$tbs"
grep -qF -- "--bg --name #84 worker: G" "$STUB_LOG" || { echo "FAIL: the worker on the existing branch's tip was not started"; fail=1; }
[ "$(git -C "$wtb" rev-parse HEAD 2>/dev/null)" = "$tb" ] || { echo "FAIL: the worktree is not on the existing branch's tip"; fail=1; }
g -C "$wtb" commit -q --allow-empty -m "work on top"; git -C "$tmp/repo" worktree remove --force "$wtb"
: > "$STUB_LOG"
check 0 "start: tests_first yes, --tester-commit an ancestor of the existing branch's tip, no worktree" -- start --name "#84 worker: G" "${F[@]}" --branch 84-gate --brief-file "$tmp/brief-tfyes.md" --tester-commit "$tb"
one_line "$tbs"
grep -qF -- "--bg --name #84 worker: G" "$STUB_LOG" || { echo "FAIL: the worker on an ancestor of the branch's tip was not started"; fail=1; }
git -C "$tmp/repo" worktree remove --force "$wtb" 2>/dev/null
# --tester-commit and --tester-tests are alternatives: both together are refused with their own message,
# before anything is created (each value valid on its own)
both_named() {
  printf '%s\n' "$LAST" | grep -E -- '--tester-commit|-TesterCommit' | grep -Eq -- '--tester-tests|-TesterTests' ||
    { echo "FAIL: no line names both --tester-commit and --tester-tests"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
  case "$LAST" in *"has tests_first: yes"*|*"tester's tests:"*) echo "FAIL: both flags: not their own message"; fail=1 ;; esac
}
: > "$STUB_LOG"
check 1 "start: both --tester-commit and --tester-tests" -- start --name "#85 worker: G" "${F[@]}" --branch 85-gate --brief-file "$tmp/brief-tfyes.md" --tester-commit "$bc" --tester-tests "$tmp/lead276/.lead/tt276"
both_named; nothing_made 85-gate
# a lead's task gets no task-level tester (#289): the lead runs the tester per sub-contract, its tests on
# the sub-branches (roles/lead.md step 3), so a lead whose contract (in the brief, or --contract) says
# `tests_first: yes`, or a lead given --tester-commit / --tester-tests, is refused before anything is
# created (--dry-run too); the refusal says a lead's contract has `tests_first: no - the lead runs the
# tester per sub-contract`. A lead with `tests_first: no - <reason>` starts as before (the loop above)
expect_lead() {   # expect_lead [<contract label>]: one line says lead and sub-contract (and names the contract)
  printf '%s\n' "$LAST" | grep -F -- "${1:-lead}" | grep -i lead | grep -q sub-contract ||
    { echo "FAIL: no line${1:+ names the contract ($1),} says lead and sub-contract"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
}
: > "$STUB_LOG"
check 1 "start: a lead, tests_first yes in the brief" -- start --name "#86 lead: G" "${F[@]}" --branch 86-lead --brief-file "$tmp/brief-tfyes.md"
expect_lead "contract in the brief"; expect_in tests_first; nothing_made 86-lead
check 1 "start: a lead, tests_first yes by --contract" -- start --name "#86 lead: G" "${F[@]}" --branch 86-lead --brief-file "$tmp/brief.md" --contract "$tmp/c276-yes.md"
expect_lead "c276-yes.md"; expect_in tests_first; nothing_made 86-lead
check 1 "start: a lead, tests_first yes in a contract: block" -- start --name "#86 lead: G" "${F[@]}" --branch 86-lead --brief-file "$tmp/brief.md" --contract "$tmp/c276-cblock-yes.md"
expect_lead "c276-cblock-yes.md"; nothing_made 86-lead
# a lead given the tester's flags: refused the same way, whatever its contract says (each value valid)
for v in "--tester-commit|$bc|$tmp/brief-tfno.md" "--tester-tests|$tmp/lead276/.lead/tt276|$tmp/brief-tfno.md"; do
  vf="${v%%|*}"; vr="${v#*|}"; vv="${vr%%|*}"; vb="${vr#*|}"
  for d in ""; do
    check 1 "start: a lead given $vf, $(basename "$vb")${d:+, dry run}" -- start --name "#87 lead: G" "${F[@]}" --branch 87-lead --brief-file "$vb" "$vf" "$vv" $d
    expect_lead; nothing_made 87-lead
  done
done
# a lead with tests_first no starts as before, past the dry run too: a worktree and claude
check 0 "start: a lead, tests_first no by --contract" -- start --name "#88 lead: G" "${F[@]}" --branch 88-lead --brief-file "$tmp/brief.md" --contract "$tmp/c276-no.md"
[ -d "$tmp/repo/.claude/worktrees/88-lead" ] || { echo "FAIL: no worktree for a lead with tests_first no"; fail=1; }
grep -qF -- "--bg --name #88 lead: G" "$STUB_LOG" || { echo "FAIL: the lead with tests_first no was not started"; fail=1; }
case "$LAST" in *sub-contract*) echo "FAIL: a lead with tests_first no got the lead refusal's text"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/88-lead" 2>/dev/null; git -C "$tmp/repo" branch -q -D 88-lead 2>/dev/null
# --- round 3 (#276, the re-review of 2fe293c): one parser - start-worker takes tests_first from check-contract
# itself, so the two cannot disagree. Access point: check-contract's read-only option that prints the value
# of a key as its own extraction reads it (the key's text with its continuation lines, comment and quotes
# removed), exit 0 and the value on one line when the contract passes, else its usual errors and exit -
# `check-contract.sh --<fopt> tests_first <file>`; the worker names it: set fopt to that name ---
fopt=field
cc_run() {   # cc_run [option args] <file>: check-contract, its output without CRs
  bash "$core/scripts/check-contract.sh" "$@" 2>&1 | tr -d '\r'
  return "${PIPESTATUS[0]}"
}
cc_decide() {   # cc_decide <file>: what check-contract reads - fail, yes or no into GD (a FAIL if its option and check-contract disagree)
  local out rc prc v d=--
  cc_run "$1" > /dev/null; prc=$?
  out="$(cc_run "$d$fopt" tests_first "$1")"; rc=$?
  if [ "$rc" != "$prc" ]; then
    echo "FAIL: check-contract's $fopt option exits $rc on $(basename "$1"), check-contract itself $prc"
    printf '%s\n' "$out" | sed 's/^/    /'; fail=1; GD=fail; return
  fi
  [ "$rc" = 0 ] || { GD=fail; return; }
  [ "$(printf '%s\n' "$out" | grep -c .)" = 1 ] ||
    { echo "FAIL: check-contract's $fopt option printed not one line on $(basename "$1")"; printf '%s\n' "$out" | sed 's/^/    /'; fail=1; }
  v="$(printf '%s\n' "$out" | grep . | head -n 1)"
  if printf '%s\n' "$v" | grep -Eiq '^yes([[:space:],:;(]|$)'; then GD=yes; else GD=no; fi
}
gate_as() {   # gate_as <decision> <label>: the last start did what check-contract read (fail / yes; no: its exit 0)
  case "$1" in
    fail) case "$LAST" in *"refused: the contract fails check-contract"*) ;;
      *) echo "FAIL: $2: check-contract fails it, start-worker did not refuse on it"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac ;;
    yes) printf '%s\n' "$LAST" | grep tests_first | grep -q '§4 step 3' ||
      { echo "FAIL: $2: check-contract reads tests_first yes, no gate refusal"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; } ;;
  esac
}
drop_gate() {   # drop_gate <branch>: a start these cases wrongly let through leaves nothing for the next case
  git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/$1" 2>/dev/null; git -C "$tmp/repo" branch -q -D "$1" 2>/dev/null; : > "$STUB_LOG"
}
# N1: a quoted tests_first value spanning lines reads as yes in check-contract - the gate refuses it too
for qn in dq sq; do
  if [ "$qn" = dq ]; then qc='"'; else qc="'"; fi
  sed "s/^tests_first: yes\$/tests_first: ${qc}yes, because\\
  it is cheap${qc}/" "$cc/budget-time-ok.md" > "$tmp/c276-span-$qn.md"
  { printf 'contract:\n'; cbody "$tmp/c276-span-$qn.md"; } > "$tmp/c276-cspan-$qn.md"
  { printf 'Do it.\n\n'; cat "$tmp/c276-span-$qn.md"; } > "$tmp/brief-span-$qn.md"
  grep -q "^tests_first: ${qc}yes, because\$" "$tmp/c276-span-$qn.md" && grep -q "^  it is cheap${qc}\$" "$tmp/c276-span-$qn.md" &&
    grep -q "^    it is cheap${qc}\$" "$tmp/c276-cspan-$qn.md" || { echo "FAIL: could not write the spanning contracts ($qn)"; fail=1; }
  # the precondition: check-contract passes them (its own reading is yes: the gate's to agree with)
  cc_run "$tmp/c276-span-$qn.md" > /dev/null || { echo "FAIL: check-contract does not pass c276-span-$qn.md"; fail=1; }
  cc_run "$tmp/c276-cspan-$qn.md" > /dev/null || { echo "FAIL: check-contract does not pass c276-cspan-$qn.md"; fail=1; }
  : > "$STUB_LOG"
  check 1 "start: tests_first yes spanning lines ($qn), front matter, no tester flag, dry run" -- start --name "#86 worker: G" "${F[@]}" --branch 86-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-span-$qn.md" --dry-run
  keep_start contract "$tmp/c276-span-$qn.md"; expect_gate "c276-span-$qn.md"; nothing_made 86-gate
  check 1 "start: tests_first yes spanning lines ($qn), front matter, no tester flag" -- start --name "#86 worker: G" "${F[@]}" --branch 86-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-span-$qn.md"
  expect_gate "c276-span-$qn.md"; nothing_made 86-gate; drop_gate 86-gate
  check 1 "start: tests_first yes spanning lines ($qn), a contract: block, no tester flag, dry run" -- start --name "#86 worker: G" "${F[@]}" --branch 86-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-cspan-$qn.md" --dry-run
  keep_start contract "$tmp/c276-cspan-$qn.md"; expect_gate "c276-cspan-$qn.md"; nothing_made 86-gate
  check 1 "start: tests_first yes spanning lines ($qn), in the brief, no tester flag, dry run" -- start --name "#86 worker: G" "${F[@]}" --branch 86-gate --brief-file "$tmp/brief-span-$qn.md" --dry-run
  keep_start brief "$tmp/brief-span-$qn.md"; expect_gate "contract in the brief"; nothing_made 86-gate
  check 1 "start: tests_first yes spanning lines ($qn), in the brief, no tester flag" -- start --name "#86 worker: G" "${F[@]}" --branch 86-gate --brief-file "$tmp/brief-span-$qn.md"
  expect_gate "contract in the brief"; nothing_made 86-gate; drop_gate 86-gate
done
# N2: a valid tests_first yes contract saved with CR-only line endings - check-contract fails it (then
# start-worker refuses on its ERROR) or passes it (then the gate refuses it); never a start without the tester
tr '\n' '\r' < "$cc/budget-time-ok.md" > "$tmp/c276-cr.md"
[ "$(tr -cd '\n' < "$tmp/c276-cr.md" | wc -c | tr -d ' ')" = 0 ] && grep -q 'tests_first: yes' "$tmp/c276-cr.md" ||
  { echo "FAIL: could not write the CR-only contract"; fail=1; }
crd=fail; cc_run "$tmp/c276-cr.md" > /dev/null && crd=yes
: > "$STUB_LOG"
check 1 "start: tests_first yes with CR-only line endings, no tester flag, dry run" -- start --name "#87 worker: G" "${F[@]}" --branch 87-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-cr.md" --dry-run
keep_start contract "$tmp/c276-cr.md"; gate_as "$crd" c276-cr.md; nothing_made 87-gate; drop_gate 87-gate
check 1 "start: tests_first yes with CR-only line endings, no tester flag" -- start --name "#87 worker: G" "${F[@]}" --branch 87-gate --brief-file "$tmp/brief.md" --contract "$tmp/c276-cr.md"
gate_as "$crd" c276-cr.md; nothing_made 87-gate; drop_gate 87-gate
# the agreement guard: for every contract the gate's cases use, and the forms the round-2 review tried,
# start-worker (no tester flag, dry run) does what check-contract reads: refuses on its ERROR, refuses at
# the gate on yes, starts on no - by --contract, and in a brief for the front-matter forms; a start an earlier
# case kept (the same contract by --contract, or a brief of the same bytes) is not run again: the guard's
# checks run on its exit and output
sed 's/$/\r/' "$cc/budget-time-ok.md" > "$tmp/g276-crlf.md"
reused() {   # reused <contract | brief> <file> <expected exit> <label>: a kept start of the same file and form, as the last start
  local k f m
  while IFS="$(printf '\t')" read -r k f m; do
    [ "$k" = "$1" ] || continue
    if [ "$k" = contract ]; then [ "$f" = "$2" ] || continue; else cmp -s "$f" "$2" || continue; fi
    LAST="$(cat "$tmp/kept/$m.out")"; LRC="$(cat "$tmp/kept/$m.rc")"; nr=$((nr + 1))
    [ "$LRC" = "$3" ] || { echo "FAIL ($4, the start kept from an earlier case): expected exit $3, got $LRC"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
    return 0
  done < "$tmp/kept/index"
  return 1
}
gi=0
for gf in "$tmp/c276-yes.md" "$tmp/c276-no.md" "$tmp/budget-time-ok.md" "$tmp/c276-cblock-yes.md" "$tmp/c276-cblock-no.md" "$tmp/c276-body-yes.md" \
  "$cc/budget-time.md" "$cc/quoted.md" "$cc/tests-first-missing.md" "$cc/tests-first-bad.md" "$cc/tests-first-no-reason.md" \
  "$tmp/c276-span-dq.md" "$tmp/c276-span-sq.md" "$tmp/c276-cspan-dq.md" "$tmp/c276-cspan-sq.md" "$tmp/c276-cr.md" \
  "$tmp/g276-crlf.md"; do
  gi=$((gi + 1)); gb="$(basename "$gf")"
  [ -f "$gf" ] || { echo "FAIL: the guard's fixture $gb is missing"; fail=1; continue; }
  cc_decide "$gf"; gd="$GD"; gw=1; [ "$gd" = no ] && gw=0
  : > "$STUB_LOG"
  reused contract "$gf" "$gw" "guard: --contract $gb (check-contract reads: $gd)" ||
  { check "$gw" "guard: --contract $gb (check-contract reads: $gd)" -- start --name "#88 worker: G" "${F[@]}" --branch 88-gate --brief-file "$tmp/brief.md" --contract "$gf" --dry-run; elsewhere "$gf"; }
  gate_as "$gd" "$gb"; [ "$gw" = 0 ] || nothing_made 88-gate
  # a brief holding it: the front-matter forms with LF endings and no BOM (a brief's contract follows its text)
  case "$gb" in g276-crlf.md|c276-cr.md) continue ;; esac
  [ "$(head -n 1 "$gf")" = "---" ] || continue
  { printf 'Do it.\n\n'; cat "$gf"; } > "$tmp/brief-g$gi.md"
  : > "$STUB_LOG"
  reused brief "$tmp/brief-g$gi.md" "$gw" "guard: a brief holding $gb (check-contract reads: $gd)" ||
  { check "$gw" "guard: a brief holding $gb (check-contract reads: $gd)" -- start --name "#88 worker: G" "${F[@]}" --branch 88-gate --brief-file "$tmp/brief-g$gi.md" --dry-run; elsewhere "$tmp/brief-g$gi.md"; }
  gate_as "$gd" "brief with $gb"; [ "$gw" = 0 ] || nothing_made 88-gate
done
drop_gate 88-gate
git -C "$tmp/repo" worktree remove --force "$wtg" 2>/dev/null; git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/78-gate" 2>/dev/null
: > "$STUB_LOG"
check 0 "start: --effort passed to claude" -- start --repo "$tmp/repo" --name "#54 worker: e" --branch 54-effort "${W[@]}" --safety "$tmp/safety.json" --effort low
grep -q -- "--bg --name #54 worker: e --model opus --effort low --permission-mode auto" "$STUB_LOG" ||
  { echo "FAIL: claude did not get --effort low:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/54-effort" 2>/dev/null

# --- a big brief through a file (#291): above 24 000 characters of full launch text (first line + role +
# brief) start-worker writes that text to a file under <config>/coordinator/briefs/ and the session's first
# message is one short instruction naming the file's absolute path (read it in full with the Read tool);
# one output line says the brief goes through a file and names it (the words "brief" and "file", and the
# path); a dry run says so too and creates nothing; at or below the threshold nothing changes. A launch
# that fails: a non-zero exit and a line naming what was created and cleanup-worker. (brief-big.md: the set-up)
# the role's body as start-worker puts it in front of the brief (CRs dropped for the comparison)
# (its leading blank lines are not compared)
wbody="$(awk 'NR == 1 && /^---/ { f = 1; next } f && /^---/ { f = 0; next } !f' "$core/roles/worker.md" | tr -d '\r' | awk 'length || s { s = 1; print }')"
big0=(--repo "$tmp/repo" --name "#91 worker: Big" --model opus --safety "$tmp/safety.json" --report-to "Core lead"); big=("${big0[@]}" --brief-file "$tmp/brief-big.md")
bd291="$tmp/cfg/coordinator/briefs"
# the full launch text: the first line, the report line, a blank, the role, a blank, the brief
is_launch_text() {   # is_launch_text <file> <branch> <brief file>
  local f="$1"
  [ -f "$f" ] || { echo "FAIL: no launch text file $f"; fail=1; return; }
  tr -d '\r' < "$f" | sed -n 1p | grep -q "^FIRST ACTION, before anything else: use the EnterWorktree tool with path = .*/.claude/worktrees/$2\." ||
    { echo "FAIL: $f does not start with the first line"; fail=1; }
  [ "$(tr -d '\r' < "$f" | sed -n 2p)" = 'Report to: the session named "Core lead" (SendMessage) - your report and your questions; if SendMessage is deferred, load it first with ToolSearch (select:SendMessage).' ] &&
    [ -z "$(tr -d '\r' < "$f" | sed -n 3p)" ] || { echo "FAIL: $f lacks the report line and a blank after it"; fail=1; }
  [ "$(tr -d '\r' < "$f" | sed -n '4,$p' | awk 'length || s { s = 1; print }')" = "$(printf '%s\n\n%s' "$wbody" "$(cat "$3")")" ] ||
    { echo "FAIL: $f is not the role and the brief exactly (line 4 on, leading blanks aside)"; tr -d '\r' < "$f" | sed -n '4,$p' | awk 'length || s { s = 1; print }' | diff - <(printf '%s\n\n%s\n' "$wbody" "$(cat "$3")") | head -n 5 | sed 's/^/    /'; fail=1; }
}
# the dry run: says it would go through a file, creates nothing
ls "$bd291" > "$tmp/briefs-before" 2>/dev/null; : > "$STUB_LOG"
check 0 "start: a big brief, dry run" -- start "${big[@]}" --branch 91-big --dry-run
printf '%s\n' "$LAST" | grep -i 'brief' | grep -v -e 'then the brief>' -e '^role ' -e '^contract: ' | grep -iq 'file' || { echo "FAIL: the dry run does not say a big brief would go through a file"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
[ -e "$tmp/repo/.claude/worktrees/91-big" ] && { echo "FAIL: the dry run of a big brief created the worktree"; fail=1; }
git -C "$tmp/repo" show-ref -q --verify refs/heads/91-big && { echo "FAIL: the dry run of a big brief created the branch"; fail=1; }
[ "$(ls "$bd291" 2>/dev/null)" = "$(cat "$tmp/briefs-before")" ] || { echo "FAIL: the dry run of a big brief wrote under $bd291"; fail=1; }
[ -s "$STUB_LOG" ] && { echo "FAIL: the dry run of a big brief called claude"; fail=1; }
# the real start: a short first message naming the file, the file the full launch text, one output line
: > "$STUB_LOG"; rm -f "$STUB_LOG.arg"
check 0 "start: a big brief through a file" -- start "${big[@]}" --branch 91-big
a291="$(cat "$STUB_LOG.arg" 2>/dev/null)"
[ -n "$a291" ] && [ "${#a291}" -lt 2000 ] || { echo "FAIL: the first message of a big brief is not short (${#a291} characters)"; fail=1; }
case "$a291" in *"Read tool"*) ;; *) echo "FAIL: the first message does not say to read the file with the Read tool"; fail=1 ;; esac
case "$a291" in *"Строка 0001"*) echo "FAIL: the big brief went on the command line"; fail=1 ;; esac
if f291="$(argfile "$a291")"; then
  case "$f291" in "$bd291"/*|"$(cd "$bd291" 2>/dev/null && pwd -P)"/*) ;; *) echo "FAIL: the brief file $f291 is not under <config>/coordinator/briefs/"; fail=1 ;; esac
  is_launch_text "$f291" 91-big "$tmp/brief-big.md"
  [ "$(printf '%s\n' "$LAST" | grep -v 'kept for after a compaction' | grep -i 'brief' | grep -i 'file' | grep -cF "$(basename "$f291")")" = 1 ] ||
    { echo "FAIL: no one output line saying the brief goes through the file $(basename "$f291")"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
else echo "FAIL: the first message names no absolute file under coordinator/briefs/: $(printf '%s' "$a291" | head -c 200)"; fail=1; fi
# the kept brief for after a compaction is the full launch text too
s291="$(grep -nxF "#91 worker: Big" "$STUB_LOG.names" | tail -n 1 | cut -d: -f1)"
k291="$bd291/5e550000-0000-4000-8000-$(printf '%012d' "${s291:-0}").md"
is_launch_text "$k291" 91-big "$tmp/brief-big.md"
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/91-big" 2>/dev/null
# a small brief: on the command line as today, no line about a file
: > "$STUB_LOG"; rm -f "$STUB_LOG.arg"
check 0 "start: a small brief on the command line" -- start "${big0[@]}" --branch 91-small --brief-file "$tmp/brief.md"
is_launch_text "$STUB_LOG.arg" 91-small "$tmp/brief.md"
printf '%s\n' "$LAST" | grep -v 'kept for after a compaction' | grep -q 'coordinator[/\\]briefs' &&
  { echo "FAIL: a small brief got a line about a brief file"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/91-small" 2>/dev/null
# a launch that fails: non-zero, the worktree and branch it made named, and how to clean them
: > "$STUB_LOG"
n=$((n + 1)); LAST="$(STUB_BG_RC=3 start "${big0[@]}" --branch 91-fail --brief-file "$tmp/brief.md" 2>&1)"; LRC=$?
[ "$LRC" = 0 ] && { echo "FAIL (start: the launch fails): exited 0"; fail=1; }
case "$LAST" in *91-fail*cleanup-worker*|*cleanup-worker*91-fail*) ;; *) echo "FAIL: a failed launch does not name what it created and cleanup-worker"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac
case "$LAST" in *"trust prompt"*) echo "FAIL: a failed launch that is no trust refusal names the trust step"; fail=1 ;; esac
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/91-fail" 2>/dev/null
# #864: the launch refused because the folder is not trusted ($STUB_BG_ERR: the stub's error text): after the launch failed line, its Created kept, one line names the owner's step
n=$((n + 1)); LAST="$(STUB_BG_RC=1 STUB_BG_ERR="Error: Workspace not trusted" start "${big0[@]}" --branch 91-trust --brief-file "$tmp/brief.md" 2>&1)"; LRC=$?
tl="$(printf '%s\n' "$LAST" | tr -d '\r' | tr '\\' '/' | sed '1,/^launch failed: .*Created: .*91-trust/d')"; ok=1; [ "$LRC" != 0 ] && [ "$(printf '%s\n' "$tl" | grep -c .)" = 1 ] || ok=0
for x in owner claude "trust prompt" "$(basename "$tmp")/repo"; do case "$tl" in *"$x"*) ;; *) ok=0 ;; esac; done
[ $ok = 1 ] || { echo "FAIL (#864, a folder not trusted): want a failed launch and, after its launch failed line with Created, one line holding owner, claude, 'trust prompt' and the folder; got exit $LRC and:"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/91-trust" 2>/dev/null
# #864, round 2: the refusal's text on the launch's stdout while its stderr is not empty (4000 lines, more than a pipe holds: a reader that stops at the first match must not lose it): the same one line after launch failed
n=$((n + 1)); LAST="$(STUB_BG_RC=1 STUB_BG_OUT="Error: Workspace not trusted" STUB_BG_ERR="stub claude: exited" STUB_BG_NOISE=4000 start "${big0[@]}" --branch 91-trust-out --brief-file "$tmp/brief.md" 2>&1)"; LRC=$?
LAST="$(printf '%s\n' "$LAST" | grep -v '^stub claude noise: ')"; printf '%s\n' "$LAST" | grep -qxF 'Error: Workspace not trusted' || { echo "FAIL: the stub's failed launch did not print its \$STUB_BG_OUT line"; fail=1; }
tl="$(printf '%s\n' "$LAST" | tr -d '\r' | tr '\\' '/' | sed '1,/^launch failed: .*Created: .*91-trust-out/d')"; ok=1; [ "$LRC" != 0 ] && [ "$(printf '%s\n' "$tl" | grep -c .)" = 1 ] || ok=0
for x in owner claude "trust prompt" "$(basename "$tmp")/repo"; do case "$tl" in *"$x"*) ;; *) ok=0 ;; esac; done
[ $ok = 1 ] || { echo "FAIL (#864, a folder not trusted, the text on stdout beside a long stderr): want a failed launch and, after its launch failed line with Created, one line holding owner, claude, 'trust prompt' and the folder; got exit $LRC and (the stub's noise lines dropped):"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
git -C "$tmp/repo" worktree remove --force "$tmp/repo/.claude/worktrees/91-trust-out" 2>/dev/null

# --- a lead's notes beside its worktree (#310): start-worker makes <worktree>.lead/ (same parent, the
# worktree's folder name plus .lead) for a lead only, keeps an existing one, and names its absolute path
# in the launch text on a line that says notes; a dry run says it would create it and creates nothing ---
nwt="$tmp/repo/.claude/worktrees"
L=(--repo "$tmp/repo" --model opus --safety "$tmp/safety.json" --report-to "Core lead")
names_notes() {   # names_notes <launch text> <branch>: a line says notes and gives <worktree>.lead by absolute path
  local l p
  l="$(printf '%s\n' "$1" | tr -d '\r' | grep -i notes | grep -F "$2.lead" | head -n 1)"
  [ -n "$l" ] || { echo "FAIL: the launch text has no line naming the notes folder $2.lead"; fail=1; return; }
  p="$(printf '%s' "$l" | grep -oE "(/|[A-Za-z]:[/\\\\])[^ \"'<>()]*$2\\.lead" | head -n 1)"
  [ -n "$p" ] && command -v cygpath >/dev/null 2>&1 && p="$(cygpath -u "$p")"
  [ -n "$p" ] && [ -d "$p" ] && [ "$(cd "$p" && pwd -P)" = "$(cd "$nwt/$2.lead" 2>/dev/null && pwd -P)" ] ||
    { echo "FAIL: the notes line does not give $nwt/$2.lead by absolute path: $l"; fail=1; }
}
: > "$STUB_LOG"
check 0 "start: a lead, dry run - the notes folder" -- start "${L[@]}" --name "#310 lead: Notes" --branch 310-dry --brief-file "$tmp/brief.md" --dry-run
printf '%s\n' "$LAST" | grep -F '[dry-run]' | grep -qF "310-dry.lead" ||
  { echo "FAIL: a lead's dry run does not say it would create 310-dry.lead"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
[ -e "$nwt/310-dry.lead" ] && { echo "FAIL: a lead's dry run created the notes folder"; fail=1; }
[ -e "$nwt/310-dry" ] && { echo "FAIL: a lead's dry run created the worktree"; fail=1; }
[ -s "$STUB_LOG" ] && { echo "FAIL: a lead's dry run called claude"; fail=1; }
rm -f "$STUB_LOG.arg"
check 0 "start: a lead - the notes folder beside the worktree" -- start "${L[@]}" --name "#310 lead: Notes" --branch 310-lead --brief-file "$tmp/brief.md"
[ -d "$nwt/310-lead.lead" ] || { echo "FAIL: no notes folder $nwt/310-lead.lead after a lead's start"; fail=1; }
[ -e "$nwt/310-lead/.lead" ] && { echo "FAIL: the notes folder was made inside the worktree"; fail=1; }
names_notes "$(cat "$STUB_LOG.arg" 2>/dev/null)" 310-lead
# #864: a lead's report line too says how a deferred SendMessage is loaded
tr -d '\r' < "$STUB_LOG.arg" 2>/dev/null | grep -F 'Report to: the session named "Core lead"' | grep -qF 'ToolSearch (select:SendMessage)' || { echo "FAIL (#864): a lead's report line lacks ToolSearch (select:SendMessage)"; fail=1; }
# an existing notes folder is kept: a file in it survives the start
mkdir -p "$nwt/311-lead.lead" && echo kept > "$nwt/311-lead.lead/sub-1.md"
rm -f "$STUB_LOG.arg"
check 0 "start: a lead, the notes folder there already" -- start "${L[@]}" --name "#311 lead: Notes" --branch 311-lead --brief-file "$tmp/brief.md"
[ "$(cat "$nwt/311-lead.lead/sub-1.md" 2>/dev/null)" = kept ] || { echo "FAIL: the existing notes folder's file did not survive the start"; fail=1; }
names_notes "$(cat "$STUB_LOG.arg" 2>/dev/null)" 311-lead
# a big brief: the launch file names the notes folder
rm -f "$STUB_LOG.arg"
check 0 "start: a lead, a big brief - the notes folder in the launch file" -- start "${L[@]}" --name "#312 lead: Notes" --branch 312-lead --brief-file "$tmp/brief-big.md"
[ -d "$nwt/312-lead.lead" ] || { echo "FAIL: no notes folder $nwt/312-lead.lead after a lead's start with a big brief"; fail=1; }
if f310="$(argfile "$(cat "$STUB_LOG.arg" 2>/dev/null)")"; then names_notes "$(cat "$f310" 2>/dev/null)" 312-lead
else echo "FAIL: a lead's big brief went through no launch file"; fail=1; fi
# a worker, a tester and a session with no role: no notes folder, none named
for v in "#313 worker: N|313-w" "#313 tester: N|313-t" "Plain session|313-n"; do
  vn="${v%%|*}" vb="${v#*|}"; rm -f "$STUB_LOG.arg"
  check 0 "start: $vn - no notes folder" -- start "${L[@]}" --name "$vn" --branch "$vb" --brief-file "$tmp/brief.md"
  [ -e "$nwt/$vb.lead" ] && { echo "FAIL ($vn): a notes folder $vb.lead was made"; fail=1; }
  grep -qF "$vb.lead" "$STUB_LOG.arg" 2>/dev/null && { echo "FAIL ($vn): the launch text names a notes folder"; fail=1; }
done
for b in 310-lead 311-lead 312-lead 313-w 313-t 313-n; do git -C "$tmp/repo" worktree remove --force "$nwt/$b" 2>/dev/null; done
# a lead's notes path that is another git worktree (a branch <x>.lead checked out there) is never used:
# start-worker refuses (exit 1) before anything is created, naming the conflict (#310, round 2)
git -C "$tmp/repo" worktree add -q -b 314-lead.lead "$nwt/314-lead.lead" main && echo precious > "$nwt/314-lead.lead/uncommitted.txt"
: > "$STUB_LOG"
check 1 "start: a lead whose notes path is another worktree - refused" -- start "${L[@]}" --name "#314 lead: Notes" --branch 314-lead --brief-file "$tmp/brief.md"
printf '%s\n' "$LAST" | grep -qF "314-lead.lead" || { echo "FAIL: the refusal does not name the notes path 314-lead.lead"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
[ -e "$nwt/314-lead" ] && { echo "FAIL: a refused lead's start created the worktree"; fail=1; }
git -C "$tmp/repo" show-ref -q --verify refs/heads/314-lead && { echo "FAIL: a refused lead's start created the branch"; fail=1; }
[ -s "$STUB_LOG" ] && { echo "FAIL: a refused lead's start called claude"; fail=1; }
[ "$(cat "$nwt/314-lead.lead/uncommitted.txt" 2>/dev/null)" = precious ] || { echo "FAIL: the other worktree's file did not survive"; fail=1; }
git -C "$tmp/repo" worktree remove --force "$nwt/314-lead" 2>/dev/null; git -C "$tmp/repo" worktree remove --force "$nwt/314-lead.lead" 2>/dev/null
# the lead's first line - work only inside the worktree - names the notes folder as the exception, on
# that line or the one right after it, in both launch shapes; a worker's and a tester's first two lines
# stay as they were and name no notes folder
first2() { printf '%s\n' "$(cat "$STUB_LOG.arg" 2>/dev/null)" | tr -d '\r' | sed -n '1,2p'; }
# #737: Claude Code's worktree isolation refuses Write, Edit and NotebookEdit into the notes folder, and may refuse a heredoc whose text holds a git command (#854), so the
# notes line (the one naming <branch>.lead) says how it is written, in both launch shapes: the words cp,
# printf, Write and heredoc, each a whole word in that case, outside the folder's path
notes_how() {   # notes_how <branch> <launch shape>
  local l t miss=""
  l="$(cat "$STUB_LOG.arg" 2>/dev/null | tr -d '\r' | grep -i notes | grep -F "$1.lead" | head -n 1)"
  for t in cp printf Write heredoc; do
    printf '%s\n' "$l" | sed "s#[^ ]*$1\\.lead[^ ]*##g" | grep -qw -- "$t" || miss="$miss $t"
  done
  [ -z "$miss" ] || { echo "FAIL (#737, $2): the notes line does not say how the notes folder is written, missing:$miss"; printf '%s\n' "$l" | sed 's/^/    /'; fail=1; }
}
rm -f "$STUB_LOG.arg"
check 0 "start: a lead - the first line names the notes folder" -- start "${L[@]}" --name "#315 lead: Notes" --branch 315-lead --brief-file "$tmp/brief.md"
first2 | grep -qF "315-lead.lead" ||
  { echo "FAIL: the lead's first-action line and the line after it do not name the notes folder 315-lead.lead"; first2 | sed 's/^/    /'; fail=1; }
notes_how 315-lead "launched from the repository root"
# #854: that line says what was measured - NotebookEdit among the refused tools, and a heredoc that holds a git command
for w854 in NotebookEdit "git command"; do
  tr -d '\r' < "$STUB_LOG.arg" 2>/dev/null | grep -i notes | grep -F "315-lead.lead" | head -n 1 | grep -qF -- "$w854" ||
    { echo "FAIL (#854): the lead's notes line does not name '$w854'"; fail=1; }
done
rm -f "$STUB_LOG.arg"
check 0 "start: a lead launched from another folder - the first line names the notes folder" -- start "${L[@]}" --name "#316 lead: Notes" --branch 316-lead --brief-file "$tmp/brief.md" --launch-from "$tmp/launch"
first2 | grep -qF "316-lead.lead" ||
  { echo "FAIL: the lead's working-copy line and the line after it do not name the notes folder 316-lead.lead"; first2 | sed 's/^/    /'; fail=1; }
notes_how 316-lead "launched from another folder"
for v in "#317 worker: N|317-w"; do
  vn="${v%%|*}" vb="${v#*|}"; rm -f "$STUB_LOG.arg"
  check 0 "start: $vn - the first two lines as before" -- start "${L[@]}" --name "$vn" --branch "$vb" --brief-file "$tmp/brief.md"
  first2 | sed -n 1p | grep -qxE "FIRST ACTION, before anything else: use the EnterWorktree tool with path = .*/$vb\. Work only inside it; never change files outside it\." &&
    first2 | sed -n 2p | grep -qxF 'Report to: the session named "Core lead" (SendMessage) - your report and your questions; if SendMessage is deferred, load it first with ToolSearch (select:SendMessage).' ||
    { echo "FAIL ($vn): the first two lines changed"; first2 | sed 's/^/    /'; fail=1; }
done
for b in 315-lead 316-lead 317-w 317-t; do git -C "$tmp/repo" worktree remove --force "$nwt/$b" 2>/dev/null; done

# --- an assistant (#281): --name "assistant: <name>" (letters, digits, . _ -) and --brief-file
# <repo>/coordinator/assistants/<name>/BRIEF.md start a background session with no worktree and no branch, from the
# --repo root, --settings the --safety file, whose env COORD_ASSISTANT_DIR names that folder. Access points: the
# settings fixture is $tmp/safety.json with the line `"COORD_ASSISTANT_DIR": "<folder>"` added to its env and `"defaultMode": "dontAsk"` to its permissions (#563; the
# folder in the C:/... form on Windows, as a settings file holds it); the stub claude lists every name it started
# (`claude agents --json`, with --all too) and a session of $STUB_LOG.sessions (`<id> <sessionId> <state> <name>`).
# A refusal is exit 1 before anything is created, and its line names what it refuses: the name, BRIEF.md or the
# assistants/ folder, COORD_ASSISTANT_DIR and both folders, the flag (any spelling) with the word assistant, the
# existing session's name and id. The launch text's lines before its first blank line (the first one naming the
# folder, `<folder>/`) say BRIEF.md, NOTES.md, compaction, restart, SendMessage and the --report-to session ---
asnothing() {   # asnothing <what>: no session started, no worktree, no branch but main, nothing added to the folder $ad
  grep -q -- '--bg' "$STUB_LOG" && { echo "FAIL ($1): claude was started"; fail=1; }
  [ -e "$ar/.claude/worktrees" ] && { echo "FAIL ($1): a worktree folder was created"; fail=1; }
  [ "$(git -C "$ar" for-each-ref --format='%(refname)' refs/heads)" = refs/heads/main ] || { echo "FAIL ($1): a branch was created"; fail=1; }
  [ "$(ls -A "$ad" | tr '\n' ' ')" = "BRIEF.md NOTES.md " ] || { echo "FAIL ($1): the folder $ad changed:"; ls -A "$ad" | sed 's/^/    /'; fail=1; }
}
mkas timesheet; tsd="$ad"; tsf="$asf"
exb="$(cksum < "$ar/.git/info/exclude" 2>/dev/null)"; bdb="$(ls "$tmp/cfg/coordinator/briefs" 2>/dev/null)"
: > "$STUB_LOG"
check 0 "start: an assistant, dry run" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$tsd/BRIEF.md" --safety "$tsf" --dry-run
expect_in "[dry-run]"; expect_in "assistant: timesheet"
asnothing "an assistant, dry run"
[ -e "$ar/.claude" ] && { echo "FAIL (an assistant, dry run): $ar/.claude was created"; fail=1; }
[ "$(cksum < "$ar/.git/info/exclude" 2>/dev/null)" = "$exb" ] || { echo "FAIL (an assistant, dry run): info/exclude changed"; fail=1; }
[ "$(ls "$tmp/cfg/coordinator/briefs" 2>/dev/null)" = "$bdb" ] || { echo "FAIL (an assistant, dry run): a brief file was written"; fail=1; }
: > "$STUB_LOG"; rm -f "$STUB_LOG.arg"
check 0 "start: an assistant" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$tsd/BRIEF.md" --safety "$tsf"
tr -d '\r' < "$STUB_LOG.arg" 2>/dev/null | grep -F 'Questions to: the session named "Core lead"' | grep -qF 'ToolSearch (select:SendMessage)' || { echo "FAIL (#864): an assistant's questions line lacks ToolSearch (select:SendMessage)"; fail=1; }
grep -qF -- "--bg --name assistant: timesheet --model sonnet --permission-mode dontAsk --settings " "$STUB_LOG" &&
  grep -F -- "--bg --name assistant: timesheet" "$STUB_LOG" | grep -qF "as-timesheet.json" ||
  { echo "FAIL (an assistant): claude got unexpected arguments:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
grep -qx "cwd $(cd "$ar" && pwd -P)" "$STUB_LOG" || { echo "FAIL (an assistant): not launched from the repository root:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
[ -e "$ar/.claude/worktrees" ] && { echo "FAIL (an assistant): a worktree folder was created"; fail=1; }
[ "$(git -C "$ar" for-each-ref --format='%(refname)' refs/heads)" = refs/heads/main ] || { echo "FAIL (an assistant): a branch was created"; fail=1; }
[ "$(ls -A "$tsd" | tr '\n' ' ')" = "BRIEF.md NOTES.md " ] || { echo "FAIL (an assistant): start-worker wrote into the folder"; fail=1; }
ahead="$(tr -d '\r' < "$STUB_LOG.arg" 2>/dev/null | tr '\\' '/' | awk '!length { exit } { print }')"
case "$(printf '%s\n' "$ahead" | sed -n 1p)" in *"$(basename "$tmp")/arepo/coordinator/assistants/timesheet/"*) ;;
  *) echo "FAIL (an assistant): the launch text's first line does not name the folder .../coordinator/assistants/timesheet/"; printf '%s\n' "$ahead" | sed 's/^/    /'; fail=1 ;; esac
for x in BRIEF.md NOTES.md SendMessage '"Core lead"' compact restart; do
  printf '%s\n' "$ahead" | grep -qiF -- "$x" || { echo "FAIL (an assistant): the launch text's first lines do not say $x"; printf '%s\n' "$ahead" | sed 's/^/    /'; fail=1; }
done
grep -q EnterWorktree "$STUB_LOG.arg" 2>/dev/null && { echo "FAIL (an assistant): the launch text sends it into a worktree"; fail=1; }
grep -qF 'Log the hours (the fixture brief of timesheet).' "$STUB_LOG.arg" 2>/dev/null || { echo "FAIL (an assistant): the brief is not in the launch text"; fail=1; }
expect_in 'claude attach "assistant: timesheet"'
# an assistant (a session named `assistant: ...`) keeps the subscribe line, not the watch list (#365)
expect_in 'subscribe: SendMessage(to: "assistant: timesheet", notify_when_idle: true)'
expect_no_line "watch:"
# its session exists now (listed): a second start of that name is refused
: > "$STUB_LOG"
check 1 "start: an assistant whose session exists" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$tsd/BRIEF.md" --safety "$tsf"
says "an assistant whose session exists" "assistant: timesheet"; ad="$tsd"; asnothing "an assistant whose session exists"
# a stopped (done) session of that name, listed by --all only: refused, the line naming it and its id
mkas jira
printf '%s %s %s %s\n' ab12cd34 ab12cd34-1111-4222-8333-444455556666 done "assistant: jira" > "$STUB_LOG.sessions"
: > "$STUB_LOG"
check 1 "start: an assistant whose stopped session is listed" -- start "${A[@]}" --name "assistant: jira" --brief-file "$ad/BRIEF.md" --safety "$asf"
says "an assistant whose stopped session is listed" "assistant: jira" ab12cd34; asnothing "an assistant whose stopped session is listed"
: > "$STUB_LOG.sessions"
# roles/assistant.md heads the brief when the core has it (a copy of the core with a fixture role), by the role
# mechanism; without it the brief goes alone
acore="$mtmp/acore"; ncore="$mtmp/ncore"
mkdir -p "$acore" "$ncore" && core_copy "$core/scripts" "$core/roles" "$acore/" && core_copy "$core/scripts" "$core/roles" "$ncore/"
rm -f "$ncore/roles/assistant.md"
printf -- '---\nname: assistant\n---\nYou are an assistant (the fixture role of tests/workers).\n' > "$acore/roles/assistant.md"
mkas r1; : > "$STUB_LOG"; rm -f "$STUB_LOG.arg"
core="$acore" check 0 "start: an assistant, roles/assistant.md there" -- start "${A[@]}" --name "assistant: r1" --brief-file "$ad/BRIEF.md" --safety "$asf"
expect_in "role assistant: roles/assistant.md heads the brief"
tr -d '\r' < "$STUB_LOG.arg" 2>/dev/null | awk '/^You are an assistant \(the fixture role/ { r = NR } /^Log the hours \(the fixture brief of r1\)/ { b = NR } END { exit !(r && b && r < b) }' ||
  { echo "FAIL (an assistant, roles/assistant.md there): the role does not head the brief"; fail=1; }
mkas r2; : > "$STUB_LOG"; rm -f "$STUB_LOG.arg"
core="$ncore" check 0 "start: an assistant, no roles/assistant.md" -- start "${A[@]}" --name "assistant: r2" --brief-file "$ad/BRIEF.md" --safety "$asf"
case "$LAST" in *"role assistant"*) echo "FAIL (an assistant, no roles/assistant.md): a role line"; fail=1 ;; esac
grep -qF 'Log the hours (the fixture brief of r2).' "$STUB_LOG.arg" 2>/dev/null || { echo "FAIL (an assistant, no roles/assistant.md): the brief is not in the launch text"; fail=1; }
# names outside letters, digits, . _ - are refused, the line naming the name (its folder and settings there)
for nm in "time sheet"; do
  mkas "$nm"; : > "$STUB_LOG"
  check 1 "start: an assistant named '$nm'" -- start "${A[@]}" --name "assistant: $nm" --brief-file "$ad/BRIEF.md" --safety "$asf"
  says "an assistant named '$nm'" "$nm"; asnothing "an assistant named '$nm'"
done
# the brief: another file name, a folder outside assistants/, another assistant's folder
ad="$tsd"; : > "$STUB_LOG"
check 1 "start: an assistant, --brief-file NOTES.md" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$tsd/NOTES.md" --safety "$tsf"
says "an assistant, --brief-file NOTES.md" BRIEF.md; asnothing "an assistant, --brief-file NOTES.md"
mkas other; od="$ad"; ofs="$asf"; ad="$tsd"; : > "$STUB_LOG"
check 1 "start: an assistant, another assistant's folder" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$od/BRIEF.md" --safety "$ofs"
says "an assistant, another assistant's folder" assistants; asnothing "an assistant, another assistant's folder"
# COORD_ASSISTANT_DIR missing, or naming another folder: refused, naming both
: > "$STUB_LOG"
check 1 "start: an assistant, no COORD_ASSISTANT_DIR" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$tsd/BRIEF.md" --safety "$tmp/safety.json"
says "an assistant, no COORD_ASSISTANT_DIR" COORD_ASSISTANT_DIR assistants/timesheet; asnothing "an assistant, no COORD_ASSISTANT_DIR"
: > "$STUB_LOG"
check 1 "start: an assistant, COORD_ASSISTANT_DIR another folder" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$tsd/BRIEF.md" --safety "$ofs"
says "an assistant, COORD_ASSISTANT_DIR another folder" COORD_ASSISTANT_DIR assistants/other; says "an assistant, COORD_ASSISTANT_DIR another folder" assistants/timesheet
asnothing "an assistant, COORD_ASSISTANT_DIR another folder"
# a worker's flags with an assistant are refused, the line naming the flag and the assistant
ad="$tsd"; ash="$(git -C "$ar" rev-parse HEAD)"; mkdir -p "$tmp/as-tt"
for v in "branch|--branch|70-as"; do
  vk="${v%%|*}"; vr="${v#*|}"; vf="${vr%%|*}"; vv="${vr#*|}"
  : > "$STUB_LOG"
  check 1 "start: an assistant given $vf" -- start "${A[@]}" --name "assistant: timesheet" --brief-file "$tsd/BRIEF.md" --safety "$tsf" "$vf" "$vv"
  printf '%s\n' "$LAST" | tr 'A-Z' 'a-z' | tr -d '-' | grep -F "$vk" | grep -q assistant ||
    { echo "FAIL (an assistant given $vf): no line names the flag and the assistant"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
  asnothing "an assistant given $vf"
  [ -e "$tmp/as-wt" ] && { echo "FAIL (an assistant given $vf): a worktree root was created"; fail=1; }
done
# --model, --safety and --report-to are required as for the other roles
for v in "--safety|$tsf"; do
  vf="${v%%|*}"; R=(--repo "$ar" --name "assistant: timesheet" --brief-file "$tsd/BRIEF.md" --model sonnet --safety "$tsf" --report-to "Core lead")
  a=(); i=0; while [ $i -lt ${#R[@]} ]; do [ "${R[$i]}" = "$vf" ] || a+=("${R[$i]}" "${R[$((i + 1))]}"); i=$((i + 2)); done
  : > "$STUB_LOG"
  check 1 "start: an assistant without $vf" -- start "${a[@]}"
  asnothing "an assistant without $vf"
  expect_no_line "watch:"; expect_no_line "subscribe:"   # refused: neither line (#365)
done

# --- the round and money gate (#381, the header): dry runs on a fixture run log, its columns in their own order ---
rg="$tmp/rgrepo"; git init -q -b main "$rg"; git -C "$rg" config core.autocrlf false; mkdir -p "$rg/coordinator"
{ printf 'date\trole\ttask\tcost\tkind\tmodel\tresult\tstart\n'
  rgl() { printf '2026-11-01\t%s\t%s\t%s\tordinary\topus\tdone\t2026-11-01T%02d:00:00Z\n' "$1" "$2" "$3" "$RGN"; RGN=$((RGN + 1)); }
  RGN=1
  rgl tester 501 1.00; rgl worker 501 3.00; rgl verifier 501 1.50
  rgl worker 5010 90; rgl worker 5010 90; rgl worker 5010 90                # a longer id: not task 501
  rgl tester 502 'in a1b2c3d4'; rgl worker 502 2.00; rgl verifier 502 0.50; rgl worker 502 2.50
  rgl tester 503 2.00; rgl worker 503 7.00; rgl verifier 503 3.00           # one worker row, exactly twice 6
  rgl worker 504.1 1.00; rgl worker 504.1 1.00                              # a sub-contract's own two rounds
  rgl worker gps-1 1.00; rgl worker gps-1 1.00; rgl worker gps-10 1.00; rgl worker 426-2 1.00; rgl worker 426-2 1.00   # ids with letters and a dash (#616)
  for i in 1 2 3 4 5 6 7 8 9; do rgl worker 613 4.00; done; rgl tester 613-C 1.25   # a task in parts (#793): nine rounds of 613, past twice 14; part C's tester
  rgl worker 501-B 1.00; rgl worker 501-B 1.00                              # a part's own two rounds
} > "$rg/coordinator/RUNS.tsv"
g -C "$rg" add -A; g -C "$rg" commit -q -m init
rgr="$tmp/rgnolog"; git init -q -b main "$rgr"; g -C "$rgr" commit -q --allow-empty -m init
rgc 501 14 > "$tmp/rg501.md"; rgc 502 14 > "$tmp/rg502.md"; rgc 503 6 > "$tmp/rg503.md"; rgc 502 1 > "$tmp/rg502t.md"   # rg502t: 5.00 is past three times 1
{ printf 'Fix it.\n\n'; cat "$tmp/rg502.md"; } > "$tmp/brief-rg502.md"
RG=(--repo "$rg" --model opus --safety "$tmp/safety.json" --report-to x)
rgone() {   # rgone <what>: exactly one line starting `round gate: `
  [ "$(printf '%s\n' "$LAST" | tr -d '\r' | grep -c '^round gate: ')" = 1 ] ||
    { echo "FAIL ($1): not exactly one line starting 'round gate: '"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
}
rgrefused() { case "$LAST" in *"[dry-run]"*) echo "FAIL ($1): the dry run went on after the refusal"; fail=1 ;; esac; }
check 0 "gate: a second round starts, other tasks' spend aside" -- start --name "#501 worker: G" "${RG[@]}" --branch 501-g --brief-file "$tmp/brief.md" --contract "$tmp/rg501.md" --dry-run
expect_in "[dry-run]"; case "$LAST" in *"refused"*) echo "FAIL (gate: a second round): refused"; fail=1 ;; esac
check 0 "gate: a third round under twice the estimate goes on, journaled" -- start --name "#502 worker: G" "${RG[@]}" --branch 502-g --brief-file "$tmp/brief-rg502.md" --dry-run
says "gate: a third round under twice" "round gate: " "round 3" "task 502" "spent 5.00 against estimate 14" "API list price - the coordinator's own decision (under 3x): journal it"; expect_in "[dry-run]"; rgone "gate: a third round under twice"
check 0 "gate: exactly twice the estimate in round 2 goes on, journaled" -- start --name "#503 worker: G" "${RG[@]}" --branch 503-g --brief-file "$tmp/brief.md" --contract "$tmp/rg503.md" --dry-run
says "gate: exactly twice the estimate" "round gate: " "round 2" "task 503" "spent 12.00 against estimate 6" "API list price - the coordinator's own decision (under 3x): journal it"; expect_in "[dry-run]"; rgone "gate: exactly twice the estimate"
check 0 "gate: --owner-ok passes and prints the words" -- start --name "#502 worker: G" "${RG[@]}" --branch 502-g --brief-file "$tmp/brief-rg502.md" --owner-ok "the owner said go on" --dry-run
expect_in "the owner said go on"; expect_in "[dry-run]"
check 1 "gate: blank --owner-ok words pass nothing" -- start --name "#502 worker: G" "${RG[@]}" --branch 502-g --brief-file "$tmp/brief.md" --contract "$tmp/rg502t.md" --owner-ok " " --dry-run
says "gate: blank --owner-ok words pass nothing" "refused: " "round 3" "task 502"; rgrefused "gate: blank --owner-ok words"
check 1 "gate: the log given by --runs" -- start --name "#502 worker: G" --repo "$rgr" --model opus --safety "$tmp/safety.json" --report-to x --runs "$rg/coordinator/RUNS.tsv" --branch 502-g --brief-file "$tmp/brief.md" --contract "$tmp/rg502t.md" --dry-run; says "gate: --runs" "refused: " "round 3" "task 502"; rgrefused "gate: --runs"
check 0 "gate: no log, no gate" -- start --name "#502 worker: G" --repo "$rgr" --model opus --safety "$tmp/safety.json" --report-to x --branch 502-g --brief-file "$tmp/brief-rg502.md" --dry-run
expect_in "[dry-run]"; rgone "gate: no log"
rgc 504.1 14 > "$tmp/rg504.md"
check 0 "gate: a lead's sub-contract has no gate" -- start --name "#504.1 worker: G" "${RG[@]}" --go "go" --branch 504-1-g --brief-file "$tmp/brief.md" --contract "$tmp/rg504.md" --dry-run
expect_in "[dry-run]"; rgone "gate: a lead's sub-contract"
mkas rg; cp "$rg/coordinator/RUNS.tsv" "$ar/coordinator/RUNS.tsv"
check 0 "gate: an assistant has no gate" -- start "${A[@]}" --name "assistant: rg" --brief-file "$ad/BRIEF.md" --safety "$asf" --dry-run
expect_in "[dry-run]"; rgone "gate: an assistant"
rm -f "$ar/coordinator/RUNS.tsv"
# no contract (#616): the id from the name `#<id> <role>:`; earlier worker rows gate it by the round count, the cost rule said not to apply
NC=("${RG[@]}" --brief-file "$tmp/brief.md" --dry-run)
check 0 "gate, no contract: a second round starts" -- start --name "#501 worker: G" "${NC[@]}" --branch 501-g
says "gate, no contract: a second round" "round gate: " "round 2" "task 501" "no contract" "the cost rule could not apply"; expect_in "[dry-run]"; rgone "gate, no contract: a second round"
check 1 "gate, no contract: a third round is refused" -- start --name "#502 worker: G" "${NC[@]}" --branch 502-g
says "gate, no contract: a third round is refused" "refused: " "round 3" "task 502" "no contract" "the cost rule could not apply"; rgrefused "gate, no contract: a third round"
check 1 "gate, no contract: a lead's third round is refused" -- start --name "#502 lead: G" "${NC[@]}" --branch 502-g
says "gate, no contract: a lead's third round is refused" "refused: " "round 3" "task 502" "no contract"; rgrefused "gate, no contract: a lead's third round"
check 0 "gate, no contract: --owner-ok passes and prints the words" -- start --name "#502 worker: G" "${NC[@]}" --branch 502-g --owner-ok "the owner said go on"
says "gate, no contract: --owner-ok" "round gate: " "round 3" "task 502" "the cost rule could not apply" "the owner said go on"; expect_in "[dry-run]"; rgone "gate, no contract: --owner-ok"
check 0 "gate, no contract: twice the spend alone is no refusal" -- start --name "#503 worker: G" "${NC[@]}" --branch 503-g
says "gate, no contract: twice the spend alone" "round gate: " "round 2" "task 503"; expect_in "[dry-run]"
check 1 "gate, no contract: an id of letters and a dash, a third round is refused" -- start --name "#gps-1 worker: G" "${NC[@]}" --branch gps-1-g
says "gate, no contract: an id of letters and a dash" "refused: " "round 3" "task gps-1," "no contract"; rgrefused "gate, no contract: an id of letters and a dash"
check 0 "gate, no contract: rows of 426-2 are not task 426" -- start --name "#426 worker: G" "${NC[@]}" --branch 426-g
expect_in "round gate: no contract, no gate"; expect_in "[dry-run]"; rgone "gate, no contract: rows of 426-2"
check 0 "gate, no contract: an id with no rows, as before" -- start --name "#777 worker: G" "${NC[@]}" --branch 777-g
expect_in "round gate: no contract, no gate"; expect_in "[dry-run]"; rgone "gate, no contract: an id with no rows"
check 0 "gate, no contract: a lead's sub-task, as before" -- start --name "#504.1 worker: G" "${NC[@]}" --go "go" --branch 504-1-g
expect_in "round gate: no contract, no gate"; rgone "gate, no contract: a lead's sub-task"
check 0 "gate, no contract: another role, as before" -- start --name "#502 verifier: G" "${NC[@]}" --branch 502-g
expect_in "round gate: a verifier, no gate"; rgone "gate, no contract: another role"
# a task in parts (#793, CORE §4 step 5): a part's own id `<n>-<part>` is counted on its own rows; a refusal of an id with no part points at the rule
rgx() {   # rgx <what> <line>: one output line is exactly <line>; a refusal (`refused: ...`): exactly <line>, then the role tail (#882, decision (2)) - every refusal here is of a session named `worker`
  local w="$2"; case "$w" in "refused: "*) w="$w - role worker read from the name (a role is written \`<role>:\` or \`<role> r<n>:\`, after an optional \`#<id> \`)" ;; esac
  printf '%s\n' "$LAST" | tr -d '\r' | grep -Fxq -- "$w" || { echo "FAIL ($1): no line is exactly: $w"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }; }
rgc 613 14 > "$tmp/rg613.md"; rgc 613-C 14 > "$tmp/rg613c.md"; rgc 501-B 0.5 > "$tmp/rg501b.md"; rgc 613 12 > "$tmp/rg613t.md"   # 36.00 is exactly three times 12
RGP="API list price - three times the estimate needs the owner's word, for this task and up to a named amount: --owner-ok <the owner's words> (CORE §4 step 5)"
RG3="API list price - a third round with no estimate needs the owner's word: --owner-ok <the owner's words> (CORE §4 step 5)"; RGJ="API list price - the coordinator's own decision (under 3x): journal it"
check 0 "parts: 613-C beside nine rounds of 613 is its round 1" -- start --name "#613-C worker: G" "${RG[@]}" --branch 613-C-g --brief-file "$tmp/brief.md" --contract "$tmp/rg613c.md" --dry-run
rgx "parts: 613-C round 1" "round gate: round 1, task 613-C, spent 1.25 against estimate 14, API list price"; expect_in "[dry-run]"; rgone "parts: 613-C round 1"
check 1 "parts: 613's tenth round is refused, pointing at the rule" -- start --name "#613 worker: G" "${RG[@]}" --branch 613-g --brief-file "$tmp/brief.md" --contract "$tmp/rg613t.md" --dry-run
rgx "parts: 613 refused" "refused: round 10, task 613, spent 36.00 against estimate 12, $RGP (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)"; rgrefused "parts: 613 refused"
check 1 "parts: a part's own third round is refused, no clause" -- start --name "#501-B worker: G" "${RG[@]}" --branch 501-B-g --brief-file "$tmp/brief.md" --contract "$tmp/rg501b.md" --dry-run
rgx "parts: 501-B refused" "refused: round 3, task 501-B, spent 2.00 against estimate 0.5, $RGP"; rgrefused "parts: 501-B refused"
check 0 "parts: --owner-ok passes 613, the line as before" -- start --name "#613 worker: G" "${RG[@]}" --branch 613-g --brief-file "$tmp/brief.md" --contract "$tmp/rg613.md" --owner-ok "the owner said go on" --dry-run
rgx "parts: 613 --owner-ok" "round gate: round 10, task 613, spent 36.00 against estimate 14, API list price - passed on the owner's words: the owner said go on"; expect_in "[dry-run]"; rgone "parts: 613 --owner-ok"
check 1 "parts: no contract, 613 refused as before, no clause" -- start --name "#613 worker: G" "${NC[@]}" --branch 613-g
rgx "parts: no contract" "refused: round 10, task 613, spent 36.00, no contract so no estimate: the cost rule could not apply, the round count only, $RG3"; rgrefused "parts: no contract"
# #847: an id is a part only when the text before its last dash ends in a digit (613-C, 613-2, gps-7-C); a prefixed id (gps-7, ARXVR-12) is no part: the clause
{ sed -n 1p "$rg/coordinator/RUNS.tsv"; RGN=1; for i in gps-7 ARXVR-12 613-C 613-2 gps-7-C; do rgl worker $i 1.00; rgl worker $i 1.00; done; } > "$tmp/rg847.tsv"
for i in gps-7:clause ARXVR-12:clause 613-C: 613-2: gps-7-C:; do h="${i#*:}"; i="${i%:*}"; rgc "$i" 0.5 > "$tmp/rg847.md"
  check 1 "parts (#847): $i's third round is refused" -- start --name "#$i worker: G" "${RG[@]}" --runs "$tmp/rg847.tsv" --branch "$i-g" --brief-file "$tmp/brief.md" --contract "$tmp/rg847.md" --dry-run
  rgx "parts (#847): $i, ${h:-no clause}" "refused: round 3, task $i, spent 2.00 against estimate 0.5, $RGP${h:+ (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)}"; rgrefused "parts (#847): $i"; done
# #886: the owner is asked at three times the estimate, whatever the round; under it round 3 or twice is the coordinator's own, one line. 503 spent 12.00, round 2:
G3=(--name "#503 worker: G" "${RG[@]}" --branch 503-g --brief-file "$tmp/brief.md" --contract "$tmp/rg886.md" --dry-run)
for e in "6.01:API list price" "4.01:$RGJ"; do h="${e#*:}"; e="${e%%:*}"; rgc 503 "$e" > "$tmp/rg886.md"; check 0 "gate (#886): 12.00 against $e goes on" -- start "${G3[@]}"
  rgx "gate (#886): 12.00 against $e" "round gate: round 2, task 503, spent 12.00 against estimate $e, $h"; expect_in "[dry-run]"; rgone "gate (#886): 12.00 against $e"; done
rgc 503 4 > "$tmp/rg886.md"; check 1 "gate: three times the estimate is refused" -- start "${G3[@]}"
rgx "gate: exactly three times, round 2" "refused: round 2, task 503, spent 12.00 against estimate 4, $RGP (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)"; rgrefused "gate: exactly three times, round 2"
check 0 "gate (#886): --owner-ok passes three times the estimate" -- start "${G3[@]}" --owner-ok "the owner said go on"
rgx "gate (#886): three times, --owner-ok" "round gate: round 2, task 503, spent 12.00 against estimate 4, API list price - passed on the owner's words: the owner said go on"; expect_in "[dry-run]"; rgone "gate (#886): three times, --owner-ok"
rgc 613-C 0.4 > "$tmp/rg886.md"; check 1 "gate (#886): past three times in round 1 is refused; a part, no clause" -- start --name "#613-C worker: G" "${RG[@]}" --branch 613-C-g --brief-file "$tmp/brief.md" --contract "$tmp/rg886.md" --dry-run
rgx "gate (#886): past three times, round 1" "refused: round 1, task 613-C, spent 1.25 against estimate 0.4, $RGP"; rgrefused "gate (#886): past three times, round 1"
# a contract with no budget.cost: no estimate, so round 2 goes on with today's line and round 3 needs the owner's words, as with no contract
for i in 501 502; do rgc $i 14 | sed '/^  cost: /d' > "$tmp/rg886-$i.md"; done; G3=("${RG[@]}" --brief-file "$tmp/brief.md" --dry-run)
check 0 "gate (#886): no budget.cost, a second round starts" -- start --name "#501 worker: G" "${G3[@]}" --branch 501-g --contract "$tmp/rg886-501.md"
says "gate (#886): no budget.cost, round 2" "round gate: " "round 2" "task 501" "spent 5.50"; expect_in "[dry-run]"; case "$LAST" in *"journal it"*) echo "FAIL (gate (#886): no budget.cost, round 2): the line of an estimate"; fail=1 ;; esac
check 1 "gate (#886): no budget.cost, a third round is refused" -- start --name "#502 worker: G" "${G3[@]}" --branch 502-g --contract "$tmp/rg886-502.md"
says "gate (#886): no budget.cost, round 3" "refused: round 3, task 502, spent 5.00" "$RG3 (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)"; rgrefused "gate (#886): no budget.cost, round 3"
check 0 "gate (#886): no budget.cost, --owner-ok passes the third round" -- start --name "#502 worker: G" "${G3[@]}" --branch 502-g --contract "$tmp/rg886-502.md" --owner-ok "the owner said go on"
says "gate (#886): no budget.cost, --owner-ok" "round gate: round 3, task 502, spent 5.00" "API list price - passed on the owner's words: the owner said go on"; expect_in "[dry-run]"; rgone "gate (#886): no budget.cost, --owner-ok"
# the worker's cases (task 886): a lead at three times; round 3 at exactly twice; a sum three times its estimate in cents only (3 * 1.1 is above 3.3 in binary); budget.cost 0 or no number is no estimate
rgc 503 4 > "$tmp/rg886.md"; check 1 "gate (#886): a lead at three times the estimate is refused" -- start --name "#503 lead: G" "${G3[@]}" --branch 503-g --contract "$tmp/rg886.md"
says "gate (#886): a lead at three times" "refused: round 2, task 503, spent 12.00 against estimate 4, $RGP (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5) - role lead read from the name"; rgrefused "gate (#886): a lead at three times"
rgc 502 2.5 > "$tmp/rg886.md"; check 0 "gate (#886): round 3 at exactly twice the estimate goes on, journaled" -- start --name "#502 worker: G" "${G3[@]}" --branch 502-g --contract "$tmp/rg886.md"
rgx "gate (#886): round 3 at exactly twice" "round gate: round 3, task 502, spent 5.00 against estimate 2.5, $RGJ"; expect_in "[dry-run]"; rgone "gate (#886): round 3 at exactly twice"
{ sed -n 1p "$rg/coordinator/RUNS.tsv"; RGN=1; rgl worker 886 3.30; } > "$tmp/rg886.tsv"; rgc 886 1.1 > "$tmp/rg886.md"
check 1 "gate (#886): 3.30 against 1.1 is three times the estimate" -- start --name "#886 worker: G" "${G3[@]}" --runs "$tmp/rg886.tsv" --branch 886-g --contract "$tmp/rg886.md"
rgx "gate (#886): 3.30 against 1.1" "refused: round 2, task 886, spent 3.30 against estimate 1.1, $RGP (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)"; rgrefused "gate (#886): 3.30 against 1.1"
for e in 0 soon; do rgc 502 $e > "$tmp/rg886.md"; check 1 "gate (#886): budget.cost $e is no estimate, a third round is refused" -- start --name "#502 worker: G" "${G3[@]}" --branch 502-g --contract "$tmp/rg886.md"
  says "gate (#886): budget.cost $e, round 3" "refused: round 3, task 502, spent 5.00 against estimate $e, $RG3 (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)"; rgrefused "gate (#886): budget.cost $e, round 3"
  rgc 503 $e > "$tmp/rg886.md"; check 0 "gate (#886): budget.cost $e is no estimate, a second round goes on whatever the spend" -- start --name "#503 worker: G" "${G3[@]}" --branch 503-g --contract "$tmp/rg886.md"
  rgx "gate (#886): budget.cost $e, round 2" "round gate: round 2, task 503, spent 12.00 against estimate $e, API list price"; expect_in "[dry-run]"; done
# the watch: line's cost limit (#831): ` $<limit>` at its end (dollars; trailing zeros allowed) by the round gate's numbers; dry runs print the name
wend() { local l; l="$(printf '%s\n' "$LAST" | tr -d '\r' | grep '^watch:')"; printf '%s\n' "$l" | grep -Eq -- "list: $2\$" || { echo "FAIL (watch limit: $1): the watch: line does not end with /list: $2/: $l"; fail=1; }; }
check 0 "watch limit: a second round, the remainder" -- start --name "#501 worker: G" "${RG[@]}" --branch 501-g --brief-file "$tmp/brief.md" --contract "$tmp/rg501.md" --dry-run
wend "the remainder 14 - 5.50" '#501 worker: G \$8\.50*'
rgc 501 5 > "$tmp/rg501o.md"
check 0 "watch limit: a round after an overshoot, a quarter" -- start --name "#501 worker: G" "${RG[@]}" --branch 501-g --brief-file "$tmp/brief.md" --contract "$tmp/rg501o.md" --dry-run
wend "spent 5.50 of 5: a quarter of 5" '#501 worker: G \$1\.250*'
check 0 "watch limit: a sub-contract, budget.cost" -- start --name "#504.1 worker: G" "${RG[@]}" --go "go" --branch 504-1-g --brief-file "$tmp/brief.md" --contract "$tmp/rg504.md" --dry-run
wend "a sub-contract" '#504\.1 worker: G \$14(\.0+)?'
check 0 "watch limit: no run log, budget.cost" -- start --name "#501 worker: G" --repo "$rgr" --model opus --safety "$tmp/safety.json" --report-to x --branch 501-g --brief-file "$tmp/brief.md" --contract "$tmp/rg501.md" --dry-run
wend "no run log" '#501 worker: G \$14(\.0+)?'
check 0 "watch limit: a tester, a quarter" -- start --name "#501 tester: G" "${RG[@]}" --branch 501-g --brief-file "$tmp/brief.md" --contract "$tmp/rg501.md" --dry-run
wend "a tester" '#501 tester: G \$3\.50*'
check 0 "watch limit: no contract, no limit" -- start --name "#501 worker: G" "${NC[@]}" --branch 501-g
wend "no contract" '#501 worker: G'

# --- the lead's go gate (#558): a lead's sub-task (named `#<n>.<m>`, or reporting to a `#<n> lead:`) starts only on the coordinator's go ---
gl="$tmp/repo/.claude/worktrees/558-lead"; git -C "$tmp/repo" worktree add -q --no-track -b 558-lead "$gl" main
GS=(--repo "$tmp/repo" --model opus --safety "$tmp/safety.json" --brief-file "$tmp/brief.md" --base 558-lead --dry-run)
gorefused() { says "$1" "refused: " "send the plan, wait for go"; case "$LAST" in *"[dry-run]"*) echo "FAIL ($1): the dry run went on"; fail=1 ;; esac; }
check 1 "go: a sub-task by its name, no go" -- start "${GS[@]}" --name "#558.1 worker: G" --branch 558-1-g --report-to x; gorefused "go: by its name"
check 1 "go: a sub-task reporting to a lead, no go" -- start "${GS[@]}" --name "#558 worker: G" --branch 558-2-g --report-to "#558 lead: L"; gorefused "go: reporting to a lead"
check 1 "go: blank --go words are no go" -- start "${GS[@]}" --name "#558.1 worker: G" --branch 558-1-g --report-to x --go " "; gorefused "go: blank words"
mkdir -p "$gl.lead"; printf '\n' > "$gl.lead/go.txt"
check 1 "go: an empty go file is no go" -- start "${GS[@]}" --name "#558.1 worker: G" --branch 558-1-g --report-to x; gorefused "go: an empty go file"
check 0 "go: --go passes and prints the words" -- start "${GS[@]}" --name "#558.1 worker: G" --branch 558-1-g --report-to x --go "go: the budget is now 9"
says "go: --go" "go: the budget is now 9"; expect_in "[dry-run]"
printf '2026-11-09T10:00:00Z go: the budget is now 12\n' > "$gl.lead/go.txt"
check 0 "go: the go file beside the lead's notes" -- start "${GS[@]}" --name "#558.1 worker: G" --branch 558-1-g --report-to "#558 lead: L"
says "go: the go file" "go.txt" "go: the budget is now 12"; expect_in "[dry-run]"
for v in "#558 worker: G" "#558 lead: G"; do
  check 0 "go: the coordinator's own start ($v) is unchanged" -- start "${F[@]}" --brief-file "$tmp/brief.md" --name "$v" --branch 558-c --dry-run
  expect_in "[dry-run]"; expect_no_line "go gate"; case "$LAST" in *refused*) echo "FAIL (go: $v): refused"; fail=1 ;; esac
done
rm "$gl.lead/go.txt"; rmdir "$gl.lead"; git -C "$tmp/repo" worktree remove "$gl"; git -C "$tmp/repo" branch -q -D 558-lead

# --- the contract's copy (#387, the header): real starts on the stub, its worktrees left to the temporary folder ---
cb="$tmp/cbrepo" cbd="$tmp/cbrepo/coordinator/briefs"; git init -q -b main "$cb"; g -C "$cb" commit -q --allow-empty -m init; mkdir -p "$cbd"; git init -q -b main "$tmp/cb2"; g -C "$tmp/cb2" commit -q --allow-empty -m init
{ printf -- '---\nbounds:\n  - src/* 9\nwall: only a test\n'; rgc 601 14 | sed 1d; } > "$tmp/cb.md"; { printf 'Fix it.\n\n'; cat "$tmp/cb.md"; } > "$tmp/brief-cb.md"; rgc 602 14 | sed '/^bounds:/,/^  - /d' > "$tmp/cbn.md"; sed 's/^touches: .*/touches: [none]/' "$tmp/cbn.md" > "$tmp/cb0.md"; sed 's/^touches: .*/touches: ["none"]/' "$tmp/cbn.md" > "$tmp/cbq.md"; sed 's/^tests_first: no.*/tests_first: yes/' "$tmp/cb.md" > "$tmp/cby.md"
CB=(--model opus --safety "$tmp/safety.json" --report-to x); CBW=(--repo "$cb" "${CB[@]}" --brief-file "$tmp/brief.md")
cbone() { [ "$(printf '%s\n' "$LAST" | grep -c -- "$1")" = 1 ] || { echo "FAIL (copy): not exactly one line naming $1"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }; }
cbno() { [ -z "$(ls -A "${2:-$cbd}" 2>/dev/null)" ] || { echo "FAIL (copy, $1): written:"; ls -A "${2:-$cbd}" | sed 's/^/    /'; fail=1; }; }
check 0 "copy: a tester writes nothing" -- start --name "#601 tester: C" "${CBW[@]}" --branch 601-t --contract "$tmp/cb.md"; cbno tester
check 0 "copy: no bounds, nothing" -- start --name "#602 worker: C" "${CBW[@]}" --branch 602-n --contract "$tmp/cbn.md"; cbno "no bounds"
check 1 "copy: a refused start writes nothing" -- start --name "#601 worker: C" "${CBW[@]}" --branch 601-y --contract "$tmp/cby.md"; cbno "a refused start"
check 0 "copy: no coordinator/briefs, nothing there; #927: none quoted, no bounds: the file in the config folder" -- start --name "#602 worker: C" --repo "$tmp/cb2" "${CB[@]}" --brief-file "$tmp/brief.md" --branch 601-b --contract "$tmp/cbq.md"; cbno "no folder" "$tmp/cb2/coordinator"; says "#927: none quoted, no bounds" "contract written for check-bounds: " "/coordinator/briefs/contract-601-b-"
check 0 "copy: a worker's, a / in the branch" -- start --name "#601 worker: C" "${CBW[@]}" --branch 601/a-b --contract "$tmp/cb.md"; cbone 601-a-b-contract.md
tr -d '\r' < "$cbd/601-a-b-contract.md" 2>/dev/null | cmp -s - "$tmp/cb.md" || { echo "FAIL (copy): 601-a-b-contract.md is not the contract"; fail=1; }
echo older > "$cbd/601-c-contract.md"; check 0 "copy: a lead's, from the brief, over an older copy" -- start --name "#601 lead: C" --repo "$cb" "${CB[@]}" --brief-file "$tmp/brief-cb.md" --branch 601-c; cbone 601-c-contract.md
grep -q '^bounds:' "$cbd/601-c-contract.md" && ! grep -q older "$cbd/601-c-contract.md" || { echo "FAIL (copy): the older copy was not overwritten by the contract"; fail=1; }
echo older > "$cbd/601-d-contract.md"; check 0 "copy: a dry run names it, writes nothing" -- start --name "#601 worker: C" "${CBW[@]}" --branch 601-d --contract "$tmp/cb.md" --dry-run; cbone 601-d-contract.md
[ "$(cat "$cbd/601-d-contract.md")" = older ] || { echo "FAIL (copy): the dry run overwrote the copy"; fail=1; }
for cbx in "601-g|coordinator/briefs"; do cbb="${cbx%%|*}"; cbc="${cbx#*|}/$cbb-contract.md"; cp "$tmp/cb.md" "$cbd/$cbb-contract.md"; cd "$cb" || exit 1; check 0 "copy: --contract named as the copy itself, $cbb" -- start --name "#601 worker: $cbb" "${CBW[@]}" --branch "$cbb" --contract "$cbc"; cd - >/dev/null || exit 1
  cmp -s "$tmp/cb.md" "$cbd/$cbb-contract.md" && grep -qxF "#601 worker: $cbb" "$STUB_LOG.names" || { echo "FAIL (copy, --contract named as the copy itself, $cbb): its bytes changed ($(wc -c < "$cbd/$cbb-contract.md") of $(wc -c < "$tmp/cb.md")), or claude was not started"; fail=1; }; done
[ "$(git -C "$cb" rev-list --all --count)" = 1 ] || { echo "FAIL (copy): start-worker committed"; fail=1; }
# #864: a contract lacking a bound glob of the queue's copy (the 746 shape: a merge round's own bounds under the same id), in the brief or by --contract, never replaces it: the copy stays,
# the one line naming it holds the globs missing and CONTRACT.md, the launch text names it, the start goes on; a later round holding every glob (#840) is written over it
sed -e 's|^  - src/\* 9|  - CHANGELOG.md 3|' -e 's|^  - sort.sh 10|  - PatchNotes.lua 2|' "$tmp/cb.md" > "$tmp/cbm.md"; { printf 'Merge it.\n\n'; cat "$tmp/cbm.md"; } > "$tmp/brief-cbm.md"; sed 's|^  - src/\* 9|  - src/* 12|' "$tmp/cb.md" > "$tmp/cbr.md"
for xb in 864-k 864-m; do xa=(--brief-file "$tmp/brief-cbm.md"); [ "$xb" = 864-k ] || xa=(--brief-file "$tmp/brief.md" --contract "$tmp/cbm.md"); cp "$tmp/cb.md" "$cbd/$xb-contract.md"; rm -f "$STUB_LOG.arg"
  check 0 "#864 copy: fewer globs than the copy's, ${xa[2]:---brief-file}" -- start --name "#601 worker: $xb" --repo "$cb" "${CB[@]}" "${xa[@]}" --branch "$xb"; cbone "$xb-contract.md"; says "#864 copy $xb: the copy's line" "$xb-contract.md" 'src/*' sort.sh CONTRACT.md
  cmp -s "$tmp/cb.md" "$cbd/$xb-contract.md" && grep -qxF "#601 worker: $xb" "$STUB_LOG.names" && grep -F check-bounds "$STUB_LOG.arg" | grep -qF "$xb-contract.md" || { echo "FAIL (#864 copy $xb): the copy with more globs was overwritten, claude was not started, or the launch text does not name the copy"; fail=1; }; done
# #864, round 2: the kept line also names the next step for a deliberate replacement - the words `remove` and `edit` (whole words, any letter case: the copy is edited or removed first)
n=$((n + 1)); kl="$(printf '%s\n' "$LAST" | tr -d '\r' | grep -F 'contract copy kept' | grep -F 864-m-contract.md)"
printf '%s\n' "$kl" | grep -iw remove | grep -qiw edit || { echo "FAIL (#864 copy: the kept line names the next step): the 'contract copy kept' line lacks the word remove or the word edit (a deliberate replacement: edit or remove the copy first):"; printf '%s\n' "${kl:-(no such line)}" | sed 's/^/    /'; fail=1; }
# #864, round 2: "lacks any", not "lacks all" (the real 746 shape kept two globs, lost four): a contract keeping one of the copy's globs (sort.sh) and lacking another (src/*)
# keeps the copy too; its one line names the glob missing, not the one kept
sed 's|^  - src/\* 9|  - CHANGELOG.md 3|' "$tmp/cb.md" > "$tmp/cbp.md"; cp "$tmp/cb.md" "$cbd/864-p-contract.md"
grep -qxF '  - sort.sh 10' "$tmp/cbp.md" && grep -qxF '  - CHANGELOG.md 3' "$tmp/cbp.md" && ! grep -qF 'src/* 9' "$tmp/cbp.md" || { echo "FAIL: the fixture contract cbp.md does not keep sort.sh and lack src/*"; fail=1; }
check 0 "#864 copy: one of the copy's globs kept, another lacking" -- start --name "#601 worker: 864-p" "${CBW[@]}" --branch 864-p --contract "$tmp/cbp.md"; cbone 864-p-contract.md; says "#864 copy 864-p: the copy's line" 'contract copy kept' 864-p-contract.md 'src/*' CONTRACT.md
cmp -s "$tmp/cb.md" "$cbd/864-p-contract.md" && grep -qxF "#601 worker: 864-p" "$STUB_LOG.names" && ! printf '%s\n' "$LAST" | grep -F 'contract copy kept' | grep -qF 'sort.sh' ||
  { echo "FAIL (#864 copy 864-p): a contract keeping one glob of the copy and lacking another overwrote it, claude was not started, or the kept line names the glob the contract keeps (sort.sh)"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
cp "$tmp/cb.md" "$cbd/864-r-contract.md"; check 0 "#864 copy: a later round with every glob is written" -- start --name "#601 worker: 864-r" "${CBW[@]}" --branch 864-r --contract "$tmp/cbr.md"; says "#864 copy: written" "contract copied for the merge queue: " 864-r-contract.md
tr -d '\r' < "$cbd/864-r-contract.md" | cmp -s - "$tmp/cbr.md" || { echo "FAIL (#864 copy): a later round's contract with every glob was not written over the copy"; fail=1; }
# #745: the launch text's line that says check-bounds names a contract file (absolute, `contract` in its name) that exists and check-bounds accepts: the queue's copy where <state>/briefs/ is, else one start-worker writes
# #927: 927-a, the same for `touches: [none]` without `bounds:` - roles/worker.md asks for the check there too
sed '/^touches:/d' "$tmp/cb.md" > "$tmp/c750.md"
for x in "750-a|$cb|c750" "750-b|$tmp/cb2|c750" "927-a|$cb|cb0"; do xb="${x%%|*}" xr="${x#*|}" xc="$tmp/${x##*|}.md"; xr="${xr%|*}"; rm -f "$STUB_LOG.arg"
  check 0 "#745: a start with --contract, $xb" -- start --name "#601 worker: $xb" --repo "$xr" "${CB[@]}" --brief-file "$tmp/brief.md" --branch "$xb" --contract "$xc"
  p="$(tr -d '\r' < "$STUB_LOG.arg" | grep -F check-bounds | grep -oE '([A-Za-z]:)?[/\\][^ "`<>()]*contract[^ "`<>()/\\]*\.md' | head -n 1)"
  [ -f "$p" ] || { echo "FAIL (#745 $xb): no line of the launch text with check-bounds names a contract file that exists: '$p'"; fail=1; continue; }
  [ "$xr" != "$cb" ] || case "$p" in *coordinator[/\\]briefs[/\\]"$xb"-contract.md) ;; *) echo "FAIL (#745 $xb): not the queue's copy: $p"; fail=1 ;; esac
  n=$((n + 1)); o="$(cd "$xr" && bash "$core/scripts/check-bounds.sh" "$p" main...HEAD 2>&1)" && case "$o" in *"check-bounds: OK"*) ;; *) false ;; esac || { echo "FAIL (#745 $xb): check-bounds does not accept $p:"; printf '%s\n' "$o" | sed 's/^/    /'; fail=1; }
done; cbno "no folder, with bounds" "$tmp/cb2/coordinator"

# --- one coordinator, a second repository (#613, the header): the whole cycle from the first repository's state folder - the round gate, the contract's copy, the merge queue's bounds - in a repository with no coordinator/ ---
st="$tmp/st1/coordinator" s2="$tmp/st2"; mkdir -p "$st/briefs"; git init -q --bare "$tmp/st2.git"; git init -q -b main "$s2"; git -C "$s2" config core.autocrlf false
g -C "$s2" commit -q --allow-empty -m init; git -C "$s2" remote add origin "$tmp/st2.git"; git -C "$s2" push -q origin main 2>/dev/null
{ printf 'date\trole\ttask\tcost\tkind\tmodel\tresult\tstart\n'; for sth in 1 2; do printf '2026-11-01\tworker\tgps-7\t1.00\tordinary\topus\tdone\t2026-11-01T0%s:00:00Z\n' "$sth"; done; } > "$st/RUNS.tsv"
{ printf -- '---\nwall: only a test\n'; rgc gps-7 14 | sed -e 1d -e 's|^  - sort.sh 10|  - tests/*/run.* 3|'; } > "$tmp/st.md"
ST=(--name "#gps-7 worker: S" --repo "$s2" --model opus --safety "$tmp/safety.json" --report-to x --brief-file "$tmp/brief.md" --branch gps-7-x --contract "$tmp/st.md")
sed 's/^  cost: .*/  cost: 0.5/' "$tmp/st.md" > "$tmp/st3x.md"; check 1 "state: the round gate reads <state>/RUNS.tsv" -- start "${ST[@]}" --contract "$tmp/st3x.md" --state "$st" --dry-run
says "state: the round gate" "refused: " "round 3" "task gps-7," "spent 2.00 against estimate 0.5"
check 0 "state: without it, as before - no run log, no copy" -- start "${ST[@]}" --dry-run
expect_in "round gate: no run log, no gate"; case "$LAST" in *"copy the contract"*) echo "FAIL (state: without it): a copy is named"; fail=1 ;; esac
check 1 "state: not a folder is refused" -- start "${ST[@]}" --state "$tmp/st1/no-such" --dry-run; says "state: not a folder" "tate" "st1/no-such" "not a folder"
# the state paths loud (#633, #635): a --state folder holding neither RUNS.tsv nor briefs/ (the project root, the natural typo) and a --runs file that does not
# exist are refused before anything is made; a fresh folder (briefs/, no run log yet) starts; --runs beside --state wins; a relative --state prints the absolute copy
check 1 "state: a folder that is not a coordinator's is refused" -- start "${ST[@]}" --state "$tmp/st1"; says "state: not a coordinator's" "tate" "st1 holds neither RUNS.tsv nor briefs/"
check 1 "runs: a file that does not exist is refused" -- start "${ST[@]}" --runs "$tmp/st1/no-such.tsv"; says "runs: a missing file" "uns" "st1/no-such.tsv does not exist"
check 1 "runs: a missing file beside --state is refused" -- start "${ST[@]}" --state "$st" --runs "$tmp/st1/no-such.tsv" --owner-ok "the owner said go on"; says "runs beside state: a missing file" "st1/no-such.tsv does not exist"
[ ! -e "$s2/.claude/worktrees/gps-7-x" ] && [ ! -e "$st/briefs/gps-7-x-contract.md" ] || { echo "FAIL (state paths): a refused start made the worktree or the copy"; fail=1; }
mkdir -p "$tmp/st3/briefs"; check 0 "state: a fresh folder, briefs/ and no RUNS.tsv yet, starts" -- start "${ST[@]}" --state "$tmp/st3" --dry-run; expect_in "round gate: no run log, no gate"
sed -n '1,2p' "$st/RUNS.tsv" > "$tmp/st-r.tsv"; check 0 "state: --runs beside --state wins" -- start "${ST[@]}" --state "$st" --runs "$tmp/st-r.tsv" --dry-run; says "state: --runs wins" "round gate: " "round 2" "spent 1.00"
strel() { (cd "$tmp/st1" && start "${ST[@]}" --state coordinator --owner-ok "the owner said go on" --dry-run); }
check 0 "state: a relative --state, the copy named by its absolute path" -- strel; says "state: relative" "copy the contract" "$(basename "$tmp")/st1/coordinator/briefs/gps-7-x-contract.md"
check 0 "state: a real start copies the contract to <state>/briefs/" -- start "${ST[@]}" --state "$st" --owner-ok "the owner said go on"
says "state: the copy's line" "contract copied for the merge queue: " "st1/coordinator/briefs/gps-7-x-contract.md"; says "state: the gate's line" "round gate: " "round 3" "task gps-7," "the owner said go on"
tr -d '\r' < "$st/briefs/gps-7-x-contract.md" 2>/dev/null | cmp -s - "$tmp/st.md" && [ ! -e "$s2/coordinator" ] ||
  { echo "FAIL (state): <state>/briefs/gps-7-x-contract.md is not the contract, or the second repository got a coordinator/"; fail=1; }
# the merge queue in the second repository, its PR's head five lines over a bound of three: found through the same --state (the stub gh answers `pr view` with $STUB_HEADS)
stw="$s2/.claude/worktrees/gps-7-x"; mkdir -p "$stw/tests/a"; printf '1\n2\n3\n4\n5\n' > "$stw/tests/a/run.sh"; g -C "$stw" add -A; g -C "$stw" commit -q -m five; git -C "$stw" push -q origin gps-7-x 2>/dev/null
stq() { cd "$s2" || return 9; bash "$core/scripts/merge-queue.sh" land 7 --dry-run --state "$st"; }
STUB_HEADS="OPEN false $(git -C "$stw" rev-parse HEAD) gps-7-x main false" check 3 "state: the merge queue finds the copy and checks the bounds there" -- stq
printf '%s\n' "$LAST" | tr -d '\r' | grep -qxF 'OVER BOUNDS 7 tests/*/run.* 5/3' || { echo "FAIL (state: the merge queue): no line OVER BOUNDS 7 tests/*/run.* 5/3"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
mkas st-a; mkdir -p "$ar/coordinator/briefs"; check 0 "state: an assistant's folder is <state>/assistants/<name>" -- start --name "assistant: st-a" --repo "$s2" --state "$ar/coordinator" --model sonnet --report-to x --brief-file "$ad/BRIEF.md" --safety "$asf" --dry-run; expect_in "[dry-run]"

# --- cleanup-worker ---
wt="$tmp/repo/.claude/worktrees/12-fix"
[ -d "$wt" ] || git -C "$tmp/repo" worktree add -q -b 12-fix "$wt" main   # the worktree the start-worker section's real start made, when that section is not in this part
check 3 "cleanup: mistyped worktree path" -- cleanup --worktree "$tmp/repo/.claude/worktrees/12-fxi" --session s1
expect_in "NO WORKTREE"
check 3 "cleanup: the main checkout" -- cleanup --worktree "$tmp/repo"
# a commit of its own: never pushed is refused (an empty never-pushed branch is removed, #257, below)
g -C "$wt" commit -q --allow-empty -m first
check 3 "cleanup: never pushed" -- cleanup --worktree "$wt"
expect_in "NO UPSTREAM"
g -C "$wt" commit -q --allow-empty -m work && git -C "$wt" push -q -u origin 12-fix 2>/dev/null
head="$(git -C "$wt" rev-parse HEAD)"
echo dirt > "$wt/dirt.txt"
check 3 "cleanup: uncommitted changes" -- cleanup --worktree "$wt"
expect_in "NOT CLEAN"
mv "$wt/dirt.txt" "$tmp/dirt.txt"
STUB_GH_RC=1 check 3 "cleanup: gh fails" -- cleanup --worktree "$wt"
expect_in "UNKNOWN"
STUB_HEADS="" check 3 "cleanup: no merged PR" -- cleanup --worktree "$wt"
expect_in "NOT MERGED"
STUB_HEADS="0123456789012345678901234567890123456789" check 3 "cleanup: merged PR of an older use of the branch name" -- cleanup --worktree "$wt"
expect_in "branch name reused"
: > "$STUB_LOG"
# --session followed by a flag: a usage error, not a session called --dry-run and a real cleanup
STUB_HEADS="$head" check 1 "cleanup: --session followed by a flag" -- cleanup --worktree "$wt" --session --dry-run
expect_in "got the flag --dry-run"
[ -d "$wt" ] || { echo "FAIL: --session --dry-run removed the worktree"; fail=1; }
[ -s "$STUB_LOG" ] && { echo "FAIL: --session --dry-run called claude"; fail=1; }
STUB_HEADS="$head" check 0 "cleanup: dry run" -- cleanup --worktree "$wt" --session s1 --dry-run
expect_in "[dry-run]"
[ -d "$wt" ] || { echo "FAIL: the dry run removed the worktree"; fail=1; }
# it reads the listing (the session's folder, CORE §1.17), and stops or removes nothing
grep -v -x 'agents --json --all' "$STUB_LOG" | grep -q . && { echo "FAIL: the dry run called claude beyond the listing:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
STUB_HEADS="$head" check 0 "cleanup: merged" -- cleanup --worktree "$wt" --session s1
expect_in "cleaned: s1"
[ -d "$wt" ] && { echo "FAIL: the worktree is still there"; fail=1; }
grep -qx "stop s1" "$STUB_LOG" && grep -qx "rm s1" "$STUB_LOG" || { echo "FAIL: the session was not stopped and removed"; fail=1; }
# a branch pushed without -u (no upstream configured): origin/<branch> counts as its remote branch
wt2="$tmp/repo/.claude/worktrees/13-fix"
git -C "$tmp/repo" worktree add -q -b 13-fix "$wt2" main && g -C "$wt2" commit -q --allow-empty -m work2
check 3 "cleanup: not on the remote at all" -- cleanup --worktree "$wt2"
expect_in "NO UPSTREAM"
git -C "$wt2" push -q origin 13-fix 2>/dev/null
STUB_HEADS="$(git -C "$wt2" rev-parse HEAD)" check 0 "cleanup: pushed without -u" -- cleanup --worktree "$wt2" --session s2
expect_in "cleaned: s2"
# the server added a commit on top of the pushed head (gh pr update-branch) and the branch was deleted
# after the merge: the local origin/<branch> stays at the pushed head, the merged PR's head is newer
wt3="$tmp/repo/.claude/worktrees/15-fix"
git -C "$tmp/repo" worktree add -q -b 15-fix "$wt3" main && g -C "$wt3" commit -q --allow-empty -m work3
git -C "$wt3" push -q -u origin 15-fix 2>/dev/null
git clone -q "$tmp/remote.git" "$tmp/server" 2>/dev/null && git -C "$tmp/server" checkout -q 15-fix &&
  g -C "$tmp/server" commit -q --allow-empty -m "merge main into 15-fix" && git -C "$tmp/server" push -q origin 15-fix 2>/dev/null
prhead="$(git -C "$tmp/server" rev-parse HEAD)"
git -C "$tmp/server" push -q origin --delete 15-fix 2>/dev/null
git -C "$tmp/remote.git" config uploadpack.allowAnySHA1InWant true
STUB_HEADS="$prhead" check 0 "cleanup: a server-side commit on the merged PR's head" -- cleanup --worktree "$wt3" --session s3
expect_in "cleaned: s3"
expect_in "server-side commit"

# fetch.prune: the merged branch's remote branch was deleted and the script's own fetch prunes
# origin/<branch> - the merged PR's head still shows every commit is on the remote
wt4="$tmp/repo/.claude/worktrees/16-fix"
git -C "$tmp/repo" worktree add -q -b 16-fix "$wt4" main && g -C "$wt4" commit -q --allow-empty -m work4
git -C "$wt4" push -q -u origin 16-fix 2>/dev/null
h4="$(git -C "$wt4" rev-parse HEAD)"
git -C "$wt4" push -q origin --delete 16-fix 2>/dev/null
git -C "$tmp/repo" config fetch.prune true
STUB_HEADS="$h4" check 0 "cleanup: the remote branch pruned after the merge" -- cleanup --worktree "$wt4" --session s4
expect_in "cleaned: s4"
expect_in "remote branch is gone"
git -C "$tmp/repo" config --unset fetch.prune

# --- the session's two ids (#151): stop / rm take the short job id, a full sessionId is mapped to it
# through claude agents --json --all; a session still listed after rm is reported, never `cleaned` ---
mk 17-fix
# the listing gives the job id (here not the sessionId's first 8 characters, so the mapping is proven)
sid=5f0e1d2c-1111-4222-8333-444455556666
printf '%s %s %s %s\n' a1b2c3d4 "$sid" running "#17 worker: Fix" > "$SS"
: > "$STUB_LOG"
STUB_HEADS="$h" check 0 "cleanup: a full sessionId, dry run" -- cleanup --worktree "$w" --session "$sid" --dry-run
expect_in "[dry-run] claude rm a1b2c3d4"
grep -q -e '^stop' -e '^rm' "$STUB_LOG" && { echo "FAIL: the dry run stopped or removed a session"; fail=1; }
STUB_HEADS="$h" check 0 "cleanup: a full sessionId mapped to its job id" -- cleanup --worktree "$w" --session "$sid"
expect_in "session $sid: job id a1b2c3d4"
expect_in "cleaned: a1b2c3d4"
grep -qx "stop a1b2c3d4" "$STUB_LOG" && grep -qx "rm a1b2c3d4" "$STUB_LOG" || { echo "FAIL: the job id was not stopped and removed:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
grep -q a1b2c3d4 "$SS" && { echo "FAIL: the session is still listed"; fail=1; }
[ -d "$w" ] && { echo "FAIL: the worktree is still there"; fail=1; }
# a full sessionId the listing does not have: its first 8 characters
mk 18-fix
STUB_HEADS="$h" check 0 "cleanup: an unlisted full sessionId, dry run" -- cleanup --worktree "$w" --session 9abcdef0-1111-4222-8333-444455556666 --dry-run
expect_in "[dry-run] claude rm 9abcdef0"
# claude rm fails and the session stays listed (stopped already, so the stop fails too): SESSION KEPT,
# exit 4, the worktree and branch left as is; after the session is gone, the same command cleans
printf '%s %s %s %s\n' 2be9934b 2be9934b-aaaa-4bbb-8ccc-dddddddddddd done "#18 worker: Fix" > "$SS"
STUB_RM_FAIL="Error: cannot remove 2be9934b" STUB_HEADS="$h" check 4 "cleanup: claude rm fails" -- cleanup --worktree "$w" --session 2be9934b-aaaa-4bbb-8ccc-dddddddddddd
expect_in "SESSION KEPT: 2be9934b (claude rm failed: Error: cannot remove 2be9934b)"
case "$LAST" in *cleaned*) echo "FAIL: cleaned although the session is still listed"; fail=1 ;; esac
[ -d "$w" ] && git -C "$tmp/repo" show-ref -q --verify refs/heads/18-fix || { echo "FAIL: the worktree or branch was removed although the session is kept"; fail=1; }
grep -q 2be9934b "$SS" || { echo "FAIL: the stub lost the session"; fail=1; }
STUB_HEADS="$h" check 0 "cleanup: run again once rm works" -- cleanup --worktree "$w" --session 2be9934b
expect_in "cleaned: 2be9934b"
[ -s "$SS" ] && { echo "FAIL: the session is still listed"; fail=1; }

# --- own sessions only (CORE §1.17): a session the listing gives a working folder outside the project
# (the repository's main checkout, its .claude/worktrees, the worktree) is never stopped or removed:
# SESSION FOREIGN, exit 5, the worktree and branch kept. The folders as the real listing gives them: as
# they lie on disk, on Windows in the C:\... form ---
mk 19-fix
printf '%s %s %s %s\n' c0ffee01 c0ffee01-1111-4222-8333-444455556666 running "#19 worker: Fix" > "$SS"
printf 'c0ffee01\t%s\n' "$(native "$w")" > "$SS.cwd"
STUB_HEADS="$h" check 0 "cleanup: a session in the worktree" -- cleanup --worktree "$w" --session c0ffee01
expect_in "cleaned: c0ffee01"
mk 20-fix
for f in other repo-old; do
  : > "$STUB_LOG"
  printf '%s %s %s %s\n' f0e1d2c3 f0e1d2c3-1111-4222-8333-444455556666 running "#20 worker: Fix" > "$SS"
  fw="$(native "$tmp/$f")"; printf 'f0e1d2c3\t%s\n' "$fw" > "$SS.cwd"
  STUB_HEADS="$h" check 5 "cleanup: a session in $f" -- cleanup --worktree "$w" --session f0e1d2c3
  expect_in "SESSION FOREIGN: f0e1d2c3 ($fw): not this project's session - nothing done"
  case "$LAST" in *cleaned*) echo "FAIL: cleaned a session of another folder"; fail=1 ;; esac
  grep -q -e '^stop' -e '^rm' "$STUB_LOG" && { echo "FAIL: a session of another folder was stopped or removed:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
  [ -d "$w" ] && git -C "$tmp/repo" show-ref -q --verify refs/heads/20-fix || { echo "FAIL: the worktree or branch was removed for a foreign session"; fail=1; }
  grep -q f0e1d2c3 "$SS" || { echo "FAIL: the stub lost the foreign session"; fail=1; }
done
# by its full sessionId, and in a dry run
STUB_HEADS="$h" check 5 "cleanup: a foreign session by its full sessionId" -- cleanup --worktree "$w" --session f0e1d2c3-1111-4222-8333-444455556666
expect_in "SESSION FOREIGN: f0e1d2c3 ("
STUB_HEADS="$h" check 5 "cleanup: a foreign session, dry run" -- cleanup --worktree "$w" --session f0e1d2c3 --dry-run
expect_in "SESSION FOREIGN: f0e1d2c3 ("
grep -q -e '^stop' -e '^rm' "$STUB_LOG" && { echo "FAIL: a session of another folder was stopped or removed"; fail=1; }
# launched from the repository's root (the usual case), its folder written with a trailing separator
printf 'f0e1d2c3\t%s\n' "$rp$sep" > "$SS.cwd"
STUB_HEADS="$h" check 0 "cleanup: a session in the repository's root" -- cleanup --worktree "$w" --session f0e1d2c3
expect_in "cleaned: f0e1d2c3"
# the self-test's shape: a worktree under another folder's .claude/worktrees (a state repository's,
# started from the project root), the session in that folder - its folder is the project's
mkdir -p "$tmp/project2"
w="$tmp/project2/.claude/worktrees/22-fix"
git -C "$tmp/repo" worktree add -q -b 22-fix "$w" main && g -C "$w" commit -q --allow-empty -m 22-fix && git -C "$w" push -q -u origin 22-fix 2>/dev/null
h="$(git -C "$w" rev-parse HEAD)"
printf '%s %s %s %s\n' 5e1f7e57 5e1f7e57-1111-4222-8333-444455556666 running "#st1 worker: selftest" > "$SS"
printf '5e1f7e57\t%s\n' "$(native "$tmp/project2")" > "$SS.cwd"
STUB_HEADS="$h" check 0 "cleanup: the session in the folder that holds the worktree" -- cleanup --worktree "$w" --session 5e1f7e57
expect_in "cleaned: 5e1f7e57"
# the same root in another letter case is the root where letter case in paths is ignored (Windows, macOS)
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*|Darwin)
  mk 21-fix
  printf '%s %s %s %s\n' 0a0b0c0d 0a0b0c0d-1111-4222-8333-444455556666 running "#21 worker: Fix" > "$SS"
  printf '0a0b0c0d\t%s\n' "$(printf '%s' "$rp" | tr '[:lower:]' '[:upper:]')" > "$SS.cwd"
  STUB_HEADS="$h" check 0 "cleanup: the root in another letter case" -- cleanup --worktree "$w" --session 0a0b0c0d
  expect_in "cleaned: 0a0b0c0d" ;;
esac

# --- findings of a macOS review: an upper-case sessionId, a session folder through a symlink (a junction on Windows) to the repository, a non-ASCII letter in another case, no claude on PATH ---
# a full sessionId typed in upper case is the listed session: here a foreign one, so nothing is removed
mk 23-fix
printf '%s %s %s %s\n' f0e1d2c3 f0e1d2c3-1111-4222-8333-444455556666 running "#23 worker: Fix" > "$SS"
printf 'f0e1d2c3\t%s\n' "$(native "$tmp/other")" > "$SS.cwd"
: > "$STUB_LOG"
STUB_HEADS="$h" check 5 "cleanup: a full sessionId in upper case" -- cleanup --worktree "$w" --session F0E1D2C3-1111-4222-8333-444455556666
expect_in "SESSION FOREIGN: f0e1d2c3 ("
[ -d "$w" ] || { echo "FAIL: an upper-case sessionId removed the worktree"; fail=1; }
grep -q -e '^stop' -e '^rm' "$STUB_LOG" && { echo "FAIL: an upper-case sessionId stopped or removed a session"; fail=1; }
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    # the listing gives the session's folder through a junction to the repository (C:\...): own
    MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' cmd /c mklink /J "$(cygpath -w "$tmp/repo-link")" "$(cygpath -w "$tmp/repo")" >/dev/null 2>&1
    printf 'f0e1d2c3\t%s\n' "$(cygpath -w "$tmp/repo-link")" > "$SS.cwd"
    STUB_HEADS="$h" check 0 "cleanup: the session's folder through a junction" -- cleanup --worktree "$w" --session f0e1d2c3 --dry-run
    expect_in "[dry-run] claude rm f0e1d2c3" ;;
  *)
    # the listing gives the session's folder through a symlink to the repository (macOS: /tmp is one): own
    ln -s "$tmp/repo" "$tmp/repo-link"
    printf 'f0e1d2c3\t%s\n' "$tmp/repo-link" > "$SS.cwd"
    STUB_HEADS="$h" check 0 "cleanup: the session's folder through a symlink" -- cleanup --worktree "$w" --session f0e1d2c3 --dry-run
    expect_in "[dry-run] claude rm f0e1d2c3" ;;
esac
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*|Darwin)
  # a non-ASCII letter in another case is the same folder on APFS and NTFS (in a UTF-8 locale, as a
  # session runs; Git Bash's tr folds ASCII only)
  git clone -q "$tmp/remote.git" "$tmp/Ü/proj" 2>/dev/null
  w="$tmp/Ü/proj/.claude/worktrees/24-fix"
  git -C "$tmp/Ü/proj" worktree add -q -b 24-fix "$w" origin/main && g -C "$w" commit -q --allow-empty -m 24-fix && git -C "$w" push -q -u origin 24-fix 2>/dev/null
  h="$(git -C "$w" rev-parse HEAD)"
  printf 'f0e1d2c3\t%s%sü%sproj\n' "$(native "$tmp")" "$sep" "$sep" > "$SS.cwd"
  LC_ALL=en_US.UTF-8 STUB_HEADS="$h" check 0 "cleanup: a non-ASCII letter in another case" -- cleanup --worktree "$w" --session f0e1d2c3 --dry-run
  expect_in "[dry-run] claude rm f0e1d2c3" ;;
esac
# no claude on PATH: nothing can be removed - SESSION KEPT, exit 4. It runs where a real claude is installed too (#798):
# the case's PATH drops the stubs' folder and every folder holding a claude (claude, claude.exe, claude.cmd); bash and git
# resolve as before - one in a dropped folder (a Homebrew claude shares /opt/homebrew/bin with brew's bash and git) is
# linked into the case's own folder first; a PATH it cannot build gives one SKIP line naming why, never a silent skip
nocl="$tmp/nocl"; mkdir -p "$nocl"; cp "$tmp/bin/gh" "$nocl/"
p2=""; ncs=""
IFS=: read -r -a pe <<< "$PATH"
for d in "${pe[@]}"; do
  [ "$d" = "$tmp/bin" ] && continue
  if [ -n "$d" ] && { [ -e "$d/claude" ] || [ -e "$d/claude.exe" ] || [ -e "$d/claude.cmd" ]; }; then continue; fi
  p2="${p2:+$p2:}$d"
done
for t in bash git; do
  tb="$(command -v "$t")"; ta="$(PATH="$nocl:$p2" command -v "$t" 2>/dev/null)"
  [ "$ta" = "$tb" ] && continue
  ln -s "$tb" "$nocl/$t" 2>/dev/null
  PATH="$nocl:$p2" "$t" --version >/dev/null 2>&1 || ncs="$t is only in a folder with claude ($tb) and could not be linked"
done
[ -z "$ncs" ] && PATH="$nocl:$p2" command -v claude >/dev/null 2>&1 && ncs="a claude is still found: $(PATH="$nocl:$p2" command -v claude)"
if [ -n "$ncs" ]; then
  echo "SKIP (cleanup: no claude on PATH): $ncs"
else
  mk 25-fix
  PATH="$nocl:$p2" STUB_HEADS="$h" check 4 "cleanup: no claude on PATH" -- cleanup --worktree "$w" --session 0d0d0d0d
  expect_in "SESSION KEPT: 0d0d0d0d (claude rm failed: claude: command not found)"
  [ -d "$w" ] || { echo "FAIL: no claude on PATH, the worktree was removed"; fail=1; }
fi

# --- a folder git could not delete (a just-stopped session still holding it, #238): git unregisters the
# worktree but the folder stays - removed when empty, left with an error when not (the git wrapper: the set-up)
mk 26-fix; : > "$tmp/leave-folder"
PATH="$gitw:$PATH" STUB_HEADS="$h" check 0 "cleanup: git leaves the folder empty - it is removed" -- cleanup --worktree "$w"
expect_in "removed the empty folder git left"
[ -d "$w" ] && { echo "FAIL: the empty folder git left was not removed"; fail=1; }
mk 27-fix; : > "$tmp/leave-folder"
PATH="$gitw:$PATH" STUB_HEADS="$h" LEAVE_FILE=1 check 1 "cleanup: git leaves the folder with a file - kept, reported" -- cleanup --worktree "$w"
expect_in "is no longer a worktree but not empty - left as is"
[ -f "$w/held" ] || { echo "FAIL: a folder with a file in it was touched"; fail=1; }

# --- nothing to lose (#257): a branch with no commits beyond its base, never pushed, in a clean worktree
# is removed without a merged PR (gh is not needed: it fails here); a commit, a push, an upstream or a
# dirty worktree keeps today's checks and leaves everything as is ---
kept() {   # kept <branch> <what>: the worktree, the branch and the checkout are all still there
  [ -d "$w" ] && git -C "$tmp/repo" show-ref -q --verify "refs/heads/$1" &&
    [ "$(git -C "$w" symbolic-ref -q HEAD)" = "refs/heads/$1" ] || { echo "FAIL ($2): the worktree or branch $1 was touched"; fail=1; }
}
gone() {   # gone <branch> <what>: the worktree and the branch are removed
  [ -d "$w" ] && { echo "FAIL ($2): the worktree $w is still there"; fail=1; }
  git -C "$tmp/repo" show-ref -q --verify "refs/heads/$1" && { echo "FAIL ($2): the branch $1 is still there"; fail=1; }
}
me 30-empty
printf '%s %s %s %s\n' e3030303 e3030303-1111-4222-8333-444455556666 running "#30 worker: e" > "$SS"
printf 'e3030303\t%s\n' "$(native "$w")" > "$SS.cwd"
: > "$STUB_LOG"
STUB_GH_RC=1 check 0 "cleanup: an empty never-pushed branch, dry run" -- cleanup --worktree "$w" --session e3030303 --dry-run
expect_in "EMPTY: 30-empty has no commits beyond origin/main and was never pushed - would be removed"
expect_in "[dry-run] git -C"
kept 30-empty "empty branch, dry run"
grep -v -x 'agents --json --all' "$STUB_LOG" | grep -q . && { echo "FAIL: the empty-branch dry run called claude beyond the listing:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
STUB_GH_RC=1 check 0 "cleanup: an empty never-pushed branch" -- cleanup --worktree "$w" --session e3030303
expect_in "EMPTY: 30-empty has no commits beyond origin/main and was never pushed - removed"
expect_in "cleaned: e3030303"
gone 30-empty "empty branch"
grep -qx "stop e3030303" "$STUB_LOG" && grep -qx "rm e3030303" "$STUB_LOG" || { echo "FAIL: the empty branch's session was not stopped and removed"; fail=1; }
# one commit, never pushed: refused as before
me 31-empty; g -C "$w" commit -q --allow-empty -m one
STUB_GH_RC=1 check 3 "cleanup: one commit, never pushed" -- cleanup --worktree "$w"
expect_in "UNKNOWN"
check 3 "cleanup: one commit, never pushed (gh works)" -- cleanup --worktree "$w"
expect_in "NO UPSTREAM"
kept 31-empty "one commit"
# no commits but pushed with -u: the merged-PR checks as before
me 32-empty; git -C "$w" push -q -u origin 32-empty 2>/dev/null
check 3 "cleanup: an empty branch pushed with -u" -- cleanup --worktree "$w"
expect_in "NOT MERGED"
kept 32-empty "pushed with -u"
# its upstream configured but the remote branch and its local copy gone: still not "never pushed"
me 33-empty; git -C "$w" push -q -u origin 33-empty 2>/dev/null; git -C "$w" push -q origin --delete 33-empty 2>/dev/null
git -C "$tmp/repo" update-ref -d refs/remotes/origin/33-empty 2>/dev/null
check 3 "cleanup: an empty branch with an upstream configured" -- cleanup --worktree "$w"
expect_in "NO UPSTREAM"
kept 33-empty "upstream configured"
# pushed without -u and its origin/<branch> not fetched (a narrow fetch refspec): ls-remote finds it
me 34-empty; git -C "$w" push -q origin 34-empty 2>/dev/null
git -C "$tmp/repo" update-ref -d refs/remotes/origin/34-empty 2>/dev/null
git -C "$tmp/repo" config remote.origin.fetch '+refs/heads/main:refs/remotes/origin/main'
check 3 "cleanup: an empty branch on origin, not fetched" -- cleanup --worktree "$w"
expect_in "NO UPSTREAM"
git -C "$tmp/repo" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
kept 34-empty "on origin, not fetched"
# a dirty worktree (an untracked file): refused as before
me 35-empty; echo dirt > "$w/dirt.txt"
STUB_GH_RC=1 check 3 "cleanup: an empty branch, untracked file" -- cleanup --worktree "$w"
expect_in "NOT CLEAN"
kept 35-empty "untracked file"
rm -f "$w/dirt.txt"
# a session of another folder: SESSION FOREIGN as for a merged branch, nothing touched
me 36-empty; : > "$STUB_LOG"
printf '%s %s %s %s\n' f0e1d2c3 f0e1d2c3-1111-4222-8333-444455556666 running "#36 worker: e" > "$SS"
printf 'f0e1d2c3\t%s\n' "$(native "$tmp/other")" > "$SS.cwd"
check 5 "cleanup: an empty branch, a foreign session" -- cleanup --worktree "$w" --session f0e1d2c3
expect_in "SESSION FOREIGN: f0e1d2c3 ("
kept 36-empty "foreign session"
grep -q -e '^stop' -e '^rm' "$STUB_LOG" && { echo "FAIL: a foreign session of an empty branch was stopped or removed"; fail=1; }
# a commit made after the checks, as its session stops: decided again before anything is deleted -
# CHANGED, exit 3, the branch with the new commit and the worktree kept
me 40-empty
printf '%s %s %s %s\n' e4040404 e4040404-1111-4222-8333-444455556666 running "#40 worker: e" > "$SS"
printf 'e4040404\t%s\n' "$(native "$w")" > "$SS.cwd"
STUB_STOP_COMMIT="$w" STUB_GH_RC=1 check 3 "cleanup: an empty branch gets a commit as its session stops" -- cleanup --worktree "$w" --session e4040404
expect_in "CHANGED: "
expect_in " moved since the checks - left as is"
kept 40-empty "a commit as the session stops"
[ "$(git -C "$w" rev-list --count main..HEAD)" = 1 ] || { echo "FAIL: the commit made as the session stopped is gone"; fail=1; }
# the removal fails (a locked worktree, as a folder a just-stopped session holds): the branch is put
# back on the worktree at the same commit, and a run once the removal works removes it as EMPTY
me 41-empty; git -C "$tmp/repo" worktree lock "$w"
STUB_GH_RC=1 check 1 "cleanup: an empty branch, the removal fails" -- cleanup --worktree "$w"
expect_in "REMOVE FAILED: git worktree remove "
expect_in "; branch 41-empty put back at "
kept 41-empty "the removal fails"
git -C "$tmp/repo" worktree unlock "$w"
STUB_GH_RC=1 check 0 "cleanup: an empty branch, run again once the removal works" -- cleanup --worktree "$w"
expect_in "EMPTY: 41-empty has no commits beyond origin/main and was never pushed - removed"
gone 41-empty "run again once the removal works"
# git unregisters the worktree but leaves a file in the folder: the branch is put back in the repository
me 42-empty; : > "$tmp/leave-folder"
PATH="$gitw:$PATH" STUB_GH_RC=1 LEAVE_FILE=1 check 1 "cleanup: an empty branch, git leaves the folder with a file" -- cleanup --worktree "$w"
expect_in "is no longer a worktree but not empty - left as is; branch 42-empty put back at "
git -C "$tmp/repo" show-ref -q --verify refs/heads/42-empty || { echo "FAIL: the branch was not put back after the failed removal"; fail=1; }
# pushed to another remote only (refs/remotes/backup/<branch>): not never pushed - the usual checks
git init -q --bare "$tmp/backup.git" && git -C "$tmp/repo" remote add backup "$tmp/backup.git"
me 43-empty; git -C "$w" push -q backup 43-empty 2>/dev/null
STUB_GH_RC=1 check 3 "cleanup: an empty branch pushed to another remote" -- cleanup --worktree "$w"
expect_in "UNKNOWN"
kept 43-empty "pushed to another remote"
git -C "$tmp/repo" remote remove backup
# the main checkout's HEAD behind the base (origin/main moved on, local main did not): the branch is
# still deleted with git branch -d (checked against its own commit, not the main checkout's HEAD)
# (clone -b main: the bare remote's HEAD names git's default branch, which is not main on every machine - #661)
git clone -q -b main "$tmp/remote.git" "$tmp/server2" 2>/dev/null && g -C "$tmp/server2" commit -q --allow-empty -m "main moves on" &&
  git -C "$tmp/server2" push -q origin main 2>/dev/null || { echo "FAIL: could not move origin's main on (37-empty)"; fail=1; }
git -C "$tmp/repo" fetch -q
[ "$(git -C "$tmp/repo" rev-list --count main..origin/main 2>/dev/null)" = 1 ] || { echo "FAIL: origin/main is not ahead of the main checkout's HEAD (37-empty)"; fail=1; }
me 37-empty origin/main
STUB_GH_RC=1 check 0 "cleanup: an empty branch ahead of the main checkout's HEAD" -- cleanup --worktree "$w"
expect_in "EMPTY: 37-empty has no commits beyond origin/main and was never pushed - removed"
gone 37-empty "ahead of the main checkout's HEAD"
# no origin at all (a local-only repository): the base is the local main
git init -q -b main "$tmp/local" && g -C "$tmp/local" commit -q --allow-empty -m init
w="$tmp/local/.claude/worktrees/38-empty"; git -C "$tmp/local" worktree add -q -b 38-empty "$w" main
STUB_GH_RC=1 check 0 "cleanup: an empty branch, no origin" -- cleanup --worktree "$w"
expect_in "EMPTY: 38-empty has no commits beyond main and was never pushed - removed"
[ -d "$w" ] && { echo "FAIL (no origin): the worktree is still there"; fail=1; }
git -C "$tmp/local" show-ref -q --verify refs/heads/38-empty && { echo "FAIL (no origin): the branch is still there"; fail=1; }
w="$tmp/local/.claude/worktrees/39-empty"; git -C "$tmp/local" worktree add -q -b 39-empty "$w" main && g -C "$w" commit -q --allow-empty -m one
STUB_GH_RC=1 check 3 "cleanup: one commit, no origin" -- cleanup --worktree "$w"
[ -d "$w" ] && git -C "$tmp/local" show-ref -q --verify refs/heads/39-empty || { echo "FAIL (one commit, no origin): touched"; fail=1; }
# applied (#498): a never-pushed branch whose every commit a person applied to the base as an equal patch under another sha (git cherry: a '-' line for each
# commit of the branch), or its whole diff as one commit, is removed as a merged one, gh not needed; a commit not applied, more in the person's commit, a merge commit or a dirty worktree: as before
ap() {   # ap <branch> <file>...: a worktree on a new branch, never pushed, with one commit per file (each adds that file)
  me "$1"; shift; for f in "$@"; do echo "$f" > "$w/$f" && git -C "$w" add "$f" 2>/dev/null && g -C "$w" commit -q -m "$f"; done; }
person() {   # person <branch> <commits> [more]: a person applies those commits of the branch (FETCH_HEAD, FETCH_HEAD~1, a range) to origin's main in one commit of their own; more: with one more file in it
  git -C "$tmp/server2" fetch -q origin 2>/dev/null && git -C "$tmp/server2" checkout -q --detach origin/main 2>/dev/null && git -C "$tmp/server2" fetch -q "$tmp/repo" "$1" 2>/dev/null && g -C "$tmp/server2" cherry-pick -n "$2" >/dev/null 2>&1 &&   # (detached: the clone has no main where git's default branch name is another)
    { [ -z "${3:-}" ] || { echo more > "$tmp/server2/more-$1.txt" && git -C "$tmp/server2" add "more-$1.txt" 2>/dev/null; }; } &&
    g -C "$tmp/server2" commit -q -m "applied by a person" && git -C "$tmp/server2" push -q origin HEAD:main 2>/dev/null || { echo "FAIL: could not apply $1 as a person"; fail=1; }
}
ap 60-applied a60.txt; person 60-applied FETCH_HEAD; echo dirt > "$w/dirt.txt"
STUB_GH_RC=1 check 3 "cleanup: an applied never-pushed branch, untracked file" -- cleanup --worktree "$w"
expect_in "NOT CLEAN"; kept 60-applied "applied, untracked file"; rm -f "$w/dirt.txt"
printf '%s %s %s %s\n' a6060606 a6060606-1111-4222-8333-444455556666 running "#60 worker: a" > "$SS"; printf 'a6060606\t%s\n' "$(native "$w")" > "$SS.cwd"; : > "$STUB_LOG"
STUB_GH_RC=1 check 0 "cleanup: an applied never-pushed branch, dry run" -- cleanup --worktree "$w" --session a6060606 --dry-run
expect_in "APPLIED: 60-applied has no remote branch; its 1 commits are in origin/main (git cherry) - would be removed"; kept 60-applied "applied, dry run"
STUB_GH_RC=1 check 0 "cleanup: an applied never-pushed branch" -- cleanup --worktree "$w" --session a6060606
expect_in "APPLIED: 60-applied has no remote branch; its 1 commits are in origin/main (git cherry) - removed"; expect_in "cleaned: a6060606"; gone 60-applied "applied"
grep -qx "stop a6060606" "$STUB_LOG" && grep -qx "rm a6060606" "$STUB_LOG" || { echo "FAIL: the applied branch's session was not stopped and removed"; fail=1; }
# two commits, one of them applied: refused as before; the other applied too: removed
ap 61-applied a61.txt b61.txt; person 61-applied FETCH_HEAD~1
check 3 "cleanup: one of two commits applied" -- cleanup --worktree "$w"
expect_in "NO UPSTREAM"; kept 61-applied "one of two commits applied"
person 61-applied FETCH_HEAD
STUB_GH_RC=1 check 0 "cleanup: both commits applied" -- cleanup --worktree "$w"
expect_in "APPLIED: 61-applied has no remote branch; its 2 commits are in origin/main (git cherry) - removed"; gone 61-applied "both commits applied"
# a person's commit that holds the branch's change and more is no equal patch: refused as before
ap 62-applied a62.txt; person 62-applied FETCH_HEAD more
check 3 "cleanup: applied with more in the person's commit" -- cleanup --worktree "$w"
expect_in "NO UPSTREAM"; kept 62-applied "applied with more"
# two commits a person applied as one commit, the whole diff: removed, the line naming that proof; with more in that commit: refused as before
ap 64-applied a64.txt b64.txt; person 64-applied FETCH_HEAD~2..FETCH_HEAD
STUB_GH_RC=1 check 0 "cleanup: the whole diff applied as one commit" -- cleanup --worktree "$w"
expect_in "APPLIED: 64-applied has no remote branch; its 2 commits are in origin/main (the whole diff as one commit, git cherry) - removed"; gone 64-applied "the whole diff as one commit"
ap 65-applied a65.txt b65.txt; person 65-applied FETCH_HEAD~2..FETCH_HEAD more
check 3 "cleanup: the whole diff applied as one commit with more in it" -- cleanup --worktree "$w"
expect_in "NO UPSTREAM"; kept 65-applied "the whole diff with more"
# a merge of the base with a change of its own on the branch, the other commit applied: git cherry does not list a merge commit (one '-' line for two commits) and the whole diff is more than the person's commit - refused as before
ap 63-applied a63.txt; git -C "$w" fetch -q && g -C "$w" merge -q --no-ff --no-commit origin/main >/dev/null 2>&1; echo more > "$w/m63.txt" && git -C "$w" add m63.txt 2>/dev/null && g -C "$w" commit -q -m "merge main" && person 63-applied FETCH_HEAD~1
check 3 "cleanup: applied, with a merge commit on the branch" -- cleanup --worktree "$w"
expect_in "NO UPSTREAM"; kept 63-applied "a merge commit on the branch"
# an equal patch id is not equal content (git's patch id ignores blanks, and one commit of the base answers for two equal ones of the branch): `git cherry` has a '-' line for
# every commit here, but merging the branch into the base would change the base - refused as before (round 2 of #498, the verifier's probes p11, p12, p13, p21)
refused() { check 3 "cleanup: $2" -- cleanup --worktree "$w"; expect_in "NO UPSTREAM"; kept "$1" "$2"; }   # refused <branch> <what>
blanks() {   # blanks <branch> <its file> <the person's file> (printf formats): the branch commits one file, a person the same file with other blanks, stored as written (no end-of-line conversion)
  me "$1"; printf "$2" > "$w/$1.txt" && git -C "$w" -c core.autocrlf=false add "$1.txt" 2>/dev/null && g -C "$w" commit -q -m "$1" &&
    git -C "$tmp/server2" fetch -q origin 2>/dev/null && git -C "$tmp/server2" checkout -q --detach origin/main 2>/dev/null && printf "$3" > "$tmp/server2/$1.txt" &&
    git -C "$tmp/server2" -c core.autocrlf=false add "$1.txt" 2>/dev/null && g -C "$tmp/server2" commit -q -m "applied by a person" && git -C "$tmp/server2" push -q origin HEAD:main 2>/dev/null ||
    { echo "FAIL: could not make the files of $1"; fail=1; }
}
blanks 66-applied 'if x:\n\ty = 1\n' 'if x:\n    y = 1\n'; refused 66-applied "applied with spaces where the branch has a tab"
blanks 67-applied 'if x:\n    y = 1\nz = 2\n' 'if x:\n    y = 1\n    z = 2\n'; refused 67-applied "applied with a line at another indentation"
blanks 68-applied 'one\r\ntwo\r\n' 'one\ntwo\n'; refused 68-applied "applied with LF where the branch has CRLF"
# the same patch twice on the branch (a line put into a file of equal lines at two places), once in the base
me 69-applied; f69="$w/69.txt"; put() { awk -v n="$1" 'NR == n { print "x" } { print }' "$f69" > "$f69.new" && mv "$f69.new" "$f69" && g -C "$w" commit -q -a -m "x at $1" 2>/dev/null; }
awk 'BEGIN { for (i = 0; i < 20; i++) print "a" }' > "$f69" && git -C "$w" add 69.txt 2>/dev/null && g -C "$w" commit -q -m 69 && put 5 && put 15
person 69-applied FETCH_HEAD~2; person 69-applied FETCH_HEAD~1; refused 69-applied "the same patch twice on the branch, once in the base"
# a clean merge that gives another tree (#663, the verifier's probe p36): a person applied the branch's commit and then reverted it - `git cherry` still has its '-' line and
# merging the branch into the base has no conflict, but it would bring the file back: refused by the comparison with the base's tree alone
ap 70-applied a70.txt; person 70-applied FETCH_HEAD
g -C "$tmp/server2" revert --no-edit HEAD >/dev/null 2>&1 && git -C "$tmp/server2" push -q origin HEAD:main 2>/dev/null || { echo "FAIL: could not revert 70-applied as a person"; fail=1; }
refused 70-applied "applied, then reverted in the base"
# merge.renormalize on with core.autocrlf=input (#663, the probe p43): the merge would read CRLF against LF as no difference - the merge-tree call turns it off, refused as 68
blanks 71-applied 'one\r\ntwo\r\n' 'one\ntwo\n'; git -C "$tmp/repo" config merge.renormalize true; git -C "$tmp/repo" config core.autocrlf input
refused 71-applied "applied with LF where the branch has CRLF, merge.renormalize on"
git -C "$tmp/repo" config --unset merge.renormalize; git -C "$tmp/repo" config --unset core.autocrlf

# --- a lead's notes beside its worktree (#310): <worktree>.lead/ is removed with the worktree (one line
# says so, naming the folder), kept whenever the worktree is left (a dry run, NOT CLEAN, NOT MERGED,
# CHANGED, a failed removal); a worktree with no notes folder is cleaned as before ---
notes() { mkdir -p "$w.lead" && echo n > "$w.lead/run-notes.md"; }
nkept() { [ -f "$w.lead/run-notes.md" ] || { echo "FAIL ($1): the notes folder $w.lead was removed"; fail=1; }; }
ngone() {   # ngone <branch> <what>: the notes folder is gone and one output line names it as notes
  [ -e "$w.lead" ] && { echo "FAIL ($2): the notes folder $1.lead is still there"; fail=1; }
  printf '%s\n' "$LAST" | grep -i notes | grep -qF "$1.lead" ||
    { echo "FAIL ($2): no output line says the notes folder $1.lead was removed"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
}
mk 50-lead; notes
STUB_HEADS="$h" check 0 "cleanup: merged, dry run - the notes folder kept" -- cleanup --worktree "$w" --dry-run
nkept "merged, dry run"
STUB_HEADS="$h" check 0 "cleanup: merged - the notes folder removed with the worktree" -- cleanup --worktree "$w"
ngone 50-lead "merged"
me 51-lead origin/main; notes
STUB_GH_RC=1 check 0 "cleanup: an empty never-pushed branch - the notes folder removed with the worktree" -- cleanup --worktree "$w"
ngone 51-lead "empty branch"
mk 52-lead; notes; echo dirt > "$w/dirt.txt"
STUB_HEADS="$h" check 3 "cleanup: NOT CLEAN - the notes folder kept" -- cleanup --worktree "$w"
expect_in "NOT CLEAN"; nkept "not clean"
rm -f "$w/dirt.txt"
mk 53-lead; notes
STUB_HEADS="" check 3 "cleanup: NOT MERGED - the notes folder kept" -- cleanup --worktree "$w"
expect_in "NOT MERGED"; nkept "not merged"
me 54-lead origin/main; notes
printf '%s %s %s %s\n' e5454545 e5454545-1111-4222-8333-444455556666 running "#54 lead: n" > "$SS"
printf 'e5454545\t%s\n' "$(native "$w")" > "$SS.cwd"
STUB_STOP_COMMIT="$w" STUB_GH_RC=1 check 3 "cleanup: CHANGED - the notes folder kept" -- cleanup --worktree "$w" --session e5454545
expect_in "CHANGED: "; nkept "changed"
mk 55-lead; notes; : > "$tmp/leave-folder"
PATH="$gitw:$PATH" STUB_HEADS="$h" LEAVE_FILE=1 check 1 "cleanup: a failed removal - the notes folder kept" -- cleanup --worktree "$w"
expect_in "not empty - left as is"; nkept "failed removal"
mk 56-lead
STUB_HEADS="$h" check 0 "cleanup: merged, no notes folder - no error" -- cleanup --worktree "$w"
expect_in "cleaned: "
[ -d "$w" ] && { echo "FAIL (no notes folder): the worktree is still there"; fail=1; }
# a lead's notes path that is another git worktree (a branch <x>.lead checked out there) is never removed:
# its uncommitted file survives, it stays a listed, not prunable worktree, and one line names it as a
# git working copy that was left (#310, round 2); the exit code is the script's choice
nwtree() { git -C "$tmp/repo" worktree add -q -b "$1.lead" "$w.lead" main && echo precious > "$w.lead/uncommitted.txt"; }
nwkept() {   # nwkept <branch> <what>
  [ "$(cat "$w.lead/uncommitted.txt" 2>/dev/null)" = precious ] || { echo "FAIL ($2): the uncommitted file in $1.lead was removed"; fail=1; }
  git -C "$tmp/repo" worktree list --porcelain | tr -d '\r' |
    awk -v s="/$1.lead" 'BEGIN { RS = "" } { p = $2; if (substr(p, length(p) - length(s) + 1) == s) { f = 1; if ($0 ~ /prunable/) b = 1 } } END { exit !(f && !b) }' ||
    { echo "FAIL ($2): the worktree $1.lead is no longer a listed, not prunable worktree"; git -C "$tmp/repo" worktree list --porcelain | sed 's/^/    /'; fail=1; }
  printf '%s\n' "$LAST" | tr -d '\r' | grep -F "$1.lead" | sed 's#[^ ]*[/\\][^ ]*##g' | grep -qiE 'worktree|working copy' ||
    { echo "FAIL ($2): no output line says the notes path $1.lead is a git working copy and was left"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
  git -C "$tmp/repo" worktree remove --force "$w.lead" 2>/dev/null
}
mk 57-lead; nwtree 57-lead; n=$((n + 1))
LAST="$(STUB_HEADS="$h" cleanup --worktree "$w" 2>&1)"
nwkept 57-lead "merged, the notes path a worktree"
me 58-lead origin/main; nwtree 58-lead; n=$((n + 1))
LAST="$(STUB_GH_RC=1 cleanup --worktree "$w" 2>&1)"
nwkept 58-lead "empty branch, the notes path a worktree"
# a worktree path given with a trailing backslash (Windows) - its notes folder goes with it
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
  mk 59-lead; notes
  STUB_HEADS="$h" check 0 "cleanup: merged, a trailing backslash - the notes folder removed" -- cleanup --worktree "$(native "$w")\\"
  ngone 59-lead "a trailing backslash" ;;
esac

# --- an assistant is never cleaned up (#281): --session naming a session the listing calls `assistant: <name>`
# (by its short id or full sessionId, running or stopped) changes nothing and exits 6 with one line
# `ASSISTANT KEPT: <name> (<id>) - an assistant is removed only on the owner's word`, before any stop, removal or
# worktree check; the header documents code 6. A name that only holds `assistant:` further on is no assistant ---
mk 60-asst
printf '%s %s %s %s\n' a5515700 a5515700-1111-4222-8333-444455556666 running "assistant: timesheet" > "$SS"
printf 'a5515700\t%s\n' "$(native "$tmp/repo")" > "$SS.cwd"
akl="ASSISTANT KEPT: timesheet (a5515700) - an assistant is removed only on the owner's word"
akept() {   # akept <what>: exit 6 checked; one line akl, nothing stopped or removed, the worktree, branch and session kept
  [ "$(printf '%s\n' "$LAST" | tr -d '\r' | grep -cxF "$akl")" = 1 ] || { echo "FAIL ($1): not exactly one line '$akl'"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
  grep -q -e '^stop' -e '^rm' "$STUB_LOG" && { echo "FAIL ($1): a session was stopped or removed:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
  [ -d "$w" ] && git -C "$tmp/repo" show-ref -q --verify refs/heads/60-asst || { echo "FAIL ($1): the worktree or branch was removed"; fail=1; }
  grep -q a5515700 "$SS" || { echo "FAIL ($1): the assistant's session is gone"; fail=1; }
}
for v in "a5515700|" "a5515700-1111-4222-8333-444455556666|"; do
  vs="${v%%|*}" vd="${v#*|}"; : > "$STUB_LOG"
  STUB_HEADS="$h" check 6 "cleanup: an assistant by $vs${vd:+ $vd}" -- cleanup --worktree "$w" --session "$vs" $vd
  akept "an assistant by $vs${vd:+ $vd}"
done
printf '%s %s %s %s\n' a5515700 a5515700-1111-4222-8333-444455556666 done "assistant: timesheet" > "$SS"
: > "$STUB_LOG"
STUB_HEADS="$h" check 6 "cleanup: a stopped assistant" -- cleanup --worktree "$w" --session a5515700
akept "a stopped assistant"
# before the worktree checks: a worktree that does not exist, one with uncommitted changes
: > "$STUB_LOG"
STUB_HEADS="$h" check 6 "cleanup: an assistant, no such worktree" -- cleanup --worktree "$tmp/repo/.claude/worktrees/60-nope" --session a5515700
akept "an assistant, no such worktree"
echo dirt > "$w/dirt.txt"; : > "$STUB_LOG"
STUB_HEADS="$h" check 6 "cleanup: an assistant, a worktree not clean" -- cleanup --worktree "$w" --session a5515700
akept "an assistant, a worktree not clean"
rm -f "$w/dirt.txt"
# the negative control: `assistant:` later in the name is an ordinary session, cleaned as before (its own worktree)
mk 61-asst
printf '%s %s %s %s\n' c0ffee60 c0ffee60-1111-4222-8333-444455556666 running "#60 worker: assistant: tools" > "$SS"
printf 'c0ffee60\t%s\n' "$(native "$tmp/repo")" > "$SS.cwd"
STUB_HEADS="$h" check 0 "cleanup: a worker whose title holds assistant:" -- cleanup --worktree "$w" --session c0ffee60
expect_in "cleaned: c0ffee60"
for f in cleanup-worker.sh; do
  awk 'NR > 1 && !/^#/ { exit } { sub(/^# ?/, ""); print }' "$core/scripts/$f" | tr -d '\r' | tr '\n' ' ' | grep -q '6 ASSISTANT KEPT' ||
    { echo "FAIL: the header of $f does not document exit code 6 (ASSISTANT KEPT)"; fail=1; }
done

# --- --contract with its text not in the brief: one WARN line (#331; a worker's or a lead's goes into the launch text, the #504 section) ---
# given --contract <file> whose text is not in the brief (its `id:` line and its `title:` line both absent
# from the brief file): one line holding WARN and --contract says so, and the start
# goes on - a real start calls claude, a dry run prints the line and creates nothing. With the contract's
# text in the brief, or without --contract, no such line
tfno "$cc/budget-time-ok.md" > "$tmp/c331.md"
{ printf 'Do it.\n\n'; cat "$tmp/c331.md"; } > "$tmp/brief-c331.md"
grep -qx 'id: t8' "$tmp/c331.md" && ! grep -q '^id:\|^title:' "$tmp/brief.md" || { echo "FAIL: could not write the #331 contract and briefs"; fail=1; }
cwarn() { printf '%s\n' "$LAST" | tr -d '\r' | grep -F WARN | grep -ci -- '-contract'; }
K=(--repo "$tmp/repo" --model opus --safety "$tmp/safety.json" --report-to x --contract "$tmp/c331.md")
: > "$STUB_LOG"
check 0 "start: --contract, its text not in the brief" -- start --name "#331 worker: W" "${K[@]}" --branch 331-warn --brief-file "$tmp/brief.md"
[ "$(cwarn)" = 1 ] || { echo "FAIL (--contract, its text not in the brief): not exactly one line holding WARN and --contract"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
grep -q -- '--bg' "$STUB_LOG" || { echo "FAIL (--contract, its text not in the brief): claude was not started"; fail=1; }
: > "$STUB_LOG"
check 0 "start: --contract, its text not in the brief, dry run" -- start --name "#331 worker: W" "${K[@]}" --branch 331-dry --brief-file "$tmp/brief.md" --dry-run
[ "$(cwarn)" = 1 ] || { echo "FAIL (--contract, its text not in the brief, dry run): not exactly one line holding WARN and --contract"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
[ -d "$tmp/repo/.claude/worktrees/331-dry" ] && { echo "FAIL (dry run): a worktree was created"; fail=1; }
git -C "$tmp/repo" show-ref -q --verify refs/heads/331-dry && { echo "FAIL (dry run): a branch was created"; fail=1; }
grep -q -- '--bg' "$STUB_LOG" && { echo "FAIL (dry run): claude was started"; fail=1; }
check 0 "start: --contract, its text in the brief" -- start --name "#331 worker: W" "${K[@]}" --branch 331-dry --brief-file "$tmp/brief-c331.md" --dry-run
[ "$(cwarn)" = 0 ] || { echo "FAIL (--contract, its text in the brief): a line holding WARN and --contract"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
check 0 "start: no --contract" -- start --name "#331 worker: W" --repo "$tmp/repo" --model opus --safety "$tmp/safety.json" --report-to x --branch 331-dry --brief-file "$tmp/brief.md" --dry-run
[ "$(cwarn)" = 0 ] || { echo "FAIL (no --contract): a line holding WARN and --contract"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }

# --- the after-compact hook: one instruction into the context, as JSON (plain stdout never reaches the model)
# the hook stays a pair (#705): the .sh, then the .ps1 where a PowerShell is on PATH (5.1 on Windows, pwsh elsewhere)
ac() { if [ -n "$acp" ]; then "$acp" -NoProfile -ExecutionPolicy Bypass -File "$core/scripts/hooks/after-compact.ps1" "$1"; else bash "$core/scripts/hooks/after-compact.sh" "$1"; fi; }
for acp in "" "$(command -v powershell || command -v pwsh || true)"; do [ -n "$acp" ] || [ -z "${acdone:-}" ] || continue; acdone=1; f0=$fail
cfgw="$tmp/cfg"; command -v cygpath >/dev/null 2>&1 && cfgw="$(cygpath -m "$tmp/cfg")"
kb0="$tmp/cfg/coordinator/briefs/5e550000-0000-4000-8000-000000000001.md"; mkdir -p "${kb0%/*}"   # the kept brief of the first start: made by a real start in this part, else here
[ -f "$kb0" ] || printf 'You implement one contract\n' > "$kb0"
j='{"session_id":"5e550000-0000-4000-8000-000000000001","cwd":"/work/proj","source":"compact"}'
LAST="$(printf '%s' "$j" | CLAUDE_CONFIG_DIR="$cfgw" ac worker | tr -d '\r')"
expect_in '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"The conversation was just compacted'
expect_in "read your brief in full with the Read tool: $cfgw/coordinator/briefs/5e550000-0000-4000-8000-000000000001.md"
LAST="$(printf '%s' '{"session_id":"5e550000-0000-4000-8000-0000000000ff"}' | CLAUDE_CONFIG_DIR="$cfgw" ac worker | tr -d '\r')"
expect_in "re-read your role file and the contract your brief gave"
pj="$tmp/work/proj"; mkdir -p "$pj/coordinator/core"; : > "$pj/coordinator/core/CORE.md"   # a real root: the hook says when CORE.md is missing (#342)
pjw="$pj"; command -v cygpath >/dev/null 2>&1 && pjw="$(cygpath -m "$pj")"
jc="$(printf '{"session_id":"c0c00000-0000-4000-8000-000000000001","cwd":"%s","source":"compact"}' "$pjw")"
LAST="$(printf '%s' "$jc" | CLAUDE_CONFIG_DIR="$cfgw" ac coordinator | tr -d '\r')"
expect_in "re-read with the Read tool: $pjw/coordinator/core/CORE.md (section 1, the hard rules, and the event table of section 4 - any duty there not done since the last journal line, do it now; find them by a literal search, read with offset and limit: section 1 from the line '## 1.' to '## 2.', the table from the line starting '| Event |' to the line starting '**Where the topics live', which ends it; the rest of CORE when a topic needs it), $pjw/coordinator/PROJECT.md"
# the coordinator variant also loads in a worker launched from the project root (#217): silent there -
# a session with a kept brief, or one working in a worktree (either separator)
out="$(printf '%s' "$j" | CLAUDE_CONFIG_DIR="$cfgw" ac coordinator | tr -d '\r')"
[ -z "$out" ] || { echo "FAIL: the coordinator variant spoke in a session with a kept brief: $out"; fail=1; }
for wc in '/work/proj/.claude/worktrees/12-fix' 'E:\\work\\proj\\.claude\\worktrees\\12-fix\\src'; do
  out="$(printf '{"session_id":"c0c00000-0000-4000-8000-000000000002","cwd":"%s"}' "$wc" | CLAUDE_CONFIG_DIR="$cfgw" ac coordinator | tr -d '\r')"
  [ -z "$out" ] || { echo "FAIL: the coordinator variant spoke in a worktree ($wc): $out"; fail=1; }
done
LAST="$(printf 'not json' | ac coordinator | tr -d '\r')"
expect_in '"additionalContext":"The conversation was just compacted'
out="$(printf '%s' "$j" | ac nobody 2>/dev/null)"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] || { echo "FAIL: after-compact with an unknown role: exit $rc, printed '$out'"; fail=1; }
# the assistant variant (281.5): an assistant outlives its kept brief (pruned after 14 days), so with or
# without one it names its own files - <COORD_ASSISTANT_DIR>/BRIEF.md and NOTES.md, and the core's
# roles/assistant.md (the core the hook runs from) - to read in full with the Read tool and follow, not the
# summary; paths in the forward-slash form the worker variant prints; never a worker's or the coordinator's
# text. Access points: the text holds "with the Read tool", "not the summary" and the three paths; without
# COORD_ASSISTANT_DIR it still names BRIEF.md and NOTES.md and says the folder is "unknown"; the usage line
# names assistant.
ad="$tmp/assist/a1"; mkdir -p "$ad"; printf 'brief\n' > "$ad/BRIEF.md"; printf 'notes\n' > "$ad/NOTES.md"
adw="$ad"; command -v cygpath >/dev/null 2>&1 && adw="$(cygpath -m "$ad")"
mkdir -p "$tmp/cfg/coordinator/briefs"; printf 'You implement one contract\n' > "$tmp/cfg/coordinator/briefs/a5500000-0000-4000-8000-000000000001.md"
not_worker_or_coord() {   # <case>: the text of neither the worker nor the coordinator variant
  case "$LAST" in *coordinator/briefs*|*"your role file and the contract"*|*CORE.md*|*BINDINGS.md*|*"git status"*)
    echo "FAIL (after-compact assistant, $1): a worker's or the coordinator's text: $LAST"; fail=1 ;; esac; }
for as in a5500000-0000-4000-8000-000000000001; do   # a kept brief
  w="kept brief"; [ "$as" = a5500000-0000-4000-8000-000000000001 ] || w="no kept brief"
  LAST="$(set -o pipefail; printf '{"session_id":"%s","cwd":"/work/proj","source":"compact"}' "$as" | CLAUDE_CONFIG_DIR="$cfgw" COORD_ASSISTANT_DIR="$adw" ac assistant | tr -d '\r')"; rc=$?
  [ "$rc" = 0 ] || { echo "FAIL (after-compact assistant, $w): exit $rc"; fail=1; }
  expect_in '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"The conversation was just compacted'
  expect_in "with the Read tool"; expect_in "not the summary"
  expect_in "$adw/BRIEF.md"; expect_in "$adw/NOTES.md"; expect_in "$core/roles/assistant.md"
  not_worker_or_coord "$w"
done
# COORD_ASSISTANT_DIR with backslashes (Windows): printed in the forward-slash form
if command -v cygpath >/dev/null 2>&1; then
  LAST="$(printf '%s' '{"session_id":"a5500000-0000-4000-8000-0000000000ff"}' | COORD_ASSISTANT_DIR="$(cygpath -w "$ad")" ac assistant | tr -d '\r')"
  expect_in "$adw/BRIEF.md"; expect_in "$adw/NOTES.md"
fi
LAST="$(set -o pipefail; unset COORD_ASSISTANT_DIR; printf '%s' '{"session_id":"a5500000-0000-4000-8000-0000000000ff","cwd":"/work/proj"}' | CLAUDE_CONFIG_DIR="$cfgw" ac assistant | tr -d '\r')"; rc=$?
[ "$rc" = 0 ] || { echo "FAIL (after-compact assistant, no COORD_ASSISTANT_DIR): exit $rc"; fail=1; }
expect_in '"additionalContext":"The conversation was just compacted'
expect_in "BRIEF.md"; expect_in "NOTES.md"; expect_in "unknown"
not_worker_or_coord "no COORD_ASSISTANT_DIR"
# the coordinator variant is silent in an assistant's session (its settings load the project's too)
out="$(set -o pipefail; printf '%s' "$jc" | CLAUDE_CONFIG_DIR="$cfgw" COORD_ASSISTANT_DIR="$adw" ac coordinator | tr -d '\r')"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] || { echo "FAIL: the coordinator variant spoke in an assistant's session: exit $rc, printed '$out'"; fail=1; }
err="$(printf '%s' "$j" | ac nobody 2>&1 >/dev/null | tr -d '\r')"
case "$err" in *usage*assistant*) ;; *) echo "FAIL: the after-compact usage line does not name assistant: '$err'"; fail=1 ;; esac
[ "$fail" = "$f0" ] || echo "(the after-compact FAIL lines above: ${acp:-the .sh})"; done

# --- the board line (#466): `board: ...`, exactly as below, the line before `watch:`; <n> where the session's name holds no number; a tester, a worker, a lead; a verifier, an assistant, a researcher none; printed only: gh not called ---
bl() { export STUB_GH_LOG="$mtmp/gh-466.log"; : > "$STUB_GH_LOG"; start "${F[@]}" --brief-file "$tmp/brief.md" --branch 77-board --name "#77 worker: B" --dry-run && echo "== verifier" && start "${F[@]}" --brief-file "$tmp/brief.md" --branch 77-board --name "#77 verifier: B" --dry-run; }
check 0 "board: a worker's line with its number, none for a verifier, no gh call" -- bl
bw="board: move issue #77 to In Progress on the board, by the project's words (PROJECT.md) where it has none"; bo="$(printf '%s\n' "$LAST" | tr -d '\r')"
[ "$(printf '%s\n' "$bo" | sed '/^== verifier/,$d' | grep -B1 '^watch:' | head -n 1)" = "$bw" ] || { echo "FAIL (board): the worker's line before watch: is not: $bw"; printf '%s\n' "$bo" | sed 's/^/    /'; fail=1; }
printf '%s\n' "$bo" | sed -n '/^== verifier/,$p' | grep -q '^board:' && { echo "FAIL (board): a verifier got a board: line"; fail=1; }
[ -s "$mtmp/gh-466.log" ] && { echo "FAIL (board): gh called: $(cat "$mtmp/gh-466.log")"; fail=1; }

# --- a started session never listed, and a lead's watch line (#370 items 2 and 3) ---
# the listing never has the session (a project whose listing is late): the start still exits 0, says so, and prints its watch: line
{ export STUB_NOLIST=1; check 0 "never listed: the start goes on" -- start "${F[@]}" --brief-file "$tmp/brief.md" --branch 78-nolist --name "#78 worker: N"; unset STUB_NOLIST; expect_in "no sessionId in the listing"; expect_watch "$(stub_id)"; }
# a lead's entry is `<id> @120`, a worker's the bare id (a dry run: the name)
check 0 "a lead's real start: its watch line ends with @120" -- start "${F[@]}" --brief-file "$tmp/brief.md" --branch 79-lead --name "#79 lead: L"
expect_watch "$(stub_id) @120"
check 0 "a worker's real start: no @120" -- start "${F[@]}" --brief-file "$tmp/brief.md" --branch 80-w --name "#80 worker: W"
expect_watch "$(stub_id)"; printf '%s\n' "$LAST" | grep '^watch:' | grep -q '@120' && { echo "FAIL: a worker's watch: line holds @120"; fail=1; }

# --- the contract reaches the session (#504): a worker's or a lead's --contract its brief does not hold (no `acceptance:` block) ends the launch text and the kept brief, whole ---
c504="$tmp/c504.md"; tfno "$cc/budget-time-ok.md" | sed 's/^  budget\.time in whole.*/  Контракт "в кавычках" 504./' > "$c504"
c504big="$tmp/c504-big.md"; LC_ALL=C awk '{ print } /^intent:/ { for (i = 1; i <= 1500; i++) print "  Строка контракта " i }' "$c504" > "$c504big"
kept504() { printf '%s' "$tmp/cfg/coordinator/briefs/5e550000-0000-4000-8000-$(printf '%012d' "$(grep -nxF "$1" "$STUB_LOG.names" | tail -n 1 | cut -d: -f1)").md"; }
ends504() { [ -f "$2" ] && [ "$(tr -d '\r' < "$2" | tail -n "$(wc -l < "$1" | tr -d ' ')")" = "$(cat "$1")" ] || { echo "FAIL ($3): $2 does not end with the contract, whole"; fail=1; }; }
once504() { [ "$(tr -d '\r' < "$1" | grep -c '^acceptance:')" = 1 ] || { echo "FAIL ($2): not one acceptance: block in $1"; fail=1; }; }
rm -f "$STUB_LOG.arg"; check 0 "#504: a worker's --contract, the brief without it" -- start "${F[@]}" --name "#504 worker: A" --branch 504-a --brief-file "$tmp/brief.md" --contract "$c504"
ends504 "$c504" "$STUB_LOG.arg" "worker, the launch text"; once504 "$STUB_LOG.arg" "worker, the launch text"; ends504 "$c504" "$(kept504 "#504 worker: A")" "worker, the kept brief"; tr -d '\r' < "$STUB_LOG.arg" | grep -q '^Fix the thing\.$' || { echo "FAIL (worker): the brief is gone from the launch text"; fail=1; }
rm -f "$STUB_LOG.arg"; check 0 "#504: a lead's long --contract goes through a file" -- start "${F[@]}" --name "#504 lead: B" --branch 504-b --brief-file "$tmp/brief.md" --contract "$c504big"
expect_in "brief through a file"; f504="$(argfile "$(cat "$STUB_LOG.arg")")" || { echo "FAIL (lead): the first message names no file"; fail=1; }
[ "$(wc -c < "$STUB_LOG.arg")" -lt 2000 ] || { echo "FAIL (lead): the first message is not short"; fail=1; }; ends504 "$c504big" "$f504" "lead, the file"; ends504 "$c504big" "$(kept504 "#504 lead: B")" "lead, the kept brief"
{ printf 'Do it.\n\n'; cat "$c504"; } > "$tmp/brief-c504.md"; rm -f "$STUB_LOG.arg"
check 0 "#504: a brief that holds the contract is not doubled" -- start "${F[@]}" --name "#504 worker: C" --branch 504-c --brief-file "$tmp/brief-c504.md" --contract "$c504"
once504 "$STUB_LOG.arg" "holds it, the launch text"; once504 "$(kept504 "#504 worker: C")" "holds it, the kept brief"
rm -f "$STUB_LOG.arg"; check 0 "#504: a tester's --contract is only checked" -- start "${F[@]}" --name "#504 tester: D" --branch 504-d --brief-file "$tmp/brief.md" --contract "$c504"
grep -q '^acceptance:' "$STUB_LOG.arg" && { echo "FAIL (tester): the contract in its launch text"; fail=1; }
# #594: a tester's, a verifier's or a researcher's --contract its brief does not hold ends the kept brief, whole; its launch text is unchanged
printf 'Verify task 594: the contract is at %s.\n' "$c504" > "$tmp/brief-c594.md"
for r in tester verifier researcher; do rm -f "$STUB_LOG.arg"; check 0 "#594: a $r's --contract, a brief naming only its path" -- start "${F[@]}" --name "#594 $r: V" --branch "594-$r" --brief-file "$tmp/brief-c594.md" --contract "$c504"
  grep -q '^acceptance:' "$STUB_LOG.arg" && { echo "FAIL (#594 $r): the contract in its launch text"; fail=1; }
  tr -d '\r' < "$STUB_LOG.arg" | grep -qF 'Verify task 594: the contract is at' || { echo "FAIL (#594 $r): the brief is gone from the launch text"; fail=1; }
  ends504 "$c504" "$(kept504 "#594 $r: V")" "#594 $r, the kept brief"; once504 "$(kept504 "#594 $r: V")" "#594 $r, the kept brief"; done
for r in worker; do check 0 "#504: a $r with neither a contract in the brief nor --contract" -- start "${F[@]}" --name "#504 $r: E" --branch 504-e --brief-file "$tmp/brief.md" --dry-run
  [ "$(printf '%s\n' "$LAST" | grep -c 'starts without a contract')" = 1 ] || { echo "FAIL ($r, no contract): not one line naming it"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }; done
# --- a task's earlier finished sessions (#521): found by the worktree their kept brief names (else by `#<id> `), removed with a run row ---
r5="$tmp/r521" F5=(--repo "$tmp/r521" --model opus --safety "$tmp/safety.json" --report-to x --brief-file "$tmp/brief.md"); git init -q -b main "$r5" && g -C "$r5" commit -q --allow-empty -m init && git -C "$r5" remote add origin "$tmp/remote.git"; mkdir -p "$r5/coordinator" "$tmp/cfg/projects/p521" "$tmp/cfg/coordinator/briefs"
r5c="$(cd "$r5" && { pwd -W 2>/dev/null || pwd -P; })"; printf 'date\ttask\trole\tkind\tmodel\teffort\testimate\ttokens\tcost\tresult\tstart\twall\tactive\twait\testimate_time\n' > "$r5/coordinator/RUNS.tsv"
s521() { local sid="5e552100-0000-4000-8000-00000000000$1" t="2026-11-0$1T10:00:00Z"; printf 'c521000%s %s %s %s\n' "$1" "$sid" "$2" "$3" >> "$STUB_LOG.sessions"; printf 'c521000%s\t%s\n' "$1" "$4" >> "$STUB_LOG.sessions.cwd"
  printf '{"cwd":"x","sessionId":"%s","type":"assistant","message":{"id":"m%s","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}},"timestamp":"%s"}\n' "$sid" "$1" "$t" > "$tmp/cfg/projects/p521/$sid.jsonl"
  [ -z "${5:-}" ] || printf 'FIRST ACTION, before anything else: use the EnterWorktree tool with path = %s/.claude/worktrees/%s. Work only inside it.\n' "$r5c" "$5" > "$tmp/cfg/coordinator/briefs/$sid.md"
  [ -z "${6:-}" ] || printf '2026-11-05\tx\tworker\tordinary\topus\tmedium\t1\t1\t0.1\tdone\t%s\t1\t1\t\t-\n' "$t" >> "$r5/coordinator/RUNS.tsv"; }
s521 1 done "#BIN-161 tester: a" "$r5c" BIN-161-x row; s521 2 done "#BIN-161 worker: b" "$r5c" BIN-161-x; s521 3 working "#BIN-161 worker: c" "$r5c" BIN-161-x row
s521 4 done "#BIN-161 worker: d" "$tmp/other" BIN-161-x row; s521 5 done "#BIN-77 worker: e" "$r5c" BIN-77-y row; s521 6 done "#BIN-161 tester: old" "$r5c" "" row
s521 7 done "CORE Coordinator" "$r5c" "" row; s521 8 done "#RECEPTION-FLOW worker: renamed" "$r5c" BIN-161-x row; s521 9 stopped "#BIN-1610 worker: f" "$r5c" "" row
check 0 "#521: a worker's start removes the task's earlier finished sessions with a run row" -- start "${F5[@]}" --branch BIN-161-x --name "#BIN-161 worker: next"
for i in 1 6 8; do expect_in "removed the earlier session c521000$i"; grep -qx "rm c521000$i" "$STUB_LOG" || { echo "FAIL (#521): c521000$i not removed"; fail=1; }; done
expect_in "earlier session c5210002 (#BIN-161 worker: b) kept: no run row - write it first (scripts/runs add"; expect_watch "$(stub_id)"
for i in 2 3 4 5 7 9; do grep -qx "rm c521000$i" "$STUB_LOG" && { echo "FAIL (#521): c521000$i removed"; fail=1; }; done
[ "$(printf '%s\n' "$LAST" | grep -cE 'c52100(0[3457]|09)')" = 0 ] || { echo "FAIL (#521): a session of another task, project or state named"; fail=1; }
STUB_LIST_FAIL=1 check 0 "#521: a failing listing: one line, the start goes on" -- start "${F5[@]}" --branch BIN-161-x --name "#BIN-161 tester: t2"
expect_in "earlier sessions: the listing failed - none removed"; expect_watch "$(stub_id)"
s521 1 done "#BIN-161 tester: a2" "$r5c" BIN-161-x   # its row is written above
STUB_RM_FAIL="rm broke" check 0 "#521: a failing claude rm: one line, the start goes on" -- start "${F5[@]}" --branch BIN-161-x --name "#BIN-161 lead: l"
expect_in "earlier session c5210001 (#BIN-161 tester: a2): claude rm failed - remove it by hand"; expect_watch "$(stub_id) @120"
# --runs names the run log (#525); a backslash folder in another drive-letter case is the forward-slash one (#527): rows in $tmp/r525.tsv only
r5b="$(printf '%s' "$r5c" | tr '/' '\\' | awk '{ c = substr($0, 1, 1); if (substr($0, 2, 1) == ":") c = (c == toupper(c)) ? tolower(c) : toupper(c); print c substr($0, 2) }')"
head -n 1 "$r5/coordinator/RUNS.tsv" > "$tmp/r525.tsv"
s525() { local sid="5e552500-0000-4000-8000-00000000000$1" t="2026-11-0$1T11:00:00Z"; printf 'c525000%s %s done %s\n' "$1" "$sid" "$2" >> "$STUB_LOG.sessions"; printf 'c525000%s\t%s\n' "$1" "$3" >> "$STUB_LOG.sessions.cwd"
  printf '{"cwd":"x","sessionId":"%s","type":"assistant","message":{"id":"n%s","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}},"timestamp":"%s"}\n' "$sid" "$1" "$t" > "$tmp/cfg/projects/p521/$sid.jsonl"
  printf 'FIRST ACTION, before anything else: use the EnterWorktree tool with path = %s/.claude/worktrees/BIN-525-x. Work only inside it.\n' "$r5c" > "$tmp/cfg/coordinator/briefs/$sid.md"
  printf '2026-11-05\tx\tworker\tordinary\topus\tmedium\t1\t1\t0.1\tdone\t%s\t1\t1\t\t-\n' "$t" >> "$4"; }
s525 1 "#BIN-525 worker: a" "$r5c" "$tmp/r525.tsv"; s525 2 "#BIN-525 worker: b" "$r5c" "$r5/coordinator/RUNS.tsv"
s525 3 "#BIN-525 tester: c" "$r5b" "$tmp/r525.tsv"; s525 4 "#BIN-525 tester: d" "$r5b" "$r5/coordinator/RUNS.tsv"
check 0 "#525, #527: --runs, a backslash folder" -- start "${F5[@]}" --branch BIN-525-x --name "#BIN-525 worker: next" --runs "$tmp/r525.tsv"
for i in 1 3; do expect_in "removed the earlier session c525000$i"; grep -qx "rm c525000$i" "$STUB_LOG" || { echo "FAIL (#525): c525000$i not removed"; fail=1; }; done
for i in "2 (#BIN-525 worker: b)" "4 (#BIN-525 tester: d)"; do expect_in "earlier session c525000$i kept: no run row"; i="${i%% *}"; grep -qx "rm c525000$i" "$STUB_LOG" && { echo "FAIL (#525): c525000$i removed"; fail=1; }; done
expect_in "/r525.tsv --session c5250002 ..."; expect_watch "$(stub_id)"
# cleanup-worker --task (#621), after a human's merge: the task's finished sessions of the project the command runs in, found as merge-queue finds
# them (the kept brief naming a worktree `<id>-...`, else the name `#<id> ` or `#<id>.`); with a run row removed, the others `MISSING <id> <name>`
s621() { local i="c621000$1" sid="5e562100-0000-4000-8000-00000000000$1" t="2026-11-06T12:0$1:00Z"; printf '%s %s %s %s\n' "$i" "$sid" "$2" "$3" >> "$STUB_LOG.sessions"; printf '%s\t%s\n' "$i" "$4" >> "$STUB_LOG.sessions.cwd"
  printf '{"cwd":"x","sessionId":"%s","type":"assistant","message":{"id":"k%s","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}},"timestamp":"%s"}\n' "$sid" "$1" "$t" > "$tmp/cfg/projects/p521/$sid.jsonl"
  [ -z "${5:-}" ] || printf 'FIRST ACTION, before anything else: use the EnterWorktree tool with path = %s/.claude/worktrees/%s. Work only inside it.\n' "$r5c" "$5" > "$tmp/cfg/coordinator/briefs/$sid.md"
  [ -z "${6:-}" ] || printf '2026-11-06\tx\tworker\tordinary\topus\tmedium\t1\t1\t0.1\tdone\t%s\t1\t1\t\t-\n' "$t" >> "$r5/coordinator/RUNS.tsv"; }
t621() { (cd "$r5c" && cleanup "$@"); }
# 1 a row; 2 no row; 3 live by its state; 4 another project's; 5 a sub-task, by its name; 6 another task; 7 live by its status; 8 by its brief, any name; 9 its brief names another worktree
s621 1 done "#621 worker: a" "$r5c" 621-x row; s621 2 done "#621 verifier: b" "$r5c" 621-x; s621 3 working "#621 worker: c" "$r5c" 621-x row
s621 4 done "#621 tester: d" "$tmp/other" 621-x row; s621 5 failed "#621.2 worker: e" "$r5c" "" row; s621 6 done "#6210 worker: f" "$r5c" "" row
s621 7 done+status "#621 worker: g" "$r5c" 621-x row; s621 8 stopped "#OTHER worker: renamed" "$r5c" 621-x row; s621 9 done "#621 worker: h" "$r5c" 77-y row
: > "$STUB_LOG"; check 0 "#621: --task alone, a dry run" -- t621 --task 621 --dry-run
for i in 1 5 8; do expect_in "[dry-run] claude rm c621000$i ("; done; expect_in "MISSING c6210002 #621 verifier: b"; expect_in "task 621: 3 would be removed, 1 without a run row"
grep -q '^rm ' "$STUB_LOG" && { echo "FAIL (#621): the dry run removed a session"; fail=1; }
check 0 "#621: --task alone removes the finished sessions with a run row, names the others MISSING" -- t621 --task 621
for i in 1 5 8; do expect_in "removed c621000$i ("; grep -qx "rm c621000$i" "$STUB_LOG" || { echo "FAIL (#621): c621000$i not removed"; fail=1; }; done
expect_in "removed c6210001 (#621 worker: a)"; expect_in "MISSING c6210002 #621 verifier: b"; expect_in "task 621: 3 removed, 1 without a run row"
[ "$(grep -c -e '^rm ' -e '^stop ' "$STUB_LOG")" = 3 ] || { echo "FAIL (#621): not exactly the three sessions removed:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
[ "$(printf '%s\n' "$LAST" | grep -cE 'c62100(0[34679])|c52')" = 0 ] || { echo "FAIL (#621): a live session or one of another task or project named"; fail=1; }
s621 1 done "#621 worker: a2" "$r5c" 621-x   # its row is written above
STUB_RM_FAIL="rm broke" check 4 "#621: a failing claude rm" -- t621 --task 621; expect_in "SESSION KEPT: c6210001 (#621 worker: a2): claude rm failed"
STUB_LIST_FAIL=1 check 3 "#621: a failing listing" -- t621 --task 621; expect_in "LISTING FAILED"; check 3 "#621: no run log" -- t621 --task 621 --runs "$tmp/none.tsv"; expect_in "RUNS CHECK FAILED"
# --state (#635): the run log is <state>/RUNS.tsv; --runs beside it wins; a folder that is not a coordinator's, or no folder, is refused
mkdir -p "$tmp/st635"; sed -n 1p "$r5/coordinator/RUNS.tsv" > "$tmp/st635/RUNS.tsv"; check 0 "#635: --task, the default log" -- t621 --task 621 --dry-run; b635="$(printf '%s\n' "$LAST" | tr -d '\r' | grep '^task 621: ')"
check 0 "#635: --state, its RUNS.tsv is the log" -- t621 --task 621 --state "$tmp/st635" --dry-run; expect_in "task 621: 0 would be removed, "; case "$b635" in "task 621: 0 "*|"") echo "FAIL (#635): the fixture has no session with a run row"; fail=1 ;; esac
check 0 "#635: --runs beside --state wins" -- t621 --task 621 --state "$tmp/st635" --runs "$r5/coordinator/RUNS.tsv" --dry-run; expect_in "$b635"
check 1 "#635: a --state that is not a coordinator's" -- t621 --task 621 --state "$tmp/cfg" --dry-run; says "#635: not a coordinator's" "tate" "cfg holds neither RUNS.tsv nor briefs/"
check 1 "#635: a --state that is no folder" -- t621 --task 621 --state "$tmp/st635/none" --dry-run; says "#635: no folder" "tate" "st635/none" "not a folder"
check 1 "#621: neither --worktree nor --task" -- t621 --dry-run; check 1 "#621: a task id that is no id" -- t621 --task '6*'
# with --worktree: the worker's cleanup first, then the task's sessions of that repository (c6210001 above is another project's there)
mk 621-z; s621 0 done "#621 tester: z" "$(cd "$tmp/repo" && { pwd -W 2>/dev/null || pwd -P; })" "" row; : > "$STUB_LOG"
STUB_HEADS="$h" check 0 "#621: --task with --worktree" -- cleanup --worktree "$w" --task 621 --runs "$r5/coordinator/RUNS.tsv"
expect_in "cleaned: no session"; expect_in "removed c6210000 (#621 tester: z)"; [ "$(tr '\n' ' ' < "$STUB_LOG" | sed 's/agents --json --all //g')" = "rm c6210000 " ] || { echo "FAIL (#621): with --worktree, not only c6210000 removed"; fail=1; }
# #629: a lead's sub-task session, its kept brief naming the worktree <id>.<k>-..., is found by the parent id; other tasks' never; --task 621.2 as before
s629() { local i="c629000$1" sid="5e562900-0000-4000-8000-00000000000$1" t="2026-11-07T12:0$1:00Z"; printf '%s %s done #OTHER sub: %s\n' "$i" "$sid" "$1" >> "$STUB_LOG.sessions"; printf '%s\t%s\n' "$i" "$r5c" >> "$STUB_LOG.sessions.cwd"
  printf '{"cwd":"x","sessionId":"%s","type":"assistant","message":{"id":"k9%s","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}},"timestamp":"%s"}\n' "$sid" "$1" "$t" > "$tmp/cfg/projects/p521/$sid.jsonl"
  printf 'FIRST ACTION, before anything else: use the EnterWorktree tool with path = %s/.claude/worktrees/%s. Work only inside it.\n' "$r5c" "$2" > "$tmp/cfg/coordinator/briefs/$sid.md"
  [ -z "${3:-}" ] || printf '2026-11-07\tx\tworker\tordinary\topus\tmedium\t1\t1\t0.1\tdone\t%s\t1\t1\t\t-\n' "$t" >> "$r5/coordinator/RUNS.tsv"; }
s629 1 621.2-x row; s629 2 621.2-y; s629 3 6210-x row; s629 4 62-x row; s629 5 622.1-x row; s629 6 1621.2-x row; : > "$STUB_LOG"
check 0 "#629: --task 621 finds a sub-task's session by its kept brief, a dry run" -- t621 --task 621 --dry-run; expect_in "[dry-run] claude rm c6290001 (#OTHER sub: 1)"; expect_in "MISSING c6290002 #OTHER sub: 2"
[ "$(printf '%s\n' "$LAST" | grep -c 'c629000[3-6]')" = 0 ] || { echo "FAIL (#629): a session of another task named"; fail=1; }
check 0 "#629: --task 621.2 as before" -- t621 --task 621.2 --dry-run; expect_in "[dry-run] claude rm c6290001 (#OTHER sub: 1)"; expect_in "MISSING c6290002 #OTHER sub: 2"
[ "$(printf '%s\n' "$LAST" | grep -c 'c629000[3-6]')" = 0 ] || { echo "FAIL (#629): --task 621.2 named a session of another task"; fail=1; }
check 0 "#629: --task 621 removes the sub-task's session with a run row" -- t621 --task 621; expect_in "removed c6290001 (#OTHER sub: 1)"; expect_in "MISSING c6290002 #OTHER sub: 2"
grep -qx "rm c6290001" "$STUB_LOG" && ! grep -q "rm c629000[2-6]" "$STUB_LOG" || { echo "FAIL (#629): not c6290001 alone of the #629 sessions removed:"; sed 's/^/    /' "$STUB_LOG"; fail=1; }
# --- a merged task's task row (#784): cleanup-worker --task appends it when the task's PR is merged and the run log has none ---
r784="$tmp/r784"; git init -q -b main "$r784" && g -C "$r784" commit -q --allow-empty -m init; mkdir -p "$tmp/cfg/coordinator/briefs"
r784c="$(cd "$r784" && { pwd -W 2>/dev/null || pwd -P; })"
printf '{"statusCheckRollup":[{"__typename":"CheckRun","name":"ci","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-11-08T11:00:00Z","completedAt":"2026-11-08T11:10:00Z"}],"mergedAt":"2026-11-08T12:00:00Z","createdAt":"2026-11-08T10:30:00Z"}\n' > "$tmp/pr784.json"
log784="$tmp/rl784.tsv"
row784() { printf '2026-11-08\t%s\t%s\tordinary\topus\tmedium\t1\t1\t0.1\t%s\t2026-11-08T10:0%s:00Z\t20\t10\t\t-\n' "$1" "$2" "$3" "$4" >> "$log784"; }
base784() {   # base784 <task>: the header, the task's worker and verifier rows, no task row; a copy in $log784.was
  printf 'date\ttask\trole\tkind\tmodel\teffort\testimate\ttokens\tcost\tresult\tstart\twall\tactive\twait\testimate_time\n' > "$log784"
  row784 "$1" worker ready 0; row784 "$1" verifier approved 3; cp "$log784" "$log784.was"; }
same784() { cmp -s "$log784" "$log784.was" || { echo "FAIL (#784 $1): the run log changed:"; diff "$log784.was" "$log784" | sed 's/^/    /'; fail=1; }; }
added784() {   # added784 <what> <task>: exactly one line more, the old ones kept, a task row of <task> with a merged result, printed as written
  local new; new="$(tail -n 1 "$log784")"
  { [ "$(wc -l < "$log784" | tr -d ' ')" = "$(($(wc -l < "$log784.was" | tr -d ' ') + 1))" ] && sed '$d' "$log784" | cmp -s - "$log784.was" &&
    printf '%s\n' "$new" | awk -F '\t' -v t="$2" '{ exit !($2 == t && $3 == "task" && $10 ~ /^merged/) }'; } ||
    { echo "FAIL (#784 $1): not exactly one merged task row of $2 appended:"; sed 's/^/    /' "$log784"; fail=1; }
  case "$LAST" in *"task row: $new"*) ;; *) echo "FAIL (#784 $1): no 'task row: <the row>' line"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac; }
has784() { case "$LAST" in *"$2"*) ;; *) echo "FAIL (#784 $1): output lacks '$2'"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1 ;; esac; }
w784() {   # w784 <branch> [option...]: --worktree on a new pushed branch whose merged PR 41 has its head, --task 784
  mk "$1"; shift; : > "$mtmp/gh784.log"
  STUB_HEADS="$h 41" STUB_PRVIEW="$tmp/pr784.json" STUB_GH_LOG="$mtmp/gh784.log" check 0 "#784: --worktree ${*:-without --task}" -- cleanup --worktree "$w" "$@"; }
T784=(--task 784 --runs "$log784")
base784 784; w784 784-a "${T784[@]}"; added784 "a merged PR, no task row" 784
printf '%s\n' "$LAST" | awk '/^task row: / { t = NR } /^cleaned: / { c = NR } END { exit !(t && c && t < c) }' || { echo "FAIL (#784): no 'task row:' line before 'cleaned:'"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
grep -q '^pr view 41 --json statusCheckRollup,mergedAt,createdAt' "$mtmp/gh784.log" || { echo "FAIL (#784): no pr view of PR 41:"; sed 's/^/    /' "$mtmp/gh784.log"; fail=1; }
# the same log again, now holding the row: nothing written, no pr view
cp "$log784" "$log784.was"; w784 784-b "${T784[@]}"; has784 "a second run" "task row: already written"; same784 "a second run"
grep -q '^pr view' "$mtmp/gh784.log" && { echo "FAIL (#784): pr view although the row is written"; fail=1; }
base784 784; row784 784 task ready 5; cp "$log784" "$log784.was"; w784 784-c "${T784[@]}"; added784 "a ready task row only" 784
base784 784; row784 784.1 task merged 5; cp "$log784" "$log784.was"; w784 784-d "${T784[@]}"; has784 "a sub-task's row" "task row: already written"; same784 "a sub-task's row"
# a later part of a task (#793): its own id 613-C, the task 613's merged row is not its row
base784 613-C; row784 613 task merged 5; cp "$log784" "$log784.was"; w784 613-C-a --task 613-C --runs "$log784"; added784 "a later part beside its task's merged row" 613-C
base784 784; STUB_PRVIEW_RC=1 w784 784-f "${T784[@]}"; has784 "pr view fails" "task row: not written ("; same784 "pr view fails"; has784 "pr view fails" "cleaned: "
base784 784; w784 784-g "${T784[@]}" --dry-run; has784 "a dry run" "[dry-run] task row:"; same784 "a dry run"
base784 784; w784 784-h --runs "$log784"; same784 "without --task"
case "$LAST" in *"task row"*) echo "FAIL (#784): a task row line without --task"; fail=1 ;; esac
grep -q '^pr view' "$mtmp/gh784.log" && { echo "FAIL (#784): pr view without --task"; fail=1; }
# EMPTY: a branch with nothing to lose has no PR
base784 784; me 784-i; check 0 "#784: an empty branch with --task" -- cleanup --worktree "$w" "${T784[@]}"; has784 "EMPTY" "task row: not written (no merged PR)"; same784 "EMPTY"
# the worker's cases for the tester's gaps: a merged head without its number (a bare sha), and no run log
base784 784; mk 784-j; STUB_HEADS="$h" check 0 "#784: a bare sha, no PR number" -- cleanup --worktree "$w" "${T784[@]}"; has784 "no PR number" "task row: not written (no PR number)"; same784 "no PR number"
mk 784-k; STUB_HEADS="$h 41" STUB_PRVIEW="$tmp/pr784.json" check 0 "#784: no run log" -- cleanup --worktree "$w" --task 784 --runs "$tmp/no-such-runs.tsv"; has784 "no run log" "task row: not written (no run log"; has784 "no run log" "cleaned: "
[ -e "$tmp/no-such-runs.tsv" ] && { echo "FAIL (#784 no run log): a run log was made"; fail=1; }
# --task alone: the branches are the worktree folders the task's kept briefs name - both brief forms, 7841-x by two sessions; 9-other is another task's
s784() { local i="c784000$1" sid="5e578400-0000-4000-8000-00000000000$1"; printf '%s %s done #%s worker: %s\n' "$i" "$sid" "$2" "$1" >> "$STUB_LOG.sessions"; printf '%s\t%s\n' "$i" "$r784c" >> "$STUB_LOG.sessions.cwd"
  if [ "$4" = enter ]; then printf 'FIRST ACTION, before anything else: use the EnterWorktree tool with path = %s/.claude/worktrees/%s. Work only inside it.\n' "$r784c" "$3"
  else printf 'YOUR WORKING COPY is %s/.claude/worktrees/%s, a worktree of %s. Work in it by absolute path.\n' "$r784c" "$3" "$r784c"; fi > "$tmp/cfg/coordinator/briefs/$sid.md"; }
s784 1 7841 7841-x enter; s784 2 7841 7841-x copy; s784 3 7842 7842-x copy; s784 4 7842 7842-y enter; s784 5 7843 7843-x enter; s784 6 9 9-other enter
printf '7841-x aaa 51\n7842-x bbb 52\n7842-y ccc 53\n9-other ddd 54\n' > "$tmp/prs784"
t784() { : > "$mtmp/gh784.log"; (cd "$r784c" && STUB_PRS="$tmp/prs784" STUB_PRVIEW="$tmp/pr784.json" STUB_GH_LOG="$mtmp/gh784.log" cleanup "$@" --runs "$log784"); }
base784 7841; check 0 "#784: --task alone, a dry run" -- t784 --task 7841 --dry-run; has784 "alone, a dry run" "[dry-run] task row:"; same784 "alone, a dry run"
check 0 "#784: --task alone, one merged PR" -- t784 --task 7841; added784 "alone, one merged PR" 7841
grep -q '^pr view 51 ' "$mtmp/gh784.log" || { echo "FAIL (#784): alone: no pr view of PR 51:"; sed 's/^/    /' "$mtmp/gh784.log"; fail=1; }
# the row is there and the sessions removed since: decided before any gh call
cp "$log784" "$log784.was"; check 0 "#784: --task alone again" -- t784 --task 7841; has784 "alone again" "task row: already written"; same784 "alone again"
[ -s "$mtmp/gh784.log" ] && { echo "FAIL (#784): gh called although the row is written:"; sed 's/^/    /' "$mtmp/gh784.log"; fail=1; }
base784 7842; check 0 "#784: --task alone, two merged PRs" -- t784 --task 7842; has784 "two merged PRs" "task row: not written ("; has784 "two merged PRs" "run-stats --task 7842 --pr-json"; same784 "two merged PRs"
base784 7843; check 0 "#784: --task alone, no merged PR" -- t784 --task 7843; has784 "no merged PR" "task row: not written ("; has784 "no merged PR" "run-stats --task 7843 --pr-json"; same784 "no merged PR"
# failures keep the exit code (0, the task's sessions have their rows) and the log; a run removes the sessions, so they are listed again before each
again784() { s784 1 7841 7841-x enter; s784 2 7841 7841-x copy; base784 7841; }
called784() { grep -q "^$2" "$mtmp/gh784.log" || { echo "FAIL (#784 $1): no '$2' call"; fail=1; }; }
again784; STUB_PRLIST_RC=1 check 0 "#784: --task alone, pr list fails" -- t784 --task 7841; has784 "alone, pr list fails" "task row: not written ("; same784 "alone, pr list fails"; called784 "alone, pr list fails" "pr list --head 7841-x"
again784; STUB_PRVIEW_RC=1 check 0 "#784: --task alone, pr view fails" -- t784 --task 7841; has784 "alone, pr view fails" "task row: not written ("; same784 "alone, pr view fails"; called784 "alone, pr view fails" "pr view 51 "
printf '{"statusCheckRollup":[{"__typename":"CheckRun","name":"ci","status":"COMPLETED","conclusion":"FAILURE"}],"mergedAt":"2026-11-08T12:00:00Z"}\n' > "$tmp/pr784-red.json"
r784red() { : > "$mtmp/gh784.log"; (cd "$r784c" && STUB_PRS="$tmp/prs784" STUB_PRVIEW="$tmp/pr784-red.json" STUB_GH_LOG="$mtmp/gh784.log" cleanup --task 7841 --runs "$log784"); }
again784; check 0 "#784: --task alone, run-stats refuses (a red check)" -- r784red; has784 "run-stats fails" "task row: not written ("; same784 "run-stats fails"; called784 "run-stats fails" "pr view 51 "

# --- the guard's self-test sees the safety file's env (#613): a root list with an entry that protects nothing is refused before any worktree, the entry named; a sound list starts as before; every key of the env block reaches it ---
: > "$STUB_LOG"; mkdir -p "$tmp/repo-b" "$tmp/envg"; rl="$proot|$mtmp/repo-b"; RL=(--repo "$tmp/repo" --name "#613 worker: a" --branch 613-a "${W[@]}")
sed "s#\"COORD_PROTECTED_ROOT\": \"[^\"]*\"#\"COORD_PROTECTED_ROOT\": \"$rl\"#" "$tmp/safety.json" > "$tmp/safety-list.json"
sed "s#\"COORD_PROTECTED_ROOT\": \"[^\"]*\"#\"COORD_PROTECTED_ROOT\": \"$rl|$mtmp/no-such-root\"#" "$tmp/safety.json" > "$tmp/safety-listbad.json"
grep -q 'repo-b|' "$tmp/safety-listbad.json" && grep -q 'repo-b"' "$tmp/safety-list.json" || { echo "FAIL: could not write the root lists into the safety files"; fail=1; }
for dry in "" --dry-run; do
  check 1 "start: a root list with an entry that is no folder${dry:+, dry run}" -- start "${RL[@]}" --safety "$tmp/safety-listbad.json" $dry
  expect_in "COORD_PROTECTED_ROOT entry 3 of 3"; expect_in "no-such-root) is not a folder on this machine"; nothing_made 613-a
done
check 0 "start: a sound root list, dry run" -- start "${RL[@]}" --safety "$tmp/safety-list.json" --dry-run
expect_in "[dry-run] (cd "
# a guard that prints what it was given: the other keys of the env block reach the self-test too, JSON escapes decoded
printf '#!/usr/bin/env bash\necho "safety-guard: mark=${COORD_T613:-unset}"\n' > "$tmp/envg/safety-guard.sh"
sed -e "s#$core/scripts/hooks/#$mtmp/envg/#g" -e 's#"COORD_PROTECTED_BRANCHES": ""#"COORD_PROTECTED_BRANCHES": "", "COORD_T613": "a b\\\\c"#' "$tmp/safety.json" > "$tmp/safety-env.json"
check 1 "start: the self-test runs with every key of the file's env" -- start "${RL[@]}" --safety "$tmp/safety-env.json"
expect_in 'safety-guard: mark=a b\c'; nothing_made 613-a
# --- what only start-worker.ps1 did on Windows, now start-worker.sh's (#770): an older settings file whose guard hook is safety-guard.ps1, self-tested with PowerShell -File ... -SelfTest; a --worktree-root with backslashes reaches the brief with forward slashes ---
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
  psrun='powershell -NoProfile -ExecutionPolicy Bypass -File'
  sed -e "s#C:/ABSOLUTE/PATH/scripts/hooks/#$core/scripts/hooks/#g" -e "s#C:/ABSOLUTE/PROJECT#$proot#" -e "s#bash \([^\"]*safety-guard\)\.sh --self-test\"#$psrun \1.ps1 -SelfTest\"#" -e "s#bash \([^\"]*safety-guard\)\.sh\"#$psrun \1.ps1\"#" "$core/settings.example.windows.json" > "$tmp/safety-ps1.json"
  [ "$(grep -c "$psrun .*safety-guard\.ps1" "$tmp/safety-ps1.json")" = 2 ] || { echo "FAIL: could not write the PowerShell-hook settings"; fail=1; }
  P1=(--repo "$tmp/repo" --name "#770 worker: a" --branch 770-ps1 "${W[@]}")
  : > "$STUB_LOG"; check 0 "start: the guard hook is safety-guard.ps1 (an older settings file)" -- start "${P1[@]}" --safety "$tmp/safety-ps1.json" --dry-run; expect_in "[dry-run] (cd "
  # its self-test decides, run with -SelfTest and the file's env: one that does not answer OK refuses before anything is created
  mkdir -p "$tmp/ps1bad"; printf '%s\n' 'param([switch]$SelfTest)' 'if ($SelfTest) { "safety-guard: broken, root=$env:COORD_PROTECTED_ROOT" }' > "$tmp/ps1bad/safety-guard.ps1"
  sed "s#$core/scripts/hooks/#$mtmp/ps1bad/#g" "$tmp/safety-ps1.json" > "$tmp/safety-ps1bad.json"
  : > "$STUB_LOG"; check 1 "start: a safety-guard.ps1 hook whose self-test fails" -- start "${P1[@]}" --safety "$tmp/safety-ps1bad.json"; expect_in "safety-guard: broken, root=$proot"; nothing_made 770-ps1
  : > "$STUB_LOG"; check 0 "start: --worktree-root with backslashes" -- start --repo "$tmp/repo" --name "#770 worker: b" --branch 770-bs "${W[@]}" --safety "$tmp/safety.json" --worktree-root "$(cygpath -w "$tmp/wtbs")"
  grep -qF "path = $mtmp/wtbs/770-bs. " "$STUB_LOG.arg" || { echo "FAIL: the brief does not name the worktree with forward slashes: $(head -n 1 "$STUB_LOG.arg")"; fail=1; }
  git -C "$tmp/repo" worktree remove "$tmp/wtbs/770-bs" 2>/dev/null
  # a relative --worktree-root reaches the brief as C:/..., the safety file too; a brief saved with a UTF-8 BOM goes without it
  { printf '\357\273\277'; cat "$tmp/brief.md"; } > "$tmp/brief-bom.md"; : > "$STUB_LOG"
  mkdir -p "$tmp/rel"   # run from a temp folder: a killed run leaves nothing in the checkout (#774)
  check 0 "start: a relative --worktree-root, a brief with a BOM" -- in_dir "$tmp/rel" start --repo "$tmp/repo" --name "#770 worker: c" --branch 770-rel "${W[@]}" --brief-file "$tmp/brief-bom.md" --safety "$tmp/safety.json" --worktree-root "wtrel$$"
  { grep -qF "/wtrel$$/770-rel. " "$STUB_LOG.arg" && head -n 1 "$STUB_LOG.arg" | grep -q 'path = [A-Za-z]:/' && grep -qF -- "--settings $mtmp/safety.json " "$STUB_LOG"; } || { echo "FAIL: the worktree or the safety file is not named in the C:/ form: $(head -n 1 "$STUB_LOG.arg")"; fail=1; }
  LC_ALL=C grep -q "$(printf '\357\273\277')" "$STUB_LOG.arg" && { echo "FAIL: the brief's BOM is in the launch text"; fail=1; }
  git -C "$tmp/repo" worktree remove "$tmp/rel/wtrel$$/770-rel" && rmdir "$tmp/rel/wtrel$$" ;;
esac
# --- #882, #884, #866: the role from a name with a round number, each role refusal's last part, --base origin/<branch>, the critic WARN, the --state line, runs task's sum in the gate line - dry runs, nothing made ---
# Access points (the contract fixes the rest): a role refusal goes on, in its own line, after today's text, with `role <role>` (the role read) or `no role` and `worker` (none read),
# and the two forms `<role>:` and `<role> r<n>:`; the critic WARN's line holds the contract's id as a word; the --state line's folder is `cd <the folder of --runs> && pwd -P`, through `cygpath -m` where there is one.
x="$tmp/x882"; git init -q -b main "$x"; g -C "$x" commit -q --allow-empty -m init; mkdir -p "$x/coordinator" "$tmp/o882"; xs="$(git -C "$x" rev-parse HEAD)"
{ printf 'date\trole\ttask\tcost\tkind\tmodel\tresult\tstart\town_cost\n'   # 7: two worker rounds; 9: one, and a critic's own cost; a critic of 613 and of gps
  while read -r a b c d e; do printf '2026-12-01\t%s\t%s\t%s\tordinary\topus\tdone\t%s\t%s\n' "$a" "$b" "$(printf '%s' "$c" | tr _ ' ')" "$d" "$e"; done <<'EOF'
worker 7 1.00 s1
worker 7 1.00 s2
worker 9 2.00 s3
critic 9 in_coordinator s4 1.50
critic 613 in_coordinator s5
critic gps in_coordinator s6
EOF
} > "$x/coordinator/RUNS.tsv"; sed -n 1p "$x/coordinator/RUNS.tsv" > "$tmp/o882/RUNS.tsv"
od="$(cd "$tmp/o882" && pwd -P)"; od="$(cygpath -m "$od" 2>/dev/null || printf '%s' "$od")"
c882() { rgc "$1" 14 | awk -v y="${2:-no}" -v k="${3:-ordinary}" '/^tests_first:/ && y == "yes" { $0 = "tests_first: yes" } { print } /^title:/ { print "kind: " k }'; }   # c882 <id> [yes|no [<kind>]]
c882 7 > "$tmp/c7.md"; c882 7 yes > "$tmp/c7y.md"; c882 9 > "$tmp/c9.md"; c882 9 yes > "$tmp/c9y.md"; c882 8 yes > "$tmp/c8y.md"; c882 8.1 > "$tmp/c81.md"; c882 613-C > "$tmp/c613c.md"; rgc 7 0.5 > "$tmp/c7t.md"; rgc 9 1.1 > "$tmp/c9t.md"   # #886: 2.00 past three times 0.5; 3.50 past three times 1.1, its worker's 2.00 under twice
c882 gps-7 > "$tmp/cg.md"; c882 gps-7 no trivial > "$tmp/cgt.md"; sed '/^bounds:/,/^  - /d' "$tmp/cg.md" > "$tmp/cgn.md"; { printf 'Fix it.\n\n'; cat "$tmp/cg.md"; } > "$tmp/b882.md"
X=(--repo "$x" --model opus --safety "$tmp/safety.json" --report-to x --brief-file "$tmp/brief.md" --dry-run)
ran() { [ "$LRC" = 0 ]; }   # the lines of a start that went on are read only when it did
crit() {   # crit <what> <0|1> [<id>]: that many lines `WARN ... unless PROJECT.md Settings, Critic, is off`; the one names the id and CORE §4 step 2
  local l; l="$(printf '%s\n' "$LAST" | tr -d '\r' | grep '^WARN.*unless PROJECT\.md Settings, Critic, is off$')"
  [ "$(printf '%s' "$l" | grep -c .)" = "$2" ] && { [ "$2" = 0 ] || printf '%s\n' "$l" | grep -F 'CORE §4 step 2' | grep -Eq "(^|[^A-Za-z0-9_.-])$3([^A-Za-z0-9_.-]|\$)"; } ||
    { echo "FAIL (critic, $1): want $2 line 'WARN ... ${3:+$3 ... }CORE §4 step 2 ... unless PROJECT.md Settings, Critic, is off'"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }; }
stl() {   # stl <what> <0|1>: no `another repository of one project:` line, or the one, whole, with the real folder of --runs
  local w=""; [ "$2" = 0 ] || w="another repository of one project: add --state $od, and use it in merge-queue and cleanup-worker too (TOOLKIT, several repositories)"
  [ "$(printf '%s\n' "$LAST" | tr -d '\r' | grep '^another repository of one project: ')" = "$w" ] || { echo "FAIL (--state line, $1): want ${w:-none}"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }; }
rtail() {   # rtail <what> <today's refusal, whole> <role | ->: a line starts with it, word for word (a pin), and goes on with the role read (-: none, taken for a worker) and the name's two forms
  local t s m=""; t="$(printf '%s\n' "$LAST" | tr -d '\r' | P="$2" awk 'index($0, ENVIRON["P"]) == 1 { print "=" substr($0, length(ENVIRON["P"]) + 1); exit }')"
  [ -n "$t" ] || { echo "FAIL ($1): no line starts with today's refusal: $2"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; return; }
  for s in "$([ "$3" = - ] && echo "no role" || echo "role $3")" "$([ "$3" = - ] && echo worker || echo "$3")" "<role>:" "<role> r<n>:"; do
    case "$t" in *"$s"*) ;; *) m="$m '$s'" ;; esac; done; [ -z "$m" ] || { echo "FAIL ($1): after today's refusal, no$m: ${t#=}"; fail=1; }; }
# (1) the three roles written with a round, in every reader: the contract and tests_first, the round gate, the role file, the foresight, the board and watch lines
check 0 "name: '#7 tester r2: x' is a tester" -- start "${X[@]}" --name "#7 tester r2: x" --branch 7-t --contract "$tmp/c7y.md"
ran && { expect_in "round gate: a tester, no gate"; expect_in "role tester: roles/tester.md heads the brief"; expect_in "board: move issue #7 "; expect_no_line "foresight:"; says "a tester's watch limit" "watch: " '#7 tester r2: x $3.5'; crit "a tester" 1 7; stl "no --runs" 0; }
check 0 "name: '#7 verifier 3: x' is a verifier" -- start "${X[@]}" --name "#7 verifier 3: x" --branch 7-v --contract "$tmp/c7y.md"
ran && { expect_in "round gate: a verifier, no gate"; expect_in "role verifier: roles/verifier.md heads the brief"; expect_no_line "foresight:"; expect_no_line "board:"; crit "a verifier" 0; }
check 0 "name: 'worker r2: x' is a worker; the contract in the brief" -- start "${X[@]}" --name "worker r2: x" --branch w-r2 --brief-file "$tmp/b882.md"
expect_in "role worker: roles/worker.md heads the brief"; expect_in "board: move issue "; expect_in "foresight: "; crit "a worker written with a round, the contract in the brief, gps-7 no part of gps" 1 gps-7
# (1) pins, green before the change: a name with no role, a number or a round in it, is gated as a worker - by tests_first (#8: no rows) and by the round gate (#7: two rounds); (2) each refusal's last part
check 1 "name: '#8 part 2: x' has no role, tests_first gates it as a worker" -- start "${X[@]}" --name "#8 part 2: x" --branch 8-p --contract "$tmp/c8y.md"
rtail "tests_first, no role" "refused: $tmp/c8y.md has tests_first: yes - start the worker with the tester's tests: --tester-commit <sha> or --tester-tests <path> (CORE §4 step 3)" -
check 1 "name: '#7 fix r2: x' has no role, the round gate gates it as a worker" -- start "${X[@]}" --name "#7 fix r2: x" --branch 7-f --contract "$tmp/c7t.md"
rtail "the round gate, no role" "refused: round 3, task 7, spent 2.00 against estimate 0.5, API list price - three times the estimate needs the owner's word, for this task and up to a named amount: --owner-ok <the owner's words> (CORE §4 step 5) (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)" -
check 1 "name: '#9 lead r2: x' is a lead: no task-level tester" -- start "${X[@]}" --name "#9 lead r2: x" --branch 9-l --contract "$tmp/c9.md" --tester-tests "$tmp/brief.md"
rtail "a lead with the tester's tests" 'refused: a lead'"'"'s task gets no task-level tester - start the lead without --tester-commit / --tester-tests; its contract has `tests_first: no - the lead runs the tester per sub-contract` (roles/lead.md step 3)' lead
check 1 "name: '#9 lead 2: x' is a lead: tests_first yes" -- start "${X[@]}" --name "#9 lead 2: x" --branch 9-l --contract "$tmp/c9y.md"
rtail "a lead, tests_first yes" "refused: $tmp/c9y.md has tests_first: yes, but a lead's task gets no task-level tester - a lead's contract has "'`tests_first: no - the lead runs the tester per sub-contract`, yes belongs only in its sub-contracts (roles/lead.md step 3)' lead
for v in "lead r2" "lead 2"; do check 1 "go: a sub-task reporting to '#8 $v: x', no go" -- start "${X[@]}" --name "#8 worker: G" --branch 8-g --report-to "#8 $v: x"; says "go: reporting to a $v" "refused: " "send the plan, wait for go"; done
# the worker's additions (task 882): a refusal with the role read `worker`; the bare `<n>` form for a worker and a tester
check 1 "name: '#8 worker 2: x' is a worker, tests_first refuses it and names the role" -- start "${X[@]}" --name "#8 worker 2: x" --branch 8-w --contract "$tmp/c8y.md"
rtail "tests_first, the role worker" "refused: $tmp/c8y.md has tests_first: yes - start the worker with the tester's tests: --tester-commit <sha> or --tester-tests <path> (CORE §4 step 3)" worker
check 0 "name: '#7 tester 2: x' is a tester" -- start "${X[@]}" --name "#7 tester 2: x" --branch 7-t2 --contract "$tmp/c7y.md"
ran && { expect_in "round gate: a tester, no gate"; expect_in "role tester: roles/tester.md heads the brief"; crit "a tester, the bare <n> form" 1 7; }
# (8) the gate line shows runs task's sum, a critic's own_cost in it; (4) and (5), each condition and each exclusion
check 0 "gate: spent holds a subagent's own_cost (#866); a critic row, --runs inside --repo" -- start "${X[@]}" --name "#9 worker: G" --branch 9-g --contract "$tmp/c9.md" --runs "$x/coordinator/RUNS.tsv"
expect_in "round gate: round 2, task 9, spent 3.50 against estimate 14, API list price"; crit "a critic row of the id" 0; stl "--runs inside --repo" 0
check 1 "gate (#886): a subagent's own_cost carries the task past three times the estimate" -- start "${X[@]}" --name "#9 worker: G" --branch 9-g --contract "$tmp/c9t.md"
rtail "the round gate, own_cost" "refused: round 2, task 9, spent 3.50 against estimate 1.1, API list price - three times the estimate needs the owner's word, for this task and up to a named amount: --owner-ok <the owner's words> (CORE §4 step 5) (a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)" worker
check 0 "critic: a name with no role, as a worker" -- start "${X[@]}" --name "#gps-7 part 2: x" --branch gps-7-p --contract "$tmp/cg.md"; crit "no role" 1 gps-7
so882() { start "$@" 2>/dev/null; }   # stdout alone
check 0 "critic: a lead; --runs outside --repo, no --state: the line, on stdout" -- so882 "${X[@]}" --name "#gps-7 lead: G" --branch gps-7-l --contract "$tmp/cg.md" --runs "$tmp/o882/RUNS.tsv"; crit "a lead" 1 gps-7; stl "--runs outside --repo" 1
check 0 "critic: kind trivial; --state beside --runs; no origin, a sha as --base" -- start "${X[@]}" --name "#gps-7 worker: G" --branch gps-7-t --contract "$tmp/cgt.md" --state "$tmp/o882" --runs "$tmp/o882/RUNS.tsv" --base "$xs"
crit "kind trivial" 0; stl "--state given" 0; expect_in " $xs"; case "$LAST" in *"never a commit"*) echo "FAIL (no origin): a sha as --base got the clause"; fail=1 ;; esac
check 0 "critic: a sub-contract" -- start "${X[@]}" --name "#8.1 worker: G" --branch 8-1-g --contract "$tmp/c81.md" --go go; crit "a sub-contract" 0
check 0 "critic: no contract" -- start "${X[@]}" --name "#8 worker: G" --branch 8-g; crit "no contract" 0
check 0 "critic: a part whose task has a critic row" -- start "${X[@]}" --name "#613-C worker: G" --branch 613-C-x --contract "$tmp/c613c.md"; crit "613-C, a critic row of 613" 0
# (3) --base origin/main is --base main; a sha where origin is: today's line and the clause; no run log: no critic WARN
B=("${F[@]}" --name "#gps-7 worker: G" --branch gps-7-b --brief-file "$tmp/brief.md" --contract "$tmp/cgn.md" --dry-run); bs="$(git -C "$tmp/repo" rev-parse main)"
check 0 "base: --base main" -- start "${B[@]}" --base main; bm="$LAST"; crit "no run log" 0; expect_in " origin/main"
check 0 "base: --base origin/main, the output of --base main" -- start "${B[@]}" --base origin/main
[ "$LAST" = "$bm" ] || { echo "FAIL (base: origin/main): not the output of --base main"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
check 1 "base: a sha where origin is" -- start "${B[@]}" --base "$bs"; says "base: a sha" "base $bs: not on origin and no local branch" '--base takes a branch name (`main` or `origin/main`), never a commit'
echo "worker scripts ($kind${WK_PART:+ part $pk/$pn}): $n checks ($nr agreement-guard starts kept from earlier cases), $( [ $fail = 0 ] && echo all pass || echo FAILURES )"
exit $fail
