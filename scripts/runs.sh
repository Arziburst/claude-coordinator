#!/usr/bin/env bash
# A run's row in the run log, and the finished runs that have none (#332; the implementation on every OS, no dependencies;
# runs.ps1 is a thin shim over it - the same output and exit codes).
#   scripts/runs.sh add --log <RUNS.tsv> --session <id> --task <n> --role <role> --kind <kind> --model <m>
#                   --effort <e> --estimate <cost|-> --estimate-time <t|-> --result <word> [--date <YYYY-MM-DD>]
#   scripts/runs.sh add --log <RUNS.tsv> --in <parent> --tokens <n> --task ... --result <word> [--date ...]
#                   a subagent's row (a tester or verifier run as a subagent): no --session
#   add ... [--findings "Fix now: blocker=<n> major=<n> minor=<n> nit=<n>"] the verifier's line as written, never re-counted (#490)
#   add --session ... --later-round  a later round of a resumed session whose start and role have a row (#806): cost, tokens and
#                   active the session's less the earlier rows' of that start and role (floored at 0), wall the session's as printed;
#                   refused (exit 2, the file unchanged) with no such row or one of another task id; a usage error with --in or
#                   role assistant or coordinator (they subtract already)
#   add --in ... --agent <agentId>: where its transcript reads, tokens, start, wall, active from it, own_cost at the list prices
#                   of prices.txt next to the log (the cost cell stays `in <parent>`; `runs task` alone adds it), machine macos|linux|windows;
#                   else the row without them and a note. New last columns own_cost machine fix_now: by the header, else after
#                   CORE 7's 15, trailing empty ones not written. A resumed agent's later round (#863: its start, task and role have rows whose cost is
#                   `in ...`): tokens, own_cost and active less those rows' (floored at 0), start and wall the transcript's; nothing new: exit 2, the file unchanged.
#   scripts/runs.sh check --log <RUNS.tsv> --root <project root> [--self <session id>] [--since <YYYY-MM-DD>]
#   scripts/runs.sh task --log <RUNS.tsv> --task <id>   read-only (#381, start-worker's gate): one line `<worker rounds> <spent>`,
#                   the distinct starts of that exact id's worker rows (one without a start counts alone; a later round's row adds none); spent, two decimals, the cost cells' leading numbers of the task's rows (before the first dot),
#                   and (#866) the own_cost of a row whose cost cell is `in <parent>`, found as add finds it; never a sub-contract's (`<n>.<k>`: the lead's session holds it)
# add appends exactly one row (CORE 7) and prints it. Its cells follow the file's header (a first line whose
# fields include `date` and `role`; a column it does not name stays empty, the names it lacks follow in CORE
# 7's order), else CORE 7's order: date task role kind model effort estimate tokens cost result start wall
# active wait estimate_time. tokens, cost, start, wall and active come from `scripts/session-tokens <id>`
# (its total line, its cost line's number, its time line's start= wall= active=), never typed by hand; no
# cost line leaves the cell empty (a note on stderr). An assistant's row (role assistant) and a coordinator's
# (role coordinator, #389: a row per day, --task -) get the cost the session spent since its previous row: the
# session's priced total (#624: session-tokens' `priced` line at prices.txt next to the log - the cost line reads low when
# a process ended without a stop; no prices.txt, or a model not in it: the cost line, and a line `runs:` says why) less
# the earlier rows' of the same task column, role and start (CORE 7). With --in: tokens = --tokens, cost `in <parent>`,
# start, wall and active empty. wait stays empty (task rows: run-stats --task ... --append); date: --date,
# else today (UTC). Result words: approved done pass `rework <n>` escalated failed dropped (stopped without a
# result) ready. The file keeps its BOM and its line ends (a CRLF file gets a CRLF row); a last line
# without its end gets one first. Refused, the file unchanged: another result word (the line says which word fits) or a cell with a tab or
# a line break (exit 2); a missing argument or value, named in one line `runs:` (#884, exit 2); no transcript for --session (exit 1); a run log that is no file or cannot be read
# or written (exit 1, a line `runs:`, no row printed); a row already there with the same start and role
# (exit 1) - except roles assistant and coordinator, whose rows share their session's start, and --later-round.
# check lists the project's finished sessions (`claude agents --json --all`: the process ended - state
# done, stopped or failed and no status field; a status idle, a worker waiting between rounds, or busy is
# not finished: its row is written when it is stopped) whose start has no row: one line
# `MISSING <short id> <name> <start>` each, else
# `ALL LOGGED`. A session is the project's when its folder is the root or inside it, or a root of the
# root's repository's worktrees (`git worktree list`) or inside one, compared as paths (CORE 1.17). Never
# listed: --self (by its session id or short id; the coordinator's own runs get a row per day), a name
# starting `assistant:` (rows per day, CORE 7), a session without a transcript (no row can be written).
# Its start: the session-tokens time line's start=; logged = a row's start cell equals it. --since: only
# sessions started on that date or later. check only reads - a log it cannot read is exit 1, never read
# as empty: it writes only its own temp folder (claude's output, removed at its end), touches no
# session, and runs nothing but claude agents --json --all, git worktree list and session-tokens.
# check --self <id> (#883) then names that session's subagents no row covers: <config>/projects/<any folder>/<self>/subagents/agent-<id>.jsonl (a short --self: the
# folder whose name starts with it). Start = the first record's timestamp cut to the second (none: `-`); type = `agentType` of the sibling agent-<id>.meta.json (`-`
# without one; `isBuiltIn` true is never listed). Per start second each row whose cost cell starts `in ` covers one agent; a row without a start covers none. Newest
# first, at most 10: `MISSING-AGENT <agent id> <type> <start>`, then `MISSING-AGENT <n> more, the oldest <start> (--since <its date> lists from a date)`; with --since
# every one from that date. No word of a prompt is printed. `ALL LOGGED` only when no session and no agent is missing; no --self or no such folder: as before.
# Exit 0 (check: also when it lists some), 1 as above or when claude agents fails, 2 on a usage error.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
usage() { sed -n '2,56s/^# \{0,1\}//p' "$0" >&2; exit 2; }
die() { echo "runs: $2" >&2; exit "$1"; }
[ $# -ge 1 ] || usage
cmd="$1"; shift
case "$cmd" in add|check|task) ;; *) usage ;; esac
log="" session="" task="" role="" kind="" model="" effort="" est="" estt="" result="" date="" in="" tokens=""
root="" self="" since="" agent="" findings="" later="" nov=""
seen=""
while [ $# -gt 0 ]; do
  [ "$1" = --later-round ] && { later=1; seen="$seen $1"; shift; continue; }   # a switch, no value
  [ $# -ge 2 ] || { [ "$cmd" = add ] || usage; nov="$1"; set -- "$1" ""; }   # #884: add names it, below (an unknown one: the usage)
  case "$1" in
    --log) log="$2" ;; --session) session="$2" ;; --task) task="$2" ;; --role) role="$2" ;; --kind) kind="$2" ;;
    --model) model="$2" ;; --effort) effort="$2" ;; --estimate) est="$2" ;; --estimate-time) estt="$2" ;;
    --result) result="$2" ;; --date) date="$2" ;; --in) in="$2" ;; --tokens) tokens="$2" ;;
    --root) root="$2" ;; --self) self="$2" ;; --since) since="$2" ;; --agent) agent="$2" ;; --findings) findings="$2" ;;
    *) usage ;;
  esac
  [ -z "$nov" ] || die 2 "$nov is given without its value"
  seen="$seen $1"; shift 2
