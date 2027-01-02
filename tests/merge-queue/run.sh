#!/usr/bin/env bash
# Checks of merge-queue against a stub `gh` on PATH (GitHub is never called): the stub answers from the
# files of a state folder and logs every call.
#   tests/merge-queue/run.sh sh                    # merge-queue.sh, with the bash running this file (Git Bash on Windows)
# merge-queue.ps1 is a thin shim over it (#705): tests/check-shims/run.sh.
# Exit 1 if any check fails.
# Access points of the bounds (#381, #387): land reads the PR's contract at coordinator/briefs/<head branch, / as ->-contract.md, then by the id
# its branch starts with (`<id>-...`: coordinator/briefs/<id>-contract.md) and runs check-bounds on it and
# <base>...<head>. An OVER: the line of its own `OVER BOUNDS <pr> <glob> <added>/<max>`, no merge, in the summary as
# `left: #<pr> (OVER BOUNDS)`, the queue goes on, exit 3. No contract, or a branch with no id: one line
# `BOUNDS #<pr>: no contract ...` (nothing at that path), no stop. check-bounds exiting 2 (a folder at that path, a
# malformed bound, a head git cannot read) stops that PR, fail-closed: the line `BOUNDS #<pr>: check-bounds ...`, no
# merge, in the summary as `left: #<pr> (BOUNDS)`, the queue goes on, exit 3. --over-bounds-ok <pr>:<the owner's words>: that PR
# passes and one line holds the words; another PR's stays stopped; no words, blank words, or no number before the colon: a usage
# error, exit 1. The folder (#387): land's cwd must be a repository's root (`git rev-parse --show-prefix` empty) whose origin has each open PR's
# branch (`git ls-remote origin <branch>`), checked before any PR merges: else exit 1, one line naming the cwd's folder, --dry-run too. status: anywhere.
# Access point (#392): land, a PR whose isCrossRepository is true (the sixth word of the stub's pr-<n>): no `gh api -X DELETE`, whatever is based on its branch,
# and in place of the deleted/kept line this one: `left the fork's branch <branch>: #<pr> is a fork's PR, nothing deleted on origin`. A PR from this repository: as before.
# Access point (#419): land stops as above only on an OVER whose glob matches or holds an important glob (check-contract's list: its defaults and the row *Important components* of the PROJECT.md
# two folders above the scripts). Any other OVER, instead of `OVER BOUNDS`: exactly the line `bounds over, not important: <pr> <glob> <added>/<max>`, and if no OVER stops it the PR goes on.
# Access point (#909), land and --dry-run: each `check-bounds: WARN <path> is outside touches` is one line `outside touches: <pr> <path>` beside the PR's other bounds lines, also for a PR left for an OVER; it never leaves a PR.
# Access point (#466): after each MERGED and its AFFECTED lines, in place of the one AFTER MERGE line, exactly these `AFTER MERGE #<pr>: ` lines in this order (the case "after a merge" holds them word by word). <n> is the
# task id the branch starts with, read as the contract lookup reads it (`466` of `466-feat`, `gps-7` of `gps-7-x`, #645), else the literal `<n>`. Printed only: gh sees no call beyond today's.
# Access points (#781), land: the default branch is what `git ls-remote --symref origin HEAD` names (no gh call for it); the merged commit: `gh pr view <pr> --json mergeCommit --template "{{if .mergeCommit}}{{.mergeCommit.oid}}{{end}}"`, still unread after the 5 empty polls: `MAIN #<pr>: ... merge commit not read ...`, the next step, exit 4;
# its runs: `gh run list --commit <sha> --event push ...` (those words in that order) with the .sh's T_RUNS template; a failed run's jobs: `gh run view <id> --json jobs --template "{{range .jobs}}{{.conclusion}}<TAB>{{.name}}<NL>{{end}}"`.
# Lines: `MAIN #<pr>: <sha7> green (<n> runs)` | `... RED (run <id>: <job>, <job>; run <id>: <job>)` | `... TIMEOUT ... <id> ...` | `... no push run`; after RED or TIMEOUT the very next line, the next step, holds `classify`, `self-update` and `tag`.
# --no-wait-main: one line holding `--no-wait-main`. A stacked PR: `MAIN #<pr>: ...skipped...`. --dry-run: one line `[dry-run] ... --event push ...`.
# Access points (#846), land: a failed read of the checks (no row, a non-zero exit, stderr not gh's `no checks reported on the '<branch>' branch`) falls back to `gh pr view <pr> --json statusCheckRollup ...`, whose template prints
# one line per entry, 5 TAB fields `<name | context><TAB><startedAt><TAB><status><TAB><conclusion><TAB><state>`, mapped in the script. Both failing 5 polls in a row: `FAILED #<pr>: gh could not read its checks (<the fallback's first stderr line>) - read them, never merge over it`.
# A failed `gh pr list --base`: no DELETE, one line starting `kept the remote branch <branch>: ` that holds gh's first stderr line.
# Access points (#860), land: the REST read of a PR is `gh api repos/{owner}/{repo}/pulls/<n> --template <t>`, <t> of the plain fields {{.state}} {{.merged}} {{.head.sha}} {{.mergeable_state}} only, any order and separators;
# the PUTs in the contract's words and order: `gh api -X PUT repos/{owner}/{repo}/pulls/<n>/merge -f merge_method=<method> -f sha=<head>`, `... /update-branch -f expected_head_sha=<head>`. Any other form fails in the stub.
# (#862, folded from #860) the REST read's template may hold {{.draft}} too: a draft is MERGE FAILED, its line holding `draft`, no PUT; a refused merge PUT: one more REST read, and merged at the proved head is the MERGED path.
# Access points (#862), land: after the bounds and before any write the PR's verdicts are read, every page, in the contract's words and order (any other form fails in the stub): `gh api repos/{owner}/{repo}/issues/<n>/comments?per_page=100 --paginate --jq <filter>`
# and `gh api repos/{owner}/{repo}/pulls/<n>/reviews?per_page=100 --paginate --jq <filter>`; the filter prints `<time><TAB><verdict><TAB><association><TAB><login>` rows, a comment's verdict its first line (the stub's default row below).
# Lines: `NO VERDICT #<pr>: no approval of <sha7> is posted on the PR - post the verifier's verdict (first line: APPROVE <the head whole>), then queue it again` | `... the newest verdict on <sha7> is REQUEST CHANGES` |
# `... its comments could not be read (<gh's first line>)` (the reviews unread: a NO VERDICT line holding `could not be read (<gh's first line>)`); `verdict ignored #<pr>: APPROVE by <login> (<association>)`; left, exit 3, `left: #<pr> (NO VERDICT)`.
# The queue's own merge: the head's parents by git in the cwd's repository; the files it brought: `gh api repos/{owner}/{repo}/compare/<p1>...<head>` (T_CMPFILES) or git; its second parent in the base: git, or `compare/<p2>...<base>` `{{.behind_by}}` 0. --no-verdict-ok <pr>:<words>: that PR passes, a line holds the words.
# Access points (#930), land: the PR's files are git's - the names of `origin/<base>...<head>` after a fetch of both, the head from `pull/<n>/head` first, then its branch - and what an update brought is git's too, the new head fetched anew; every line as before.
# Only where git cannot give the range gh's list stays, and exactly 100 names (compare's: 300) are no full list: where such a list would decide, and only there, the PR is left - in the walk back `NO VERDICT #<pr>: ...` holding `100 files`, after an update `REVIEW #<pr>: ...` holding `100 files` (compare's: `300`).
set -u
[ $# -eq 1 ] && [ "$1" = sh ] || { sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 2; }
kind=sh; shift
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"; trap 'cd /; rm -rf "$tmp"' EXIT
command -v cygpath >/dev/null 2>&1 && core="$(cygpath -m "$core")"

# The stub's state folder $STUB_D:
#   pr-<n>         `<state> <isDraft> <head> <branch> <base>`        files-<n>  the PR's files, one a line (#930: the first 100 are given, as gh does)
#   behind-<sha>   how far <sha> is behind the base (none: 0)          cmp-<a>-<b> files the base brought
#   update-<n>     the pr-<n> line after `gh pr update-branch` (none: the update changes nothing);
#                  update-<n>.lag  that many `pr view` reads still show the old head (GitHub lags);
#                  update-<n>.fail the update refused with this text                delete-fail  the
#                  remote branch cannot be deleted
#   checks-<sha>   one poll a line, the buckets of that poll (the last line repeats); `MOVE <sha>` moves
#                  the PR's head to <sha> and answers pending
#   runs-commit-<sha>, runs-branch-<branch>  `<id> <sha> <status> <conclusion>` lines
#   merge-<n>.fail a merge refused with this text                      fail-view  every `pr view` fails
#   (#846) no checks-<sha>: gh's own answer for a head with no check (exit 1, its stderr); a poll line `FAIL`: `pr checks` fails (two stderr lines, no row); rows with a fail exit 1, with a pending 8, as gh does;
#                  rollup-<sha>  the `pr view --json statusCheckRollup` answer, the lines as the template prints them (none: that read fails too, another text)      fail-list  `pr list --base` fails
#   prlist         `<n>\t<mergeable>\t<mergeStateStatus>\t<branch>\t<file>...` lines
#   push-runs      (#781) the merged sha's push runs, one poll a line (the last repeats): words `<id>=<status>/<conclusion>[@<another sha>]`, `none`: no run;
#                  no file: one green run. jobs-<id>: `<conclusion>\t<job name>` lines. The merged sha of PR <n>: `ee<n, 5 digits>000...`
#   null-merge     (#781) that many mergeCommit reads see a null mergeCommit: the template `{{if .mergeCommit}}{{.mergeCommit.oid}}{{end}}` prints an empty line, any other fails as gh does
#   (#815) a run word may end `:<attempt>[~<workflow name>]` (push-runs, runs-poll-<sha>): the run's line then holds `<attempt> <updatedAt> <name, default check-core>`, updatedAt
#                  from `updated` (none: now); runs-poll-<sha>: land's `run list --commit` answer, the line of the current `pr checks` poll (the last repeats)
#   wf             the automatic rerun's state (`active`; none: gh fails as on a 404)      jobs-api-<id>  the jobs api's answer as the .sh's --jq prints it (TSV),
#                  a leading `A` the run's attempt; jobs-api-<id>.json: JSON, run through jq with the .sh's own --jq (none: gh fails)
#   (#860) rest-<n>  the REST read of PR <n>, one read a line (the last repeats): `<state>|<merged>|<head sha>|<mergeable_state>[|<draft>, none: false]` (none: gh fails)      fail-prlist  `pr list` without --base fails
#                  put-merge-<n>.fail, put-update-branch-<n>.fail  that PUT refused with this text; else a PUT is answered, update-branch moving the PR as `pr update-branch` does
#   (#862) comments-<n>.json, reviews-<n>.json  the verdict reads of PR <n>: raw JSON, a page a JSON array, run through jq with the .sh's own --jq; comments-<n>.fail, reviews-<n>.fail: that read fails with this text.
#                  Neither: no review, and one comment row approving the PR's head as it is then: `2026-01-01T00:00:00Z<TAB>APPROVE <head><TAB>OWNER<TAB>owner`.      behind-<a>-<b>  the behind_by of compare/<a>...<b>, before behind-<b>
mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
D="$STUB_D"; a="$*"
words() { for w in $1; do s="$2" x=""; case "$w" in *@*) s="${w#*@}"; w="${w%@*}" ;; esac; r="${w#*=}"
  case "$r" in *:*) t="${r#*:}"; r="${r%%:*}"; m=check-core; case "$t" in *~*) m="${t#*~}"; t="${t%%~*}" ;; esac; echo "$t" > "$D/attempt-${w%%=*}"
    x=" $t $(cat "$D/updated" 2>/dev/null || date -u +%Y-%m-%dT%H:%M:%SZ) $m" ;; esac
  printf 'https://github.com/o/r/actions/runs/%s %s %s %s%s\n' "${w%%=*}" "$s" "${r%/*}" "${r#*/}" "$x"; done; }
