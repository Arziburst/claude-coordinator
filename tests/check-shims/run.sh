#!/usr/bin/env bash
# #705 batch 1: scripts/check-core.ps1, check-contract.ps1 and check-bounds.ps1 are thin shims over their .sh. Each runs
# the .sh beside it with the same arguments and gives the same output and exit code; a mapped parameter; an in-process
# capture; closed with one line when no bash can be found; at most 60 lines each. Exit 1 if any case fails.
#   tests/check-shims/run.sh powershell      (Windows PowerShell 5.1; Windows only)
#   tests/check-shims/run.sh pwsh            (PowerShell 7)
# The access points (named in the contract, implemented as written):
#   - `scripts/check-core.ps1 [-Root <dir> | <dir>]`           -> `check-core.sh [<dir>]`
#   - `scripts/check-contract.ps1 <contract>... [-Runs <tsv>] [-Kind <k>]`, `-Field <key> <contract>`, `-Important`
#     (a name matched in any letter case, `-field:` too) -> `check-contract.sh <contract>... [--runs <tsv>] [--kind <k>]`,
#     `--field <key> <contract>`, `--important`;  `scripts/check-bounds.ps1 <contract> <range>`, positional only.
#   - the shim's output is the .sh's lines (UTF-8, the same text, CR aside) on the PowerShell output stream, so
#     `$x = @(& check-contract.ps1 -Field id <c>)` holds the id as one element; the console encoding is the caller's again after it;
#     its exit code is the .sh's.
#   - with no bash findable (no CLAUDE_CODE_GIT_BASH_PATH, no Git, no bash on PATH): exit 2 and exactly ONE line of
#     output, on stdout or stderr, naming bash.
set -u
[ $# -eq 1 ] || { sed -n '2,4s/^# \{0,1\}//p' "$0"; exit 2; }
ps="$1"; here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
unset COORD_PROTECTED_ROOT COORD_PROTECTED_BRANCHES COORD_ASSISTANT_DIR COORD_NO_PUSH CLAUDE_CODE_GIT_BASH_PATH
m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
psbin="$(command -v "$ps")" || { echo "no $ps on PATH"; exit 2; }
core="$(m "$core")"; S="$core/scripts"; T="$(m "$tmp")"
fail=0; n=0; bad() { echo "FAIL ($ps) $1"; fail=1; }
cr() { tr -d '\r'; }
# run the shim `<name>.ps1 <args>` in $wd; its stdout, stderr and exit code in $tmp/o1 e1, $r1
shim() { local name="$1"; shift; (cd "$wd" && "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$S/$name.ps1" "$@") > "$tmp/o1" 2> "$tmp/e1"; r1=$?; cr < "$tmp/o1" > "$tmp/o1c"; cr < "$tmp/e1" > "$tmp/e1c"; }
wd="$tmp"
# same <what> <expected exit> <script name> <shim args> -- <.sh args>: the shim and the .sh give the same lines and exit code
same() { local w="$1" x="$2" name="$3" t; shift 3; local a=() b=() into=a
  for t in "$@"; do if [ "$t" = -- ]; then into=b; elif [ "$into" = a ]; then a+=("$t"); else b+=("$t"); fi; done
  n=$((n + 1)); shim "$name" "${a[@]}"
  (cd "$wd" && bash "$core/scripts/$name.sh" "${b[@]}") > "$tmp/o2" 2> "$tmp/e2"; r2=$?
  [ "$r2" = "$x" ] || { bad "$w: the fixture is wrong, the .sh ends in $r2, expected $x: $(head -c 300 "$tmp/o2")"; return; }
  [ "$r1" = "$x" ] || bad "$w: exit $r1 through the shim, $r2 from the .sh"
  cmp -s "$tmp/o1c" "$tmp/o2" && cmp -s "$tmp/e1c" "$tmp/e2" || bad "$w: the output differs: shim '$(head -c 300 "$tmp/o1c")$(head -c 200 "$tmp/e1c")' / sh '$(head -c 300 "$tmp/o2")$(head -c 200 "$tmp/e2")'"
}
# --- check-core: the real core passes (-Root), a root with a broken link to a non-ASCII name fails (positional)
same "check-core, the core, -Root" 0 check-core -Root "$core" -- "$core"
bad_root="$tmp/Üд core"; mkdir -p "$bad_root"; git -C "$core" archive HEAD | tar -x -C "$bad_root"; printf '\nsee [x](ü-ж.md)\n' >> "$bad_root/CORE.md"
same "check-core, a broken link, positional root" 1 check-core "$(m "$bad_root")" -- "$(m "$bad_root")"
# --- check-contract: the example contract of CONTRACT.md passes, a contract without id and title fails
awk '/^```yaml$/ {on = 1; next} on && /^```/ {exit} on' "$core/CONTRACT.md" > "$tmp/example.md"
[ -s "$tmp/example.md" ] || bad "no example contract in CONTRACT.md"
ex="$T/example.md"; ef="$core/tests/check-contract/empty-id-title.md"; rt="$core/tests/check-contract/runs.tsv"
same "check-contract, a passing contract" 0 check-contract "$ex" -- "$ex"
same "check-contract, a failing contract" 1 check-contract "$ef" -- "$ef"
want="$(awk '$1 == "id:" { print $2; exit }' "$tmp/example.md" | tr -d "\"'\r")"
same "check-contract -Field id" 0 check-contract -Field id "$ex" -- --field id "$ex"
same "check-contract -FIELD (letter case)" 0 check-contract -FIELD id "$ex" -- --field id "$ex"
same "check-contract -field: id" 0 check-contract -field: id "$ex" -- --field id "$ex"
same "check-contract -Field on a failing contract" 1 check-contract -Field id "$ef" -- --field id "$ef"
same "check-contract -Runs -Kind" 0 check-contract "$ex" -Runs "$rt" -Kind ordinary -- "$ex" --runs "$rt" --kind ordinary
same "check-contract -Important" 0 check-contract -Important -- --important
# --- check-bounds: a throwaway repository, one OK contract and one OVER, positional
g() { git -C "$tmp/repo" -c user.email=t@t -c user.name=t "$@"; }
git init -q -b main "$tmp/repo"; g config core.autocrlf false; mkdir -p "$tmp/repo/src" "$tmp/c"; echo base > "$tmp/repo/base.txt"; g add -A; g commit -q -m base
g checkout -q -b work; printf 'a\nb\nc\n' > "$tmp/repo/src/three.txt"; g add -A; g commit -q -m work
mk() { printf -- '---\nid: 1\ntitle: t\nbounds:\n  - %s\nwall: only a test\n---\n' "$2" > "$tmp/c/$1.md"; }
mk ok 'src/* 10'; mk over 'src/* 2'; wd="$tmp/repo"
same "check-bounds, within the bound" 0 check-bounds "$T/c/ok.md" main...work -- "$T/c/ok.md" main...work
same "check-bounds, over the bound" 1 check-bounds "$T/c/over.md" main...work -- "$T/c/over.md" main...work
wd="$tmp"
# --- an in-process capture: `$x = @(& check-contract.ps1 -Field id <c>)` holds the id, as one string; the console encoding comes back
cap="$tmp/cap.ps1"
printf '%s\n' 'param($s, $c)' 'function E { try { [Console]::OutputEncoding.CodePage } catch { 0 } }' \
  '$e0 = E; $x = @(& $s -Field id $c); $e1 = E' '"$($x.Count)|$($x[0])|$($x[0].GetType().Name)|$($e0 -eq $e1)"' > "$cap"
