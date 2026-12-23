#!/usr/bin/env bash
# Watch the sessions a report is awaited from, in place of subscribing to their idle notices (#342): run
# as one background command, it polls `claude agents --json --all` and ends - waking its caller once -
# only when a listed session stopped, vanished, went quiet, blocked on a prompt (BLOCKED) or ran long (LONG) without its report.
#   scripts/watch-sessions.sh --list <file> [--list <file> ...] [--interval <s>] [--quiet-minutes <m>] [--quiet-seconds <s>]
#                             [--long-minutes <m>] [--long-seconds <s>] [--empty-minutes <m>] [--empty-seconds <s>]
#                             [--agents-timeout <s>] [--once]
# The list file: one awaited session per line, its short id (`id` in claude agents --json) or its whole
# name; blank lines and comments ignored - a comment is a line whose first non-blank `#` is followed by a
# blank or the line's end (`#12 worker: Fix` is a name); a UTF-8 BOM at its start is not part of the
# first line. A line may end with its own quiet limit, ` @<n>` minutes (` @<n>s`: seconds), in place of
# the global one (e.g. a lead waiting for its workers: `<id> @120`), and then its cost limit, ` $<limit>` (dollars at
# API list price, decimals allowed: `<id> $1.77`, `<id> @120 $3`; #831); the entry is the line without those
# ends (a name may hold blanks). An entry matches a session by the whole id or the whole name, never a
# part of it; a name several sessions have: the one at work, else a quiet one, else a stopped one. The
# file is read again on every poll (it is edited while the watcher runs). --list may repeat (#861): the watched sessions are every file's, a missing or empty file adding none.
# States, as measured: the listing gives `state`, and `status` (busy / idle) only while the session's
# process lives - a live session between turns is `done` + `idle`, an exited one `done` with no status.
# State working or status busy = at work, nothing printed; state stopped / failed (any status), or done
# with no status = STOPPED; state blocked (a permission prompt; any status but busy) = BLOCKED on the first poll
# that sees it, once per stretch (#574), then quiet; done + idle and any other state (idle, waiting - a permission
# prompt or a limit), with or without a status = quiet: QUIET once it stayed quiet for its limit
# (--quiet-minutes, default 20; --quiet-seconds in its place, for tests; or the line's own), counted by
# the watcher from the first poll that saw it quiet and started again after a poll that saw it at work.
# State working, its transcript (<config>/projects/<cwd, all but A-Za-z0-9 as ->/<sessionId>.jsonl) unchanged for its limit
# (--long-minutes, default 45; --long-seconds, for tests; or the line's own) = LONG, once per stretch; no transcript, no LONG.
# At work (working or busy) with a cost limit on its line: its cost - session-tokens.sh --cost-only <sessionId>, the status
# line's file <config>/coordinator/sessions/<sessionId>.json - at or above the limit = OVER, once per session and limit (a
# raised limit arms it again); the coordinator stops the worker or raises the limit. No status file (the status line declined,
# INIT question 9): no OVER, one WARN line on stderr per session in a run. No limit on the line: nothing of this.
# Output (stdout): the findings of one poll, one line each, then the end -
#   STOPPED <id> <name> | GONE <entry> (claude does not list it) | QUIET <id> <name> <minutes> | LONG <id> <name> <minutes>
#   | BLOCKED <id> <name> | OVER <id> <name> $<cost> of $<limit>
#   EMPTY: the list file (several: every one) is missing or holds no session at the start (nothing to watch: it does not run), or it went
#   empty and stayed so --empty-minutes (default 30; --empty-seconds for tests), read every poll, claude not called (#471)
# One per list (#528): with entries, a watcher (not --once) writes its token to <temp>/watch-sessions-own/<the list's
# full path (several: the set's, sorted, a line each; a missing folder's as given), all but A-Za-z0-9 as ->, past 200 characters set-<cksum>-<bytes> (#875); it ends without a line on another token there (a newer one) or CLAUDE_PID gone. A token that cannot be written: one `watch-sessions: WARN` line on stderr, the watch goes on.
#   ERROR <first line of claude's stderr, or the timeout>: claude agents failed on two polls in a row
#   (one failure is retried on the next poll; with --once there is no next poll)
# --interval: seconds between polls (default 120). --agents-timeout: seconds one claude agents call may
# take (default 60); past it the one claude process the watcher started is killed - nothing under it,
# nothing else - and the poll failed. --once: one poll, then the end (tests, a manual check).
# Exit codes: 0 a finding, EMPTY, or --once with nothing found (nothing printed); 1 ERROR; 2 usage error.
# Its files, in the temp folder: watch-sessions-long/<sessionId> (LONG's last time), watch-sessions-blocked/<sessionId>
# (BLOCKED printed for this stretch; removed when the session is seen at work), watch-sessions-over/<sessionId> (the limit OVER
# last printed) and one folder per call (mktemp -d) holding claude's stdout and stderr - read
# from files, not a pipe, so a process left under a killed claude cannot hang the watcher - removed as
# soon as it is read and on every way out. It never stops, messages or changes a session (the
# implementation on every OS; watch-sessions.ps1 is a thin shim over it).
set -u
here="$(cd "$(dirname "$0")" && pwd)"   # agents-list.sh beside it reads the listing (#706)

