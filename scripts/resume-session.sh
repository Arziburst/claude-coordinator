#!/usr/bin/env bash
# Resume a stopped background session by its rules (#787; the implementation on every OS, resume-session.ps1 is a thin shim
# over it): the same session wakes with its saved options (its guard --settings and its name), or the copy it started is stopped
# and removed at once (TOOLKIT *Pause and resume a session*).
#   scripts/resume-session.sh <short or full id> "<message>" [--root <project root>] [--runs <run log>]
# --root: the project's root (default: the current folder); --runs: the run log whose row names the original's task and role.
# In order: (1) claude agents --json --all: a failed listing (or no JSON list) -> exit 4; no row (removed) -> refused, exit 1: a
# fresh session through start-worker; a cwd outside the root (its .claude/worktrees within) -> refused, exit 5: another project's
# session (CORE 1.17); a row with a status (running or still stopping) -> refused, exit 1: the stop is the caller's, in another
# call before this one; (2) its sessionId and name; (3) `claude --bg --resume <sessionId> "<message>"`, no other flag, from the
# root, its output through files (a process it leaves running holds no pipe, #770); (4) stderr's `woke session <short> ...` line
# naming --settings and the same short id printed -> `RESUMED <short> <name>`; the original's id printed (its short id, its
# full sessionId or a prefix of it) otherwise -> claude stop of it, never rm (#796): a woke line without --settings ->
# `GUARD LOST <short>: ...`, else (no woke line it reads, a non-zero exit) `RESUME UNREAD <short>: ...`, exit 6; another id
# printed (a copy) -> claude stop and claude rm of it, `COPY STOPPED <short>`, a line for the caller's run log or journal
# (printed, never written here) and the next step, exit 3; a failed stop or rm -> exit 4;
# (5) after RESUMED the row again: another name -> `NAME CHANGED <old> -> <new>: ...` (no CLI renames a running session), exit 0.
# Exit codes: 0 resumed; 1 refused; 2 usage; 3 a copy stopped and removed; 4 a failed listing, resume, stop or rm; 5 another
# project's; 6 the original stopped, not removed (its output unread, or its guard lost).
set -u
usage="usage: resume-session.sh <short or full id> \"<message>\" [--root <project root>] [--runs <run log>]"
id="" msg="" root="" runs="" np=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root|--runs) [ $# -ge 2 ] && [ -n "$2" ] || { echo "missing value for $1; $usage" >&2; exit 2; }
      if [ "$1" = --root ]; then root="$2"; else runs="$2"; fi; shift 2 ;;
    --*) echo "unknown option: $1; $usage" >&2; exit 2 ;;
    *) np=$((np + 1)); if [ "$np" = 1 ]; then id="$1"; elif [ "$np" = 2 ]; then msg="$1"; else echo "too many arguments: $1; $usage" >&2; exit 2; fi; shift ;;
  esac
done
[ -n "$id" ] && [ -n "$msg" ] || { echo "$usage" >&2; exit 2; }
case "$id" in *[!0-9A-Fa-f-]*) echo "not a session id: $id; $usage" >&2; exit 2 ;; esac
id="$(printf '%s' "$id" | tr 'A-F' 'a-f')"
root="${root:-$(pwd)}"
[ -d "$root" ] || { echo "--root: $root is not a folder; $usage" >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/resume-session.XXXXXX")" || { echo "cannot make a temp folder" >&2; exit 4; }
trap 'rm -rf "$tmp"' EXIT

# a folder in one form for comparing (cleanup-worker's canon): / separators (a JSON \\ is one \), none trailing, Git Bash's
# /c/x as c:/x, lower case where letter case in paths is ignored (Windows, macOS)
case "${OSTYPE:-}" in msys*|cygwin*) os=win ;; darwin*) os=mac ;; *) os="" ;; esac
canon() {
  local x
  x="$(printf '%s' "$1" | sed 's#\\\\#/#g' | tr '\\' '/')"
  if [ "$os" = win ]; then x="$(printf '%s\n' "$x" | LC_ALL=C.UTF-8 awk '{ print tolower($0) }')"
  elif [ -n "$os" ]; then x="$(printf '%s' "$x" | tr '[:upper:]' '[:lower:]')"; fi
  while :; do case "$x" in ?*/) x="${x%/}" ;; *) break ;; esac; done
  if [ "$os" = win ]; then case "$x" in /[a-z]|/[a-z]/*) x="${x:1:1}:${x:2}" ;; esac; fi
  printf '%s' "$x"
}
pw=-P; [ "$os" = win ] && pw=-W
phys() { (cd -P -- "$1" 2>/dev/null && pwd $pw) || true; }

# row: the listing's row of this session as `id sessionId name cwd status`, separated by \037 (the status with a `.` after
# it when the row has one), read by agents-list.sh (#706); exit 4 when the listing fails or prints no JSON list
row() {
  local ls rows
  ls="$(claude agents --json --all 2>"$tmp/le" </dev/null)" || return 4
  rows="$(printf '%s' "$ls" | bash "$here/agents-list.sh" --from - 2>/dev/null)" || return 4
  printf '%s\n' "$rows" | awk -F'\t' -v want="$id" '{ for (i = 1; i <= 7; i++) if ($i == "-") $i = "" }
    $1 != "" && (tolower($1) == want || tolower($2) == want) { print $1 "\037" $2 "\037" $5 "\037" $6 "\037" ($3 != "" ? $3 "." : ""); exit }'
}

# (1) the row before
r="$(row)" || { echo "LISTING FAILED: claude agents --json --all failed or printed no JSON list ($(tr -d '\r' < "$tmp/le" | head -n 1)) - nothing resumed" >&2; exit 4; }
[ -n "$r" ] || { echo "REFUSED: no session $id in claude agents --json --all (removed): nothing to resume - start a fresh session through start-worker" >&2; exit 1; }
IFS="$(printf '\037')" read -r short sid name cwd status <<EOF
$r
EOF
own=""
for c in "$cwd" "$(phys "$(printf '%s' "$cwd" | sed 's#\\\\#\\#g')")"; do
  [ -n "$c" ] || continue; c="$(canon "$c")"
  for d in "$root" "$(phys "$root")" "$(cd "$root" && pwd -P)"; do
    [ -n "$d" ] || continue; d="$(canon "$d")"
    case "$c/" in "$d/"*) own=1; break 2 ;; esac
  done
done
[ -n "$own" ] || { echo "REFUSED (SESSION FOREIGN): $short works in $(printf '%s' "$cwd" | sed 's#\\\\#\\#g'), outside $root and its .claude/worktrees: another project's session is never resumed here (CORE 1.17)" >&2; exit 5; }
[ -z "$status" ] || { echo "REFUSED: $short ($name) has the status ${status%.}: still running or still stopping - run this again once its row has no status (claude agents --json --all); never SendMessage and resume both" >&2; exit 1; }
[ -n "$sid" ] || { echo "REFUSED: the row of $short has no sessionId - nothing resumed" >&2; exit 1; }

# (2)-(3) the resume: no flag but the message, from the root (a trusted folder)
rrc=0; ( cd "$root" && claude --bg --resume "$sid" "$msg" ) > "$tmp/o" 2> "$tmp/e" < /dev/null || rrc=$?
tr -d '\r' < "$tmp/o" | sed -n '1p'; tr -d '\r' < "$tmp/e" | sed '/^[[:space:]]*$/d' >&2
got="$(tr -d '\r' < "$tmp/o" | sed -n 's/.*backgrounded[^0-9A-Za-z]*\([0-9A-Za-z][0-9A-Za-z-]*\).*/\1/p' | head -n 1)"
woke="$(tr -d '\r' < "$tmp/e" | grep -F "woke session $short " | head -n 1)"