printf '%s\n' "$a" | tr '\n\t' '  ' >> "$D/log"; echo >> "$D/log"
rate() { printf 'GraphQL: API rate limit already exceeded (%s)\nretry later\n' "$1" >&2; exit 1; }
move() { if [ -f "$D/update-$1.lag" ]; then cp "$D/update-$1.lag" "$D/lag-$1"; elif [ -f "$D/update-$1" ]; then cp "$D/update-$1" "$D/pr-$1"; fi; }
case "$1 $2" in
  "pr view")
    [ -f "$D/fail-view" ] && { echo "GraphQL: Could not resolve to a PullRequest" >&2; exit 1; }
    case " $a " in *" statusCheckRollup "*) read -r _ _ h _ < "$D/pr-$3"; [ -f "$D/rollup-$h" ] || rate rollup; cat "$D/rollup-$h" ;;
      *" files "*) head -n 100 "$D/files-$3" 2>/dev/null ;;
      *" mergeCommit "*) k=0; [ ! -f "$D/null-merge" ] || k=$(cat "$D/null-merge.n" 2>/dev/null || cat "$D/null-merge")
        if [ "$k" -gt 0 ]; then echo $((k - 1)) > "$D/null-merge.n"   # a null mergeCommit, answered as the real gh does
          case "$a" in *'{{if .mergeCommit}}{{.mergeCommit.oid}}{{end}}'*) echo ;;
            *) echo 'template: :1:14: executing "" at <.mergeCommit.oid>: nil pointer evaluating interface {}.oid' >&2; exit 1 ;; esac
        else printf 'ee%05d%033d\n' "$3" 0; fi ;;
      *) if [ -f "$D/lag-$3" ]; then k=$(cat "$D/lag-$3")
           if [ "$k" -gt 0 ]; then echo $((k - 1)) > "$D/lag-$3"; else cp "$D/update-$3" "$D/pr-$3"; rm "$D/lag-$3"; fi; fi
         cat "$D/pr-$3" ;; esac ;;
  "pr update-branch")
    [ -f "$D/update-$3.fail" ] && { cat "$D/update-$3.fail" >&2; exit 1; }
    move "$3"; echo "updated" ;;
  "api -X") n="${4#*/pulls/}"; n="${n%%/*}"; f="$D/put-${4##*/}-$n.fail"
    case "$a" in
      "api -X DELETE "*) [ -f "$D/delete-fail" ] && { echo "Reference does not exist" >&2; exit 1; } ;;
      "api -X PUT repos/{owner}/{repo}/pulls/$n/merge -f merge_method="*" -f sha="*|"api -X PUT repos/{owner}/{repo}/pulls/$n/update-branch -f expected_head_sha="*)
        [ ! -f "$f" ] || { printf '{"message":"%s"}' "$(cat "$f")"; echo "gh: $(cat "$f")" >&2; exit 1; }   # as gh: the body, then its own line
        case "$4" in */update-branch) move "$n" ;; esac; echo '{"message":"done"}' ;;
      *) echo "stub: not a pinned call: $a" >&2; exit 1 ;; esac ;;
  "pr checks")
    read -r _ _ h b _ < "$D/pr-$3"; f="$D/checks-$h"; [ -f "$f" ] || { echo "no checks reported on the '$b' branch" >&2; exit 1; }
    n=$(cat "$f.n" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$f.n"
    l="$(sed -n "${n}p" "$f")"; [ -n "$l" ] || l="$(tail -n 1 "$f")"
    [ "$l" != FAIL ] || rate checks
    case "$l" in MOVE\ *) p="$3"; set -- $l; read -r s d _ b c < "$D/pr-$p"; echo "$s $d $2 $b $c" > "$D/pr-$p"; printf 'c1\t2026-01-01T00:00:01Z\tpending\n'; exit 8 ;; esac
    # each word a check: `<bucket>` (its own name), or `<name>@<second>=<bucket>` (`@-` not started yet)
    i=0; for k in $l; do i=$((i + 1))
      case "$k" in *@*=*) nm="${k%%@*}"; s="${k#*@}"; s="${s%%=*}"; bk="${k#*=}"
                          [ "$s" = - ] && t="" || t="2026-01-01T00:00:$(printf '%02d' "$s")Z" ;;
                   *) nm="c$i"; t="2026-01-01T00:00:00Z"; bk="$k" ;; esac
      printf '%s\t%s\t%s\n' "$nm" "$t" "$bk"; done; case "$l" in *fail*) exit 1 ;; *pending*) exit 8 ;; esac ;;
  "pr merge") [ -f "$D/merge-$3.fail" ] && { cat "$D/merge-$3.fail" >&2; exit 1; }; echo "merged" ;;
  "pr list")   # --base <branch>: the open PRs based on it (base-<branch>), else the open PRs (prlist)
    b=""; p=""; for x in "$@"; do [ "$p" = --base ] && b="$x"; p="$x"; done
    if [ -n "$b" ]; then [ ! -f "$D/fail-list" ] || rate list; cat "$D/base-$b" 2>/dev/null; else [ ! -f "$D/fail-prlist" ] || rate prlist; cat "$D/prlist" 2>/dev/null; fi ;;
  "run list")
    case " $a " in
      *" --event push "*)
        n=$(cat "$D/push-runs.n" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$D/push-runs.n"; l=900=completed/success
        [ ! -f "$D/push-runs" ] || { l="$(sed -n "${n}p" "$D/push-runs")"; [ -n "$l" ] || l="$(tail -n 1 "$D/push-runs")"; }
        [ "$l" = none ] && exit 0
        words "$l" "$4" ;;
      *) case "$3" in --commit) if [ -f "$D/runs-poll-$4" ]; then n=$(cat "$D/checks-$4.n" 2>/dev/null || echo 1); l="$(sed -n "${n}p" "$D/runs-poll-$4")"
           [ -n "$l" ] || l="$(tail -n 1 "$D/runs-poll-$4")"; words "$l" "$4"; else cat "$D/runs-commit-$4" 2>/dev/null; fi ;; --branch) cat "$D/runs-branch-$4" 2>/dev/null ;; esac ;;
    esac ;;
  "run view") cat "$D/jobs-$3" 2>/dev/null ;;
  "run rerun"|"run cancel") ;;
  api\ */actions/workflows/*) [ -f "$D/wf" ] && cat "$D/wf" || { echo 'gh: Not Found (HTTP 404)' >&2; exit 1; } ;;
  api\ */actions/runs/*/jobs*) i="${2#*/actions/runs/}"; i="${i%%/*}"; q=""; p=""; for x in "$@"; do [ "$p" = --jq ] && q="$x"; p="$x"; done
    if [ -f "$D/jobs-api-$i.json" ]; then jq -r "$q" "$D/jobs-api-$i.json"; exit; fi
    [ -f "$D/jobs-api-$i" ] || { echo 'gh: Not Found (HTTP 404)' >&2; exit 1; }; sed "s/^A$(printf '\t')/$(cat "$D/attempt-$i")$(printf '\t')/" "$D/jobs-api-$i" ;;
  api\ */issues/*|api\ */pulls/*/reviews*) k="${2%%\?*}"; i="${k%/*}"; i="${i##*/}"; k="${k##*/}"; q=""; p=""; for x in "$@"; do [ "$p" = --jq ] && q="$x"; p="$x"; done   # the verdict reads (#862)
    case "$a" in "api repos/{owner}/{repo}/issues/$i/comments?per_page=100 --paginate --jq "?*|"api repos/{owner}/{repo}/pulls/$i/reviews?per_page=100 --paginate --jq "?*) ;; *) echo "stub: not a pinned call: $a" >&2; exit 1 ;; esac
    [ ! -f "$D/$k-$i.fail" ] || { cat "$D/$k-$i.fail" >&2; exit 1; }
    if [ -f "$D/$k-$i.json" ]; then jq -r "$q" "$D/$k-$i.json"; elif [ "$k" = comments ]; then read -r _ _ h _ < "$D/pr-$i"; printf '2026-01-01T00:00:00Z\tAPPROVE %s\tOWNER\towner\n' "$h"; fi ;;
  api\ */pulls/*) i="${2##*/}"; f="$D/rest-$i"; [ -f "$f" ] || rate rest
    n=$(cat "$f.n" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$f.n"; l="$(sed -n "${n}p" "$f")"; [ -n "$l" ] || l="$(tail -n 1 "$f")"
    t=""; p=""; for x in "$@"; do [ "$p" = --template ] && t="$x"; p="$x"; done; IFS='|' read -r s m h g d <<< "$l"
    t="$(printf '%s\n' "$t" | sed "s/{{.state}}/$s/g; s/{{.merged}}/$m/g; s/{{.head.sha}}/$h/g; s/{{.mergeable_state}}/$g/g; s/{{.draft}}/${d:-false}/g")"
    case "$t" in ''|*'{{'*) echo "stub: the REST read of a PR takes --template with the plain fields only: $a" >&2; exit 1 ;; esac; printf '%s\n' "$t" ;;
  api\ *)
    p="${2##*/compare/}"; x="${p%%...*}"; y="${p#*...}"
    case "$a" in *behind_by*) cat "$D/behind-$x-$y" 2>/dev/null || cat "$D/behind-$y" 2>/dev/null || echo 0 ;; *) cat "$D/cmp-$x-$y" 2>/dev/null ;; esac ;;
esac
exit 0
EOF
# a stub `claude` (#493): `agents --json --all` prints $STUB_D/agents (none: an empty list), or fails when $STUB_D/agents-fail exists
cat > "$tmp/bin/claude" <<'EOF'
#!/usr/bin/env bash
[ "$1" = rm ] && { echo "rm $2" >> "$STUB_D/claude-rm"; [ ! -f "$STUB_D/rm-fail" ]; exit; }   # #521: rm logged, failing with $STUB_D/rm-fail
[ "$1" = agents ] || exit 1
[ -f "$STUB_D/agents-fail" ] && { echo "claude: listing failed" >&2; exit 1; }
cat "$STUB_D/agents" 2>/dev/null || echo '[]'
EOF
chmod +x "$tmp/bin/gh" "$tmp/bin/claude"
export PATH="$tmp/bin:$PATH"

mq() { bash "$core/scripts/merge-queue.sh" "$@"; }

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL [$name] $*"; printf '%s\n' "$out" | sed 's/^/    | /'; }
# fresh <name>: a new state folder; run <args>: merge-queue's output and exit code
fresh() { name="$1"; export STUB_D="$tmp/s$((pass + fail))-$RANDOM"; mkdir -p "$STUB_D"; : > "$STUB_D/log"; }
run() { out="$(mq "$@" 2>&1)"; rc=$?; out="$(printf '%s\n' "$out" | tr -d '\r')"; }
has() { printf '%s\n' "$out" | grep -qF -- "$1" && ok || bad "expected the line: $1"; }
hasnt() { printf '%s\n' "$out" | grep -qF -- "$1" && bad "unexpected: $1" || ok; }
called() { grep -qF -- "$1" "$STUB_D/log" && ok || { bad "gh not called with: $1"; sed 's/^/    log: /' "$STUB_D/log"; }; }
notcalled() { grep -qF -- "$1" "$STUB_D/log" && { bad "gh called with: $1"; sed 's/^/    log: /' "$STUB_D/log"; } || ok; }
code() { [ "$rc" = "$1" ] && ok || bad "expected exit $1, got $rc"; }
pr() { echo "OPEN false $2 $3 main" > "$STUB_D/pr-$1"; }
count() { [ "$(printf '%s\n' "$out" | grep -c -- "$2")" = "$1" ] && ok || bad "expected $1 line(s) matching: $2"; }
H11=a111111111111111111111111111111111111111 H13=c131313131313131313131313131313131313131 N13=d131313131313131313131313131313131313131
# the cases below run from a repository's root whose origin has their open PRs' branches (#387); 1-a is off it: a merged PR's branch is gone
git init -q --bare "$tmp/r.git"; git init -q -b main "$tmp/r"; cd "$tmp/r" || exit 1; git -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
for b in 11-fix 13-x 14-y 15-z 16-a 17-b 18-c 2-b 3-c 4-d 426-1-x 466-feat 621-feat ARXVR-12-feat hotfix-x reception-flow; do git branch "$b"; done; git remote add origin "$tmp/r.git"; git push -q origin --all 2>/dev/null; git -C "$tmp/r.git" symbolic-ref HEAD refs/heads/main

fresh "up to date, green: merged; an open PR changing the same file is AFFECTED"
pr 11 $H11 11-fix; printf 'src/x.ts\ndocs/LOG.md\n' > "$STUB_D/files-11"; echo "pass skipping" > "$STUB_D/checks-$H11"
printf '11\tMERGEABLE\tCLEAN\t11-fix\tsrc/x.ts\n12\tMERGEABLE\tBEHIND\t12-feat\tsrc/x.ts\tdocs/LOG.md\n19\tMERGEABLE\tBEHIND\t19-other\tsrc/q.ts\n' > "$STUB_D/prlist"
run land 11 --poll 0
code 0; has "MERGED #11: a111111"; has "AFFECTED #12: 12-feat - merge main now: src/x.ts, docs/LOG.md"; hasnt "AFFECTED #19"
# the event table's merge row, printed line by line so its duties have a trigger (#242, #466)
has "AFTER MERGE #11: cleanup-worker --worktree .claude/worktrees/11-fix --task 11 --runs coordinator/RUNS.tsv (CORE §8)"; hasnt "the event table (CORE §4) -"
has "merge-queue: 1 merged"; called "pr merge 11 --squash --match-head-commit $H11"; notcalled "--delete-branch"
called "api -X DELETE repos/"; called "/git/refs/heads/11-fix"; has "deleted the remote branch 11-fix"