lists=() interval=120 qmin=20 qsec="" lmin=45 lsec="" emin=30 esec="" atimeout=60 once=0
usage="usage: --list <file> [--list <file> ...] [--interval <s>] [--quiet-minutes <m>] [--quiet-seconds <s>] [--long-minutes <m>] [--long-seconds <s>] [--empty-minutes <m>] [--empty-seconds <s>] [--agents-timeout <s>] [--once]"
need() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "missing value for $1; $usage" >&2; exit 2; }
         case "$2" in -*) echo "missing value for $1 (got the flag $2); $usage" >&2; exit 2 ;; esac; }
num() { need "$@"; case "$2" in *[!0-9]*) echo "$1 takes a whole number (got $2); $usage" >&2; exit 2 ;; esac; }
while [ $# -gt 0 ]; do
  case "$1" in
    --list) need "$@"; lists+=("$2"); shift 2 ;;
    --interval) num "$@"; interval="$2"; shift 2 ;;
    --quiet-minutes) num "$@"; qmin="$2"; shift 2 ;;
    --quiet-seconds) num "$@"; qsec="$2"; shift 2 ;;
    --long-minutes) num "$@"; lmin="$2"; shift 2 ;;
    --long-seconds) num "$@"; lsec="$2"; shift 2 ;;
    --empty-minutes) num "$@"; emin="$2"; shift 2 ;;
    --empty-seconds) num "$@"; esec="$2"; shift 2 ;;
    --agents-timeout) num "$@"; atimeout="$2"; shift 2 ;;
    --once) once=1; shift ;;
    -h|--help) sed -n '2,49s/^# \{0,1\}//p' "$0"; exit 2 ;;
    *) echo "unknown argument: $1; $usage" >&2; exit 2 ;;
  esac
done
[ ${#lists[@]} -gt 0 ] || { echo "$usage" >&2; exit 2; }
[ "$atimeout" -gt 0 ] || { echo "--agents-timeout must be above 0; $usage" >&2; exit 2; }
limit=$((qmin * 60)); [ -n "$qsec" ] && limit=$qsec
llimit=$((lmin * 60)); [ -n "$lsec" ] && llimit=$lsec
elimit=$((emin * 60)); [ -n "$esec" ] && elimit=$esec
tab="$(printf '\t')" nl='
'

# entries: the list files' sessions (#861: every --list in turn), one a line as `<own limit in seconds, or empty> TAB <entry>`, the
# blanks around each trimmed (bytes as they are: C locale, so a BOM is three bytes)
entries() { local list; for list in "${lists[@]}"; do
  [ -f "$list" ] || continue
  LC_ALL=C awk 'NR == 1 && substr($0, 1, 3) == "\357\273\277" { $0 = substr($0, 4) }
    { sub(/\r$/, ""); sub(/^[ \t]+/, ""); sub(/[ \t]+$/, "") }
    $0 == "" || /^#([ \t]|$)/ { next }
    { l = ""; c = ""
      if (match($0, /[ \t]+[$]([0-9]+[.]?[0-9]*|[.][0-9]+)$/)) { c = substr($0, RSTART); $0 = substr($0, 1, RSTART - 1); sub(/^[ \t]+[$]/, "", c) }
      if (match($0, /[ \t]+@[0-9]+s?$/)) {
        t = substr($0, RSTART); $0 = substr($0, 1, RSTART - 1); sub(/^[ \t]+@/, "", t)
        if (t ~ /s$/) l = substr(t, 1, length(t) - 1) + 0; else l = t * 60 }
      print l "\t" c "\t" $0 }' "$list"; done
}
# over: OVER (#831, the header) for the session at work in id, nm, w whose line's cost limit (clim) its cost reaches - the
# status file's, through session-tokens --cost-only (the one place cost is read); once per session and limit (a file
# holding the limit OVER last printed); no cost: one WARN on stderr per session in this run
warned=""
over() { local s="${w##*[/:]}" c k="${TMPDIR:-/tmp}/watch-sessions-over/${w##*[/:]}"
  c="$(bash "$here/session-tokens.sh" --cost-only "$s" 2>/dev/null | tr -d '\r' | sed -n 's/^cost.[$]//p')"
  if [ -z "$c" ]; then case " $warned " in *" $s "*) ;; *) warned="$warned $s"
    echo "WARN: no cost for $id $nm (no status file $s.json - OVER needs the status line), its \$$clim not watched" >&2 ;; esac; return 0; fi
  LC_ALL=C awk -v c="$c" -v l="$clim" 'BEGIN { exit !(c + 0 >= l + 0) }' && [ "$(cat "$k" 2>/dev/null)" != "$clim" ] || return 0
  found="${found}OVER $id $nm \$$c of \$$clim$nl"; { mkdir -p "${k%/*}" && echo "$clim" > "$k"; } 2>/dev/null; }