done
[ -n "$log" ] || usage
TAB="$(printf '\t')"; CR="$(printf '\r')"
NAMES="date task role kind model effort estimate tokens cost result start wall active wait estimate_time"
# plain <file>: its lines without the BOM and the CRs (bytes as they are: C locale, a BOM is three bytes)
plain() { LC_ALL=C awk '{ if (NR == 1 && substr($0, 1, 3) == "\357\273\277") $0 = substr($0, 4); sub(/\r$/, ""); print }' "$1"; }
# header <file>: the header's names, one per line, when its first line is one; else none
header() { plain "$1" | LC_ALL=C awk -F'\t' '
  NR == 1 { h = 0; for (i = 1; i <= NF; i++) if ($i == "date" || $i == "role") h++
    if (h >= 2) for (i = 1; i <= NF; i++) print $i; exit }'; }
# cols <file>: the column names in the file's order (its header, then the CORE 7 names it lacks, as add
# writes them; else CORE 7's), space-separated
cols() { local h; h="$(header "$1")"; if [ -n "$h" ]; then printf '%s\n' "$h" | awk -v nn="$NAMES" '{ s[$0] = 1; printf "%s ", $0 }
  END { m = split(nn, d, " "); for (i = 1; i <= m; i++) if (!(d[i] in s)) printf "%s ", d[i] }'; else printf '%s' "$NAMES"; fi; }
# rowsof <file>: the data rows as they are (the header, comments and empty lines left out)
rowsof() { plain "$1" | LC_ALL=C awk -F'\t' '
  NR == 1 { h = 0; for (i = 1; i <= NF; i++) if ($i == "date" || $i == "role") h++; if (h >= 2) next }
  /^#/ || /^$/ { next } { print }'; }
# canread <file>: a file that can be read, else exit 1 (a directory, a missing file, one held open without
# sharing: never read as empty)
canread() { [ -f "$1" ] || die 1 "no run log at $1 (no such file)"
  { : < "$1"; } 2>/dev/null && cat "$1" > /dev/null 2>&1 || die 1 "cannot read the run log $1"; }
# colno <cols> <name>: its field number, 0 when absent
colno() { printf '%s\n' "$1" | tr ' ' '\n' | awk -v n="$2" 'NF { i++; if ($0 == n) { print i; f = 1; exit } } END { if (!f) print 0 }'; }

if [ "$cmd" = add ]; then
  for o in $seen; do case "$o" in --root|--self|--since) usage ;; esac; done
  mi=""; for p in "task=$task" "role=$role" "kind=$kind" "model=$model" "effort=$effort" "estimate=$est" "estimate-time=$estt" "result=$result"; do
    [ -n "${p#*=}" ] || mi="$mi --${p%%=*}"; done   # #884: what is missing is named, not the whole usage
  case "$mi" in "") ;; *" "*" "*) die 2 "missing:$mi" ;; *) die 2 "${mi# } is missing" ;; esac
  [ -z "$agent" ] || [ -n "$in" ] || usage
  [ -z "$later" ] || { [ -z "$in" ] && [ "$role" != assistant ] && [ "$role" != coordinator ]; } || usage
  [ -z "$findings" ] || printf '%s\n' "$findings" | grep -Eqx 'Fix now: blocker=[0-9]+ major=[0-9]+ minor=[0-9]+ nit=[0-9]+' ||
    die 2 "--findings is one line: Fix now: blocker=<n> major=<n> minor=<n> nit=<n>"
  if [ -n "$session" ]; then [ -z "$in$tokens" ] || usage
  else [ -n "$in$tokens" ] || die 2 "neither --session <id> (a session's row) nor --in <parent> --tokens <n> (a subagent's row) is given"
       [ -n "$in" ] && [ -n "$tokens" ] || usage
       printf '%s' "$tokens" | grep -Eq '^[0-9]+$' || die 2 "--tokens must be a number: $tokens"; fi
  printf '%s\n' "$result" | grep -Eqx 'approved|done|pass|rework [0-9]+|escalated|failed|dropped|ready' ||
    die 2 "result '$result' is not one of: approved done pass 'rework <n>' escalated failed dropped ready; a verdict that asks for changes is 'rework <n>', stopped by a limit with nothing pushed is failed, its head pushed but no report is ready"
  [ -n "$date" ] || date="$(date -u +%Y-%m-%d)"
  printf '%s\n' "$date" | grep -Eqx '[0-9]{4}-[0-9]{2}-[0-9]{2}' || die 2 "--date must be YYYY-MM-DD: $date"
  for v in "$task" "$role" "$kind" "$model" "$effort" "$est" "$estt" "$date" "$in" "$session" "$agent"; do
    case "$v" in *"$TAB"*|*"$CR"*|*'