fresh "after a merge: the AFTER MERGE lines in order, filled in, the issue from the branch or <n>; printed only"
H77=7777777777777777777777777777777777777777 H78=7878787878787878787878787878787878787878
pr 77 $H77 466-feat; pr 78 $H78 hotfix-x; echo src/x.ts > "$STUB_D/files-77"; echo src/y.ts > "$STUB_D/files-78"; echo pass > "$STUB_D/checks-$H77"; echo pass > "$STUB_D/checks-$H78"
printf '79\tMERGEABLE\tBEHIND\t79-other\tsrc/x.ts\n' > "$STUB_D/prlist"
amw=--worktree amt='--task 466 --pr-json - --append'
am77="AFTER MERGE #77: cleanup-worker $amw .claude/worktrees/466-feat --task 466 --runs coordinator/RUNS.tsv (CORE §8)
AFTER MERGE #77: the run rows of task 466 (branch 466-feat), then runs check, and the journal line (CORE §7)
AFTER MERGE #77: close issue #466 and move it on the board, by the project's words (PROJECT.md) where it has none
AFTER MERGE #77: the task row, from the product repository: gh pr view 77 --json statusCheckRollup,mergedAt,createdAt | run-stats coordinator/RUNS.tsv $amt
AFTER MERGE #77: tell each AFFECTED PR's session to merge main (CORE §4a)
AFTER MERGE #77: did a rule or number in the project's own files move? did a core rule or check fail us, the verifier's core_findings too (CORE §10)? an escape (CORE §12)?
AFTER MERGE #77: the project's own after-merge duties (PROJECT.md)"
am78="$(printf '%s\n' "$am77" | sed 's/#77/#78/; s/ --task 466 --runs [^ ]* (CORE/ (CORE/; s/pr view 77/pr view 78/; s/466-feat/hotfix-x/g; s/466/<n>/g')"
run land 77 78 --poll 0; code 0
got="$(printf '%s\n' "$out" | sed -n '/^MERGED #77:/,/^MERGED #78:/p' | grep -E '^(AFFECTED|AFTER MERGE)')"
[ "$got" = "AFFECTED #79: 79-other - merge main now: src/x.ts
$am77" ] && ok || bad "after MERGED #77 expected AFFECTED #79 as today, then exactly:
$am77"
got="$(printf '%s\n' "$out" | sed -n '/^MERGED #78:/,$p' | grep '^AFTER MERGE')"
[ "$got" = "$am78" ] && ok || bad "after MERGED #78 (no number in its branch) expected exactly:
$am78"
fresh "after a merge: the task's other finished sessions of this project are named with their rm (#493)"
qroot="$(pwd -W 2>/dev/null || pwd -P)"   # the folder as the listing gives it (Windows: C:/...)
pr 77 $H77 466-feat; echo src/x.ts > "$STUB_D/files-77"; echo pass > "$STUB_D/checks-$H77"
sess() { printf '  {\n    "id": "%s",\n    "sessionId": "5e550000-0000-4000-8000-0000000000%s",\n    "name": "%s",\n    "state": "%s"%s\n  }' "$1" "${1#a}" "$2" "$3" "${4:+,
    \"cwd\": \"$4\"}"; }
{ echo '['; sess a1 "#466 tester: x" done "$qroot/.claude/worktrees/466-feat"; echo ,; sess a2 "#466.1 worker: y" stopped "$qroot"; echo ,
  sess a3 "#466 worker: still going" working "$qroot"; echo ,; sess a4 "#4660 another task" done "$qroot"; echo ,
  sess a5 "#466 other folder" done "$qroot-other"; echo ,; sess a6 "#466 no folder" done; echo ,; sess a7 "#466 fix round" failed "$qroot"; echo ,
  sess a8 "#466 windows form" done "${qroot//\//\\\\}"; echo; echo ']'; } > "$STUB_D/agents"   # a8: the folder as a real Windows listing writes it, doubled backslashes (dropping the normalising leaves it out)
run land 77 --poll 0; code 0; has "MERGED #77:"
got="$(printf '%s\n' "$out" | grep 'other finished sessions')"
[ "$got" = "AFTER MERGE #77: other finished sessions of task 466 are still listed; claude rm only after the run rows above: claude rm a1 (#466 tester: x); claude rm a2 (#466.1 worker: y); claude rm a7 (#466 fix round); claude rm a8 (#466 windows form)" ] && ok || bad "expected exactly the sessions a1, a2, a7, a8 in one line, got: $got"
got="$(printf '%s\n' "$out" | grep -E '^AFTER MERGE #77: (the run rows|other finished)' | sed -E 's/^AFTER MERGE #77: ([a-z]+ [a-z]+).*/\1/')"
[ "$got" = "$(printf 'the run\nother finished')" ] && ok || bad "the sessions line must print below the run rows line, got: $got"
hasnt "claude rm a3"; hasnt "claude rm a4"; hasnt "claude rm a5"; hasnt "claude rm a6"; has "AFTER MERGE #77: cleanup-worker"
fresh "after a merge: a failing listing or no matching session: no line, the merge stands (#493)"
pr 77 $H77 466-feat; echo src/x.ts > "$STUB_D/files-77"; echo pass > "$STUB_D/checks-$H77"; touch "$STUB_D/agents-fail"
run land 77 --poll 0; code 0; has "MERGED #77:"; hasnt "other finished sessions"; has "AFTER MERGE #77: the project's own after-merge duties"
rm "$STUB_D/agents-fail"; sess a9 "#999 another task" done "$qroot" > "$STUB_D/agents.one"; { echo '['; cat "$STUB_D/agents.one"; echo ']'; } > "$STUB_D/agents"
pr 77 $H77 466-feat; run land 77 --poll 0; code 0; has "MERGED #77:"; hasnt "other finished sessions"
# no duty is run: every call of the stub is one the queue makes today, none to an issue, a board or a tracker
x="$(grep -vE '^(pr (view|checks|merge|list) |api -X DELETE repos/[^ ]*/git/refs/heads/|api repos/[^ ]*/(compare/|issues/[0-9]*/comments.per_page=100 --paginate |pulls/[0-9]*/reviews.per_page=100 --paginate )|run list )' "$STUB_D/log")"; [ -z "$x" ] && ok || bad "gh called beyond today's: $x"
fresh "after a merge (#521): the task's finished sessions found by the worktree their kept brief names, any id; those with a run row removed, the rest named"
export CLAUDE_CONFIG_DIR="$tmp/cfg"; kb="$tmp/cfg/coordinator/briefs"; mkdir -p "$kb" "$tmp/cfg/projects/q" coordinator; H82=8282828282828282828282828282828282828282 H83=8383838383838383838383838383838383838383
printf 'date\ttask\trole\tkind\tmodel\teffort\testimate\ttokens\tcost\tresult\tstart\twall\tactive\twait\testimate_time\n' > coordinator/RUNS.tsv
s5() { local s="5e550000-0000-4000-8000-0000000000${1#a}" t="2026-11-0${1#b}T10:00:00Z"; sess "$1" "$2" "$3" "$4"; printf '{"sessionId":"%s","type":"assistant","message":{"id":"m%s","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}},"timestamp":"%s"}\n' "$s" "$1" "$t" > "$tmp/cfg/projects/q/$s.jsonl"
  echo "FIRST ACTION, before anything else: use the EnterWorktree tool with path = $qroot/.claude/worktrees/$5. Work only inside it." > "$kb/$s.md"; [ -z "${6:-}" ] || printf '2026-11-05\tx\tworker\tordinary\topus\tmedium\t1\t1\t0.1\tdone\t%s\t1\t1\t\t-\n' "$t" >> coordinator/RUNS.tsv; }
{ echo '['; s5 b1 "#ARXVR-12 worker: a" done "$qroot" ARXVR-12-feat row; echo ,; s5 b2 "#12 tester: b" stopped "$qroot" ARXVR-12-feat; echo ,; s5 b3 "#RECEPTION-FLOW worker: c" done "$qroot" reception-flow row; echo ,
  s5 b4 "#ARXVR-12 worker: d" done "$qroot-other" ARXVR-12-feat row; echo ,; s5 b5 "#ARXVR-12 worker: e" working "$qroot" ARXVR-12-feat row; echo ,; s5 b6 "#ARXVR-12 worker: f" done "$qroot" ARXVR-12-other row; echo; echo ']'; } > "$STUB_D/agents"
pr 82 $H82 ARXVR-12-feat; pr 83 $H83 reception-flow; echo src/x.ts > "$STUB_D/files-82"; echo src/y.ts > "$STUB_D/files-83"; echo pass > "$STUB_D/checks-$H82"; echo pass > "$STUB_D/checks-$H83"
run land 82 83 --poll 0; code 0; has "AFTER MERGE #82: removed the finished sessions of this task whose run rows are written: b1 (#ARXVR-12 worker: a)"
has "AFTER MERGE #82: other finished sessions of task ARXVR-12 are still listed; claude rm only after the run rows above: claude rm b2 (#12 tester: b)"
has "AFTER MERGE #83: removed the finished sessions of this task whose run rows are written: b3 (#RECEPTION-FLOW worker: c)"; has "AFTER MERGE #82: the run rows of task ARXVR-12 (branch ARXVR-12-feat), then runs check"
for x in b4 b5 b6; do hasnt "$x ("; done; [ "$(grep -c '^rm ' "$STUB_D/claude-rm" 2>/dev/null)" = 2 ] && grep -qx 'rm b1' "$STUB_D/claude-rm" && grep -qx 'rm b3' "$STUB_D/claude-rm" && ok || bad "claude rm: $(tr '\n' ';' < "$STUB_D/claude-rm" 2>/dev/null), want b1 and b3"
touch "$STUB_D/rm-fail"; { echo '['; sess b1 "#ARXVR-12 worker: a" done "$qroot"; echo; echo ']'; } > "$STUB_D/agents"
pr 82 $H82 ARXVR-12-feat; run land 82 --poll 0; code 0; has "other finished sessions of task ARXVR-12 are still listed; claude rm only after the run rows above: claude rm b1 (#ARXVR-12 worker: a)"
rm "$STUB_D/rm-fail" "$STUB_D/claude-rm"; head -n 1 coordinator/RUNS.tsv > "$tmp/q525.tsv"; L5="$tmp/q525.tsv"   # #525: --runs names the log; #527: a backslash folder, the drive letter in another case
qb="$(printf '%s' "$qroot" | tr '/' '\\' | sed 's/\\/\\\\/g' | awk '{ c = substr($0, 1, 1); if (substr($0, 2, 1) == ":") c = (c == toupper(c)) ? tolower(c) : toupper(c); print c substr($0, 2) }')"
{ echo '['; s5 b7 "#ARXVR-12 worker: g" done "$qroot" ARXVR-12-feat; echo ,; s5 b8 "#ARXVR-12 worker: h" done "$qb" ARXVR-12-feat; echo ,; s5 b9 "#ARXVR-12 worker: i" done "$qb" ARXVR-12-feat row; echo; echo ']'; } > "$STUB_D/agents"
for b in 7 8; do printf '2026-11-05\tx\tworker\tordinary\topus\tmedium\t1\t1\t0.1\tdone\t2026-11-0%sT10:00:00Z\t1\t1\t\t-\n' "$b" >> "$L5"; done
pr 82 $H82 ARXVR-12-feat; run land 82 --poll 0 --runs "$L5"; code 0; has "AFTER MERGE #82: removed the finished sessions of this task whose run rows are written: b7 (#ARXVR-12 worker: g); b8 (#ARXVR-12 worker: h)"
has "claude rm only after the run rows above: claude rm b9 (#ARXVR-12 worker: i)"; has "/q525.tsv "; has "ARXVR-12-feat --task ARXVR-12 --runs $L5 (CORE §8)"; [ "$(tr '\n' ' ' < "$STUB_D/claude-rm")" = "rm b7 rm b8 " ] && ok || bad "claude rm: $(tr '\n' ';' < "$STUB_D/claude-rm"), want b7 and b8"
# #629: a lead's sub-task session, its kept brief naming the worktree <n>.<k>-..., is found by the parent id (rt, and tid when they differ); other tasks' never
s629() { local s="5e550000-0000-4000-8000-0000000000$1" t; t="2026-11-$([ "${1%?}" = d ] && echo 1 || echo 2)${1#?}T10:00:00Z"; sess "$1" "#OTHER sub: $1" done "$qroot"
  printf '{"sessionId":"%s","type":"assistant","message":{"id":"m%s","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}},"timestamp":"%s"}\n' "$s" "$1" "$t" > "$tmp/cfg/projects/q/$s.jsonl"
  echo "FIRST ACTION, before anything else: use the EnterWorktree tool with path = $qroot/.claude/worktrees/$2. Work only inside it." > "$kb/$s.md"; [ -z "${3:-}" ] || printf '2026-11-05\tx\tworker\tordinary\topus\tmedium\t1\t1\t0.1\tdone\t%s\t1\t1\t\t-\n' "$t" >> coordinator/RUNS.tsv; }
H84=8484848484848484848484848484848484848484 H85=8585858585858585858585858585858585858585; rm -f "$STUB_D/claude-rm"
{ echo '['; s629 d1 621.2-x row; echo ,; s629 d2 621.2-y; echo ,; s629 d3 6210-x row; echo ,; s629 d4 62-x row; echo ,; s629 d5 622.1-x row; echo ,; s629 d6 1621.2-x row; echo; echo ']'; } > "$STUB_D/agents"
pr 84 $H84 621-feat; echo src/x.ts > "$STUB_D/files-84"; echo pass > "$STUB_D/checks-$H84"; run land 84 --poll 0; code 0
has "AFTER MERGE #84: removed the finished sessions of this task whose run rows are written: d1 (#OTHER sub: d1)"; has "claude rm only after the run rows above: claude rm d2 (#OTHER sub: d2)"
for x in d3 d4 d5 d6; do hasnt "$x ("; done; [ "$(tr "\n" " " 2>/dev/null < "$STUB_D/claude-rm")" = "rm d1 " ] && ok || bad "claude rm: $(tr '\n' ';' 2>/dev/null < "$STUB_D/claude-rm"), want d1 only"
mkdir -p coordinator/briefs; printf -- '---\nid: 426-1\ntitle: t\nwall: w\n---\n' > coordinator/briefs/426-1-x-contract.md; rm -f "$STUB_D/claude-rm"
{ echo '['; s629 e1 426-1.2-x row; echo ,; s629 e2 426-2.1-x row; echo; echo ']'; } > "$STUB_D/agents"
pr 85 $H85 426-1-x; echo src/x.ts > "$STUB_D/files-85"; echo pass > "$STUB_D/checks-$H85"; run land 85 --poll 0; code 0; has "AFTER MERGE #85: the run rows of task 426-1 (branch 426-1-x)"
has "AFTER MERGE #85: removed the finished sessions of this task whose run rows are written: e1 (#OTHER sub: e1)"; hasnt "e2 ("; [ "$(tr "\n" " " 2>/dev/null < "$STUB_D/claude-rm")" = "rm e1 " ] && ok || bad "claude rm: $(tr '\n' ';' 2>/dev/null < "$STUB_D/claude-rm"), want e1 only"
rm -f coordinator/briefs/426-1-x-contract.md "$STUB_D/claude-rm"; rmdir coordinator/briefs
rm -f coordinator/RUNS.tsv; rmdir coordinator; unset CLAUDE_CONFIG_DIR

fresh "a PR from this repository (isCrossRepository false): deletes, no fork line"; echo "OPEN false $H11 11-fix main false" > "$STUB_D/pr-11"; echo pass > "$STUB_D/checks-$H11"
run land 11 --poll 0; code 0; called "api -X DELETE repos/"; called "/git/refs/heads/11-fix"; has "deleted the remote branch 11-fix"; hasnt "left the fork's branch"; own="$out"
fresh "a fork's PR, a branch of that name on origin: no DELETE, its one line, every other line as for a PR from this repository"; echo "OPEN false $H11 11-fix main true" > "$STUB_D/pr-11"; echo pass > "$STUB_D/checks-$H11"
run land 11 --poll 0; code 0; notcalled "api -X DELETE"; hasnt "deleted the remote branch"; FORKL="left the fork's branch 11-fix: #11 is a fork's PR, nothing deleted on origin"
[ "$(printf '%s\n' "$out" | grep -cxF -- "$FORKL")" = 1 ] && ok || bad "expected exactly one line: $FORKL"
[ "$(printf '%s\n' "$out" | grep -vxF -- "$FORKL")" = "$(printf '%s\n' "$own" | grep -vxF "deleted the remote branch 11-fix")" ] && ok || bad "other lines differ from the same-repository run"
fresh "a fork's PR with an open PR based on a same-named branch: the fork's line, not the kept one"; echo "OPEN false $H11 11-fix main true" > "$STUB_D/pr-11"; echo pass > "$STUB_D/checks-$H11"; echo "#40 " > "$STUB_D/base-11-fix"
run land 11 --poll 0; code 0; notcalled "api -X DELETE"; has "$FORKL"; hasnt "kept the remote branch"
fresh "a fork's PR, then a PR from this repository, in one land: each by its own field"; echo "OPEN false $H11 11-fix main true" > "$STUB_D/pr-11"; echo "OPEN false $H13 13-x main false" > "$STUB_D/pr-13"; echo pass > "$STUB_D/checks-$H11"; echo pass > "$STUB_D/checks-$H13"
run land 11 13 --poll 0; code 0; notcalled "/git/refs/heads/11-fix"; called "/git/refs/heads/13-x"; has "$FORKL"; has "deleted the remote branch 13-x"

fresh "the method is passed on"
pr 11 $H11 11-fix; echo pass > "$STUB_D/checks-$H11"
run land 11 --poll 0 --method merge
code 0; called "pr merge 11 --merge --match-head-commit $H11"

fresh "behind: updated (the base touched none of its files), then green: merged on the new head"
pr 13 $H13 13-x; echo 2 > "$STUB_D/behind-$H13"; echo "OPEN false $N13 13-x main" > "$STUB_D/update-13"
echo src/y.ts > "$STUB_D/files-13"; echo docs/other.md > "$STUB_D/cmp-$H13-$N13"; printf 'pending\npass\n' > "$STUB_D/checks-$N13"
run land 13 --poll 0
code 0; has "updated #13: c131313 -> d131313, main merged in without touching the PR's files"; has "MERGED #13: d131313"
called "pr update-branch 13"; called "pr merge 13 --squash --match-head-commit $N13"

fresh "behind and the update refused: CONFLICT with gh's words, the next PR still merges, exit 3"
pr 14 e141414 14-y; echo 1 > "$STUB_D/behind-e141414"; pr 11 $H11 11-fix; echo pass > "$STUB_D/checks-$H11"
echo "merge conflict between base and head" > "$STUB_D/update-14.fail"
run land 14 11 --poll 0
code 3; has "CONFLICT #14: 14-y - main did not merge in (merge conflict between base and head)"; has "MERGED #11"
has "merge-queue: 1 merged, left: #14 (CONFLICT)"; notcalled "pr merge 14"; notcalled "api -X PUT"

fresh "the update landed but GitHub shows the new head only a few reads later: waited for, then merged"
pr 13 $H13 13-x; echo 2 > "$STUB_D/behind-$H13"; echo "OPEN false $N13 13-x main" > "$STUB_D/update-13"; echo 3 > "$STUB_D/update-13.lag"
echo src/y.ts > "$STUB_D/files-13"; echo docs/other.md > "$STUB_D/cmp-$H13-$N13"; echo pass > "$STUB_D/checks-$N13"
run land 13 --poll 0
code 0; has "updated #13: c131313 -> d131313"; has "MERGED #13: d131313"; hasnt "CONFLICT"

fresh "the update answered but the head never moved: TIMEOUT, no merge"
pr 14 e141414 14-y; echo 1 > "$STUB_D/behind-e141414"
run land 14 --poll 0
code 3; has "TIMEOUT #14: its branch was updated, but its head did not move within 90 s - queue it again"; notcalled "pr merge"

fresh "a branch other open PRs are based on is kept: GitHub would close them (#229)"
pr 11 $H11 11-fix; echo pass > "$STUB_D/checks-$H11"; printf '#40 #41 ' > "$STUB_D/base-11-fix"
run land 11 --poll 0
code 0; has "MERGED #11"; has "kept the remote branch 11-fix: #40 #41 use it as their base"; notcalled "api -X DELETE"

fresh "the remote branch already gone (the repository deletes it on merge): still merged, exit 0"
pr 11 $H11 11-fix; echo pass > "$STUB_D/checks-$H11"; touch "$STUB_D/delete-fail"
run land 11 --poll 0
code 0; has "MERGED #11"; hasnt "deleted the remote branch"

fresh "the base changed a file the PR changes: REVIEW, no merge"
pr 15 f151515 15-z; echo 1 > "$STUB_D/behind-f151515"; echo "OPEN false 9151515 15-z main" > "$STUB_D/update-15"
printf 'src/z.ts\nmessages/en.json\n' > "$STUB_D/files-15"; printf 'messages/en.json\nsrc/z.ts\n' > "$STUB_D/cmp-f151515-9151515"; echo pass > "$STUB_D/checks-9151515"
run land 15 --poll 0
code 3; has "REVIEW #15: main changed files this PR changes too: src/z.ts, messages/en.json - re-review the merge (git diff f151515 9151515), then queue 15@9151515"
notcalled "pr merge 15"

fresh "the same with the shared files given: only the others count"
pr 15 f151515 15-z; echo 1 > "$STUB_D/behind-f151515"; echo "OPEN false 9151515 15-z main" > "$STUB_D/update-15"
printf 'src/z.ts\nmessages/en.json\n' > "$STUB_D/files-15"; echo messages/en.json > "$STUB_D/cmp-f151515-9151515"; echo pass > "$STUB_D/checks-9151515"
run land 15 --poll 0 --shared 'messages/*' --shared 'docs/*.md'
code 0; has "MERGED #15: 9151515"

fresh "a failed check re-runs once; green then: merged"
pr 16 b161616 16-a; printf 'fail pass\npending\npass\n' > "$STUB_D/checks-b161616"
printf 'https://github.com/o/r/actions/runs/901 b161616 completed failure\nhttps://github.com/o/r/actions/runs/902 b161616 completed success\n' > "$STUB_D/runs-commit-b161616"
run land 16 --poll 0
code 0; has "re-ran #16's failed runs once: 901"; has "MERGED #16"; called "run rerun 901 --failed"; notcalled "run rerun 902"

fresh "failed twice: FAILED, no merge"
pr 16 b161616 16-a; printf 'fail\npending\nfail\n' > "$STUB_D/checks-b161616"; echo '901 b161616 completed failure' > "$STUB_D/runs-commit-b161616"
run land 16 --poll 0
code 3; has "FAILED #16: its checks failed twice on b161616"; notcalled "pr merge 16"
has "the queue re-ran them once, so a flake is a flake bug; classify it (CORE §4 step 4), never merge over it"; hasnt "AFTER MERGE #16"

fresh "a failure right after the re-run (no pending seen yet) is the old result: waited for"
pr 16 b161616 16-a; printf 'fail\nfail\npending\npass\n' > "$STUB_D/checks-b161616"; echo '901 b161616 completed failure' > "$STUB_D/runs-commit-b161616"
run land 16 --poll 0
code 0; has "MERGED #16"

fresh "the same check name twice on the head: the newest run counts, an older failure is no failure (#234)"
pr 16 b161616 16-a; echo 'ci@1=fail ci@5=pass other=pass' > "$STUB_D/checks-b161616"
echo 'https://github.com/o/r/actions/runs/901 b161616 completed failure' > "$STUB_D/runs-commit-b161616"
run land 16 --poll 0
code 0; has "MERGED #16"; hasnt "re-ran"; notcalled "run rerun"

fresh "a newer run of the same name not started yet is pending, not the old pass"
pr 16 b161616 16-a; printf 'ci@3=pass ci@-=pending\nci@3=pass ci@4=pass\n' > "$STUB_D/checks-b161616"
run land 16 --poll 0
code 0; has "MERGED #16"; called "pr checks 16"

fresh "a failed check with no run to re-run: FAILED"
pr 16 b161616 16-a; echo fail > "$STUB_D/checks-b161616"
run land 16 --poll 0
code 3; has "FAILED #16: a check failed on b161616 and no run of it can be re-run - classify it from its log (CORE §4 step 4), never merge over it"

fresh "the approved commit: another head is NOT APPROVED, the approved one (upper case, short) merges"
pr 17 a171717aaaa 17-b; echo pass > "$STUB_D/checks-a171717aaaa"
run land 17@deadbee --poll 0
code 3; has "NOT APPROVED #17: its head a171717 is not the approved deadbee - verify the new commit, then queue 17@a171717"; notcalled "pr merge"
run land 17@A171717 --poll 0
code 0; has "MERGED #17"

fresh "a push while it waits: HEAD MOVED, no merge"
pr 18 c181818 18-c; printf 'pending\nMOVE e181818\n' > "$STUB_D/checks-c181818"
run land 18 --poll 0
code 3; has "HEAD MOVED #18: c181818 -> e181818 while it waited"; notcalled "pr merge"

fresh "runs of the branch on an older head are cancelled, the current head's are not"
pr 11 $H11 11-fix; echo pass > "$STUB_D/checks-$H11"
printf 'https://github.com/o/r/actions/runs/777 0ld0ld0 in_progress \nhttps://github.com/o/r/actions/runs/778 %s in_progress \n779 0ld0ld1 completed success\n' $H11 > "$STUB_D/runs-branch-11-fix"
run land 11 --poll 0
code 0; has "cancelled run 777 (0ld0ld0, superseded)"; called "run cancel 777"; notcalled "run cancel 778"; notcalled "run cancel 779"

fresh "closed, draft, no checks, a refused merge: each left, the queue goes on"
echo "MERGED false a1 1-a main" > "$STUB_D/pr-21"; echo "OPEN true a2 2-b main" > "$STUB_D/pr-22"; pr 23 a3 3-c; pr 24 a4 4-d
echo pass > "$STUB_D/checks-a4"; echo "Pull request is not mergeable: required review missing" > "$STUB_D/merge-24.fail"
run land 21 22 23 24 --poll 0
code 3; has "SKIP #21: MERGED, not open"; has "SKIP #22: a draft"; has "NO CHECKS #23: no check ran on a3"
has "MERGE FAILED #24: Pull request is not mergeable: required review missing"; count 1 '^MERGE FAILED #24: Pull request is not mergeable: required review missing$'; notcalled "/pulls/24 "; notcalled "api -X PUT"   # not the API limit: no REST call (#860); its reviews are read (#862)
has "merge-queue: 0 merged, left: #21 (SKIP), #22 (SKIP), #23 (NO CHECKS), #24 (MERGE FAILED)"

fresh "dry run: nothing is changed"
pr 13 $H13 13-x; echo 2 > "$STUB_D/behind-$H13"; pr 11 $H11 11-fix; echo pass > "$STUB_D/checks-$H11"
printf '777 0ld0ld0 in_progress \n' > "$STUB_D/runs-branch-11-fix"
run land 13 11 --poll 0 --dry-run
code 3; has "[dry-run] gh pr update-branch 13"; has "[dry-run] gh run cancel 777"
has "[dry-run] gh pr merge 11 --squash --match-head-commit $H11"
notcalled "pr update-branch"; notcalled "pr merge"; notcalled "run cancel"; notcalled "api -X"

fresh "status: merge states, the conflicting PRs and the pairs changing the same files"
printf '31\tMERGEABLE\tCLEAN\t31-a\tsrc/a.ts\tmessages/en.json\n32\tCONFLICTING\tDIRTY\t32-b\tsrc/a.ts\tsrc/b.ts\n33\tMERGEABLE\tBEHIND\t33-c\tmessages/en.json\n' > "$STUB_D/prlist"
run status --shared 'messages/*'
code 0; has "#31 CLEAN 31-a"; has "CONFLICTING #32: 32-b - its worker merges main by hand, CI does not run on it"
has "OVERLAP #31 #32: src/a.ts"; hasnt "OVERLAP #31 #33"; has "merge-queue status: 3 open, 1 conflicting, 1 overlapping pairs"
hasnt "TOUCHES"; hasnt "touching the task"
# --touches: the conflict foresight before a task (CORE §4a) - a file, a folder (with or without its
# slash) or a glob; shared files count too, the task may touch them
run status --touches src/b.ts --touches messages/
code 0; has "TOUCHES #31: 31-a - messages/en.json"; has "TOUCHES #32: 32-b - src/b.ts"; has "TOUCHES #33: 33-c - messages/en.json"
hasnt "src/a.ts, messages"; has ", 3 touching the task"
run status --touches 'src/*.ts'
code 0; has "TOUCHES #31: 31-a - src/a.ts"; has "TOUCHES #32: 32-b - src/a.ts, src/b.ts"; hasnt "TOUCHES #33"; has ", 2 touching the task"
run status --touches messages --touches src/c.ts
code 0; has "TOUCHES #31: 31-a - messages/en.json"; hasnt "TOUCHES #32"; has ", 2 touching the task"
run status --touches src/a
code 0; hasnt "TOUCHES"; has ", 0 touching the task"
# `**/` is zero or more folders (#529): a file directly in the folder matches, in --touches and --shared alike
run status --touches 'messages/**/*.json' --touches '**/b.ts'
code 0; has "TOUCHES #31: 31-a - messages/en.json"; has "TOUCHES #32: 32-b - src/b.ts"; has "TOUCHES #33: 33-c - messages/en.json"; has ", 3 touching the task"
run status --shared 'messages/**/*.json'
code 0; has "OVERLAP #31 #32: src/a.ts"; hasnt "OVERLAP #31 #33"

# main's push run on the merged commit (#781, the access points in the header)
M11=ee00011000000000000000000000000000000000 M13=ee00013000000000000000000000000000000000
mp() { pr "$1" "$2" "$3"; echo pass > "$STUB_D/checks-$2"; }
tailis() { [ "$(printf '%s\n' "$out" | tail -n "$1")" = "$2" ] && ok || bad "expected the last $1 lines:
$2"; }
polls() { [ "$(grep -c -- '--event push' "$STUB_D/log")" = "$1" ] && ok || { bad "expected $1 push-run queries"; sed 's/^/    log: /' "$STUB_D/log"; }; }
nextstep() {   # the line right after the MAIN line <$1>: CORE §4's red check - classify first, no self-update, no tag moved
  [ -n "$1" ] && printf '%s\n' "$out" | grep -A1 -xF -- "$1" | sed -n 2p | grep -i classify | grep -i 'self-update' | grep -qi tag && ok ||
    bad "expected the next-step line (classify, self-update, tag) after: ${1:-the MAIN line, not printed}"; }

fresh "main green: one MAIN line after the AFTER MERGE lines, before the summary"
mp 11 $H11 11-fix; run land 11 --poll 0
code 0; polls 1; called "pr view 11 --json mergeCommit"; called "run list --commit $M11 --event push"
tailis 3 "AFTER MERGE #11: the project's own after-merge duties (PROJECT.md)
MAIN #11: ee00011 green (1 runs)
merge-queue: 1 merged"

fresh "main RED: every run waited for, every failed run and its failed jobs named, then the next step, exit 4"
mp 11 $H11 11-fix; printf '920=completed/failure 921=in_progress/ 922=completed/success\n920=completed/failure 921=completed/failure 922=completed/success\n' > "$STUB_D/push-runs"
printf 'success\tbuild\nfailure\ttest (windows-latest)\nfailure\tcheck docs\n' > "$STUB_D/jobs-920"; printf 'failure\te2e\n' > "$STUB_D/jobs-921"
run land 11 --poll 0; red="MAIN #11: ee00011 RED (run 920: test (windows-latest), check docs; run 921: e2e)"
code 4; has "$red"; nextstep "$red"; tailis 1 "merge-queue: 1 merged"

fresh "a cancelled run on main is not green: RED, exit 4"
mp 11 $H11 11-fix; echo '940=completed/cancelled' > "$STUB_D/push-runs"
run land 11 --poll 0; code 4; has "MAIN #11: ee00011 RED (run 940"; hasnt "ee00011 green"

fresh "no push run within 5 empty polls: one line, exit 0, --timeout not counted against it"
mp 11 $H11 11-fix; echo none > "$STUB_D/push-runs"
run land 11 --poll 0 --timeout 0; code 0; polls 5
tailis 2 "MAIN #11: ee00011 no push run
merge-queue: 1 merged"

fresh "a run appearing late, then running beside a queued one: waited for, green"
mp 11 $H11 11-fix; printf 'none\nnone\n910=in_progress/\n910=completed/success 911=queued/\n910=completed/success 911=completed/success\n' > "$STUB_D/push-runs"
run land 11 --poll 0; code 0; polls 5; has "MAIN #11: ee00011 green (2 runs)"; hasnt "no push run"

fresh "a push run of another sha is ignored"
mp 11 $H11 11-fix; echo "900=completed/success 930=completed/failure@$N13" > "$STUB_D/push-runs"
run land 11 --poll 0; code 0; has "MAIN #11: ee00011 green (1 runs)"; hasnt "RED"

fresh "a started run not over within --timeout: a TIMEOUT line naming it, the next step, exit 4"
mp 11 $H11 11-fix; echo '950=in_progress/' > "$STUB_D/push-runs"
run land 11 --poll 0 --timeout 0; code 4; nextstep "$(printf '%s\n' "$out" | grep '^MAIN #11: ee00011 TIMEOUT.*950')"

fresh "--no-wait-main: one line saying so, no push run read, exit 0"
mp 11 $H11 11-fix; echo '920=completed/failure' > "$STUB_D/push-runs"
run land 11 --poll 0 --no-wait-main; code 0; has "MERGED #11"; polls 0; count 1 '--no-wait-main'; count 0 '^MAIN #11: ee00011'

fresh "several PRs in one call: one wait, after the last land, for the last merged commit"
mp 11 $H11 11-fix; mp 13 $H13 13-x; run land 11 13 --poll 0
code 0; polls 1; called "run list --commit $M13 --event push"; count 1 '^MAIN '
tailis 2 "MAIN #13: ee00013 green (1 runs)
merge-queue: 2 merged"

fresh "a PR left and a red main: exit 3; the wait is for the last PR merged, not the last listed"
mp 11 $H11 11-fix; echo "OPEN true a2 2-b main" > "$STUB_D/pr-22"; echo '920=completed/failure' > "$STUB_D/push-runs"; printf 'failure\tlint\n' > "$STUB_D/jobs-920"
run land 11 22 --poll 0; code 3; has "MAIN #11: ee00011 RED (run 920: lint)"; has "merge-queue: 1 merged, left: #22 (SKIP)"

fresh "a stacked PR (base not the default branch): skipped with one line; the wait is for the merge into main"
mp 11 $H11 11-fix; echo "OPEN false b161616 16-a 13-x" > "$STUB_D/pr-16"; echo pass > "$STUB_D/checks-b161616"
run land 11 16 --poll 0; code 0; polls 1; has "MAIN #11: ee00011 green (1 runs)"; count 1 '^MAIN #16: .*skipped'

fresh "dry run: the wait printed once, no push run read"
mp 11 $H11 11-fix; mp 13 $H13 13-x; run land 11 13 --poll 0 --dry-run
code 3; polls 0; count 1 '^\[dry-run\] .*--event push'

# the mergeCommit can still be null right after the merge; the real gh then fails on a plain template (the stub's null-merge)
reads() { [ "$(grep -c -- '--json mergeCommit' "$STUB_D/log")" = "$1" ] && ok || { bad "expected $1 mergeCommit reads"; sed 's/^/    log: /' "$STUB_D/log"; }; }

fresh "the merge commit null for two reads: read again, then its run, green"
mp 11 $H11 11-fix; echo 2 > "$STUB_D/null-merge"
run land 11 --poll 0; code 0; has "MAIN #11: ee00011 green (1 runs)"; reads 3; polls 1

fresh "the merge commit null through the 5 empty polls: not read, the next step, exit 4, never no push run"
mp 11 $H11 11-fix; echo 99 > "$STUB_D/null-merge"
run land 11 --poll 0; code 4; reads 5; polls 0; hasnt "no push run"
unread="$(printf '%s\n' "$out" | grep -E '^MAIN #11: .*merge commit (was )?not read')"; [ -n "$unread" ] && ok || bad "expected a MAIN line saying the merge commit was not read"
nextstep "$unread"

# no runner (#815, the .sh's header): a failed check-core run whose latest attempt lost macOS runners only, with the automatic rerun active, is pending below the cap (attempt 8, #907)
NRJ="$(printf 'A\tcompleted\tsuccess\t5\tno\t300\tshard-ubuntu (ubuntu-1)\nA\tcompleted\tcancelled\t0\tyes\t900\tshard-macos (macos-2)\nA\tcompleted\tfailure\t3\tno\t12\tcheck (macos-latest)')"
PIC='fail pass cancel' W1=901=completed/failure:1 W2=901=completed/failure:2 WL='lost macOS runners at attempt' WT='the automatic rerun (rerun-no-runner) takes it'
nrc() { pr 16 b161616 16-a; echo active > "$STUB_D/wf"; printf '%s\n' "${3:-$NRJ}" > "$STUB_D/jobs-api-901"; printf '%s\n' "$1" | tr , '\n' > "$STUB_D/checks-b161616"; printf '%s\n' "$2" | tr , '\n' > "$STUB_D/runs-poll-b161616"; }
hasline() { printf '%s\n' "$out" | grep -qxF -- "$1" && ok || bad "expected exactly the line: $1"; }
before() { [ "$(awk -v m="$1" -v c="$2" 'index($0, m) == 1 { f = 1; exit } index($0, c) == 1 { n++ } END { print (f ? n + 0 : "none") }' "$STUB_D/log")" = "$3" ] && ok || { bad "expected $3 '$2' calls before the first '$1'"; sed 's/^/    log: /' "$STUB_D/log"; }; }
fresh "no runner at attempt 1: waited for five polls, no re-run, no merge while it fails; the next attempt green: merged"
nrc "$PIC,$PIC,$PIC,$PIC,$PIC,pending,pass" "$W1,$W1,$W1,$W1,$W1,901=in_progress/:2,901=completed/success:2"; run land 16 --poll 0
code 0; hasline "waiting #16: run 901 $WL 1 - $WT"; count 1 '^waiting #16'; notcalled "run rerun"; hasnt FAILED; hasnt "re-ran"; has "MERGED #16"; before "pr merge" "pr checks" 7
called "api repos/{owner}/{repo}/actions/workflows/rerun-no-runner.yml --jq .state"; called "api repos/{owner}/{repo}/actions/runs/901/jobs?per_page=100&filter=latest --jq"; [ "$(grep -c 'rerun-no-runner.yml' "$STUB_D/log")" = 1 ] && ok || bad "the workflow read more than once"
nrw() { local w="901=completed/failure:$1"; fresh "no runner at attempt $1: waited for, merged on attempt $(($1 + 1))"; nrc "$PIC,$PIC,$PIC,$PIC,pass" "$w,$w,$w,$w,901=completed/success:$(($1 + 1))"; run land 16 --poll 0
  code 0; hasline "waiting #16: run 901 $WL $1 - $WT"; notcalled "run rerun"; hasnt FAILED; has "MERGED #16"; before "pr merge" "pr checks" 5; }
nrw 2; nrw 3; nrw 7; fresh "no runner at attempt 8: FAILED naming the cap, no re-run, no merge"; nrc "$PIC" "901=completed/failure:8"; echo 2026-01-01T00:00:00Z > "$STUB_D/updated"; run land 16 --poll 0
code 3; hasline "FAILED #16: run 901: no runner at attempt 8, past the automatic rerun's cap - a rerun is a human's choice; classify it from its log (CORE §4 step 4), never merge over it"; notcalled "run rerun"; notcalled "pr merge"; hasnt "waiting #16"
fresh "pending is never green (CORE 1.7): pass + cancel + fail for six polls, then a push - no merge, no re-run"; nrc "$PIC,$PIC,$PIC,$PIC,$PIC,$PIC,MOVE e161616" "$W1"; run land 16 --poll 0
code 3; has "HEAD MOVED #16"; notcalled "pr merge"; notcalled "run rerun"; before "pr merge" "pr checks" none; [ "$(grep -c '^pr checks' "$STUB_D/log")" = 7 ] && ok || bad "expected 7 polls"
# each mark alone, and every other kind of failure: today's behaviour - the one re-run, then merged
nrx() { fresh "$1: as without the workflow - re-run once"; nrc "$PIC,pending,pass" "${3:-$W1},901=in_progress/:2,901=completed/success:2" "$2"; [ -z "${4:-}" ] || eval "$4"; run land 16 --poll 0
  code 0; has "re-ran #16's failed runs once: 901${5:-}"; called "run rerun 901 --failed"; hasnt "waiting #16"; has "MERGED #16"; }
sh1() { printf '%s\n' "$NRJ" | sed "s/	0	yes	900	shard-macos (macos-2)/	$1/"; }
nrx "a shard with steps" "$(sh1 '4	yes	900	shard-macos (macos-2)')"; nrx "a shard with a runner" "$(sh1 '0	no	900	shard-macos (macos-2)')"
nrx "a shard cancelled under 840 s" "$(sh1 '0	yes	839	shard-macos (macos-2)')"; fresh "a shard cancelled at exactly 840 s: no runner, waited for"
nrc "$PIC,$PIC,pass" "$W1,$W1,901=completed/success:2" "$(sh1 '0	yes	840	shard-macos (macos-2)')"; run land 16 --poll 0; code 0; hasline "waiting #16: run 901 $WL 1 - $WT"; notcalled "run rerun"; has "MERGED #16"; nrx "a job named otherwise" "$(sh1 '0	yes	900	shard-mac (macos-2)')"
nrx "a non-macOS job cancelled" "$(printf '%s\nA\tcompleted\tcancelled\t0\tyes\t900\tshard-windows (windows-1)' "$NRJ")"; nrx "another failing job" "$(printf '%s\nA\tcompleted\tfailure\t6\tno\t400\tshard-ubuntu (ubuntu-2)' "$NRJ")"
nrx "a shard failed on a runner" "$(sh1 '0	yes	900	shard-macos (macos-2)' | sed 's/cancelled	0	yes/failure	4	no/')"
nrx "the workflow absent" "$NRJ" "" 'rm "$STUB_D/wf"'; notcalled "/jobs"; nrx "the workflow disabled" "$NRJ" "" 'echo disabled_manually > "$STUB_D/wf"'; notcalled "/jobs"
nrx "the jobs unread (gh fails)" "$NRJ" "" 'rm "$STUB_D/jobs-api-901"'; nrx "a run of another workflow" "$NRJ" "901=completed/failure:1~ci"; notcalled "/jobs"
nrx "a cancelled run" "$NRJ" "901=completed/cancelled:1"; nrx "a fork's PR" "$NRJ" "" 'echo "OPEN false b161616 16-a main true" > "$STUB_D/pr-16"'; notcalled "rerun-no-runner.yml"
nrx "two failed runs, one a real failure" "$NRJ" "$W1 902=completed/failure:1" 'printf "A\tcompleted\tfailure\t6\tno\t400\tlint\n" > "$STUB_D/jobs-api-902"' " 902"
fresh "two failed runs, both no runner: waited for"; nrc "$PIC,$PIC,pass" "$W1 902=completed/failure:1,$W1 902=completed/failure:1,901=completed/success:2 902=completed/success:2"; printf '%s\n' "$NRJ" > "$STUB_D/jobs-api-902"
run land 16 --poll 0; code 0; hasline "waiting #16: run 901, 902 $WL 1 - $WT"; notcalled "run rerun"; has "MERGED #16"
fresh "the grace: no new attempt after 3 polls and 300 s - re-run once; a no-runner picture at attempt 2 then waits again; merged"; nrc "$PIC,$PIC,$PIC,$PIC,pending,$PIC,$PIC,pass" "$W1,$W1,$W1,$W1,901=in_progress/:2,$W2,$W2,901=completed/success:3"
echo 2026-01-01T00:00:00Z > "$STUB_D/updated"; run land 16 --poll 0; code 0; hasline "waiting #16: run 901 $WL 1 - $WT"; has "no automatic rerun #16: run 901 still at attempt 1 after 3 polls"
has "re-ran #16's failed runs once: 901"; before "run rerun" "pr checks" 4; [ "$(grep -c '^run rerun' "$STUB_D/log")" = 1 ] && ok || bad "expected one re-run"; hasline "waiting #16: run 901 $WL 2 - $WT"; has "MERGED #16"
if command -v jq >/dev/null 2>&1; then   # the .sh's own --jq on the jobs API's JSON (run 49912283161's shape); a partial list (total_count): as before
  nj() { printf '{"total_count":%s,"jobs":[{"name":"shard-ubuntu (ubuntu-1)","run_attempt":1,"status":"completed","conclusion":"success","steps":[{"n":1}],"runner_name":"r1","started_at":"2026-12-17T10:00:00Z","completed_at":"2026-12-17T10:05:00Z"},{"name":"shard-macos (macos-2)","run_attempt":1,"status":"completed","conclusion":"cancelled","steps":[],"runner_name":%s,"started_at":"2026-12-17T10:00:00Z","completed_at":"2026-12-17T10:15:01Z"},{"name":"check (macos-latest)","run_attempt":1,"status":"completed","conclusion":"failure","steps":[{"n":1}],"runner_name":"r2","started_at":"2026-12-17T10:15:05Z","completed_at":"2026-12-17T10:15:20Z"}]}\n' "$1" "$2" > "$STUB_D/jobs-api-901.json"; }
  fresh "the jobs JSON through jq: waited for"; nrc "$PIC,$PIC,pass" "$W1,$W1,901=completed/success:2"; nj 3 null; run land 16 --poll 0; code 0; hasline "waiting #16: run 901 $WL 1 - $WT"; notcalled "run rerun"; has "MERGED #16"
  nrx "the jobs JSON through jq, an empty runner_name" "$NRJ" "" 'nj 3 "\"r9\""'; nrx "the jobs JSON through jq, partial" "$NRJ" "" 'nj 4 null'
else echo "merge-queue: no jq - the #815 JSON cases not run"; fi
# main's run (#781) with the automatic rerun: no RED below the cap, waited for under --timeout; at the cap RED with the note; a real failure RED as before
nrm() { fresh "$1"; mp 11 $H11 11-fix; echo active > "$STUB_D/wf"; printf '%s\n' "$NRJ" > "$STUB_D/jobs-api-920"; printf 'cancelled\tshard-macos (macos-2)\nfailure\tcheck (macos-latest)\n' > "$STUB_D/jobs-920"; printf '%s\n' "$2" | tr , '\n' > "$STUB_D/push-runs"; }
M1='920=completed/failure:1 922=completed/success:1' MR='MAIN #11: ee00011 RED (run 920: shard-macos (macos-2), check (macos-latest)'
nrm "main: no runner at attempt 1, no RED, waited for; the next attempt green" "$M1,$M1,$M1,920=in_progress/:2 922=completed/success:1,920=completed/success:2 922=completed/success:1"
run land 11 --poll 0; code 0; has "MAIN #11: ee00011 green (2 runs)"; hasnt RED; hasline "waiting #11: run 920 $WL 1 - $WT"; polls 5; notcalled "run rerun"; notcalled "run view"
nrm "main: no runner at attempt 7, no RED, waited for; attempt 8 green" "920=completed/failure:7,920=completed/failure:7,920=in_progress/:8,920=completed/success:8"; run land 11 --poll 0
code 0; has "MAIN #11: ee00011 green (1 runs)"; hasnt RED; hasline "waiting #11: run 920 $WL 7 - $WT"; polls 4; notcalled "run rerun"; notcalled "run view"
nrm "main: no runner at attempt 8, RED with the cap note, exit 4" "920=completed/failure:8"; echo 2026-01-01T00:00:00Z > "$STUB_D/updated"; run land 11 --poll 0; code 4; hasline "$MR; no runner at attempt 8, past the automatic rerun's cap)"; nextstep "$MR; no runner at attempt 8, past the automatic rerun's cap)"; polls 1
nrm "main: the grace over, RED as without the workflow" "$M1"; echo 2026-01-01T00:00:00Z > "$STUB_D/updated"; run land 11 --poll 0; code 4; hasline "$MR)"; polls 4; has "no automatic rerun #11: run 920 still at attempt 1"
nrm "main: waiting past --timeout: TIMEOUT, exit 4" "$M1"; run land 11 --poll 0 --timeout 0; code 4; nextstep "MAIN #11: ee00011 TIMEOUT - run 920 lost macOS runners, the automatic rerun not over after 0 min"; hasnt RED
nrm "main: a real failure, the workflow present: RED as before" "920=completed/failure:1"; printf 'A\tcompleted\tfailure\t5\tno\t300\tlint\n' > "$STUB_D/jobs-api-920"; printf 'failure\tlint\n' > "$STUB_D/jobs-920"
run land 11 --poll 0; code 4; hasline "MAIN #11: ee00011 RED (run 920: lint)"; hasnt waiting; polls 1
# the cap is one number in the workflow and one in the .sh, the same (#907): exactly one such line in each. A project's copy of the core holds no .github/: not run there.
# The cases at the cap above carry an old `updated`: a cap set higher fails them at once, not after the grace's 300 s
capn() { { tr -d '\r' < "$1" | grep -E "$2" | tr -cd '0-9\n'; } 2>/dev/null; }
capis() { case "$2" in ''|*[!0-9]*) bad "$1: expected exactly one line $3, found: $(printf '%s' "${2:-none}" | tr '\n' ' ')" ;; *) ok ;; esac; }
if [ -d "$core/.github/workflows" ]; then fresh "the rerun cap: one number in rerun-no-runner.yml and in merge-queue.sh, the same"; out=""
  cw="$(capn "$core/.github/workflows/rerun-no-runner.yml" '^      CAP: [0-9]+$')" cs="$(capn "$core/scripts/merge-queue.sh" '^NRCAP=[0-9]+$')"
  capis rerun-no-runner.yml "$cw" "'      CAP: <n>'"; capis merge-queue.sh "$cs" "'NRCAP=<n>'"; case "$cw$cs" in *[!0-9]*) ;; *) [ "$cw" = "$cs" ] && ok || bad "the caps differ: rerun-no-runner.yml ${cw:-none}, merge-queue.sh ${cs:-none}" ;; esac
