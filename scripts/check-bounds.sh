#!/usr/bin/env bash
# A contract's bounds against the real diff (#381; the implementation on every OS; check-bounds.ps1 is a thin shim over it - the same lines and codes).
#   scripts/check-bounds.sh <contract> <base>...<head>|<merge>^!      run from inside the repository
#   scripts/check-bounds.sh --parse <contract>      the one reader of a contract (#849): no range, no git; check-contract reads through it
# The repository is the caller's folder's, a relative contract path is read from that folder. Inside a git nested in another repository (the state repository,
# <project>/coordinator) a refusal for the folder (#615, or a range it cannot read) is tried once more in the repository enclosing its top level (#857).
# `<merge>^!` (#738, a merge commit): per file only the lines the merge itself added, in neither parent (all `+` columns of
# the combined patch). In touches and a bound's glob `[` `]` are literal (#747): an inline list drops only its outer pair
# and splits on `,`; a block item is one item. A touches item found nowhere: `check-bounds: WARN touches <item> ...`.
# With bounds and a touches item found, a path of the diff (either side) that no touches item covers and no bound's glob matches: `check-bounds: WARN <path>
# is outside touches` (#909), a warning only, after those lines and before the bounds'. An item covers a file, a folder or, with `*` or `?`, a glob.
# `touches: [none]`, its one item (#910): nothing is changed. A changed file: `check-bounds: touches is none, <n> changed` before the bounds' lines, one
# `check-bounds: OVER <path> <added>/0` a file after the bounds' own, exit 1; none: OK, also without bounds. A nested git: the enclosing repository is read, unless its origin is `repository:`.
# The bounds: the lines `- <glob> <max added lines>` under `bounds:` of the contract's block (its front matter, a
# top-level `contract:`, else the file; check-contract reads the same block, through --parse). A glob holds the whole path from the root, `*`
# crosses folders, `**/` is zero or more folders (#529), letter case counts. Per bound the added lines of
# `git diff --numstat --no-renames` of the files it matches (a file in two globs counts in both; a rename by its new path, all its lines added; a file no bound matches
# is not limited): `<glob> <added>/<max>`, a binary file it matches named before it, `binary: <path> counts as 0`, and
# `check-bounds: WARN <glob> matches no file` before it for a glob matching no path of the diff (either side) nor a file
# tracked at the head (#586). One pair of matching surrounding quotes (`"..."`, `'...'`) is dropped from a glob (#586).
# Then `check-bounds: OK`, or one `check-bounds: OVER <glob> <added>/<max>` per bound over. No bound: the one line
# `check-bounds: no bounds` (not for `none`). Exit 0 OK or no bounds, 1 OVER, 2 usage, an unreadable contract or range, a malformed bound
# (also a max too large for a long, or a `[` not closed: refused before the diff is read, the line naming the bound),
# the #615 refusal (touches found nowhere, or another repository's origin; with touches found nowhere an OVER is still reported, exit 1).
# --parse prints the block, each line as `//l <line>`: the front matter from `---` at line 1 (or at line 2 under a fence line, "```yaml" or "```",
# a fence at line 1 only) to the closing `---`, so no key holds that `---`, a fence or the body; else a top-level `contract:`, its
# indent dropped; else the file. Among them `//t <touches item>`, `//r <repository>`, a bound as `<glob> <max>`, a malformed bound after
# one blank, one quoted whole (#845) with its right form: ` - "*.lua 1400" (the right form: - "*.lua" 1400)`; `bounds: []` is no bound. Exit 0; 2 unreadable.
usage() { sed -n '2,4s/^# \{0,1\}//p' "$0" >&2; exit 2; }
# globmatch <path> <glob> [<from>]: the glob matches the path; each `**/` from <from> on: none, or `*/` (one or more folders)
globmatch() { local f="${3:-0}" r a e; r="${2:$f}"; case "$r" in *'**/'*) a="${2:0:$f}${r%%'**/'*}"; r="${r#*'**/'}"
  globmatch "$1" "$a$r" ${#a} || globmatch "$1" "$a*/$r" $((${#a} + 2)) ;; *) e="${2//\[/[[]}"; case "$1" in $e) return 0 ;; esac; return 1 ;; esac; }
[ $# -eq 2 ] || usage
c="$1" range="$2" m=""; if [ "$c" = --parse ]; then c="$2"; else case "$range" in ?*'^!') m="${range%??}" ;; *...*) ;; *) usage ;; esac; fi
{ [ -f "$c" ] && [ -r "$c" ]; } || { echo "check-bounds: cannot read $c"; exit 2; }
# the bounds as `<glob> <max>`, a malformed line with a leading blank
prs='
  # the items of touches (inline, il, or a block list) as `//t <item>`; repository as `//r <value>`
  function item(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); if (s ~ /^".*"$/ || s ~ /^\047.*\047$/) s = substr(s, 2, length(s) - 2)
    if (s != "" && s !~ /^#/) print "//t " s }
  function tks(v,   a, k, m, o, q) { sub(/[ \t]#.*$/, "", v); sub(/[ \t]+$/, "", v)
    if (!il && v ~ /^[ \t]*-[ \t]/) { sub(/^[ \t]*-[ \t]+/, "", v); item(v); return }
    o = v; q = v; if (il && gsub(/\]/, "", q) > gsub(/\[/, "", o)) { sub(/\][^]]*$/, "", v); il = 0 }
    m = split(v, a, ","); for (k = 1; k <= m; k++) item(a[k]) }
  { sub(/\r$/, ""); if (NR == 1 && substr($0, 1, 3) == "\357\273\277") $0 = substr($0, 4); L[++n] = $0 }
  END { s = 1; e = n; f = (L[1] ~ /^```(yaml)?[ \t]*$/ && L[2] ~ /^---[ \t]*$/)   # #849: a fence line, at line 1 only
    if (L[1 + f] ~ /^---[ \t]*$/) { s = 2 + f; for (i = s; i <= n; i++) if (L[i] ~ /^---[ \t]*$/) { e = i - 1; break } }
    else for (i = 1; i <= n; i++) if (L[i] ~ /^contract:[ \t]*$/) { s = i + 1; ind = 1000
      for (j = s; j <= n; j++) { if (L[j] ~ /^[^ \t]/) { e = j - 1; break }
        if (L[j] ~ /[^ \t]/) { match(L[j], /^[ \t]*/); if (RLENGTH < ind) ind = RLENGTH } }
      for (j = s; j <= e; j++) L[j] = substr(L[j], ind + 1); break }
    for (i = s; i <= e; i++) { l = L[i]; print "//l " l
      if (l ~ /^[a-z_]+:/) { on = 0; tk = (l ~ /^touches:/); if (tk) { v = substr(l, 9); sub(/^[ \t]+/, "", v); il = sub(/^\[/, "", v); tks(v) }
        if (l ~ /^repository:/) { v = substr(l, 12); sub(/[ \t]#.*$/, "", v); gsub(/[ \t"\047]/, "", v); if (v != "") print "//r " v } }
      if (tk) { if (l !~ /^[a-z_]+:/) tks(l); continue }
      if (l ~ /^[a-z_]+:/) { if (l ~ /^bounds:/) { on = 1; sub(/^bounds:[ \t]*(\[[ \t]*\][ \t]*)?/, "", l); if (l !~ /^(#.*)?$/) print " " L[i] }; continue }
      if (!on || l ~ /^[ \t]*(#.*)?$/) continue
      if (l !~ /^[ \t]*-[ \t]+[^ \t]+[ \t]+[0-9]+([ \t]+#.*)?[ \t]*$/) {   # #845: a bound quoted whole is named with its right form
        h = l; sub(/^[ \t]*-[ \t]+/, "", h); split(h, a, /[ \t]+/); q = substr(h, 1, 1); k = length(a[2])
        if ((q == "\"" || q == "\047") && a[1] != q && a[2] ~ /^[0-9]+["\047]$/ && substr(a[2], k) == q && a[3] ~ /^(#.*)?$/)
          l = l " (the right form: - " a[1] q " " substr(a[2], 1, k - 1) ")"
        print " " l; continue }
      sub(/^[ \t]*-[ \t]+/, "", l); split(l, a, /[ \t]+/); x = a[2]; q = substr(a[1], 1, 1)
      if (length(a[1]) > 2 && (q == "\"" || q == "\047") && substr(a[1], length(a[1])) == q) a[1] = substr(a[1], 2, length(a[1]) - 2)   # #586
sub(/^0+/, "", x); y = a[1]; gsub(/\[[^]]+\]/, "", y)
      if (length(x) > 19 || (length(x) == 19 && x > "9223372036854775807") || index(y, "[")) { print " " L[i]; continue }
      print a[1] " " a[2] } }'
[ "$1" != --parse ] || LC_ALL=C exec awk "$prs" "$c"; b="$(LC_ALL=C awk "$prs" "$c")"
tch="$(printf '%s\n' "$b" | sed -n 's#^//t ##p')"; repo="$(printf '%s\n' "$b" | sed -n 's#^//r ##p' | head -n 1)"; b="$(printf '%s\n' "$b" | grep -v '^//')"
bad="$(printf '%s\n' "$b" | sed -n 's/^ //p' | head -n 1)"
[ -z "$bad" ] || { echo "check-bounds: a malformed bound (- <glob> <max added lines>): $bad"; exit 2; }
none=""; [ "$tch" != none ] || none=1 tch=""   # #910
[ -n "$b$none" ] || { echo "check-bounds: no bounds"; exit 0; }
# #857: up, before a refusal for the folder: once, the same check in the repository enclosing this one's top level, the contract's path made absolute first;
# only for a nested git that is another repository: a worktree of the enclosing one (the same git folder) keeps its own refusal
up() { local t e; [ -z "${CHECK_BOUNDS_UP:-}" ] && t="$(git rev-parse --show-toplevel 2>/dev/null)" && e="$(git -C "$t/.." rev-parse --show-toplevel 2>/dev/null)" && [ -n "$e" ] &&
    [ "$(cd "$t" && cd "$(git rev-parse --git-common-dir)" && pwd -P)" != "$(cd "$e" && cd "$(git rev-parse --git-common-dir)" && pwd -P)" ] || return 0
  case "$c" in /*|[A-Za-z]:[\\/]*) ;; *) c="$PWD/$c" ;; esac; t="$(cd "$(dirname "$0")" && pwd)/${0##*/}"; cd "$e" && CHECK_BOUNDS_UP=1 exec bash "$t" "$c" "$range"; }
noread() { up; echo "check-bounds: cannot read $range in the repository $(git rev-parse --show-toplevel 2>/dev/null || echo '(none)'): $(printf '%s' "$1" | head -n 1); run it from the project's root"; exit 2; }
lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
own() { local u; o="$(git remote get-url origin 2>/dev/null)"; u="${o%/}"; case "$(lc "/${u%.git}")" in *[/:]"$(lc "${repo%.git}")") ;; *) return 1 ;; esac; }   # the folder's origin is `repository:`
[ -z "$none" ] || { [ -n "$repo" ] && own; } || up   # #910: before the range is read: an empty one in a nested git would be a false OK
if [ -z "$m" ]; then dr="$range"; nums="$(git -c core.quotePath=false diff --numstat --no-renames "$range" 2>&1)" || noread "$nums"
else
  pl="$(git rev-list --parents -n 1 "$m" -- 2>&1)" || noread "$pl"
  np=$(($(printf '%s' "$pl" | wc -w) - 1)); [ $np -ge 2 ] || { echo "check-bounds: $m is not a merge commit"; exit 2; }
  dr="$m^1..$m"; pt="$(git -c core.quotePath=false diff-tree --cc -p --no-commit-id --no-renames --no-ext-diff --no-textconv "$m" 2>&1)" || noread "$pt"
  # as numstat: the added lines are those with a `+` in every parent's column
  nums="$(printf '%s\n' "$pt" | LC_ALL=C awk -v P="$np" 'function fl() { if (p != "") print (bin ? "-" : a) "\t0\t" p }
    BEGIN { while (length(q) < P) q = q "+" }
    /^diff --(cc|combined) / { fl(); p = $0; sub(/^diff --[a-z]+ /, "", p); a = 0; bin = 0; h = 0; next }
    /^@@@/ { h = 1; next }
    h && substr($0, 1, P) == q { a++ }
    !h && /^Binary files / { bin = 1 }
    END { fl() }')"
fi
# #615: a folder that is not the contract's repository counts 0 for every bound: its OK is refused (an OVER is still said)
top="$(git rev-parse --show-toplevel 2>/dev/null)"; wrong=""
[ -z "$repo" ] || own || { up; echo "check-bounds: the origin of the repository $top (${o:-none}) is not the contract's repository $repo: run it inside that repository"; exit 2; }
warn="" any=0 nl=$'\n' cov="" pre=""   # cov: the paths touches or a bound covers, a line each
if [ -n "$tch" ]; then while IFS= read -r x; do
    P=("$x"); case "$x" in *'**/'*) P+=("${x//\*\*\//}") ;; esac
    case "$x" in *[*?]*) P=("${P[@]//\[/\\[}") ;; *) P=(":(literal)$x") ;; esac   # git would read [id] as a character class
    d="$(git -C "$top" -c core.quotePath=false diff --name-only --no-renames "$dr" -- "${P[@]}" 2>/dev/null)"
    # globmatch too: of two `**/` in one item git's two patterns drop none or both
    case "$x" in *[*?]*) while IFS=$'\t' read -r _ _ p; do [ -n "$p" ] && globmatch "$p" "$x" && d="$d$nl$p"; done <<<"$nums" ;; esac
    if [ -n "$d$(git -C "$top" ls-files -- "${P[@]}" 2>/dev/null | head -n 1)" ]; then any=1 cov="$cov$nl$d"
    else warn="${warn}check-bounds: WARN touches $x matches nothing$nl"; fi
  done <<IN
$tch
IN
  [ $any = 1 ] || { up; warn=""; wrong="check-bounds: none of the contract's touches ($(printf '%s' "$tch" | tr '\n' ' ' | sed 's/ $//')) is in the repository $top or in $range: run it inside the contract's repository"; }
fi
over="" outl="" hd="${m:-${range#*...}}" trk="" tl=0
while read -r g m; do [ -n "$g" ] || continue
  a=0 hit=0
  while IFS="$(printf '\t')" read -r x _ p; do
    [ -n "$p" ] && globmatch "$p" "$g" || continue; hit=1 cov="$cov$nl$p"; if [ "$x" = - ]; then outl="${outl}binary: $p counts as 0$nl"; else a=$((a + x)); fi
  done <<IN
$nums
IN
  # #586: a glob matching no path of the diff nor a file tracked at the head (an empty head: HEAD) is named
  if [ $hit = 0 ]; then [ $tl = 1 ] || { trk="$(git -c core.quotePath=false ls-tree -r --full-tree --name-only "${hd:-HEAD}" 2>/dev/null)"; tl=1; }
    while IFS= read -r p; do [ -n "$p" ] && globmatch "$p" "$g" && { hit=1; break; }; done <<IN
$trk
IN
    [ $hit = 1 ] || outl="${outl}check-bounds: WARN $g matches no file$nl"; fi
  outl="$outl$g $a/$m$nl"; [ "$a" -le "$m" ] || over="$over
check-bounds: OVER $g $a/$m"
done <<IN
$b
IN
if [ -n "$none" ]; then d="$(printf '%s\n' "$nums" | LC_ALL=C awk -F '\t' '$3 != "" { print "check-bounds: OVER " $3 " " ($1 == "-" ? 0 : $1) "/0" }')"
  [ -z "$d" ] || { over="$over$nl$d" pre="check-bounds: touches is none, $(($(printf '%s\n' "$d" | wc -l))) changed"; }
elif [ $any = 1 ]; then pre="$(printf '%s\n' "$cov" // "$nums" | LC_ALL=C awk -F '\t' '!s { if ($0 == "//") s = 1; else c[$0]; next }
    $3 != "" && !($3 in c) { print "check-bounds: WARN " $3 " is outside touches" }')"; fi
[ -n "$over" ] || [ -z "$wrong" ] || { echo "$wrong"; exit 2; }; printf '%s' "$warn${pre:+$pre$nl}$outl"
if [ -n "$over" ]; then printf '%s\n' "${over#?}"; exit 1; fi
echo "check-bounds: OK"