# (4) the same session with its guard; the original otherwise stopped; a copy stopped and removed
if [ "$rrc" = 0 ] && [ "$got" = "$short" ] && printf '%s' "$woke" | grep -qF -- '--settings'; then
  echo "RESUMED $short $name"
  # (5) its name, read again
  r2="$(row)" || { echo "the name was not checked: the listing failed after the resume" >&2; exit 0; }
  n2="$(printf '%s' "$r2" | cut -d "$(printf '\037')" -f3)"
  [ -z "$r2" ] || [ "$n2" = "$name" ] || echo "NAME CHANGED $name -> $n2: the owner types /rename $name in that session"
  exit 0
fi
[ -n "$got" ] || { echo "RESUME FAILED: claude --bg --resume $sid exited $rrc and printed no session id - check claude agents --json --all for a copy, stop and remove it by hand" >&2; exit 4; }
# the original printed (its short id, its full sessionId or a prefix of it): stopped, never removed (#796)
gl="$(printf '%s' "$got" | tr 'A-F' 'a-f')"
if [ "$gl" = "$short" ] || case "$sid" in "$gl"*) true ;; *) false ;; esac; then
  ln="RESUME UNREAD $short: no woke line it can read - stopped, not removed; the resume's output may have changed form: read its transcript, fix the reader (cc-formats), then resume again"
  [ -z "$woke" ] || printf '%s' "$woke" | grep -qF -- '--settings' ||
    ln="GUARD LOST $short: woke without --settings - stopped, not removed; never resume it again, a fresh session through start-worker"
  claude stop "$got" > /dev/null 2> "$tmp/x" < /dev/null || { echo "NOT STOPPED $short: claude stop $got failed ($(tr -d '\r' < "$tmp/x" | sed '/^[[:space:]]*$/d' | head -n 1)) - run claude stop $short by hand; never claude rm it (the original)" >&2; echo "$ln"; exit 4; }
  echo "$ln"; exit 6
fi
why="started a copy"
# the original's task and role: its last row in --runs whose start equals session-tokens' start= of the original
tro=""
if [ -n "$runs" ] && [ -f "$runs" ]; then
  st="$(bash "$here/session-tokens.sh" "$sid" 2>/dev/null </dev/null | tr -d '\r' | awk '$1 == "time" { for (i = 2; i <= NF; i++) if (substr($i, 1, 6) == "start=") print substr($i, 7) }')"
  [ -z "$st" ] || tro="$(tr -d '\r' < "$runs" | awk -F'\t' -v st="$st" '
    NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next } /^#/ || /^$/ { next }
    c["start"] && $(c["start"]) == st { t = $(c["task"]); r = $(c["role"]) } END { if (t != "" || r != "") print "task " t " role " r " " }')"
fi
jl="run log or journal (not written here): $got ${tro}dropped - $why on the resume of $short ($name), stopped and removed"
srec() { echo "COPY NOT STOPPED $got: claude $1 $got failed ($(tr -d '\r' < "$tmp/x" | sed '/^[[:space:]]*$/d' | head -n 1)) - run claude stop $got and claude rm $got by hand" >&2
  echo "$jl"; exit 4; }
claude stop "$got" > /dev/null 2> "$tmp/x" < /dev/null || srec stop
claude rm "$got" > /dev/null 2> "$tmp/x" < /dev/null || srec rm
echo "COPY STOPPED $got"
echo "$jl"
echo "next: a fresh session through start-worker (scripts/start-worker.sh), its brief pointing to where $name stopped"
exit 3
