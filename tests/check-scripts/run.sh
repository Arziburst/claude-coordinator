#!/usr/bin/env bash
# check-scripts on temporary folders, the same verdict from both versions:
#   - a folder named `c&d [x]` with Foo.SH, Baz.PS1 (extensions in capitals count) and a broken bad.sh:
#     every file counted, the error under the folder's own name;
#   - a .ps1 using `??` without `#Requires -Version 7`: an error wherever Windows PowerShell 5.1 exists
#     (its rules, also when check-scripts.ps1 runs under pwsh), a pass where only pwsh does;
#   - bash 3.2's misreads: a here-document or a case inside $(...) fails, outside passes; a .ps1 with a
#     non-ASCII byte fails without a UTF-8 BOM, passes with one (#562);
#   - (the .ps1 only) a `bash` first on PATH that checks nothing, as the WSL launcher: on Windows the bash
#     next to git is used instead; where none is found, the .sh files are listed as skipped and counted
#     as an error, never dropped from the count;
#   - (#927) the other shell's half counts only by exactly one `#count <n> <e>` line and exit 0: anything else is named
#     and one error; on Windows it is whole with MSYS_NO_PATHCONV=1 set too;
#   - (#930) a relative folder given as `../<folder>/x` is shown as given; (the .ps1 under Windows PowerShell 5.1 only) a
#     `pwsh` that ends non-zero on a `#Requires -Version 7` file did not run: the file listed as skipped, one error.
#   tests/check-scripts/run.sh sh                  # check-scripts.sh, with the bash running this file
#   tests/check-scripts/run.sh ps pwsh             # check-scripts.ps1 (or: ps powershell)
# Exit 1 if any check fails.
set -u
[ $# -gt 0 ] || { sed -n '2,16s/^# \{0,1\}//p' "$0"; exit 2; }
kind="$1"; shift; PS=("$@")
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -r "$tmp"' EXIT
win=""; command -v cygpath >/dev/null 2>&1 && { win=1; core="$(cygpath -m "$core")"; }

run() {   # run <folder>: check-scripts of this kind from $tmp, its output in $LAST, its exit code in $RC;
  # with $RUNPATH set (one folder, no spaces), the script runs with that PATH, the PowerShell with Program Files
  # elsewhere (set inside it: Windows hands a process its own ProgramFiles whatever the parent passes)
  if [ "$kind" = ps ] && [ -n "${RUNPATH:-}" ]; then
    (cd "$tmp" && PATH="$RUNPATH" "${PS[@]}" -NoProfile -ExecutionPolicy Bypass -Command \
      "\$env:ProgramFiles = 'C:\\nowhere'; & '$core/scripts/check-scripts.ps1' $1; exit \$LASTEXITCODE") > "$tmp/out" 2>&1
  elif [ "$kind" = ps ]; then (cd "$tmp" && "${PS[@]}" -NoProfile -ExecutionPolicy Bypass -File "$core/scripts/check-scripts.ps1" "$@") > "$tmp/out" 2>&1
  else (cd "$tmp" && PATH="${RUNPATH:-$PATH}" bash "$core/scripts/check-scripts.sh" "$@") > "$tmp/out" 2>&1; fi
  RC=$?; LAST="$(tr -d '\r' < "$tmp/out")"
}
fail=0; n=0
expect() {   # expect <case> <exit code> <line>: the exit code, and the line exactly (or, ending in *, as a prefix)
  n=$((n + 1))
  { [ "$RC" = "$2" ] && printf '%s\n' "$LAST" | P="$3" awk 'BEGIN { p = ENVIRON["P"]; s = (substr(p, length(p)) == "*") }
      (s && index($0, substr(p, 1, length(p) - 1)) == 1) || (!s && $0 == p) { f = 1 } END { exit !f }'; } ||
    { echo "FAIL ($1): expected exit $2 and the line '$3', got exit $RC:"; printf '%s\n' "$LAST" | sed 's/^/    /'; fail=1; }
}
# the PowerShell the .sh hands the .ps1 files to (5.1 first), or this kind's own
# (`powershell` is Windows PowerShell 5.1 on Windows only: elsewhere it may name pwsh, as on macOS runners)
ps1by=""
if [ -n "$win" ] && command -v powershell >/dev/null 2>&1; then ps1by=powershell
elif [ "$kind" = ps ] || command -v powershell >/dev/null 2>&1 || command -v pwsh >/dev/null 2>&1; then ps1by=ps; fi

d="c&d [x]"; mkdir -p "$tmp/$d/sub"
printf 'echo ok\n' > "$tmp/$d/Foo.SH"
printf 'if then\n' > "$tmp/$d/sub/bad.sh"
printf '$x = 1\n' > "$tmp/$d/Baz.PS1"
run "$d"
expect "a broken .sh under a folder named c&d [x]" 1 "$d/sub/bad.sh:1: *"
if [ -n "$ps1by" ]; then expect "every file, extensions in capitals too" 1 "check-scripts: 3 files, 1 errors"
else expect "every file, extensions in capitals too" 1 "check-scripts: 2 files, 1 errors"; fi

mkdir -p "$tmp/p51"; printf '$a = $null ?? 1\n$a\n' > "$tmp/p51/coalesce.ps1"
run p51
case "$ps1by" in
  powershell) expect "?? under Windows PowerShell 5.1's rules" 1 "check-scripts: 1 files, 1 errors" ;;
  ps) expect "?? where only pwsh exists" 0 "check-scripts: 1 files, 0 errors" ;;
  *) expect "?? with no PowerShell" 0 "check-scripts: 0 files, 0 errors" ;;