n=$((n + 1)); got="$("$psbin" -NoProfile -ExecutionPolicy Bypass -File "$T/cap.ps1" "$S/check-contract.ps1" "$ex" 2>&1 | cr)"
[ "$got" = "1|$want|String|True" ] || bad "in-process capture: got '$got', expected '1|$want|String|True'"
# --- no bash findable: exit 2 and one line. Windows: no Git, no bash on PATH (System32 keeps WSL's bash.exe, never taken);
# elsewhere: a PATH with the PowerShell binary only (a folder of its own when its folder holds a bash)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) nb="$(dirname "$psbin"):$(cygpath -u "${SYSTEMROOT:-C:/Windows}")/System32" ;;
  *) psd="$(dirname "$psbin")"; if [ -e "$psd/bash" ]; then mkdir -p "$tmp/nobash"; ln -s "$psbin" "$tmp/nobash/$(basename "$psbin")"; psd="$tmp/nobash"; fi; nb="$psd" ;;
esac
for name in check-core check-contract check-bounds; do
  case $name in check-core) a1="$core"; a2="" ;; check-contract) a1="$ex"; a2="" ;; *) a1="$ex"; a2="main...work" ;; esac
  n=$((n + 1)); (cd "$tmp" && PATH="$nb" "$psbin" -NoProfile -ExecutionPolicy Bypass -File "$S/$name.ps1" "$a1" $a2) > "$tmp/o1" 2>&1 < /dev/null; r=$?
  out="$(cr < "$tmp/o1")"; lines="$(printf '%s\n' "$out" | grep -c .)"
  [ "$r" = 2 ] && [ "$lines" = 1 ] && printf '%s' "$out" | grep -qi bash || bad "no bash, $name: exit $r, $lines line(s): $(printf '%s' "$out" | head -c 300)"
done
# --- thin: at most 60 lines each, naming the .sh beside it in the header
for name in check-core check-contract check-bounds; do
  n=$((n + 1)); f="$core/scripts/$name.ps1"; l="$(wc -l < "$f" | tr -d ' ')"
  [ "$l" -le 60 ] || bad "$name.ps1 has $l lines, at most 60 (a thin shim)"
  head -n 8 "$f" | grep -q "$name\.sh" || bad "$name.ps1's header does not name $name.sh"
done
echo "check-shims ($ps): $n checks, $( [ $fail = 0 ] && echo all pass || echo FAILURES )"
exit $fail