'*) die 2 "a cell may not hold a tab or a line break" ;; esac
  done
  canread "$log"
  # opened for appending, nothing written: a read-only file or one held open without sharing fails here
  { : >> "$log"; } 2>/dev/null && [ -w "$log" ] || die 1 "cannot write the run log $log"
  cost="" start="" wall="" active="" own="" machine=""
  if [ -n "$session" ]; then
    pf="" why="" st=""   # #624: a coordinator's and an assistant's row rest on the priced total, at prices.txt next to the log
    case "$role" in assistant|coordinator) pf="$(dirname "$log")/prices.txt"; [ -f "$pf" ] || { pf=""; why="no prices.txt next to the run log"; } ;; esac
    [ -z "$pf" ] || st="$(bash "$here/session-tokens.sh" "$session" --prices "$pf" 2>/dev/null | tr -d '\r')"
    [ -n "$st" ] || st="$(bash "$here/session-tokens.sh" "$session" | tr -d '\r')" || die 1 "no transcript for session $session (session-tokens failed)"
    tokens="$(printf '%s\n' "$st" | awk '$1 == "total" { print $2; exit }')"
    tl="$(printf '%s\n' "$st" | awk '$1 == "time" { print; exit }')"
    [ -n "$tokens" ] && [ -n "$tl" ] || die 1 "no transcript for session $session (no total or time line)"
    cost="$(printf '%s\n' "$st" | awk '$1 == "cost" { v = $2; sub(/^\$/, "", v); print v; exit }')"
    if [ -n "$pf" ]; then
      pr="$(printf '%s\n' "$st" | awk '$1 == "priced" { print substr($2, 2); exit }')"
      un="$(printf '%s\n' "$st" | awk '$1 == "context" { u = $0; if (sub(/^.* unpriced=/, "", u)) print u + 0; exit }')"
      if [ -z "$pr" ]; then why="session-tokens printed no priced line with prices.txt"
      elif [ "${un:-0}" != 0 ]; then why="$un requests of a model not in prices.txt"; else cost="$pr"; fi
    fi
    [ -z "$why" ] || echo "runs: $why; the cost cell rests on the cost line, not the priced total" >&2
    kv() { printf '%s\n' "$tl" | awk -v w="$1" '{ for (i = 2; i <= NF; i++) { n = index($i, "="); if (substr($i, 1, n - 1) == w) { v = substr($i, n + 1); sub(/m$/, "", v); print v } } }'; }
    start="$(kv start)"; wall="$(kv wall)"; active="$(kv active)"
    c="$(cols "$log")"; ns="$(colno "$c" start)"; nr="$(colno "$c" role)"; nc="$(colno "$c" cost)"; nt="$(colno "$c" task)"
    if [ -n "$later" ]; then   # #806: the session's numbers less the earlier rows' of this start and role, which must be this task's
      lr="$( [ "$ns" -gt 0 ] && [ "$nr" -gt 0 ] && rowsof "$log" | LC_ALL=C awk -F'\t' -v s="$ns" -v r="$nr" -v t="$nt" -v c="$nc" \
        -v k="$(colno "$c" tokens)" -v a="$(colno "$c" active)" -v S="$start" -v R="$role" -v T="$task" -v C="$cost" -v K="$tokens" -v A="$active" '
        function lead(v) { if (!match(v, /^\$?[0-9]+(\.[0-9]+)?/)) return 0; v = substr(v, RSTART, RLENGTH); sub(/^\$/, "", v); return v + 0 }
        function left(x, p) { x -= p; return x < 0 ? 0 : x }
        $s == S && $r == R { n++; if (t && $t != T) o = $t; pc += lead(c ? $c : ""); pk += lead(k ? $k : ""); pa += lead(a ? $a : "") }
        END { if (o != "") print "other", o; else if (n) printf "ok %s %d %s\n", (C == "" ? "-" : sprintf("%.4f", left(C, pc) + 1e-12)), left(K, pk), left(A, pa) }')"
      case "$lr" in
        ok\ *) set -- $lr; [ "$2" = - ] || cost="$2"; tokens="$3"; active="$4" ;;
        other\ *) die 2 "--later-round: the earlier rows of session start $start and role $role are task ${lr#other }, not $task" ;;
        *) die 2 "--later-round: no row for session start $start and role $role in $log to follow" ;;
      esac
    elif [ "$role" != assistant ] && [ "$role" != coordinator ]; then
      [ "$ns" -gt 0 ] && [ "$nr" -gt 0 ] && rowsof "$log" | awk -F'\t' -v s="$ns" -v r="$nr" -v S="$start" -v R="$role" \
        '$s == S && $r == R { f = 1 } END { exit !f }' &&
        die 1 "a row for session start $start and role $role is already in $log"
    elif [ -n "$cost" ] && [ "$ns" -gt 0 ] && [ "$nc" -gt 0 ] && [ "$nt" -gt 0 ]; then
      # the cost since this session's previous row of the role: less the earlier rows' of its name and this start
      cost="$(rowsof "$log" | awk -F'\t' -v s="$ns" -v r="$nr" -v c="$nc" -v t="$nt" -v S="$start" -v T="$task" -v R="$role" -v C="$cost" '
        $s == S && $t == T && $r == R { v = $c; if (match(v, /^\$?[0-9]+(\.[0-9]+)?/)) { v = substr(v, RSTART, RLENGTH); sub(/^\$/, "", v); p += v } }
        END { x = C - p; if (x < 0) x = 0; printf "%.4f\n", x + 1e-12 }')"
    fi
    [ -n "$cost" ] || echo "runs: session-tokens printed no cost line for $session; the cost cell is left empty" >&2
  else
    cost="in $in"
    if [ -n "$agent" ]; then
      pf="$(dirname "$log")/prices.txt"
      if [ -f "$pf" ]; then st="$(bash "$here/session-tokens.sh" "$agent" --prices "$pf" 2>/dev/null | tr -d '\r')"; else st="$(bash "$here/session-tokens.sh" "$agent" 2>/dev/null | tr -d '\r')"; fi
      tl="$(printf '%s\n' "$st" | awk '$1 == "time" { print; exit }')"; tk="$(printf '%s\n' "$st" | awk '$1 == "total" { print $2; exit }')"
      if [ -n "$tl" ] && [ -n "$tk" ]; then
        tokens="$tk"; kv() { printf '%s\n' "$tl" | awk -v w="$1" '{ for (i = 2; i <= NF; i++) { n = index($i, "="); if (substr($i, 1, n - 1) == w) { v = substr($i, n + 1); sub(/m$/, "", v); print v } } }'; }
        start="$(kv start)"; wall="$(kv wall)"; active="$(kv active)"
        case "$(uname -s)" in Darwin) machine=macos ;; Linux) machine=linux ;; *) machine=windows ;; esac
        own="$(printf '%s\n' "$st" | LC_ALL=C awk '$1 == "context" { for (i = 2; i <= NF; i++) { if ($i ~ /^unpriced=/) u = substr($i, 10) + 0; else if (n = index($i, "/$")) { s += substr($i, n + 2); h = 1 } } }
          END { if (h && !u) printf "%.4f\n", s + 1e-12 }')"
        # #863: a resumed agent's later round - less the earlier rows of this start, task and role (another agent can share the second) whose cost is `in ...`; own_cost by the header, else the cell after the columns
        c="$(cols "$log")"; ns="$(colno "$c" start)"; no="$(colno "$c" own_cost)"; [ "$no" != 0 ] || no="$(( $(printf '%s\n' "$c" | wc -w) + 1 ))"
        er="$( [ "$ns" -gt 0 ] && rowsof "$log" | LC_ALL=C awk -F'\t' -v s="$ns" -v c="$(colno "$c" cost)" -v k="$(colno "$c" tokens)" -v a="$(colno "$c" active)" \
          -v o="$no" -v t="$(colno "$c" task)" -v r="$(colno "$c" role)" -v S="$start" -v T="$task" -v R="$role" -v K="$tokens" -v A="$active" -v O="$own" '
          function lead(v) { if (!match(v, /^\$?[0-9]+(\.[0-9]+)?/)) return 0; v = substr(v, RSTART, RLENGTH); sub(/^\$/, "", v); return v + 0 }
          function left(x, p) { x -= p; return x < 0 ? 0 : x }
          c && t && r && $s == S && $t == T && $r == R && $c ~ /^in / { n++; pk += lead(k ? $k : ""); pa += lead(a ? $a : ""); po += lead($o) }
          END { if (n) printf "%d %d %s %s\n", n, left(K, pk), left(A, pa), (O == "" ? "-" : sprintf("%.4f", left(O, po) + 1e-12)) }')"
        if [ -n "$er" ]; then set -- $er
          [ "$2" != 0 ] || die 2 "--agent: no record in the transcript of subagent $agent since the $1 earlier rows of start $start, task $task and role $role in $log"
          tokens="$2"; active="$3"; [ "$4" = - ] || own="$4"; fi
      else echo "runs: cannot read the transcript of subagent $agent; its row stays in $in" >&2; fi
    fi
  fi
  c="$(cols "$log")"
  row="$(printf '%s\n' "date=$date" "task=$task" "role=$role" "kind=$kind" "model=$model" "effort=$effort" "estimate=$est" \
    "tokens=$tokens" "cost=$cost" "result=$result" "start=$start" "wall=$wall" "active=$active" "wait=" "estimate_time=$estt" \
    "own_cost=$own" "machine=$machine" "fix_now=$findings" |
    LC_ALL=C awk -v hd="$c" -v nn="$NAMES" '
    { i = index($0, "="); V[substr($0, 1, i - 1)] = substr($0, i + 1) }
    END { nh = split(hd, h, " "); m = split(nn, d, " "); o = ""
      for (i = 1; i <= nh; i++) { v = ""; if ((h[i] in V) && !(h[i] in u)) { v = V[h[i]]; u[h[i]] = 1 }; o = o (i > 1 ? "\t" : "") v }
      for (i = 1; i <= m; i++) if (!(d[i] in u)) o = o (o == "" && nh == 0 ? "" : "\t") V[d[i]]
      x = split("own_cost machine fix_now", z, " "); t = ""; for (i = 1; i <= x; i++) if (!(z[i] in u)) t = t "\t" V[z[i]]
      sub(/\t+$/, "", t); print o t }')"
  nl='