else echo "merge-queue: no .github/workflows beside scripts/ - the rerun cap's agreement with the workflow not run (#907)"; fi

# a failed read of the checks (#846, the header). rl <name> <the pr checks polls> <the rollup: entries by `,`, fields by `|`, @<s> a startedAt> [<land's arguments>]
rl() { fresh "$1"; pr 16 b161616 16-a; printf '%s\n' "$2" | tr , '\n' > "$STUB_D/checks-b161616"
  [ -z "$3" ] || printf '%s\n' "$3" | tr '|,' '\t\n' | sed 's/@\([0-9]\)/2026-01-01T00:00:0\1Z/' > "$STUB_D/rollup-b161616"; shift 3; run land 16 --poll 0 "$@"; }
RG='ok|@1|COMPLETED|SUCCESS|' RV="pr view 16 --json statusCheckRollup"
rl "pr checks fails, the rollup green (success, skipped, neutral, a status context): merged through the fallback" FAIL "$RG,docs|@1|COMPLETED|SKIPPED|,lint|@1|COMPLETED|NEUTRAL|,ctx||||SUCCESS"
code 0; has "MERGED #16: b161616"; called "$RV"; hasnt "NO CHECKS"; hasnt FAILED
rl "both reads failing five polls: FAILED with the fallback's first stderr line, never NO CHECKS, no merge" FAIL ""
code 3; hasline "FAILED #16: gh could not read its checks (GraphQL: API rate limit already exceeded (rollup)) - read them, never merge over it"; hasnt "NO CHECKS"; notcalled "pr merge"
has "merge-queue: 0 merged, left: #16 (FAILED)"; [ "$(grep -c '^pr checks' "$STUB_D/log")" = 5 ] && ok || bad "expected 5 polls"
rl "a read between failed ones resets their count: four failed, pending, four failed, green - merged" FAIL,FAIL,FAIL,FAIL,pending,FAIL,FAIL,FAIL,FAIL,pass ""
code 0; has "MERGED #16"; hasnt FAILED; hasnt "NO CHECKS"
for x in 'ci|@1|COMPLETED|FAILURE|' 'ci|@1|COMPLETED|TIMED_OUT|' 'ci|@1|COMPLETED|ACTION_REQUIRED|' 'ci|@1|COMPLETED|STARTUP_FAILURE|' 'ci|@1|COMPLETED|CANCELLED|' 'ctx||||FAILURE' 'ctx||||ERROR'; do
  rl "the rollup's $x beside a success: failed, no merge" FAIL "$RG,$x"; code 3; has "FAILED #16: a check failed on b161616 and no run of it can be re-run"; notcalled "pr merge"; done