esac

# bash 3.2's misreads (#562): a here-document or a case inside $(...), on its line or under a $( left open;
# outside $(...), in $((...)), a here-string and a comment pass
mkdir -p "$tmp/forms"
printf 'x="$(cat <<\047EOF\047\nhi\nEOF\n)"\n' > "$tmp/forms/hd.sh"
# (the case written `(a)`, which bash 3.2 parses: the rule alone refuses it, on every bash)
printf 'y=$(case a in (a) echo 1 ;; esac)\n' > "$tmp/forms/case.sh"
printf 'z="$(\n  case a in (a) echo 1 ;; esac\n)"\n' > "$tmp/forms/open.sh"
printf 'cat <<EOF\n$(echo hi)\nEOF\ncase a in a) echo "$((1 << 2))" ;; esac\nw="$(cat <<<"x")"\n# $(cat <<EOF)\n' > "$tmp/forms/ok.sh"
run forms
expect "a here-document inside \$(...)" 1 "forms/hd.sh:1: a here-document inside \$(...) - bash 3.2 misreads it (TOOLKIT Scripts)"
expect "a case inside \$(...)" 1 "forms/case.sh:1: a case inside \$(...) - bash 3.2 misreads it (TOOLKIT Scripts)"
expect "a case under a \$( left open" 1 "forms/open.sh:2: a case inside \$(...) - bash 3.2 misreads it (TOOLKIT Scripts)"
expect "the same forms outside \$(...)" 1 "check-scripts: 4 files, 3 errors"
# Windows PowerShell 5.1 reads a .ps1 without a BOM in the ANSI code page: a non-ASCII byte needs the BOM
mkdir -p "$tmp/bom"
printf '$x = 1\n# caf\303\251\n' > "$tmp/bom/nobom.ps1"; printf '\357\273\277$x = 1\n# caf\303\251\n' > "$tmp/bom/bom.ps1"
printf '$x = 1\n# cafe\n' > "$tmp/bom/ascii.ps1"
run bom
if [ -n "$ps1by" ]; then
  expect "a non-ASCII .ps1 without a BOM" 1 "bom/nobom.ps1:2: a non-ASCII byte without a UTF-8 BOM - Windows PowerShell 5.1 misreads it (TOOLKIT Scripts)"
  expect "with a BOM, or ASCII" 1 "check-scripts: 3 files, 1 errors"
fi

mkdir -p "$tmp/two" "$tmp/fake"; printf 'echo ok\n' > "$tmp/two/ok.sh"; printf '$x = 1\n' > "$tmp/two/ok.ps1"
if [ "$kind" = sh ]; then
  # #927: the .ps1 half by a stub `powershell`: no count, two counts, or a count and a non-zero exit is no half - one line naming it, one error, its files not counted
  half() { printf '#!/bin/sh\n%s\n' "$1" > "$tmp/fake/powershell"; chmod +x "$tmp/fake/powershell"; RUNPATH="$tmp/fake:$PATH" run two; }
  nohalf() { expect "$1" 1 "check-scripts: the .ps1 half did not run whole ($2)"; expect "$1: one error" 1 "check-scripts: 1 files, 1 errors"; }
  half 'exit 0'; nohalf "a .ps1 half that prints nothing" "no output"
  half 'printf "\nhalf out\n#count 1 0\n#count 1 0\n"'; nohalf "a .ps1 half that counts twice" "half out"
  half 'echo "#count 1 0"; printf "\nhalf err\n" >&2; exit 7'; nohalf "a .ps1 half that counts and dies" "half err"
  half 'echo "a note" >&2; echo "#count 1 0"'; expect "a sound .ps1 half, a note on its stderr" 0 "check-scripts: 2 files, 0 errors"
  if [ -n "$win" ]; then   # MSYS_NO_PATHCONV=1 for the one call, on a copy of the two scripts: its own folder (none given), then the same as /c/...
    own="$tmp/own/scripts"; mkdir -p "$own"; cp "$core/scripts/check-scripts.sh" "$core/scripts/check-scripts.ps1" "$own/"
    abs="$(cygpath -m "$own")"; abs="/$(printf '%s' "${abs%%:*}" | tr '[:upper:]' '[:lower:]')${abs#*:}"
    core="$tmp/own" MSYS_NO_PATHCONV=1 run; expect "MSYS_NO_PATHCONV=1, no folder given" 0 "check-scripts: 2 files, 0 errors"
    core="$tmp/own" MSYS_NO_PATHCONV=1 run "$abs"; expect "MSYS_NO_PATHCONV=1, an absolute /c/... folder" 0 "check-scripts: 2 files, 0 errors"
    printf 'if (\n' > "$own/bad.ps1"
    core="$tmp/own" MSYS_NO_PATHCONV=1 run "$abs"; expect "MSYS_NO_PATHCONV=1, a broken .ps1" 1 "check-scripts: 3 files, 1 errors"
  fi