'; [ "$(tr -cd '\r' < "$log" | wc -c | tr -d ' ')" = 0 ] || nl="$CR$nl"   # not grep: Git Bash's drops CRs
  pre=""; if [ -s "$log" ] && [ "$(tail -c 1 "$log" | wc -l | tr -d ' ')" = 0 ]; then pre="$nl"; fi
  { printf '%s%s%s' "$pre" "$row" "$nl" >> "$log"; } 2>/dev/null || die 1 "cannot write the run log $log"
  printf '%s\n' "$row"
  exit 0
fi

if [ "$cmd" = task ]; then
  for o in $seen; do case "$o" in --log|--task) ;; *) usage ;; esac; done
  [ -n "$task" ] || usage
  canread "$log"; c="$(cols "$log")"; no="$(colno "$c" own_cost)"; [ "$no" != 0 ] || no="$(( $(printf '%s\n' "$c" | wc -w) + 1 ))"
  rowsof "$log" | LC_ALL=C awk -F'\t' -v t="$(colno "$c" task)" -v r="$(colno "$c" role)" -v c="$(colno "$c" cost)" -v st="$(colno "$c" start)" -v T="$task" -v o="$no" '
    BEGIN { T = T ""; P = T; sub(/\..*/, "", P); N = "^\\$?[0-9]+(\\.[0-9]+)?" }
    t { id = $t ""; if (r && id == T && $r == "worker" && !(st && $st != "" && ($st in seen))) { w++; if (st) seen[$st] }; d = index(id, "."); sub(/\..*/, "", id); v = c ? $c : ""
      if (id != P) next   # #866: a row whose cost is `in <parent>` adds its own_cost; never one of a sub-contract, which the session of the lead holds
      if (!match(v, N)) { if (d || v !~ /^in / || !match($o, N)) next; v = $o }
      v = substr(v, RSTART, RLENGTH); sub(/^\$/, "", v); s += v }
    END { printf "%d %.2f\n", w, s + 1e-9 }'
  exit 0