for x in 'ci|@1|IN_PROGRESS||' 'ci|@1|COMPLETED||' 'ci|@1|COMPLETED|STALE|' 'ctx||||PENDING'; do   # anything else is pending, never pass (CORE 1.7)
  rl "the rollup's $x beside a success: pending, no merge" FAIL "$RG,$x" --timeout 0; code 3; called "$RV"; has "TIMEOUT #16: its checks still pending after 0 min"; notcalled "pr merge"; done
rl "the rollup's newest run of a name counts (#234)" FAIL 'ci|@1|COMPLETED|FAILURE|,ci|@5|COMPLETED|SUCCESS|'; code 0; has "MERGED #16"; hasnt "re-ran"
fresh "a failed pr list --base: the branch is kept, the line holds gh's first stderr line"; mp 11 $H11 11-fix; touch "$STUB_D/fail-list"; run land 11 --poll 0
code 0; has "MERGED #11"; notcalled "api -X DELETE"; hasnt "deleted the remote branch"; count 1 '^kept the remote branch 11-fix: .*GraphQL: API rate limit already exceeded (list)'; hasnt "retry later"
# the worker's cases (#846): the rollup read with no row is an empty poll, as `pr checks` with none; a dry run says a failed read at its first poll, never as pending
fresh "pr checks fails, the rollup read and empty: NO CHECKS after five polls, never FAILED"; pr 16 b161616 16-a; echo FAIL > "$STUB_D/checks-b161616"; : > "$STUB_D/rollup-b161616"; run land 16 --poll 0
code 3; hasline "NO CHECKS #16: no check ran on b161616"; hasnt FAILED; notcalled "pr merge"; [ "$(grep -c "^$RV" "$STUB_D/log")" = 5 ] && ok || bad "expected 5 reads of the rollup"
rl "a dry run, both reads failing: said at the first poll, not as pending" FAIL "" --dry-run
code 3; hasline "FAILED #16: gh could not read its checks (GraphQL: API rate limit already exceeded (rollup)) - read them, never merge over it"; hasnt pending; [ "$(grep -c '^pr checks' "$STUB_D/log")" = 1 ] && ok || bad "expected 1 poll"