else
  if [ -n "$win" ]; then printf '@exit /b 0\r\n' > "$tmp/fake/bash.cmd"
  else printf '#!/bin/sh\nexit 0\n' > "$tmp/fake/bash"; chmod +x "$tmp/fake/bash"; fi
  RUNPATH="$tmp/fake:$PATH" run two
  if [ -n "$win" ]; then expect "a bash on PATH that checks nothing; git's own bash is used" 0 "check-scripts: 2 files, 0 errors"
  else
    expect "a bash on PATH that checks nothing" 1 "skipped 1 .sh files: bash did not run (*"
    expect "a bash on PATH that checks nothing" 1 "check-scripts: 1 files, 1 errors"
  fi
  if [ -n "$win" ]; then
    # no git on PATH either: nothing but the fake bash and the PowerShell itself
    RUNPATH="$tmp/fake:$(dirname "$(command -v "${PS[0]}")")" run two
    expect "no git and a bash that checks nothing" 1 "skipped 1 .sh files: bash did not run (*"
    expect "no git and a bash that checks nothing" 1 "check-scripts: 1 files, 1 errors"
  fi
  # #927: a bash that counts twice, or counts and dies, did not run either: the same line, one error
  if [ -n "$win" ]; then f="$tmp/fake/bash.cmd" c='@echo #count 1 0\n' x='@exit /b' rp="$tmp/fake:$(dirname "$(command -v "${PS[0]}")")"
  else f="$tmp/fake/bash" c='echo "#count 1 0"\n' x=exit rp="$tmp/fake:$PATH"; fi
  for b in "twice|$c$c$x 0\n" "and dies|$c$x 7\n"; do
    { [ -n "$win" ] || echo '#!/bin/sh'; printf "${b#*|}"; } > "$f"; RUNPATH="$rp" run two
    expect "a bash that counts ${b%%|*}" 1 "skipped 1 .sh files: bash did not run (*"
    expect "a bash that counts ${b%%|*}: one error" 1 "check-scripts: 1 files, 1 errors"
  done
fi

# #930: a relative folder is shown as given, in the error's line (a broken .ps1: the half that gets the folders handed on)
rel="../${tmp##*/}/rel/x"; mkdir -p "$tmp/rel/x"; printf 'if (\n' > "$tmp/rel/x/bad.ps1"; run "$rel"
[ -z "$ps1by" ] || expect "a relative folder, shown as given" 1 "$rel/bad.ps1:1: *"
# #930: the hand-off of a `#Requires -Version 7` file to pwsh (Windows PowerShell 5.1 only): a pwsh that exits 7 did not run
if [ "$kind" = ps ] && [ -n "$win" ] && [ "${PS[0]}" = powershell ]; then
  mkdir -p "$tmp/rq"; cp "$here/pwsh7/needs7.ps1" "$tmp/rq/"; printf '@exit /b 7\r\n' > "$tmp/fake/pwsh.cmd"
  RUNPATH="$tmp/fake:$PATH" run rq
  expect "a pwsh that exits 7 on a file that needs PowerShell 7" 1 "skipped rq/needs7.ps1: pwsh did not run (*"
  expect "a pwsh that exits 7: one error, the file not counted" 1 "check-scripts: 0 files, 1 errors"
fi

echo "check-scripts ($kind): $n checks, $( [ $fail = 0 ] && echo all pass || echo FAILURES )"
exit $fail
