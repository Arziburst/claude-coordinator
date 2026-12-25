#!/usr/bin/env bash
# check-bounds (#381) on a throwaway git repository: the exact lines and exit codes.
#   tests/check-bounds/run.sh sh                    # check-bounds.sh, with the bash running this file (Git Bash on Windows)
# Exit 1 if any case fails. check-bounds.ps1 is a shim over the .sh (#705): tests/check-shims/run.sh.
# The access points:
#   scripts/check-bounds.sh <contract> <base>...<head>   (.ps1: the same two arguments, by position), run from
#   inside the repository; the bounds are the lines `- <glob> <max added lines>` under `bounds:` of the
#   contract's header (the front matter; a `bounds:` in the body below it is no bound; a CRLF file reads the same).
#   A glob matches the whole path from the repository's root, `*` crosses folders, letter case counts; `**/` is zero or
#   more folders (#529: `src/**/x` matches `src/x`).
#   In this order:
#     one line per bound in the contract's order, `<glob> <added>/<max>`; a binary file a bound matches counts as 0
#     and is named by one line `binary: <path> counts as 0` right before that bound's line (a binary file no
#     bound matches is not named); then `check-bounds: OK`, or one `check-bounds: OVER <glob> <added>/<max>` per
#     bound over its maximum, in the contract's order.
#   No bound in the header: the one line `check-bounds: no bounds`, exit 0.
#   Exit 0 OK, 1 OVER, 2 a usage error: an argument missing, a second argument without `...`, a contract that
#   cannot be read, a range git cannot read, a malformed bound line, also beside good ones (never `check-bounds: OK`); malformed too, also on an empty diff, a line holding its `<glob> <max>`: a max too large for a long, an unbalanced `[`.
# A file in two globs counts in both; a file no bound matches is not limited; removed lines do not count; a renamed file counts by its new path, all its lines added (`git diff --numstat --no-renames`).
# Files outside touches (#909), with bounds and a touches item found: `check-bounds: WARN <path> is outside touches` for each path of the diff (either side) that no touches item covers and no bound
#   matches, in the diff's order, after the `WARN touches <item> matches nothing` lines and before the bounds' lines; the exit stays.
# `touches: [none]` (#910), also without bounds: `check-bounds: touches is none, <n> changed` before the bounds' lines, after their own OVER lines one `check-bounds: OVER <path> <added>/0` a file, exit 1; no changed file: OK.
set -u
[ $# -eq 1 ] && [ "$1" = sh ] || { sed -n '2,4s/^# \{0,1\}//p' "$0"; exit 2; }
kind="$1"
here="$(cd "$(dirname "$0")" && pwd)"; core="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
command -v cygpath >/dev/null 2>&1 && core="$(cygpath -m "$core")"
g() { git -C "$tmp/repo" -c user.email=t@t -c user.name=t "$@"; }
lines() { i=1; while [ "$i" -le "$2" ]; do echo "line $i"; i=$((i + 1)); done > "$tmp/repo/$1"; }
git init -q -b main "$tmp/repo"; g config core.autocrlf false
mkdir -p "$tmp/repo/src/sub" "$tmp/repo/lib" "$tmp/repo/docs" "$tmp/repo/bin" "$tmp/repo/old" "$tmp/repo/new" "$tmp/c"
lines lib/old.txt 4; lines old/moved.txt 10; g add -A; g commit -q -m base
g checkout -q -b work
lines src/three.txt 3; lines src/sub/two.txt 2      # src/*: 5 added, 2 of them in a subfolder
sed -n 1p "$tmp/repo/lib/old.txt" > "$tmp/lib-old"; printf 'new line\n' >> "$tmp/lib-old"; cp "$tmp/lib-old" "$tmp/repo/lib/old.txt"   # lib/*: 1 added, 3 removed
lines docs/free.txt 50                              # no bound of these cases names it
printf 'a\000b\001\n' > "$tmp/repo/bin/blob.bin"; lines bin/note.txt 1   # bin/*: a binary file and 1 added
g mv old/moved.txt new/moved.txt; echo more >> "$tmp/repo/new/moved.txt"   # a rename, one line more
g add -A; g commit -q -m work
R='main...work'
# the fixture itself, so a red case never means a wrong repository
got="$(g diff --numstat --no-renames "$R" | tr '\t' ' ' | sort -k3)"
want="$(printf '%s\n' '- - bin/blob.bin' '1 0 bin/note.txt' '50 0 docs/free.txt' '1 3 lib/old.txt' '11 0 new/moved.txt' '0 10 old/moved.txt' '2 0 src/sub/two.txt' '3 0 src/three.txt')"
[ "$got" = "$want" ] || { echo "FAIL: the fixture repository's numstat is not the one the cases count:"; printf '%s\n' "$got" | sed 's/^/    /'; exit 1; }
g diff --numstat "$R" | grep -qF '{old => new}/moved.txt' || { echo "FAIL: git does not see the fixture's rename as a rename"; exit 1; }
# mk <name> <bound line>...: a contract with these bounds
mk() { local f="$tmp/c/$1.md" b; shift
  { printf -- '---\nid: 1\ntitle: t\nbounds:\n'; for b in "$@"; do printf '  - %s\n' "$b"; done; printf 'wall: only a test\n---\n'; } > "$f"; }
cb() { (cd "$tmp/repo" || exit 9; bash "$core/scripts/check-bounds.sh" "$@") 2>&1; }
fail=0; n=0
# t <case> <contract> <exit> <line>...: exactly these lines and this exit code on main...work
t() { local what="$1" c="$2" want="$3" out rc w; shift 3; n=$((n + 1))
  out="$(cb "../c/$c.md" "$R")"; rc=$?; out="$(printf '%s\n' "$out" | tr -d '\r')"
  w="$(printf '%s\n' "$@")"
  [ "$rc" = "$want" ] && [ "$out" = "$w" ] ||
    { echo "FAIL ($what): want exit $want and:"; printf '%s\n' "$w" | sed 's/^/    /'; echo "  got exit $rc and:"; printf '%s\n' "$out" | sed 's/^/    /'; fail=1; }
}
# u <case> <argument>...: a usage error, exit 2 and never an OK
u() { local what="$1" out rc; shift; n=$((n + 1))
  out="$(cb "$@")"; rc=$?
  { [ "$rc" = 2 ] && ! printf '%s\n' "$out" | grep -q 'check-bounds: OK'; } ||
    { echo "FAIL (usage, $what): want exit 2 and no OK, got exit $rc:"; printf '%s\n' "$out" | sed 's/^/    /'; fail=1; }
}
mk within 'src/* 6';  t "within a bound" within 0 'src/* 5/6' 'check-bounds: OK'
mk exact 'src/* 5';   t "exactly at the bound" exact 0 'src/* 5/5' 'check-bounds: OK'
mk over 'src/* 4';    t "one over" over 1 'src/* 5/4' 'check-bounds: OVER src/* 5/4'
sed 's/$/\r/' "$tmp/c/over.md" > "$tmp/c/crlf.md"; t "a CRLF contract reads the same" crlf 1 'src/* 5/4' 'check-bounds: OVER src/* 5/4'
mk nomatch 'nowhere/* 0'; t "files no bound matches are not limited" nomatch 0 'check-bounds: WARN nowhere/* matches no file' 'nowhere/* 0/0' 'check-bounds: OK'
mk anchored 'three.txt 0'; t "a glob holds from the root" anchored 0 'check-bounds: WARN three.txt matches no file' 'three.txt 0/0' 'check-bounds: OK'
mk casey 'SRC/* 0';   t "letter case counts" casey 0 'check-bounds: WARN SRC/* matches no file' 'SRC/* 0/0' 'check-bounds: OK'
mk removed 'lib/* 1'; t "removed lines do not count" removed 0 'lib/* 1/1' 'check-bounds: OK'
mk binary 'bin/* 1';  t "a binary file counts as 0 and is named" binary 0 'binary: bin/blob.bin counts as 0' 'bin/* 1/1' 'check-bounds: OK'
mk binover 'bin/* 0'; t "a binary file beside an overrun" binover 1 'binary: bin/blob.bin counts as 0' 'bin/* 1/0' 'check-bounds: OVER bin/* 1/0'
mk binonly 'bin/blob.bin 0'; t "a binary file alone is within 0" binonly 0 'binary: bin/blob.bin counts as 0' 'bin/blob.bin 0/0' 'check-bounds: OK'
mk two 'src/* 5' 'lib/* 1'; t "two globs within" two 0 'src/* 5/5' 'lib/* 1/1' 'check-bounds: OK'
mk twoone 'lib/* 0' 'src/* 5'; t "two globs, one over: the contract's order" twoone 1 'lib/* 1/0' 'src/* 5/5' 'check-bounds: OVER lib/* 1/0'
mk twoover 'src/* 4' 'lib/* 0'; t "two globs, both over" twoover 1 'src/* 5/4' 'lib/* 1/0' 'check-bounds: OVER src/* 5/4' 'check-bounds: OVER lib/* 1/0'
mk both 'src/three.txt 2' 'src/* 5'; t "a file in two globs counts in both" both 1 'src/three.txt 3/2' 'src/* 5/5' 'check-bounds: OVER src/three.txt 3/2'
printf -- '---\nid: 1\ntitle: t\n---\n' > "$tmp/c/nob.md"; t "no bounds" nob 0 'check-bounds: no bounds'
printf -- '---\nid: 1\ntitle: t\n---\nbounds:\n  - src/* 0\n' > "$tmp/c/body.md"; t "bounds in the body are no bounds" body 0 'check-bounds: no bounds'
# #849: a front matter fenced at line 1 (a "```yaml" or "```" line, `---` ... `---`, "```", the body below) reads as the same
# contract unfenced, whatever key is last: the closing `---`, the fence and the body are never a bound or a touches item
fz() { local n="$1" f="$2"; shift 2; { printf -- '---\nid: 1\n'; printf '%s\n' "$@"; printf -- '---\n'; } > "$tmp/c/$n.md"
  { printf '%s\n' "$f"; cat "$tmp/c/$n.md"; printf '```\n\nThe body.\n'; } > "$tmp/c/$n-f.md"; }
fz bl '```yaml' 'wall: w' 'bounds:' '  - src/* 6'; fz tl '```' 'bounds:' '  - src/* 6' 'touches: [src/three.txt, bin, docs, lib, new, old]'
for c in bl tl; do t "unfenced, the last key ($c)" $c 0 'src/* 5/6' 'check-bounds: OK'; t "fenced, the last key ($c)" $c-f 0 'src/* 5/6' 'check-bounds: OK'; done
printf -- '---\nid: 1\ntitle: t\n---\n```yaml\n---\nbounds:\n  - src/* 0\n---\n```\n' > "$tmp/c/low.md"; t "a fence below line 1 is no front matter" low 0 'check-bounds: no bounds'
printf -- '---\nid: 1\ntitle: t\nbounds: []   # none\n---\n' > "$tmp/c/emp.md"; t "an empty inline list is no bounds (#849)" emp 0 'check-bounds: no bounds'
# `**/` (#529): zero or more folders, also at the start and twice; `*/` alone still needs a slash
mk zero 'src/**/*.txt 5' '**/src/three.txt 3' '**/two.txt 2' '**/src/**/*.txt 5' 'src/**/two.txt 2' 'src/*/three.txt 0'
t "a **/ matches zero or more folders" zero 0 'src/**/*.txt 5/5' '**/src/three.txt 3/3' '**/two.txt 2/2' '**/src/**/*.txt 5/5' 'src/**/two.txt 2/2' 'check-bounds: WARN src/*/three.txt matches no file' 'src/*/three.txt 0/0' 'check-bounds: OK'
mk zover 'src/**/*.txt 4'; t "a **/ bound over, the file directly in the folder counted" zover 1 'src/**/*.txt 5/4' 'check-bounds: OVER src/**/*.txt 5/4'
mk renamed 'new/* 10' 'old/* 0'; t "a renamed file counts by its new path" renamed 1 'new/* 11/10' 'old/* 0/0' 'check-bounds: OVER new/* 11/10'
u "no range" ../c/within.md; u "a range without three dots" ../c/within.md main
u "a contract that cannot be read" ../c/absent.md "$R"   # a range git cannot read: the next case
mk within2 'src/* 6'; n=$((n + 1)); o="$(cb ../c/within2.md main...no-such-branch)"; rc=$?
{ [ "$rc" = 2 ] && printf '%s\n' "$o" | grep -qF "in the repository" && printf '%s\n' "$o" | grep -qF "/repo" && printf '%s\n' "$o" | grep -qF "run it from the project's root"; } ||
  { echo "FAIL (an unreadable range names the repository it read): want exit 2, the repository and the advice, got exit $rc:"; printf '%s\n' "$o" | sed 's/^/    /'; fail=1; }
mk bad1 'src/* lots'; u "a malformed bound" ../c/bad1.md "$R"
mk bad2 'src/* 5' 'lib/*'; u "a malformed bound beside a good one" ../c/bad2.md "$R"
for v in 'src/* 99999999999999999999' 'src/[* 1'; do mk bad3 "$v"; for r in main...main; do n=$((n + 1)); o="$(cb ../c/bad3.md "$r")"; rc=$?; { [ "$rc" = 2 ] && printf '%s\n' "$o" | grep -qF "$v" && ! printf '%s\n' "$o" | grep -q 'check-bounds: OK'; } || { echo "FAIL (a bad bound, $v on $r): want exit 2 and a line naming it, got exit $rc:"; printf '%s\n' "$o" | sed 's/^/    /'; fail=1; }; done; done
# #615: never an OK from a folder that is not the contract's repository. The header's `touches:` (a file, a folder or a glob per
# item, inline or a block list) none of whose items is among the folder's tracked files or the range's files, or its
# `repository: <owner>/<name>` that the folder's origin does not end with (`.git` dropped, letter case ignored; no origin: not it):
# exit 2 and one line naming why, no bound's line. Without them, and in the right repository, as before.
# mkh <name> <header line>...: its one bound is src/* 6, or B's; B empty: no `bounds:`
mkh() { local f="$tmp/c/$1.md" b="${B-src/* 6}"; shift; { printf -- '---\nid: 1\n'; printf '%s\n' "$@"; [ -z "$b" ] || printf 'bounds:\n  - %s\n' "$b"; printf 'wall: only a test\n---\n'; } > "$f"; }
# ot <path>...: their lines outside touches; O: those of main...work when src/ alone is covered; ov <path> <added>...: their OVER lines under `touches: [none]`; N8: those of main...work
ot() { printf 'check-bounds: WARN %s is outside touches\n' "$@"; }; O="$(ot bin/blob.bin bin/note.txt docs/free.txt lib/old.txt new/moved.txt old/moved.txt)"
ov() { printf 'check-bounds: OVER %s %s/0\n' "$@"; }; N8="$(ov bin/blob.bin 0 bin/note.txt 1 docs/free.txt 50 lib/old.txt 1 new/moved.txt 11 old/moved.txt 0 src/sub/two.txt 2 src/three.txt 3)"
# rf <case> <contract> <text>...: refused - exit 2 and exactly one line, which holds every text
rf() { local what="$1" c="$2" out rc x ok=1; shift 2; n=$((n + 1))
  out="$(cb "../c/$c.md" "$R")"; rc=$?; out="$(printf '%s\n' "$out" | tr -d '\r')"; [ "$rc" = 2 ] && [ "$(printf '%s\n' "$out" | grep -c .)" = 1 ] || ok=0
  for x in "$@"; do printf '%s\n' "$out" | grep -qF -- "$x" || ok=0; done
  [ $ok = 1 ] || { echo "FAIL ($what): want exit 2 and one line holding: $*"; echo "  got exit $rc and:"; printf '%s\n' "$out" | sed 's/^/    /'; fail=1; }; }
mkh tin 'touches: [app/main.c, src/three.txt]'; t "one of the touches is in the folder" tin 0 'check-bounds: WARN touches app/main.c matches nothing' "$O" 'src/* 5/6' 'check-bounds: OK'
mkh tdir 'touches:' '  - app/' '  - docs/   # a folder'; t "touches as a block list, a folder" tdir 0 'check-bounds: WARN touches app/ matches nothing' "$(ot bin/blob.bin bin/note.txt lib/old.txt new/moved.txt old/moved.txt)" 'src/* 5/6' 'check-bounds: OK'
mkh tglob 'touches: [src/**/thr*.txt]'; t "a glob among the touches" tglob 0 "$O" 'src/* 5/6' 'check-bounds: OK'
mkh tempty 'touches: []'; t "empty touches: as without them" tempty 0 'src/* 5/6' 'check-bounds: OK'
mkh tnone 'touches: [app/main.c, web/, lib/*.go]'
rf "none of the touches is in the folder" tnone "check-bounds: none of the contract's touches" 'app/main.c web/ lib/*.go' '/repo' "$R"
sed 's#src/\* 6#src/* 4#' "$tmp/c/tnone.md" > "$tmp/c/tover.md"; t "the refusal stands in for an OK only: an OVER there is still said" tover 1 'src/* 5/4' 'check-bounds: OVER src/* 5/4'
g checkout -q main   # the checkout on the base: a file only the range's head has is still the contract's
t "a touched file only in the range" tin 0 'check-bounds: WARN touches app/main.c matches nothing' "$O" 'src/* 5/6' 'check-bounds: OK'; rf "none of the touches, on the base" tnone "none of the contract's touches"
g checkout -q work
mkh rin 'repository: acme/front   # the first repository' 'touches: [src/, bin/, docs/, lib/, new/, old/]'; mkh rout 'repository: acme/back'
rf "a repository named, the folder without an origin" rin 'check-bounds: the origin' 'acme/front' '/repo'
for o in https://github.com/Acme/front.git git@github.com:acme/front https://github.com/acme/front/; do g remote remove origin 2>/dev/null; g remote add origin "$o"
  t "the contract's repository ($o)" rin 0 'src/* 5/6' 'check-bounds: OK'; rf "another repository ($o)" rout 'check-bounds: the origin' "${o%/}" 'acme/back' '/repo'; done
g remote set-url origin https://github.com/bigacme/front.git; rf "a longer owner's name is another repository" rin 'bigacme/front' 'acme/front'
# #910: `touches: [none]`, inline, quoted or a block list: nothing is changed, with and without bounds
B='' mkh no1 'touches: [none]'; B='lib/* 0' mkh no2 'touches: ["none"]'; B='src/* 4' mkh no3 'touches:' '  - none'; B='' mkh no4 'repository: acme/back' 'touches: [none]'; mkh no5 'touches: [none, src/]'
R=main...main t "none, nothing changed, no bounds" no1 0 'check-bounds: OK'; R=main...main t "none quoted, nothing changed, a bound" no2 0 'lib/* 0/0' 'check-bounds: OK'
t "none as a block list, a bound over: its own OVER first, then one a file (added, deleted, binary)" no3 1 'check-bounds: touches is none, 8 changed' 'src/* 5/4' 'check-bounds: OVER src/* 5/4' "$N8"
R=main...main rf "none in another repository, nothing changed there" no4 'check-bounds: the origin' 'acme/back' '/repo'; R=main...no-such rf "none, an unreadable range" no1 'check-bounds: cannot read main...no-such' "run it from the project's root"
t "none beside another item is an ordinary item" no5 0 'check-bounds: WARN touches none matches nothing' "$O" 'src/* 5/6' 'check-bounds: OK'
# #909: what covers a file, each path of main...work by one form only; a rename outside is both its paths
B='bin/note.txt 1' mkh o1 'touches: [docs, lib/, src/sub/**, **/moved.txt, src/three.txt]'; t "covered by a folder without and with its slash, dir/**, **/x, a file, a bound alone" o1 0 "$(ot bin/blob.bin)" 'bin/note.txt 1/1' 'check-bounds: OK'
B='bin/* 1' mkh o2 'touches: [**/src/**/t*.txt]'; t "two **/ in one item, the first zero folders and the second one" o2 0 "$(ot docs/free.txt lib/old.txt new/moved.txt old/moved.txt)" 'binary: bin/blob.bin counts as 0' 'bin/* 1/1' 'check-bounds: OK'
B='bin/* 1' mkh o7 'touches: [**/src/**/two.txt]'; t "#927: two **/ in one item, its only file one git's own patterns miss: found, and covered" o7 0 "$(ot docs/free.txt lib/old.txt new/moved.txt old/moved.txt src/three.txt)" 'binary: bin/blob.bin counts as 0' 'bin/* 1/1' 'check-bounds: OK'
B='src/* 4' mkh o3 'touches: [src/three.txt]'; t "files outside touches beside an OVER" o3 1 "$O" 'src/* 5/4' 'check-bounds: OVER src/* 5/4'
B='' mkh o4 'touches: [src/three.txt]'; R=main...no-such t "touches without bounds: the one line, the range not read" o4 0 'check-bounds: no bounds'
g remote remove origin
# #586: one pair of matching surrounding quotes is dropped from a glob; one quote alone, mismatched or inside, is kept
mk q1 '"src/*" 4' "'src/*' 6" '"**/two.txt" 1'; t "quoted globs read without their quotes" q1 1 'src/* 5/4' 'src/* 5/6' '**/two.txt 2/1' 'check-bounds: OVER src/* 5/4' 'check-bounds: OVER **/two.txt 2/1'
mk q2 '"src/* 6' "\"src/*' 6" 'src/"x"/* 0'; t "one quote, mismatched or inner quotes: kept" q2 0 'check-bounds: WARN "src/* matches no file' '"src/* 0/6' "check-bounds: WARN \"src/*' matches no file" "\"src/*' 0/6" 'check-bounds: WARN src/"x"/* matches no file' 'src/"x"/* 0/0' 'check-bounds: OK'
# #586: a glob matching neither a file tracked at the head nor a diff path (old or new side) warns; the exit stays
g checkout -q main; mkdir -p "$tmp/repo/keep"; lines keep/same.txt 2; lines keep/naïve.txt 2; g add -A; g commit -q -m keep   # main...work is unchanged
g checkout -q -b del; g rm -q lib/old.txt; g commit -q -m del; R='main...del'
mk w1 'lib/* 0' 'keep/same.txt 0' 'keep/naïve.txt 0' 'kep/* 0'; t "a deleted path and untouched files are silent, a typo warns" w1 0 'lib/* 0/0' 'keep/same.txt 0/0' 'keep/naïve.txt 0/0' 'check-bounds: WARN kep/* matches no file' 'kep/* 0/0' 'check-bounds: OK'
R='main...'; t "an empty head reads HEAD" w1 0 'lib/* 0/0' 'keep/same.txt 0/0' 'keep/naïve.txt 0/0' 'check-bounds: WARN kep/* matches no file' 'kep/* 0/0' 'check-bounds: OK'

# #747: `[` and `]` in a touches item and in a bound's glob are literal characters (a Next.js route); on br: the route 3 added lines, src/app/d 1
g checkout -q main; g checkout -q -b br; mkdir -p "$tmp/repo/src/app/[id]" "$tmp/repo/src/app/d"; lines 'src/app/[id]/page.tsx' 3; lines src/app/d/page.tsx 1; g add -A; g commit -q -m br; R='main...br'
mkh b1 'touches: [src/app/[id]/page.tsx]'; t "a touches path with [ ] is found" b1 0 'src/* 4/6' 'check-bounds: OK'
mk b2 'src/app/[id]/page.tsx 2'; t "a bound glob with [ ] is literal, not a character class" b2 1 'src/app/[id]/page.tsx 3/2' 'check-bounds: OVER src/app/[id]/page.tsx 3/2'
# wn <case> <contract>: OK, the bound checked, and exactly one WARN line, which names nope.c (the one item that matches nothing)
wn() { local out rc w; n=$((n + 1)); out="$(cb "../c/$2.md" "$R")"; rc=$?; out="$(printf '%s\n' "$out" | tr -d '\r')"; w="$(printf '%s\n' "$out" | grep '^check-bounds: WARN ')"
  [ "$rc" = 0 ] && [ "$(printf '%s\n' "$w" | grep -c 'nope\.c')" = 1 ] && [ "$(printf '%s\n' "$w" | grep -c .)" = 1 ] && [ "$(printf '%s\n' "$out" | grep -v '^check-bounds: WARN ')" = "$(printf 'src/* 4/6\ncheck-bounds: OK')" ] ||
    { echo "FAIL ($1): want exit 0, one WARN naming nope.c, 'src/* 4/6', OK; got exit $rc and:"; printf '%s\n' "$out" | sed 's/^/    /'; fail=1; }; }
mkh b3 'touches: [keep/same.txt, src/app/[id]/page.tsx, nope.c]'; wn "inline: the items after a [ ] path are read, one matching nothing warns" b3
mkh b4 'touches:' '  - src/app/[id]/page.tsx' '  - nope.c'; wn "a block list: a [ ] path, one item matching nothing warns" b4
# #909, #910 on ou: a non-ASCII path in a touched folder and one outside, a mode-only change, a deletion, a [ ] path and the neighbour it would match as a character class
g checkout -q main; g checkout -q -b ou; mkdir -p "$tmp/repo/src/app/[id]" "$tmp/repo/src/app/d" "$tmp/repo/docs"; lines 'src/app/[id]/page.tsx' 3; lines src/app/d/page.tsx 1; lines docs/naïve.txt 2; lines lib/naïve.txt 1
g rm -q lib/old.txt; g add -A; g update-index --chmod=+x keep/same.txt; g commit -q -m ou; g checkout -q -f main; R='main...ou'
B='old/* 0' mkh o5 'touches: [docs/, src/app/[id]/page.tsx]'; t "a non-ASCII path under a folder and a [ ] path are covered; a mode change, a deletion and the neighbour are outside" o5 0 "$(ot keep/same.txt lib/naïve.txt lib/old.txt src/app/d/page.tsx)" 'old/* 0/0' 'check-bounds: OK'
t "none without bounds: a mode-only change and a deletion are OVER too" no1 1 'check-bounds: touches is none, 6 changed' "$(ov docs/naïve.txt 2 keep/same.txt 0 lib/naïve.txt 1 lib/old.txt 0 'src/app/[id]/page.tsx' 3 src/app/d/page.tsx 1)"
# #927: a file moved inside a touched folder: both its paths are covered by the plain folder (a rename read as one names the old path outside)
g checkout -q -b mv work; g mv src/three.txt src/sub/moved3.txt; g commit -q -m mv; R='work...mv'
g diff --numstat "$R" | grep -qF '=>' || { echo "FAIL: git does not see the move inside src/ as a rename"; exit 1; }
B='docs/* 0' mkh o8 'touches: [src]'; t "#927: a file moved inside a touched folder is not outside" o8 0 'docs/* 0/0' 'check-bounds: OK'
# #738: `<merge>^!` counts only the lines the merge itself added (`++` in the combined patch: in neither parent)
mkdir -p "$tmp/repo/tests"; g checkout -q main; lines tests/s.txt 2; g add -A; g commit -q -m s
g checkout -q -b side; printf 'main 1\nmain 2\nmain 3\n' >> "$tmp/repo/tests/s.txt"; lines tests/main.txt 4; g add -A; g commit -q -m side
g checkout -q -b clean main; lines tests/pr.txt 3; g add -A; g commit -q -m pr; g merge -q --no-ff -m clean side; M1="$(g rev-parse HEAD)"
g checkout -q -b both main; printf 'pr 1\npr 2\n' >> "$tmp/repo/tests/s.txt"; g add -A; g commit -q -m pr2; g merge -q side >/dev/null 2>&1
lines tests/s.txt 2; printf 'pr 1\npr 2\nmain 1\nmain 2\nmain 3\nnew 1\nnew 2\n' >> "$tmp/repo/tests/s.txt"; g add -A; g commit -q -m both; M2="$(g rev-parse HEAD)"
[ "$(g show --format= "$M2" | grep -c '^++[^+]')" = 2 ] || { echo "FAIL: the fixture's merge does not mark exactly its own 2 lines ++"; exit 1; }
mk m0 'tests/** 0'; mk m1 'tests/** 1'
R="$M1^!"; t "a merge that adds no line of its own: main's lines are not counted" m0 0 'tests/** 0/0' 'check-bounds: OK'
R="$M2^!"; t "a merge keeping both sides and adding 2 lines counts exactly 2" m1 1 'tests/** 2/1' 'check-bounds: OVER tests/** 2/1'
B='lib/* 0' mkh o6 'touches: [lib/]'; t "#909: of a merge only the path it changed itself is outside, not main's tests/main.txt" o6 0 "$(ot tests/s.txt)" 'lib/* 0/0' 'check-bounds: OK'
# #857: run inside a nested git (the state repository: <project>/coordinator with its own .git) that would refuse, the enclosing repository is
# read, once; a relative contract path is read from the caller's folder. Pinned, green before it: a worktree, and the refusals (#615).
# nt <case> <folder> <contract path> <exit> [<line>...]: as t, run in that folder; without lines: that exit and never an OK
nt() { local what="$1" d="$2" c="$3" want="$4" out rc w; shift 4; n=$((n + 1))
  out="$(cd "$d" && bash "$core/scripts/check-bounds.sh" "$c" "$R" 2>&1)"; rc=$?; out="$(printf '%s\n' "$out" | tr -d '\r')"; w="$(printf '%s\n' "$@")"
  [ "$rc" = "$want" ] && { [ $# = 0 ] && ! printf '%s\n' "$out" | grep -q 'check-bounds: OK' || [ "$out" = "$w" ]; } ||
    { echo "FAIL ($what): want exit $want and:"; printf '%s\n' "${w:-(no OK)}" | sed 's/^/    /'; echo "  got exit $rc and:"; printf '%s\n' "$out" | sed 's/^/    /'; fail=1; }; }
ns="$tmp/repo/coordinator"; git init -q -b main "$ns"; mkdir -p "$ns/briefs"; R='main...work'; g worktree add -q "$tmp/wt" work 2>/dev/null
mkh n1 'touches: [src/three.txt, bin, docs, lib, new, old]'; cp "$tmp/c/n1.md" "$tmp/c/tnone.md" "$tmp/c/no1.md" "$ns/briefs/"
nt "#857: a nested git's subfolder, the range not in it" "$ns/briefs" n1.md 0 'src/* 5/6' 'check-bounds: OK'
git -C "$ns" -c user.email=t@t -c user.name=t commit -q --allow-empty -m state; git -C "$ns" branch -q work
nt "#857: a nested git that has the range's names, the touches not in it" "$ns" briefs/n1.md 0 'src/* 5/6' 'check-bounds: OK'
nt "#857: a nested git, the enclosing repository not the contract's either: refused" "$ns" briefs/tnone.md 2
nt "#910: none in a nested git that has the range's names: the enclosing repository's change is OVER" "$ns/briefs" no1.md 1 'check-bounds: touches is none, 8 changed' "$N8"
git -C "$ns" remote add origin https://github.com/acme/state.git; B='' mkh no6 'repository: acme/state' 'touches: [none]'; nt "#910: none, the nested git is the contract's own repository: read there" "$ns" ../../c/no6.md 0 'check-bounds: OK'; git -C "$ns" remote remove origin
nt "#857: a worktree's subfolder, a relative path" "$tmp/wt/src" ../../c/n1.md 0 'src/* 5/6' 'check-bounds: OK'
nt "#615: outside any repository" "$tmp/c" n1.md 2
# #857, round 2: a worktree of the project inside its main checkout (<project>/.claude/worktrees/<x>) is the same repository, not a git nested in another one:
# its own refusal (#615) stands, never an OK read once more in the main checkout on the main checkout's HEAD. w615 (from work) has no tests/main.txt, the main checkout (on both) tracks it
wi="$tmp/repo/.claude/worktrees/w615"; g worktree add -q -b w615 "$wi" work 2>/dev/null; mkh n2 'touches: [tests/main.txt]'; R='main...HEAD'; n=$((n + 1))
[ -f "$tmp/repo/tests/main.txt" ] && [ -f "$wi/src/three.txt" ] && [ ! -e "$wi/tests" ] || { echo "FAIL: the fixture's main checkout lacks tests/main.txt, or its worktree w615 is not on work's files"; exit 1; }
o="$(cd "$wi" && bash "$core/scripts/check-bounds.sh" "$tmp/c/n2.md" "$R" 2>&1)"; rc=$?; o="$(printf '%s\n' "$o" | tr -d '\r')"
{ [ "$rc" = 2 ] && [ "$(printf '%s\n' "$o" | grep -c .)" = 1 ] && printf '%s\n' "$o" | grep -F "check-bounds: none of the contract's touches" | grep -F 'tests/main.txt' | grep -qF '/worktrees/w615'; } ||
  { echo "FAIL (#857: a refusing worktree inside the main checkout stays refused): want exit 2 and one line holding: check-bounds: none of the contract's touches, tests/main.txt, /worktrees/w615"; echo "  got exit $rc and:"; printf '%s\n' "$o" | sed 's/^/    /'; fail=1; }

echo "check-bounds ($kind): $n cases, $( [ $fail = 0 ] && echo all pass || echo FAILURES )"
exit $fail