# gh's GraphQL calls refused with its rate limit (#860, the header): the two writes over REST, one land for many PRs (each PR a case, its number in every line)
RL='GraphQL: API rate limit already exceeded for user ID 1.' OR=" (over REST: gh's API limit)"
hx() { printf "$1%.0s" 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; }
lim() { mp "$1" "$2" "$3"; echo "${5:-$RL}" > "$STUB_D/merge-$1.fail"; printf '%s\n' "$4" | tr , '\n' > "$STUB_D/rest-$1"; }   # lim <pr> <head> <branch> <REST reads, by `,`> [<gh pr merge's words>]
both() { printf '%s\n' "$out" | grep -- "$1" | grep -F -- "$2" | grep -qF -- "$3" && ok || bad "expected a line $1 holding: $2 | $3"; }
nput() { [ "$(grep -c "^api -X PUT .*/pulls/$1/" "$STUB_D/log")" = "$2" ] && ok || { bad "expected $2 PUT(s) for #$1"; grep '/pulls/' "$STUB_D/log" | sed 's/^/    log: /'; }; }
nread() { [ "$(grep -c "^api repos/{owner}/{repo}/pulls/$1 " "$STUB_D/log")" = "$2" ] && ok || bad "expected $2 REST read(s) of #$1"; }
S13=$(hx 13) S14=$(hx 14) S15=$(hx 15) S16=$(hx 16) S17=$(hx 17) S18=$(hx 18) S22=$(hx 22) S23=$(hx 23) S24=$(hx 24) S25=$(hx 25) S26=$(hx 26) S27=$(hx 27)
fresh "pr merge refused by the API limit: over REST only when open, at the proved head and clean, unstable or has_hooks; every other state left"
lim 11 $H11 11-fix "open|false|$H11|clean"; lim 13 $S13 13-x "open|false|$S13|blocked"; lim 14 $S14 14-y "closed|true|$S14|unknown"; lim 15 $S15 15-z "open|false|$S15|unstable" 'You have exceeded a secondary Rate Limit'
echo 'Base branch was modified (HTTP 405)' > "$STUB_D/put-merge-15.fail"; lim 16 $S16 16-a "open|false|$S16|,open|false|$S16|unknown,open|false|$S16|has_hooks"; lim 17 $S17 17-b "open|false|$S17|unknown"
lim 18 $S18 18-c "open|false|$N13|clean"; lim 22 $S22 2-b "open|false|$S22|behind"; lim 23 $S23 3-c "closed|false|$S23|clean"; lim 24 $S24 4-d "closed|true|$N13|clean"
# (#862) #25 a draft over REST; a merge PUT refused or unanswered, the PR read once more: #26 merged at the proved head, #27 at another; the open PRs unread after each merge
lim 25 $S25 hotfix-x "open|false|$S25|clean|true"; lim 26 $S26 reception-flow "open|false|$S26|clean,closed|true|$S26|clean"; lim 27 $S27 466-feat "open|false|$S27|clean,closed|true|$N13|clean"
for x in 26 27; do echo 'Server Error (HTTP 502)' > "$STUB_D/put-merge-$x.fail"; done; touch "$STUB_D/fail-prlist"
run land 11 13 14 15 16 17 18 22 23 24 25 26 27 --poll 0; code 3
hasline "MERGED #11: a111111$OR"; called "api -X PUT repos/{owner}/{repo}/pulls/11/merge -f merge_method=squash -f sha=$H11 "; nput 11 1; has "deleted the remote branch 11-fix"; has "AFTER MERGE #11: the project's own after-merge duties"
both '^MERGE FAILED #13: ' '' blocked; nput 13 0; count 1 '^MERGED #14: 1414141'; nput 14 0; has "AFTER MERGE #14: the project's own"
both '^MERGE FAILED #15: ' 'secondary Rate Limit' 'Base branch was modified'; nput 15 1; hasline "MERGED #16: 1616161$OR"; nread 16 3; nput 16 1
both '^MERGE FAILED #17: ' '' unknown; nread 17 3; nput 17 0; nput 18 0; both '^MERGE FAILED #22: ' '' behind; nput 22 0; both '^MERGE FAILED #23: ' '' closed; nput 23 0; nput 24 0
both '^MERGE FAILED #25: ' '' draft; nput 25 0; count 1 '^MERGED #26: 2626262'; nput 26 1; nread 26 2; has "AFTER MERGE #26: the project's own"; both '^MERGE FAILED #27: ' '' 'HTTP 502'; nput 27 1; nread 27 2
for x in 11 14 16; do hasline "AFFECTED #$x: not read (GraphQL: API rate limit already exceeded (prlist)) - read the open PRs that touch its files"; has "AFTER MERGE #$x: the project's own after-merge duties"; done
has "merge-queue: 4 merged, left: #13 (MERGE FAILED), #15 (MERGE FAILED), #17 (MERGE FAILED), #18 (MERGE FAILED), #22 (MERGE FAILED), #23 (MERGE FAILED), #24 (MERGE FAILED), #25 (MERGE FAILED), #27 (MERGE FAILED)"

fresh "pr update-branch refused by the API limit: over REST; refused there too UPDATE FAILED, a merge conflict named there CONFLICT"
pr 13 $H13 13-x; echo 2 > "$STUB_D/behind-$H13"; echo "OPEN false $N13 13-x main" > "$STUB_D/update-13"; echo pass > "$STUB_D/checks-$N13"; echo "$RL" > "$STUB_D/update-13.fail"; echo "$RL" > "$STUB_D/merge-13.fail"; echo "open|false|$N13|clean" > "$STUB_D/rest-13"
for x in 14:$S14:14-y 15:$S15:15-z; do IFS=: read -r n h b <<< "$x"; pr $n $h $b; echo 1 > "$STUB_D/behind-$h"; echo "$RL" > "$STUB_D/update-$n.fail"; done
echo "expected head sha didn't match current head ref. (HTTP 422)" > "$STUB_D/put-update-branch-14.fail"; echo 'Merge Conflict between base and head (HTTP 422)' > "$STUB_D/put-update-branch-15.fail"
run land 13 14 15 --poll 0 --method rebase; code 3
called "api -X PUT repos/{owner}/{repo}/pulls/13/update-branch -f expected_head_sha=$H13 "; has "updated #13: c131313 -> d131313"; hasline "MERGED #13: d131313$OR"; called "api -X PUT repos/{owner}/{repo}/pulls/13/merge -f merge_method=rebase -f sha=$N13 "
both '^UPDATE FAILED #14: .* - queue it again$' "$RL" "expected head sha didn't match"; hasnt "CONFLICT #14"; nput 14 1; has "CONFLICT #15: 15-z - main did not merge in ("; hasnt "UPDATE FAILED #15"; nput 15 1; notcalled "pr merge 14"; notcalled "pr merge 15"
has "merge-queue: 1 merged, left: #14 (UPDATE FAILED), #15 (CONFLICT)"

# a failed check whose run is queued again (#860): with no completed failed run on the head it is pending, before the queue's own re-run (#16) and after it (#17); a completed failed run beside a queued one (#18): as before
q3() { pr "$1" "$2" "$3"; printf '%s\n' "$4" | tr , '\n' > "$STUB_D/checks-$2"; printf '%s\n' "$5" | tr , '\n' > "$STUB_D/runs-poll-$2"; }
fresh "a failed check, its run queued again: waited for; a completed failed run beside a queued one: re-run once, FAILED"
q3 16 $S16 16-a fail,fail,pass "901=queued/ 900=completed/success,901=in_progress/ 900=completed/success"; q3 17 $S17 17-b fail,pending,fail,fail,pass 902=completed/failure,902=in_progress/,902=queued/; q3 18 $S18 18-c fail,pending,fail "903=completed/failure 904=queued/,903=completed/failure 904=queued/,903=completed/failure 904=completed/success"
run land 16 17 18 --poll 0; code 3; has "MERGED #16: 1616161"; notcalled "run rerun 901"; hasnt "FAILED #16"; [ "$(grep -c '^pr checks 16' "$STUB_D/log")" = 3 ] && ok || bad "expected 3 polls of #16"
has "re-ran #17's failed runs once: 902"; has "MERGED #17: 1717171"; hasnt "FAILED #17"; [ "$(grep -c '^run rerun 902' "$STUB_D/log")" = 1 ] && ok || bad "expected one re-run of 902"
hasline "re-ran #18's failed runs once: 903"; has "FAILED #18: its checks failed twice on 1818181"; notcalled "pr merge 18"; has "merge-queue: 2 merged, left: #18 (FAILED)"; [ "$(grep -c '^pr checks 18' "$STUB_D/log")" = 3 ] && ok || bad "expected 3 polls of #18"
fresh "a failed check, its run queued for good: polled under --timeout"; q3 16 $S16 16-a fail 901=queued/; run land 16 --poll 0 --timeout 0; code 3; has "TIMEOUT #16: its checks still pending after 0 min"; notcalled "run rerun"; notcalled "pr merge"

# the bounds (#381, the header): a real repository beside the stub - the PR's head is a real commit, the contract a file
qg() { git -C "$tmp/q" -c user.email=t@t -c user.name=t "$@"; }
git init -q --bare "$tmp/q.git"; git init -q -b main "$tmp/q"; qg config core.autocrlf false
mkdir -p "$tmp/q/src" "$tmp/q/coordinator/briefs"; echo base > "$tmp/q/README"
qg add README; qg commit -q -m base; qg remote add origin "$tmp/q.git"; qg push -q origin main 2>/dev/null; git -C "$tmp/q.git" symbolic-ref HEAD refs/heads/main
qbranch() {   # qbranch <branch> <lines>: a pushed branch of main adding that many lines to src/, its head in QH
  local i=0; qg checkout -q -b "$1" main; mkdir -p "$(dirname "$tmp/q/src/$1.txt")"
  while [ $i -lt "$2" ]; do echo "line $i"; i=$((i + 1)); done > "$tmp/q/src/$1.txt"
  qg add src; qg commit -q -m "$1"; QH="$(qg rev-parse HEAD)"; qg push -q origin "$1" 2>/dev/null; qg checkout -q main; }
qbranch 15-over 5; H15=$QH; qbranch 16-fine 2; H16=$QH; qbranch 17-none 2; H17=$QH; qbranch nameless 1; H18=$QH
# the fixture itself, so a red case never means a wrong repository
[ "$(qg diff --numstat "main...$H15" | tr '\t' ' ')$(qg diff --numstat "main...$H16" | tr '\t' ' ')" = "5 0 src/15-over.txt2 0 src/16-fine.txt" ] ||
  { echo "FAIL: the fixture repository's branches do not add the lines the cases count"; exit 1; }
for id in 15 16; do printf -- '---\nid: %s\ntitle: t\nbounds:\n  - src/* 3\nwall: only a test\n---\n' "$id" > "$tmp/q/coordinator/briefs/$id-contract.md"; done
qpr() { pr "$1" "$2" "$3"; echo pass > "$STUB_D/checks-$2"; }
oneline() { [ "$(printf '%s\n' "$out" | grep -c -- "$1")" = 1 ] && ok || bad "expected exactly one line matching: $1"; }
qback="$(pwd)"; cd "$tmp/q" || exit 1
# a copy of the scripts under a project whose row makes src/* important (#419): the cases below that stop on src/* stop through that row; it goes before the #419 cases
mkdir -p "$tmp/p/c"; cp -R "$core/scripts" "$tmp/p/c/"; printf '| Field | Value |\n|---|---|\n| **Important components** (#381) | `docs/*` `src/*` |\n' > "$tmp/p/PROJECT.md"
core="$tmp/p/c"; command -v cygpath >/dev/null 2>&1 && core="$(cygpath -m "$core")"

fresh "over its bound: stopped with a line of its own, the next PR, within its bound, still lands, exit 3"
qpr 15 "$H15" 15-over; qpr 16 "$H16" 16-fine
run land 15 16 --poll 0
code 3; hasline "OVER BOUNDS 15 src/* 5/3"; notcalled "pr merge 15"; hasnt "MERGED #15"; hasnt "OVER BOUNDS 16"
has "MERGED #16"; called "pr merge 16 --squash --match-head-commit $H16"; has "merge-queue: 1 merged, left: #15 (OVER BOUNDS)"

fresh "no contract for the branch's id: one line, no stop"
qpr 17 "$H17" 17-none
run land 17 --poll 0
code 0; oneline "no contract"; has "BOUNDS #17: no contract"; has "MERGED #17"; hasnt "OVER BOUNDS"

fresh "a branch with no id: one line, no stop"
qpr 18 "$H18" nameless
run land 18 --poll 0
code 0; oneline "no contract"; has "BOUNDS #18: no contract"; has "MERGED #18"

fresh "check-bounds cannot read it: each PR stopped with its own line, fail-closed, the next still lands, exit 3"
qbranch 20-dir 1; H20=$QH; qbranch 21-bad 1; H21=$QH; qbranch 19-gone 1; H19=f191919191919191919191919191919191919191   # its branch is there, a head git does not have
mkdir -p coordinator/briefs/20-contract.md
sed 's/^  - src.*/  - src\/* lots/' coordinator/briefs/16-contract.md > coordinator/briefs/21-contract.md
cp coordinator/briefs/16-contract.md coordinator/briefs/19-contract.md
qpr 19 "$H19" 19-gone; qpr 20 "$H20" 20-dir; qpr 21 "$H21" 21-bad; qpr 16 "$H16" 16-fine
run land 19 20 21 16 --poll 0
code 3; has "BOUNDS #19: check-bounds"; has "BOUNDS #20: check-bounds"; has "BOUNDS #21: check-bounds"
notcalled "pr merge 19"; notcalled "pr merge 20"; notcalled "pr merge 21"; hasnt "no contract"
has "MERGED #16"; has "merge-queue: 1 merged, left: #19 (BOUNDS), #20 (BOUNDS), #21 (BOUNDS)"

fresh "--over-bounds-ok: that PR passes, the owner's words printed"
qpr 15 "$H15" 15-over
run land 15 --poll 0 --over-bounds-ok "15:the owner said yes, merge it"
code 0; has "the owner said yes, merge it"; has "MERGED #15"; called "pr merge 15 --squash"; has "merge-queue: 1 merged"

fresh "--over-bounds-ok for another PR passes nothing"
qpr 15 "$H15" 15-over
run land 15 --poll 0 --over-bounds-ok "16:the owner said yes"
code 3; hasline "OVER BOUNDS 15 src/* 5/3"; notcalled "pr merge 15"

fresh "--over-bounds-ok without its words or its PR: a usage error"
qpr 15 "$H15" 15-over
for v in 15 "15:" $'15:\t' "x:the owner said yes" ":the owner said yes"; do   # no colon, no words, blank words, a number not digits, an empty number
  run land 15 --poll 0 --over-bounds-ok "$v"; code 1; notcalled "pr merge 15"
done
for v in 15 "15:" "x:yes" "15:a --no-verdict-ok 16:b"; do run land 15 --poll 0 --no-verdict-ok $v; code 1; count 1 '^--no-verdict-ok'; notcalled "pr merge 15"; done   # --no-verdict-ok (#862): the same usage errors, and two in one run

fresh "the branch-named contract before the id-named: a part suffix, a / in the branch, both copies with different bounds"
qbranch 30a-part 5; H30=$QH; qbranch 31/slash-name 5; H31=$QH; qbranch 32-both 5; H32=$QH; qc() { sed "s/src\/\* 3/src\/* $2/" coordinator/briefs/16-contract.md > "coordinator/briefs/$1-contract.md"; }
qc 30a-part 3; qc 31-slash-name 3; qc 32-both 3; qc 32 100; qpr 30 "$H30" 30a-part; qpr 31 "$H31" 31/slash-name; qpr 32 "$H32" 32-both
run land 30 31 32 --poll 0
code 3; hasline "OVER BOUNDS 30 src/* 5/3"; hasline "OVER BOUNDS 31 src/* 5/3"; hasline "OVER BOUNDS 32 src/* 5/3"; notcalled "pr merge"; hasnt "no contract"

fresh "a prefixed id (#633): the copy saved by the id (gps-7) is found for its branch, by its exact name - never the prefix's (gps)"
qbranch gps-7-x 5; HG7=$QH; qbranch gps-8-y 5; HG8=$QH; qc gps-7 3; qc gps 100; qpr 33 "$HG7" gps-7-x; qpr 34 "$HG8" gps-8-y
run land 33 34 --poll 0
code 3; hasline "OVER BOUNDS 33 src/* 5/3"; notcalled "pr merge 33"; hasline "BOUNDS #34: no contract at coordinator/briefs/gps-8-contract.md - not checked"; has "MERGED #34"
has "AFTER MERGE #34: the run rows of task gps-8 (branch gps-8-y), then runs check"; has "AFTER MERGE #34: close issue #gps-8 and"; hasnt "<n>"

fresh "a numeric sub-id (#645): the longer id's copy (426-1) before the parent's (426), by its exact name; with no such copy the parent's, then none, as before"
qbranch 426-1-x 5; HS1=$QH; qbranch 427-2-y 5; HS2=$QH; qbranch 428-3-z 5; HS3=$QH; qc 426-1 3; qc 426 100; qc 427 3; qpr 35 "$HS1" 426-1-x; qpr 36 "$HS2" 427-2-y; qpr 37 "$HS3" 428-3-z
run land 35 36 37 --poll 0
code 3; hasline "OVER BOUNDS 35 src/* 5/3"; notcalled "pr merge 35"; hasline "OVER BOUNDS 36 src/* 5/3"; notcalled "pr merge 36"
hasline "BOUNDS #37: no contract at coordinator/briefs/428-contract.md - not checked"; has "MERGED #37"; has "AFTER MERGE #37: the run rows of task 428 (branch 428-3-z), then runs check"
fresh "the found copy's own id: (#645): a full-branch copy with id: 426-1 - the run-rows and task-row lines name 426-1, the issue line the branch's (426); a copy with no id: line: the branch's (427)"
sed 's/^id: 16/id: 426-1/; s/src\/\* 3/src\/* 100/' coordinator/briefs/16-contract.md > coordinator/briefs/426-1-x-contract.md; sed '/^id:/d; s/src\/\* 3/src\/* 100/' coordinator/briefs/16-contract.md > coordinator/briefs/427-contract.md; qpr 35 "$HS1" 426-1-x; qpr 36 "$HS2" 427-2-y; run land 35 36 --poll 0; code 0; has "AFTER MERGE #36: the run rows of task 427 (branch 427-2-y)"; hasnt "no contract"
has "AFTER MERGE #35: the run rows of task 426-1 (branch 426-1-x)"; has "AFTER MERGE #35: cleanup-worker --worktree .claude/worktrees/426-1-x --task 426-1 --runs coordinator/RUNS.tsv (CORE §8)"; has "AFTER MERGE #35: close issue #426 and"; has "run-stats coordinator/RUNS.tsv $(printf '%s' "$amt" | sed 's/466/426-1/')"