# The one place the watcher writes: a fresh temp folder per call, for claude's stdout and stderr (a pipe
# would stay open while anything under a killed claude still holds it, and the watcher would hang on it);
# read once the call ends or is killed, and removed at once - on every way out too (the trap)
tdir=""
cleanup() { [ -n "$tdir" ] || return 0; rm -f "$tdir/out" "$tdir/err"; rmdir "$tdir" 2>/dev/null; tdir=""; }
trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM
# agents: one poll; sets rc, json (claude's stdout) and err (the first line of its stderr, or the
# timeout). Past --agents-timeout only the claude process the watcher started ($!) is killed - nothing
# under it, nothing looked up by name or id.
agents() {
  local p t=0 timed=0
  json="" err="" rc=0
  tdir="$(mktemp -d "${TMPDIR:-/tmp}/watch-sessions.XXXXXX")" || { rc=1; err="no temp folder for claude's output"; return; }
  claude agents --json --all > "$tdir/out" 2> "$tdir/err" < /dev/null &
  p=$!
  while kill -0 "$p" 2>/dev/null; do
    if [ "$t" -ge $((atimeout * 10)) ]; then kill -9 "$p" 2>/dev/null; timed=1; break; fi
    sleep 0.1; t=$((t + 1))
  done
  wait "$p"; rc=$?
  json="$(cat "$tdir/out" 2>/dev/null)"
  err="$(sed -n '/./{p;q;}' "$tdir/err" 2>/dev/null)"
  cleanup
  if [ "$timed" = 1 ]; then
    rc=124; err="claude agents --json --all did not answer in $atimeout s"
  elif [ "$rc" = 0 ] && ! printf '%s' "$json" | grep -q '\['; then
    rc=1; err="claude agents --json --all printed no JSON list"
  fi
  [ -n "$err" ] || err="claude agents --json --all exited with $rc"
}
# sessions <json>: `<id> TAB <work|stop|block|quiet> TAB <name> TAB <key>` per session object of the list (string
# values unescaped; the class from state and status, as the header says; key = <cwd as ->/<sessionId> for state
# working, else :<sessionId>, the stretch files' name)
sessions() {
  # the rows of agents-list.sh (#706): id sessionId status state name cwd kind, `-` for an absent field
  printf '%s' "$1" | bash "$here/agents-list.sh" --from - 2>/dev/null | awk -F'\t' '{ for (i = 1; i <= 7; i++) if ($i == "-") $i = "" }
    $1 != "" { st = $4; su = $3
      if (st == "working" || su == "busy") cl = "work"
      else if (st == "stopped" || st == "failed" || (st == "done" && su == "")) cl = "stop"
      else if (st == "blocked") cl = "block"
      else cl = "quiet"
      w = $6; gsub(/[^A-Za-z0-9]/, "-", w)
      print $1 "\t" cl "\t" $5 "\t" (st == "working" ? w "/" : ":") $2 }'
}
# pick <sessions> <entry>: the session the entry names (by the whole id or the whole name), at work first
pick() {
  printf '%s\n' "$1" | E="$2" awk '{ i = index($0, "\t"); id = substr($0, 1, i - 1); r = substr($0, i + 1)
      j = index(r, "\t"); cl = substr(r, 1, j - 1); nm = substr(r, j + 1); sub(/\t.*/, "", nm)
      if (id != ENVIRON["E"] && nm != ENVIRON["E"]) next
      p = (cl == "work") ? 3 : (cl == "stop") ? 1 : 2
      if (p > best) { best = p; line = $0 } }
    END { if (best) print line }'
}
# since <entry>: when the watcher first saw it quiet (empty: not quiet on the last poll)
since() { printf '%s' "$timers" | E="$1" awk '{ i = index($0, "\t"); if (substr($0, i + 1) == ENVIRON["E"]) { print substr($0, 1, i - 1); exit } }'; }