fi

# check
for o in $seen; do case "$o" in --log|--root|--self|--since) ;; *) usage ;; esac; done
[ -n "$root" ] || usage
[ -z "$since" ] || printf '%s\n' "$since" | grep -Eqx '[0-9]{4}-[0-9]{2}-[0-9]{2}' || die 2 "--since must be YYYY-MM-DD: $since"
canread "$log"
# canon <path>: the path to compare - its real folder when it exists, forward slashes, no trailing slash,
# a drive letter in lower case (C:\x and C:/x the same)
canon() { local p="$1" r
  if [ -d "$p" ] && r="$(cd "$p" 2>/dev/null && pwd -P)"; then p="$r"
    command -v cygpath >/dev/null 2>&1 && p="$(cygpath -m "$p")"; fi
  printf '%s\n' "$p" | sed 's|\\|/|g; s|/*$||' | awk '{ if ($0 ~ /^[A-Za-z]:/) $0 = tolower(substr($0, 1, 1)) substr($0, 2); print }'; }
roots="$(canon "$root")"
wl="$(git -C "$root" worktree list --porcelain 2>/dev/null | tr -d '\r' | sed -n 's/^worktree //p')"
while IFS= read -r w; do [ -n "$w" ] && roots="$roots
$(canon "$w")"; done <<EOF
$wl
EOF
tdir="$(mktemp -d "${TMPDIR:-/tmp}/runs.XXXXXX")" || die 1 "no temp folder for claude's output"
trap 'rm -f "$tdir/out" "$tdir/err"; rmdir "$tdir" 2>/dev/null' EXIT
claude agents --json --all > "$tdir/out" 2> "$tdir/err" < /dev/null; rc=$?
if [ "$rc" != 0 ] || ! grep -q '\[' "$tdir/out"; then
  e="$(sed -n '/./{p;q;}' "$tdir/err")"; die 1 "claude agents --json --all failed (exit $rc)${e:+: $e}"