# one coordinator, a second repository (#613): a working copy with no coordinator/ lands with --state <the coordinator's state folder> -
# the contract is read from <state>/briefs/, the run log's default is <state>/RUNS.tsv; a --state that is not a folder: exit 1; without it: as before
git clone -q "$tmp/q.git" "$tmp/q2" 2>/dev/null; cd "$tmp/q2" || exit 1; [ ! -e coordinator ] || { echo "FAIL: the second working copy has a coordinator/"; exit 1; }
fresh "--state: a repository with no coordinator/, its contract read from the state folder - over its bound, stopped"; qpr 15 "$H15" 15-over
run land 15 --poll 0 --state "$tmp/q/coordinator"; code 3; hasline "OVER BOUNDS 15 src/* 5/3"; notcalled "pr merge 15"; hasnt "no contract"
fresh "--state: within its bound it lands; the run log named is the state folder's"; qpr 16 "$H16" 16-fine
run land 16 --poll 0 --state "$tmp/q/coordinator"; code 0; has "MERGED #16"; hasnt "no contract"; has "/q/coordinator/RUNS.tsv "
if command -v cygpath >/dev/null 2>&1; then   # Windows (#770): given with backslashes it is named with forward slashes, no trailing one
  fresh "--state with backslashes"; qpr 16 "$H16" 16-fine; run land 16 --poll 0 --state "$(cygpath -w "$tmp/q/coordinator")\\"; code 0; has "run-stats $(cygpath -m "$tmp/q/coordinator")/RUNS.tsv --task"
fi
fresh "--state with --runs: the log given wins"; qpr 16 "$H16" 16-fine; run land 16 --poll 0 --state "$tmp/q/coordinator" --runs "$tmp/q613.tsv"; code 0; has "/q613.tsv "; hasnt "coordinator/RUNS.tsv"
fresh "no --state there: as before - no contract at coordinator/briefs, not checked, the default log"; qpr 15 "$H15" 15-over
run land 15 --poll 0; code 0; hasline "BOUNDS #15: no contract at coordinator/briefs/15-contract.md - not checked"; has "MERGED #15"; has "run-stats coordinator/RUNS.tsv "
fresh "--state that is not a folder: exit 1, named, nothing merged"; qpr 16 "$H16" 16-fine; run land 16 --poll 0 --state "$tmp/q/no-such"; code 1; has "q/no-such"; notcalled "pr merge"
fresh "--state a folder that is not a coordinator's (the project root, #635): exit 1, named, nothing merged"; qpr 16 "$H16" 16-fine
run land 16 --poll 0 --state "$tmp/q"; code 1; has "q holds neither RUNS.tsv nor briefs/"; notcalled "pr merge"
cd "$tmp/q" || exit 1

# which OVER stops (#419, the header), the row gone: the core's default list alone. qo <id> <file> [<bound>...]: a pushed branch adding 5 lines to <file>, its contract (QT: its touches), its PR landed; several files: one word, blanks between
rm -f "$tmp/p/PROJECT.md"; qo() { local n="$1" f fs="$2"; shift 2; qg checkout -q -b "$n-o" main; for f in $fs; do mkdir -p "$(dirname "$f")"; printf '%s\n' 1 2 3 4 5 > "$f"; qg add "$f"; done; qg commit -q -m "$n"; QH="$(qg rev-parse HEAD)"; qg push -q origin "$n-o" 2>/dev/null; qg checkout -q main
  { printf -- '---\nid: %s\ntitle: t\n' "$n"; [ -z "${QT:-}" ] || printf 'touches: [%s]\n' "$QT"; [ $# = 0 ] || { echo 'bounds:'; printf '  - %s\n' "$@"; }; printf 'wall: w\n---\n'; } > "coordinator/briefs/$n-contract.md"; qpr "$n" "$QH" "$n-o"; run land "$n" --poll 0; }
fresh "an OVER on an ordinary glob: the one line, the PR lands"; qo 40 src/40.txt 'src/* 3'; code 0; hasline "bounds over, not important: 40 src/* 5/3"; oneline "not important"; hasnt "OVER BOUNDS"; has "MERGED #40"; called "pr merge 40 --squash --match-head-commit $QH"; has "merge-queue: 1 merged"
fresh "a glob beside an important one, holding none: ordinary"; qo 41 scripts/merge-queue.sh 'scripts/merge-queue.* 3'; code 0; hasline "bounds over, not important: 41 scripts/merge-queue.* 5/3"; hasnt "OVER BOUNDS"; has "MERGED #41"
fresh "a glob matching an important one on the default list: stops, --over-bounds-ok passes it"; qo 42 tests/q/run.sh 'tests/q/run.sh 3'; code 3; hasline "OVER BOUNDS 42 tests/q/run.sh 5/3"; notcalled "pr merge 42"; has "left: #42 (OVER BOUNDS)"; hasnt "not important"
run land 42 --poll 0 --over-bounds-ok "42:the owner said yes"; code 0; has "the owner said yes"; has "MERGED #42"
fresh "a glob holding an important one, on a file that is not: stops"; qo 43 scripts/tool.sh 'scripts/* 3'; code 3; hasline "OVER BOUNDS 43 scripts/* 5/3"; notcalled "pr merge 43"; hasnt "not important"
fresh "ordinary bounds around an important one, all OVER: stops, each its own line"; qo 44 scripts/mix.sh 'scripts/mix.* 3' 'scripts/* 3' 'scripts/mix.sh 3'; code 3; notcalled "pr merge 44"; has "left: #44 (OVER BOUNDS)"; hasline "OVER BOUNDS 44 scripts/* 5/3"; hasline "bounds over, not important: 44 scripts/mix.* 5/3"; hasline "bounds over, not important: 44 scripts/mix.sh 5/3"
fresh "check-bounds exit 2 on an ordinary glob still stops"; qpr 19 "$H19" 19-gone; qpr 20 "$H20" 20-dir; qpr 21 "$H21" 21-bad; run land 19 20 21 --poll 0; code 3; notcalled "pr merge"; has "left: #19 (BOUNDS), #20 (BOUNDS), #21 (BOUNDS)"; hasnt "not important"
fresh "a contract with no bounds: as today"; qo 45 src/45.txt; code 0; has "MERGED #45"; hasnt "OVER BOUNDS"; hasnt "not important"
fresh "files outside touches (#909): a line each, the PR lands"; QT=README qo 46 'docs/46.md src/46.txt' 'README 0'; code 0; hasline "outside touches: 46 docs/46.md"; hasline "outside touches: 46 src/46.txt"; count 2 '^outside touches: '; has "MERGED #46"
fresh "files outside touches, --dry-run"; qpr 46 "$QH" 46-o; run land 46 --poll 0 --dry-run; code 3; has "SKIP #46: dry run - green, would merge"; hasline "outside touches: 46 docs/46.md"; hasline "outside touches: 46 src/46.txt"; count 2 '^outside touches: '; hasline "[dry-run] gh pr merge 46 --squash --match-head-commit $QH"; notcalled "pr merge 46"
fresh "a file outside touches in a PR left for an OVER"; QT=README qo 47 'scripts/tool.sh src/47.txt' 'scripts/* 3'; code 3; hasline "OVER BOUNDS 47 scripts/* 5/3"; hasline "outside touches: 47 src/47.txt"; count 1 '^outside touches: '; notcalled "pr merge 47"
fresh "touches: [none] without bounds (#910): a changed file reads as a bound over, an important one stops"; QT=none qo 48 'src/48.txt tests/q/run.sh'; code 3; hasline "bounds over, not important: 48 src/48.txt 5/0"; hasline "OVER BOUNDS 48 tests/q/run.sh 5/0"; hasnt "outside touches"; notcalled "pr merge 48"
fresh "a contract without touches: no such line"; qpr 16 "$H16" 16-fine; run land 16 --poll 0; code 0; has "MERGED #16"; hasnt "outside touches"

# the verdict gate (#862, the header): raw JSON through the .sh's own --jq. vput <pr> <head> <what is posted, by `;`>: `c` a comment (`C`: on the next page) or `r` a review, the day, who,
# a review's <state>:<commit>, then the body as JSON holds it; `@` is the head whole, `%` its first 7, `^` another commit; a PENDING review has no submitted_at (#896)
if command -v jq >/dev/null 2>&1; then
  vput() { local it t d w b s x cj="" rj=""; while IFS= read -r it; do [ -n "$it" ] || continue; it="${it//@/$2}"; it="${it//%/${2:0:7}}"; it="${it//^/$(hx 99)}"; read -r t d w b <<< "$it"
      x="\"author_association\":\"$w\",\"user\":{\"login\":\"u$1\"}"; d="2026-12-0${d}T10:00:00Z"; s="${b%% *}"
      case "$t" in r) rj="$rj${rj:+,}{$x,$([ "${s%%:*}" = PENDING ] || printf '"submitted_at":"%s",' "$d")\"state\":\"${s%%:*}\",\"commit_id\":\"${s#*:}\",\"body\":\"${b#* }\"}" ;;
        *) [ "$t" = c ] && s=, || s='] ['; cj="$cj${cj:+$s}{$x,\"created_at\":\"$d\",\"updated_at\":\"2026-12-09T10:00:00Z\",\"body\":\"$b\"}" ;; esac
    done <<< "$(printf '%s\n' "$3" | tr ';' '\n')"; printf '[%s]\n' "$cj" > "$STUB_D/comments-$1.json"; printf '[%s]\n' "$rj" > "$STUB_D/reviews-$1.json"; }
  # vexp <pr> <head> <expected>: M it lands (the dry run's merge line), R the newest is REQUEST CHANGES, F <read> that read fails, else no approval posted; I <who>: the ignored line too
  vexp() { local nv="NO VERDICT #$1:"; [ "${3%% *}" != I ] || VL="${VL}verdict ignored #$1: APPROVE by u$1 (${3#I })$NL"
    case "$3" in M) vm="$vm $1"; VD="$VD[dry-run] gh pr merge $1 --squash --match-head-commit $2$NL"; return ;; R) VL="$VL$nv the newest verdict on ${2:0:7} is REQUEST CHANGES$NL" ;;
      F*) printf 'gh: Server Error (HTTP 502)\nmore\n' > "$STUB_D/${3#F }-$1.fail"; [ "$3" != "F comments" ] || VL="$VL$nv its comments could not be read (gh: Server Error (HTTP 502))$NL" ;;
      *) VL="$VL$nv no approval of ${2:0:7} is posted on the PR - post the verifier's verdict (first line: APPROVE $2), then queue it again$NL" ;; esac; vn="$vn $1"; }
  haslines() { local l; while IFS= read -r l; do [ -z "$l" ] || hasline "$l"; done <<< "$1"; }
  # NO VERDICT writes nothing: no update-branch, cancel, re-run, merge, PUT or DELETE in the stub's log (a land whose every PR is left there)
  nowrite() { local x; x="$(grep -E '^(pr (update-branch|merge) |run (cancel|rerun) |api -X )' "$STUB_D/log")"; [ -z "$x" ] && ok || bad "a PR left with NO VERDICT, yet gh was called to write: $x"; }
  fresh "the verdict gate: each form a PR - those that do not count left with NO VERDICT and nothing written, the others landed (a dry run); the queue's own merge; --no-verdict-ok"
  NL=$'\n' VL="" VD="" vn="" vm=""; for x in 17-none 80-m; do echo '777 0ld0ld0 in_progress ' > "$STUB_D/runs-branch-$x"; done
  while IFS='|' read -r n e p; do h=$(hx "$n"); qpr "$n" "$h" 17-none; vput "$n" "$h" "$p"; vexp "$n" "$h" "$e"; [ "$e" = M ] || { echo 1 > "$STUB_D/behind-$h"; echo conflict > "$STUB_D/update-$n.fail"; }; done <<'EOF'
51|M|c 1 OWNER APPROVE @\r\n\r\nthe rest, in the project's language
52|M|c 1 MEMBER **APPROVE @** - nothing found
53|M|c 1 COLLABORATOR ## `APPROVE @`
54|M|r 1 OWNER COMMENTED:@ APPROVE @\nits notes
55|M|r 1 MEMBER APPROVED:@ fine
56|M|c 1 OWNER REQUEST CHANGES @;C 2 OWNER APPROVE @
57|M|c 1 OWNER APPROVE @;C 2 NONE REQUEST CHANGES @
58|M|c 1 OWNER APPROVE @;r 2 OWNER PENDING:@ REQUEST CHANGES @
61|N|
62|N|c 1 OWNER APPROVE ^;r 2 OWNER APPROVED:^ an older head
63|N|c 1 OWNER APPROVE %
64|N|c 1 OWNER The verdict:\nAPPROVE @
65|N|c 1 OWNER > APPROVE @
66|N|c 1 OWNER I APPROVE @
67|I NONE|c 1 NONE APPROVE @
68|I CONTRIBUTOR|c 1 CONTRIBUTOR **APPROVE @**
69|R|c 1 OWNER APPROVE @;C 2 MEMBER REQUEST CHANGES @
70|R|c 1 OWNER APPROVE @;r 2 COLLABORATOR CHANGES_REQUESTED:@ not yet
71|F comments|c 1 OWNER APPROVE @
72|F reviews|c 1 OWNER APPROVE @
73|R|c 1 OWNER APPROVE @;c 1 MEMBER REQUEST CHANGES @;r 1 OWNER APPROVED:@ fine;r 2 OWNER DISMISSED:@ APPROVE @
74|N|r 1 OWNER PENDING:@ APPROVE @
EOF
  # the queue's own merge, a real history: 80-m's approved commit V[0], main merged in six times (V[1], a real merge bringing README, to V[6]); V[7]: a commit beside main merged in, never the queue's
  mkdir -p src sh; r8() { printf '%s\n' 1 2 3 4 "$1" 6 7 8; }; r8 5 > src/ж.txt; echo 1 | tee sh/a > sh/b; qg add src sh; qg commit -q -m "main 0"   # the files of the hand merges below
  qbranch 80-m 2; V=("$QH"); echo 2 > README; qg commit -q -am "main 1"; qg checkout -q 80-m; qg merge -q --no-ff -m "merge 1" main; V[1]="$(qg rev-parse HEAD)"; qg checkout -q main
  for i in 2 3 4 5 6; do qg commit -q --allow-empty -m "main $i"; V[$i]="$(qg commit-tree -p "${V[$((i - 1))]}" -p main -m "merge $i" "${V[1]}^{tree}")"; done
  # merges by hand (#896), real ones: main 7 changes sh/* and adds src/o.txt, main 8 renames src/ж.txt and changes its line 5. V[8], the PR on 80-m: README, that line, sh/*; V[17]: README renamed; V[19]: no history shared with main
  echo 2 | tee sh/a sh/b > src/o.txt; qg add src; qg commit -q -am "main 7"; qg mv src/ж.txt src/ж2.txt; r8 main > src/ж2.txt; qg commit -q -am "main 8"
  qg checkout -q "$V"; echo 3 | tee sh/a sh/b > README; r8 pr > src/ж.txt; qg commit -q -am pr; V[8]="$(qg rev-parse HEAD)"; qg checkout -q "$V"; qg mv README READ; qg commit -q -m renamed; V[17]="$(qg rev-parse HEAD)"; V[19]="$(qg commit-tree -m root "$V^{tree}")"
  # <the merge>|<its first parent>|<what of main>|<merge's options>|<the hand's part>
  while IFS='|' read -r i p m o x; do qg checkout -q "${V[$p]}"; qg merge -q --no-ff --no-commit $o "$m" >/dev/null 2>&1; eval "$x"; qg commit -q -am "by hand $i"; V[$i]="$(qg rev-parse HEAD)"; done <<'EOF'