# claim: this watcher owns the list (several: their set, whatever the order given); still: ends it, without a line, if a newer one does or its coordinator is gone
me="$$.$RANDOM.$(date +%s)" of=""
claim() { local d="${TMPDIR:-/tmp}/watch-sessions-own" p l a n
  p="$(for l in "${lists[@]}"; do if a="$(cd "$(dirname "$l")" 2>/dev/null && pwd)"; then l="$a/${l##*/}"
    else [ "${l#/}" != "$l" ] || [ "${l#[A-Za-z]:}" != "$l" ] || l="$PWD/$l"; fi   # a missing folder (#875): the path as given, not /<name> (no `case`: bash 3.2 in $())
    command -v cygpath >/dev/null 2>&1 && l="$(cygpath -m "$l")"; printf '%s\n' "$l"; done | LC_ALL=C sort -u)"
  n="$(printf '%s' "$p" | tr -c 'A-Za-z0-9' '-')"   # past 200 characters a short name (#875): a file's name holds 255, and the write failed unseen
  [ ${#n} -le 200 ] || n="set-$(printf '%s' "$p" | cksum | awk '{ print $1 "-" $2 }')"; of="$d/$n"
  { mkdir -p "$d" && echo "$me" > "$of"; } 2>/dev/null || echo "watch-sessions: WARN cannot write the token $of: a newer watcher of these lists will not end this one" >&2; }
still() { local o; o="$(cat "$of" 2>/dev/null)"; [ -z "$o" ] || [ "$o" = "$me" ] || exit 0; [ -n "${CLAUDE_PID:-}" ] || return 0
  if [ -r "/proc/$$/winpid" ]; then tasklist //FI "PID eq $CLAUDE_PID" //NH 2>/dev/null | grep -qw "$CLAUDE_PID" || exit 0
  else kill -0 "$CLAUDE_PID" 2>/dev/null || exit 0; fi; }

fails=0 timers="" seen="" e0=""
while :; do
  [ -z "$of" ] || still
  ents="$(entries)"
  if [ -z "$ents" ]; then
    [ -n "$seen" ] && [ "${e0:=$SECONDS}" ] && [ $((SECONDS - e0)) -lt "$elimit" ] || { echo EMPTY; exit 0; }
    sleep "$interval"; continue
  fi
  [ -n "$seen" ] || { seen=1; [ "$once" = 1 ] || claim; }; e0=""
  agents
  if [ "$rc" != 0 ]; then
    fails=$((fails + 1))
    if [ "$fails" -ge 2 ] || [ "$once" = 1 ]; then echo "ERROR $err"; exit 1; fi
    sleep "$interval"; continue
  fi
  fails=0
  sess="$(sessions "$json")"
  now=$SECONDS found="" quiet=""
  while IFS= read -r x; do
    lim="${x%%$tab*}"; e="${x#*$tab}"; clim="${e%%$tab*}"; e="${e#*$tab}"; [ -n "$lim" ] || lim=$limit
    m="$(pick "$sess" "$e")"
    if [ -z "$m" ]; then found="${found}GONE $e$nl"; continue; fi
    id="${m%%$tab*}"; r="${m#*$tab}"; cl="${r%%$tab*}"; nm="${r#*$tab}"; w="${nm##*$tab}"; nm="${nm%$tab*}"
    b="${TMPDIR:-/tmp}/watch-sessions-blocked/${w##*[/:]}"
    [ "$cl" = block ] && { cl=quiet; [ -f "$b" ] || { found="${found}BLOCKED $id $nm$nl"; { mkdir -p "${b%/*}" && : > "$b"; } 2>/dev/null; }; }
    case "$cl" in
      work) rm -f "$b" 2>/dev/null; [ -z "$clim" ] || over; [ "${w#:}" = "$w" ] || continue
         f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$w.jsonl"; d="${TMPDIR:-/tmp}/watch-sessions-long"; k="$d/${w##*/}"
         t="$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null)"; [ -n "$t" ] || continue
         a=$(($(date +%s) - t)); o="${x%%$tab*}"
         [ "$a" -ge "${o:-$llimit}" ] && [ "$t" != "$(cat "$k" 2>/dev/null)" ] || continue
         found="${found}LONG $id $nm $((a / 60))$nl"; { mkdir -p "$d" && echo "$t" > "$k"; } 2>/dev/null ;;
      stop) found="${found}STOPPED $id $nm$nl" ;;
      *) t0="$(since "$e")"; [ -n "$t0" ] || t0=$now
         quiet="$quiet$t0$tab$e$nl"
         [ $((now - t0)) -ge "$lim" ] && found="${found}QUIET $id $nm $(((now - t0) / 60))$nl" ;;
    esac
  done <<EOF
$ents
EOF
  timers="$quiet"
  [ -n "$found" ] && { [ -z "$of" ] || still; printf '%s' "$found"; exit 0; }
  [ "$once" = 1 ] && exit 0
  sleep "$interval"
done