fi
# the finished sessions: `<id> TAB <sessionId> TAB <cwd> TAB <name>`, read by agents-list.sh (#706: its rows are
# id sessionId status state name cwd kind, `-` for an absent field, here turned back into an empty one)
rows="$(bash "$here/agents-list.sh" --from "$tdir/out" 2>/dev/null)" || die 1 "claude agents --json --all printed no JSON list"
fin="$(printf '%s\n' "$rows" | awk -F'\t' '{ for (i = 1; i <= 7; i++) if ($i == "-") $i = "" }
  $1 != "" && $3 == "" && ($4 == "done" || $4 == "stopped" || $4 == "failed") { print $1 "\t" $2 "\t" $6 "\t" $5 }')"
starts="$(rowsof "$log" | awk -F'\t' -v s="$(colno "$(cols "$log")" start)" 's > 0 && $s != "" { print $s }')"
missing=""
while IFS="$TAB" read -r id sid cwd name; do
  [ -n "$id" ] || continue
  [ -n "$self" ] && { [ "$self" = "$id" ] || [ "$self" = "$sid" ]; } && continue
  case "$name" in assistant:*) continue ;; esac
  p="$(canon "$cwd")"; inside=0
  while IFS= read -r r; do [ -n "$r" ] || continue
    case "$p" in "$r"|"$r"/*) inside=1; break ;; esac
    if [ "${r#[a-z]:}" != "$r" ]; then   # a Windows path: no case
      lp="$(printf '%s' "$p" | tr A-Z a-z)"; lr="$(printf '%s' "$r" | tr A-Z a-z)"
      case "$lp" in "$lr"|"$lr"/*) inside=1; break ;; esac
    fi
  done <<EOF
$roots
EOF
  [ "$inside" = 1 ] || continue
  start="$(bash "$here/session-tokens.sh" "${sid:-$id}" 2>/dev/null | tr -d '\r' |
    awk '$1 == "time" { for (i = 2; i <= NF; i++) if (substr($i, 1, 6) == "start=") print substr($i, 7) }')"
  [ -n "$start" ] || continue
  [ -z "$since" ] || [ ! "${start%%T*}" \< "$since" ] || continue
  printf '%s\n' "$starts" | grep -qxF -- "$start" && continue
  missing="$missing
MISSING $id $name $start"
done <<EOF
$fin
EOF
# #883: --self's subagents with no row. One awk pass reads the first line of every transcript and its meta, never a process per file. A row whose cost
# cell starts `in ` covers one agent of its start second, whatever parent it names; an agent without a start is covered by none and sorts last
[ -z "$self" ] || set -- "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$self"*/subagents/agent-*.jsonl
if [ -n "$self" ] && [ -e "$1" ]; then c="$(cols "$log")"
  ag="$( { rowsof "$log" | awk -F'\t' -v s="$(colno "$c" start)" -v c="$(colno "$c" cost)" 's && c && $s != "" && $c ~ /^in / { print "\t" $s }'; printf '%s\n' "$@"; } |
    LC_ALL=C awk -v S="$since" '
    /^\t/ { k[substr($0, 2)]++; next }
    { f = $0; l = j = ""; getline l < f; close(f); m = f; sub(/jsonl$/, "meta.json", m); while ((getline x < m) > 0) j = j x; close(m)
      if (j ~ /"isBuiltIn": *true/) next   # a helper of Claude Code itself: no run of a role
      t = s = "-"; if (match(j, /"agentType": *"[^"]+"/)) { t = substr(j, RSTART, RLENGTH - 1); sub(/.*"/, "", t) }
      if (match(l, /"timestamp": *"[0-9]+-[0-9]+-[0-9]+T[0-9]+:[0-9]+:[0-9]+/)) s = substr(l, RSTART + RLENGTH - 19, 19) "Z"
      if (s != "-" && (k[s]-- > 0 || substr(s, 1, 10) < S)) next
      sub(/.*\/agent-/, "", f); sub(/\.jsonl$/, "", f); print s "\t" f "\t" t }' | LC_ALL=C sort -r | awk -F'\t' -v S="$since" '
    S != "" || NR <= 10 { print "MISSING-AGENT", $2, $3, $1; next } { n++; if ($1 != "-") o = $1 }
    END { if (n) print "MISSING-AGENT " n " more, the oldest " (o == "" ? "-" : o) " (--since " (o == "" ? "<YYYY-MM-DD>" : substr(o, 1, 10)) " lists from a date)" }')"
  missing="$missing${ag:+
$ag}"
fi
if [ -n "$missing" ]; then printf '%s\n' "$missing" | sed '/^$/d'; else echo "ALL LOGGED"; fi
exit 0