9|8|main~2||qg checkout -q --theirs README
10|9|main~1||qg checkout -q --theirs sh/a; qg checkout -q --ours sh/b
11|9|main~1|-X ours|qg rm -q src/80-m.txt
12|9|main~1|-X ours|echo new > src/нов.txt; qg add src
13|8|main~2|-s ours|
14|8|main~1|-X ours|
15|10|main||qg checkout -q --theirs src/ж2.txt
16|10|main||qg checkout -q --theirs src/ж2.txt; qg checkout -q HEAD -- src/ж.txt
18|17|main~2||qg checkout -q MERGE_HEAD -- README; qg checkout -q HEAD -- READ
20|19|main~2|--allow-unrelated-histories -X theirs|
21|0|main~7||echo hand >> src/80-m.txt
EOF
  qg checkout -q main; X="$(qg commit-tree -p main~2 -m beside "main~2^{tree}")"; V[7]="$(qg commit-tree -p "$V" -p "$X" -m "merge beside" "${V[1]}^{tree}")"; qg push -q origin main "${V[6]}:refs/heads/80-m" 2>/dev/null; echo 1 > "$STUB_D/behind-$X-main"; echo README > "$STUB_D/cmp-$V-${V[1]}"
  # #80 lands by its first parent's verdict; #81, the same parents, the PR's own file changed by hand in the merge (V[21], a real history, #930); #82 five steps back; #83 six; #84 its second parent not in the base
  # by hand, the approval on V[<4th>]: #85 main's whole README; #86 the same two steps back; #87 the PR's file dropped; #88 main's side of its rename; #89 the old path kept beside it; #90 the PR's rename, the old path back; #91 -s ours, nothing differs from the
  # first parent; #92 -X ours, main's src/o.txt beside it; #93 no merge base; #94 a file neither side had; #95 sh/*, --shared, whole from either side. files-<n>: the PR's as GitHub shows them after the merge
  for x in 80:1:M 81:21:N 82:5:M 83:6:N 84:7:N 85:9:N:8 86:10:N:8 87:11:N:9 88:15:N:10 89:16:N:10 90:18:N:17 91:13:N:8 92:14:N:8 93:20:N:19 94:12:N:9 95:10:M:9; do IFS=: read -r n i e a <<< "$x"
    qpr "$n" "${V[$i]}" 80-m; vput "$n" "${V[${a:-0}]}" 'c 1 OWNER APPROVE @'; vexp "$n" "${V[$i]}" "$e"; qg -c core.quotePath=false diff --name-only "main...${V[$i]}" > "$STUB_D/files-$n"; done   # the names plain, as gh gives them
  # a range git cannot give (#930: no origin/<base>, the head's parents read): gh's list decides. #96, under 100 names, the hand's file among them: as before; #97, exactly 100 and none met: no full list, NO VERDICT saying so
  wb() { qpr "$1" "${V[$2]}" 80-m; echo "OPEN false ${V[$2]} 80-m nobase" > "$STUB_D/pr-$1"; vput "$1" "${V[$3]}" 'c 1 OWNER APPROVE @'; }
  wb 96 12 9; vexp 96 "${V[12]}" N; cp "$STUB_D/files-94" "$STUB_D/files-96"; wb 97 1 0; printf 'gen/n%03d\n' {1..100} > "$STUB_D/files-97"; vn="$vn 97"
  run land $vn --poll 0 --shared 'sh/*'; code 3; haslines "$VL"; both '^NO VERDICT #72: ' 'could not be read' '(gh: Server Error (HTTP 502))'; count 29 '^NO VERDICT #'; both '^NO VERDICT #97: ' '' '100 files'; nowrite; hasnt "MERGED #"; has "merge-queue: 0 merged, left: #61 (NO VERDICT), #62 (NO VERDICT), "
  run land 61 $vm 81 83 --poll 0 --shared 'sh/*' --dry-run --no-verdict-ok "81:the owner said so, land it"; code 3; haslines "$VD$(printf '%s' "$VL" | grep -E '^NO VERDICT #(61|83):')"; count 2 '^NO VERDICT #'; has "verdict #95: the approval of ${V[9]:0:7} holds - "
  has "the owner said so, land it"; hasline "[dry-run] gh pr merge 81 --squash --match-head-commit ${V[21]}"
  hasline "verdict ignored #57: REQUEST CHANGES by u57 (NONE)"; hasline "VERDICT #81: no approval of ${V[21]:0:7} is posted on the PR - passed on the owner's words: the owner said so, land it"   # the worker's rows (#862): 57 a refusal by NONE, said and not counted; 73 a tie at the newest time between an approval, a refusal and an approval, a dismissed review after them counting for nothing (the count above: 26 and this one, then #96 and #97)
  # the large PR (#930): main 9 holds big/f001..f130 and ren/*. L, the PR 130-big: each big file changed; R, 131-ren: ren/ж.txt changed, ren/x.txt renamed. main 10: README; L[1] merges it by hand, a new file past the 100th name.
  # main 11: the PR's 120th file and ren/x.txt changed, ren/ж.txt renamed; L[2], R[1]: the queue's update, a clean merge of it. The heads are on origin, none in q2: the queue fetches them (pull/<n>/head first, then the branch)
  bigf() { local i f; for i in {1..130}; do printf -v f 'big/f%03d.txt' "$i"; printf '%s\n' "$1" 2 3 4 5 6 7 8 > "$f"; done; }; lh() { qg rev-parse HEAD; }
  mkdir big ren; bigf 1; r8 5 | tee ren/ж.txt > ren/x.txt; qg add big ren; qg commit -q -m "main 9"; qg checkout -q -b 130-big; bigf pr; qg commit -q -am big; L=("$(lh)")
  qg checkout -q -b 131-ren main; r8 pr > ren/ж.txt; qg mv ren/x.txt ren/y.txt; qg commit -q -am ren; R=("$(lh)"); qg checkout -q main; echo 4 > README; qg commit -q -am "main 10"
  qg checkout -q "$L"; qg merge -q --no-ff --no-commit main; echo hand > big/g.txt; qg add big; qg commit -q -m "by hand"; L[1]="$(lh)"; qg checkout -q main
  printf '%s\n' 1 2 3 4 5 6 7 main > big/f120.txt; qg mv ren/ж.txt ren/ж2.txt; r8 main > ren/x.txt; qg commit -q -am "main 11"
  qg checkout -q "$L"; qg merge -q --no-ff -m update main; L[2]="$(lh)"; qg checkout -q "$R"; qg merge -q --no-ff -m update main; R[1]="$(lh)"; qg checkout -q main
  qg push -q origin main "${L[1]}:refs/heads/130-hand" "${L[2]}:refs/heads/130-big" "${L[2]}:refs/pull/110/head" "${R[1]}:refs/heads/131-ren" 2>/dev/null
  [ "$(qg diff --name-only --no-renames "$R" "${R[1]}" | grep -c .) $(qg diff --name-only "main~1...${L[1]}" | grep -c .) $(qg diff --name-only "$L" "${L[2]}" | grep -c big/)" = "5 131 1" ] || { echo "FAIL: the large PR's fixture is not the history its cases count"; exit 1; }
  # up <pr> <head> <the head after the update> <branch> [<a fork's: true>]: a PR one behind, its update and the checks of the new head; rv <pr> <head> <new> <files>: its REVIEW line
  up() { echo 1 > "$STUB_D/behind-$2"; echo "OPEN false $2 $4 main ${5:-false}" > "$STUB_D/pr-$1"; echo "OPEN false $3 $4 main ${5:-false}" > "$STUB_D/update-$1"; echo pass > "$STUB_D/checks-$3"; }
  rv() { hasline "REVIEW #$1: main changed files this PR changes too: $4 - re-review the merge (git diff ${2:0:7} ${3:0:7}), then queue $1@${3:0:7}"; }
  cd "$tmp/q2" || exit 1; fresh "130 files, gh naming the first 100 (#930): a hand's file past them - NO VERDICT; the base changed the 120th - REVIEW, a fork's by pull/<n>/head too; main renamed a file the PR changes and changed one it renamed - REVIEW, the old path named"
  printf 'big/f%03d.txt\n' {1..130} | tee "$STUB_D/files-110" "$STUB_D/files-112" > "$STUB_D/files-111"; echo big/g.txt >> "$STUB_D/files-111"; printf 'ren/y.txt\nren/ж.txt\n' > "$STUB_D/files-113"   # as GitHub names them: a rename by its new path
  printf 'README\nbig/f120.txt\n' > "$STUB_D/cmp-$L-${L[2]}"; printf 'README\nbig/f120.txt\nren/y.txt\nren/ж2.txt\n' > "$STUB_D/cmp-$R-${R[1]}"
  up 110 "$L" "${L[2]}" fork-big true; qpr 111 "${L[1]}" 130-hand; vput 111 "$L" 'c 1 OWNER APPROVE @'; up 112 "$L" "${L[2]}" 130-big; up 113 "$R" "${R[1]}" 131-ren
  run land 110 111 112 113 --poll 0 --no-wait-main; cd "$tmp/q" || exit 1; code 3; rv 110 "$L" "${L[2]}" big/f120.txt; rv 112 "$L" "${L[2]}" big/f120.txt; rv 113 "$R" "${R[1]}" "ren/y.txt, ren/ж.txt"
  hasline "NO VERDICT #111: no approval of ${L[1]:0:7} is posted on the PR - post the verifier's verdict (first line: APPROVE ${L[1]}), then queue it again"; notcalled "pr merge"; has "merge-queue: 0 merged, left: #110 (REVIEW), #111 (NO VERDICT), #112 (REVIEW), #113 (REVIEW)"
  # a fork's PR whose head git cannot read (#930): gh's list, and a list of exactly 100 names (compare: 300) is no full list - it stops only where it decides. fk <pr> <names gh lists> <names compare gives>: one behind, none of its names met
  fk() { local h n; h="$(hx "a${1#10}")" n="$(hx "b${1#10}")"; printf 'gen/n%03d\n' {1..100} | head -n "$2" > "$STUB_D/files-$1"; printf 'base/m%03d\n' {1..300} | head -n "$3" > "$STUB_D/cmp-$h-$n"; up "$1" "$h" "$n" fork-x true; }
  fresh "a fork's head git cannot read: 100 names, the verdict on its head, not behind - lands; behind, 99 names - updated, lands; 100 names - REVIEW, no full list; compare's 300 - REVIEW"
  fk 101 100 1; echo 0 > "$STUB_D/behind-$(hx a1)"; echo pass > "$STUB_D/checks-$(hx a1)"; fk 102 99 1; fk 103 100 1; fk 104 2 300; run land 101 102 103 104 --poll 0 --no-wait-main; code 3
  has "MERGED #101: a1a1a1a"; has "updated #102: a2a2a2a -> b2b2b2b"; has "MERGED #102: b2b2b2b"; both '^REVIEW #103: ' '' '100 files'; count 1 '100 files'; both '^REVIEW #104: ' '' '300'; notcalled "pr merge 103"; notcalled "pr merge 104"
  has "merge-queue: 2 merged, left: #103 (REVIEW), #104 (REVIEW)"
else echo "merge-queue: no jq - the #862 JSON cases not run"; fi

# the update's new head is fetched anew (#930): origin holds it only from `gh pr update-branch` on (a gh before the stub moves the branch there), and compare's list lacks the file, so only git's list of the new head can name it.
# From q2, which has neither head: the first fetch brings A alone; without the fetch after the update the PR would land
fresh "after the update the new head is fetched anew: origin holds it only then, compare's list lacks the file - REVIEW by git's list"
qg checkout -q main; printf '%s\n' 1 2 3 4 5 6 7 8 > anew.txt; qg add anew.txt; qg commit -q -m "main anew"; qg checkout -q -b 120-anew; printf '%s\n' pr 2 3 4 5 6 7 8 > anew.txt; qg commit -q -am anew; A="$(qg rev-parse HEAD)"
qg checkout -q main; printf '%s\n' 1 2 3 4 5 6 7 main > anew.txt; qg commit -q -am "main anew 2"; qg checkout -q 120-anew; qg merge -q --no-ff -m update main; A2="$(qg rev-parse HEAD)"; qg checkout -q main
qg push -q origin main "$A:refs/heads/120-anew" "$A2:refs/hidden/anew" 2>/dev/null; mkdir -p "$tmp/bin2"; export ANEW_O="$tmp/q.git" ANEW_N="$A2" ANEW_GH="$tmp/bin/gh"
printf '%s\n' '#!/usr/bin/env bash' '[ "$1 $2" != "pr update-branch" ] || git -C "$ANEW_O" update-ref refs/heads/120-anew "$ANEW_N"' 'exec "$ANEW_GH" "$@"' > "$tmp/bin2/gh"; chmod +x "$tmp/bin2/gh"
pr 120 "$A" 120-anew; echo 1 > "$STUB_D/behind-$A"; echo "OPEN false $A2 120-anew main" > "$STUB_D/update-120"; echo pass > "$STUB_D/checks-$A2"; echo README > "$STUB_D/cmp-$A-$A2"
[ "$(git -C "$tmp/q.git" rev-parse refs/heads/120-anew) $(git -C "$tmp/q2" cat-file -e "$A2^{commit}" 2>/dev/null && echo here)" = "$A " ] || { echo "FAIL: the new head is on origin's branch or in q2 before the update"; exit 1; }
cd "$tmp/q2" || exit 1; opath="$PATH"; PATH="$tmp/bin2:$PATH"; run land 120 --poll 0 --no-wait-main; PATH="$opath"; cd "$tmp/q" || exit 1
code 3; hasline "REVIEW #120: main changed files this PR changes too: anew.txt - re-review the merge (git diff ${A:0:7} ${A2:0:7}), then queue 120@${A2:0:7}"; called "pr update-branch 120"; notcalled "pr merge 120"; notcalled "/compare/$A...$A2"

# meet's list by a here-string (#896, #930): over a pipe's 64 KB with its match first, `printf | grep -q` under pipefail reads the match as none
fresh "a list of 200 KB, its match first: the match is seen"; { printf '7\tMERGEABLE\tCLEAN\t7-a\tsrc/x.ts\n8\tMERGEABLE\tCLEAN\t8-b\tsrc/x.ts'; printf '\tgen/%0100d.ts' {1..2100}; echo; } > "$STUB_D/prlist"
run status; code 0; hasline "OVERLAP #7 #8: src/x.ts"

# the wrong folder: a subfolder, another repository (its origin lacks the branch), no repository at all
mkdir -p "$tmp/q/wrong-sub" "$tmp/wrong-none"; git init -q --bare "$tmp/w.git"; git init -q -b main "$tmp/wrong-repo"; git -C "$tmp/wrong-repo" remote add origin "$tmp/w.git"
for d in q/wrong-sub: wrong-repo:--dry-run wrong-none:; do x="${d#*:}"; d="${d%%:*}"   # each folder once, --dry-run once
  fresh "the wrong folder: $d $x"; qpr 16 "$H16" 16-fine; cd "$tmp/$d" || exit 1; run land 16 --poll 0 $x; cd "$tmp/q" || exit 1
  code 1; has "${d##*/}"; notcalled "pr merge"; hasnt "MERGED #16"; hasnt "[dry-run] gh pr merge"; hasnt "no contract"
done
fresh "gh cannot read the PR from another repository: the refusal names the folder"; touch "$STUB_D/fail-view"; cd "$tmp/wrong-repo" || exit 1; run land 16 --poll 0; cd "$tmp/q" || exit 1
  code 1; has "wrong-repo"; has "Could not resolve to a PullRequest"; notcalled "pr merge"
fresh "one PR's branch is not in this repository: nothing merged, the first PR neither"
qpr 16 "$H16" 16-fine; qpr 34 "$H19" 34-elsewhere; run land 16 34 --poll 0; code 1; notcalled "pr merge"; hasnt "MERGED #16"
fresh "status runs anywhere"; cd "$tmp/wrong-none" || exit 1; run status; cd "$qback" || exit 1; code 0; has "merge-queue status: 0 open"

fresh "usage errors and a failing gh: exit 1"
run land; code 1
run land 11 --method fast; code 1
run land 11x; code 1
run land 11@xyz; code 1
run status 11; code 1
run frobnicate; code 1
pr 11 $H11 11-fix; touch "$STUB_D/fail-view"
run land 11 --poll 0; code 1; has "Could not resolve to a PullRequest"; notcalled "pr merge"

echo "merge-queue ($kind): $((pass + fail)) checks, $([ $fail = 0 ] && echo "all pass" || echo "$fail FAILED")"
[ $fail = 0 ]
