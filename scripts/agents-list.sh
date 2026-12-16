#!/usr/bin/env bash
# agents-list.sh - the one parser of `claude agents --json [--all]` for the non-hook scripts (#706): a move of the
# listing's format is fixed here, not in each reader. The hooks, the status line and reset-coordinator keep their own.
#   bash scripts/agents-list.sh --from <file|->   parse a listing the caller already read (`-`: stdin); claude is not called
#   bash scripts/agents-list.sh [--all]           call `claude agents --json [--all]` itself (no timeout of its own)
# Prints one line per session object, in the listing's own order, TAB between, exactly these columns:
#   id sessionId status state name cwd kind
# An absent, null or empty field is `-` (bash's `IFS=$'\t' read` merges empty fields). Strings unescaped for \\ and \"
# only; other escapes (\n \t \/ \uXXXX) stay as written; a raw TAB in a string becomes a space, a CR is dropped.
# A failed claude, a missing file or no JSON list: nothing on stdout, one line on stderr (claude's exit code and its
# first stderr line in the call mode), exit 4 - never an empty success. Usage error: exit 2. Bash 3.2, BSD tools, no jq.
# The .ps1 beside it is a thin shim (-From <file|-> -> --from, -All -> --all).
set -u
usage="usage: agents-list.sh --from <file|-> | agents-list.sh [--all]"
from="" hasfrom="" all=""
while [ $# -gt 0 ]; do
  case "$1" in
    --from) [ $# -ge 2 ] || { echo "agents-list: --from needs a file or -; $usage" >&2; exit 2; }; from="$2" hasfrom=1; shift 2 ;;
    --all) all=--all; shift ;;
    *) echo "agents-list: unknown argument '$1'; $usage" >&2; exit 2 ;;
  esac
done
[ -z "$hasfrom" ] || [ -z "$all" ] || { echo "agents-list: --from and --all together; $usage" >&2; exit 2; }
# parse <file>: the rows, or exit 3 (nothing printed) when the text is no JSON list
parse() {
  LC_ALL=C awk 'BEGIN { RS = "\001"; split("id sessionId status state name cwd kind", K, " ") } { s = s $0 } END {
    n = length(s); d = 0; q = 0; after = 0; seen = 0; bad = 0; done = 0; r = 0
    for (i = 1; i <= n && !bad; i++) {
      c = substr(s, i, 1)
      if (q) {
        if (c == "\\") { c = substr(s, ++i, 1); if (c != "\\" && c != "\"") c = "\\" c }
        else if (c == "\"") { q = 0
          if (d == 2) { if (after) { v[k] = t; after = 0 } else k = t }
          continue }
        else if (c == "\t") c = " "
        else if (c == "\r") continue
        t = t c; continue
      }
      if (c == " " || c == "\t" || c == "\r" || c == "\n") continue
      if (done) { bad = 1; break }                     # text after the closing ]
      if (!seen) { if (c != "[") { bad = 1; break } seen = 1; d = 1; continue }
      if (c == "\"") { q = 1; t = "" }
      else if (c == ":") { if (d == 2) after = 1 }
      else if (c == ",") { if (d == 2) after = 0 }
      else if (c == "{" || c == "[") { if (d == 2) after = 0; d++ }
      else if (c == "}" || c == "]") {
        if (d == 2 && c == "}") { line = ""
          for (j = 1; j <= 7; j++) { x = (K[j] in v) ? v[K[j]] : ""; line = line (j > 1 ? "\t" : "") (x == "" ? "-" : x) }
          R[++r] = line }
        if (d == 2) delete v
        d--; if (d == 0) done = 1; if (d < 0) bad = 1
      }
    }
    if (bad || q || !done) exit 3
    for (j = 1; j <= r; j++) print R[j] }' "$1"
}
if [ -n "$hasfrom" ]; then
  if [ "$from" = - ]; then parse - && exit 0
    echo "agents-list: stdin holds no JSON list" >&2; exit 4; fi
  [ -f "$from" ] && [ -r "$from" ] || { echo "agents-list: no such file: $from" >&2; exit 4; }
  parse "$from" && exit 0
  echo "agents-list: $from holds no JSON list" >&2; exit 4
fi
tdir="$(mktemp -d "${TMPDIR:-/tmp}/agents-list.XXXXXX")" || { echo "agents-list: no temp folder for claude's output" >&2; exit 4; }
trap 'rm -f "$tdir/out" "$tdir/err" "$tdir/rows"; rmdir "$tdir" 2>/dev/null' EXIT
rc=0; claude agents --json $all > "$tdir/out" 2> "$tdir/err" < /dev/null || rc=$?
if [ "$rc" = 0 ] && parse "$tdir/out" > "$tdir/rows"; then cat "$tdir/rows"; exit 0; fi
e="$(tr -d '\r' < "$tdir/err" | sed -n '/./{p;q;}')"
if [ "$rc" = 0 ]; then echo "agents-list: claude agents --json${all:+ $all} printed no JSON list (exit 0)${e:+: $e}" >&2
else echo "agents-list: claude agents --json${all:+ $all} failed (exit $rc)${e:+: $e}" >&2; fi
exit 4
