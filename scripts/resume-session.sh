#!/usr/bin/env bash
# Resume a stopped background session by its rules (#787; the implementation on every OS, resume-session.ps1 is a thin shim
# over it): the same session wakes with its saved options (its guard --settings and its name), or the copy it started is stopped
# and removed at once (TOOLKIT *Pause and resume a session*).
#   scripts/resume-session.sh <short or full id> "<message>" [--root <project root>] [--runs <run log>]
# --root: the project's root (default: the current folder); --runs: the run log whose row names the original's task and role.
# In order: (1) claude agents --json --all: a failed listing (or no JSON list) -> exit 4; no row (removed) -> refused, exit 1: a
# fresh session through start-worker; a cwd outside the root (its .claude/worktrees within) -> refused, exit 5: another project's
# session (CORE 1.17); a row with a status (running or still stopping) -> refused, exit 1: the stop is the caller's, in another
# call before this one; a row `working` with no status is first read again, `sleep 1` before each of at most 15 reads (#926); (2) its sessionId and name; (3) `claude --bg --resume <sessionId> "<message>"`, no other flag, from the
# root, its output through files (a process it leaves running holds no pipe, #770); (4) stderr's `woke session <short> ...` line
# naming --settings and the same short id printed -> `RESUMED <short> <name>`; the original's id printed (its short id, its
# full sessionId or a prefix of it) otherwise -> claude stop of it, never rm (#796): a woke line without --settings ->
# `GUARD LOST <short>: ...`, else (no woke line it reads, a non-zero exit) `RESUME UNREAD <short>: ...`, exit 6; another id
# printed (a copy) -> claude stop and claude rm of it, `COPY STOPPED <short>`, a line for the caller's run log or journal
# (printed, never written here) and the next step, exit 3; a failed stop or rm -> exit 4;
# (4a) the one exception (#916), a coordinator the owner started without a safety file: it rests on the saved options AND the name,
# both read before (3) - `respawnFlags` in <config>/jobs/<short>/state.json (<config>: CLAUDE_CONFIG_DIR, else ~/.claude) read
# whole, not empty, without --settings, and a coordinator's name: then a woke line without --settings is `RESUMED <short> <name>`
# and a second line `no --settings saved: ...`, exit 0; a file it cannot read, or another name, is GUARD LOST as above;
# (5) after RESUMED the row again, by its short id: another name -> `NAME CHANGED <old> -> <new>: ...` (no CLI renames a running session), exit 0.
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

# row: the listing's row of this session as `id sessionId name cwd status state`, separated by \037 (the status with a `.` after
# it when the row has one), read by agents-list.sh (#706); exit 4 when the listing fails or prints no JSON list
row() {
  local ls rows
  ls="$(claude agents --json --all 2>"$tmp/le" </dev/null)" || return 4
  rows="$(printf '%s' "$ls" | bash "$here/agents-list.sh" --from - 2>/dev/null)" || return 4
  printf '%s\n' "$rows" | awk -F'\t' -v want="$id" '{ for (i = 1; i <= 7; i++) if ($i == "-") $i = "" }
    $1 != "" && (tolower($1) == want || tolower($2) == want) { print $1 "\037" $2 "\037" $5 "\037" $6 "\037" ($3 != "" ? $3 "." : "") "\037" $4; exit }'
}

# unsaved <state.json>: true only when its array respawnFlags is read whole, holds strings only, one at least, and none is --settings
# or --settings=...; read string by string, as agents-list.sh does: a ] or a \" inside a saved name ends nothing
unsaved() {
  [ -f "$1" ] && LC_ALL=C awk 'BEGIN { RS = "\001" } { s = s $0 } END { n = length(s)
    for (i = 1; i <= n; i++) { c = substr(s, i, 1)
      if (q) {
        if (c == "\\") t = t c substr(s, ++i, 1)
        else if (c != "\"") t = t c
        else { q = 0; if (a == 1) { m++; if (t == "--settings" || index(t, "--settings=") == 1) bad = 1 } else if (d == 1) k = t }
        continue }
      if (index(" \t\r\n", c)) continue; if (c == "\"") { q = 1; t = "" }
      else if (a == 1 && c != "," && c != "]") bad = 1
      else if (c == "{" || c == "[") { if (d == 1 && c == "[" && p == ":" && k == "respawnFlags") a = 1; d++ }
      else if (c == "}" || c == "]") { d--; if (a == 1) a = 2 }
      p = c }
    exit !(a == 2 && m && !bad && !q && d == 0) }' "$1" 2>/dev/null
}
# coordinator <name>: it holds the word Coordinator (this letter case), does not begin with #, and holds no role's word (any case)
coordinator() {
  local w; w=" $(printf '%s' "$1" | LC_ALL=C tr -c '0-9A-Za-z' ' ') "
  case "$1|$w" in "#"*) return 1 ;; *"|"*" Coordinator "*) ;; *) return 1 ;; esac
  ! printf '%s\n' "$w" | LC_ALL=C grep -qiE ' (worker|tester|lead|verifier|critic|researcher|assistant|probe) '
}

# (1) the row before. A row `working` with no status (#926: right after a resume, or its process died in mid-turn and Claude Code
# has not started it again yet) is read again by its short id, as (5) does, `sleep 1` before each read, at most 15 times, until it
# has a status or another state; the last row read is the one every check below sees. Still so after the 15: the resume goes on
nr=0
while :; do
  r="$(row)" || { echo "LISTING FAILED: claude agents --json --all failed or printed no JSON list ($(tr -d '\r' < "$tmp/le" | head -n 1)) - nothing resumed" >&2; exit 4; }
  [ -n "$r" ] || { echo "REFUSED: no session $id in claude agents --json --all (removed): nothing to resume - start a fresh session through start-worker" >&2; exit 1; }
  IFS="$(printf '\037')" read -r short sid name cwd status state <<EOF
$r
EOF
  [ -z "$status" ] && [ "$state" = working ] && [ "$nr" -lt 15 ] || break
  nr=$((nr + 1)); id="$short"; sleep 1
done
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

# (2)-(3) the resume: no flag but the message, from the root (a trusted folder); (4a)'s two before it, as it may write the file anew
bare=""; coordinator "$name" && unsaved "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/jobs/$short/state.json" && bare=1
rrc=0; ( cd "$root" && claude --bg --resume "$sid" "$msg" ) > "$tmp/o" 2> "$tmp/e" < /dev/null || rrc=$?
tr -d '\r' < "$tmp/o" | sed -n '1p'; tr -d '\r' < "$tmp/e" | sed '/^[[:space:]]*$/d' >&2
got="$(tr -d '\r' < "$tmp/o" | sed -n 's/.*backgrounded[^0-9A-Za-z]*\([0-9A-Za-z][0-9A-Za-z-]*\).*/\1/p' | head -n 1)"
woke="$(tr -d '\r' < "$tmp/e" | grep -F "woke session $short " | head -n 1)"

# (4) the same session with its guard, or (4a) as it was; the original otherwise stopped; a copy stopped and removed
guard=""; printf '%s' "$woke" | grep -qF -- '--settings' && guard=1
if [ "$rrc" = 0 ] && [ "$got" = "$short" ] && [ -n "$woke" ] && [ -n "$guard$bare" ]; then
  echo "RESUMED $short $name"
  [ -n "$guard" ] || echo "no --settings saved: started without a safety file, resumed as it was"
  # (5) its name, read again by the short id: right after a resume the row may hold another sessionId (about 12 s, 2.1.358)
  id="$short"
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
  [ -z "$woke" ] || [ -n "$guard" ] ||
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
