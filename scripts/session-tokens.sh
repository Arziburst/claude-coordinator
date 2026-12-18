#!/usr/bin/env bash
# What a Claude Code session used (the implementation on every OS, no dependencies; session-tokens.ps1 is a thin shim over it).
#   scripts/session-tokens.sh <session-id | id prefix | a subagent's agentId | transcript.jsonl>
#   scripts/session-tokens.sh --since <UTC time 2026-10-05T17:00:00Z, or Unix seconds as resets_at>
#                             every session on the account (all projects: the limits are per account)
#   scripts/session-tokens.sh --prune     delete status files older than 7 days (other projects' too) and the status
#                             line's leftover statusline.*.tmp older than an hour
# Prints lines for RUNS.tsv (CORE §7):
#   <model>  <total>  in=<n> out>=<n> cache_read=<n> cache_write=<n>   — per model, summed from the
#            transcripts and their subagents, each message once; input and cache counts are exact,
#            output is a LOWER BOUND (the transcript stores the count from before a message finished)
#   total    <total>  in=… out>=… cache_read=… cache_write=…          — all models together
#   cost     $<usd>   — one session only: the CLI's own cumulative cost at list price, from the status
#            line's per-session file ~/.claude/coordinator/sessions/<id>.json; absent if never drawn,
#            and for a subagent (its tokens are already counted in its parent session's lines)
#            It is the CLI's counter, not a sum of the transcript (#597): under what the session spent when a process of
#            it ended without a stop (a kill, a crash, a restart: the counter goes on from its last saved state), over
#            the transcript by the requests the CLI makes and does not write there. The priced line says by how much.
#   After a normal stop (claude stop, an exit) Claude Code appends to the transcript a "cost-state"
#   record with the session's own totals, subagents included (2.1.296; the name is internal). When the
#   transcript's LAST such record has no assistant message after it, the model and total lines come
#   from it: out=<n> (exact) instead of out>=, and thinking=<n> at the end (not added to the total);
#   the cost line is its totalCostUSD (before the status file's). Otherwise (no record, or the session
#   ran after it: a crash, a resume) the lines above. --since always sums the messages.
#   time     wall=<m>m active=<m>m start=<UTC> end=<UTC> [first=<UTC>]   — one session or subagent only, the last line:
#            the timestamps of every record in the files counted above (the transcript and its
#            subagents', as one set; a subagent working while the transcript is quiet is active time);
#            wall = the last minus the first; active = wall minus the idle gaps between two consecutive
#            records: a gap inside a tool call (from a tool_use to its own tool_result, matched by id) is
#            work up to 30 minutes, the rest of it idle; a gap inside only a call of a tool that asks a
#            person (a name ending in AskUserQuestion) is idle at any length, the owner's time; any other
#            gap over 5 minutes is idle (a limit, an answer, a sleeping machine); minutes rounded to the
#            nearest, a half up; start and end to the second; absent when no record has a timestamp. start=
#            is the first of them all, a file-history-snapshot record's inner one too: the session's identity for runs
#            and the status line (#597); first= only when the first record with a time of its own is later than it
#   priced   $<usd>  <what it is>[; the cost line is $<usd> less: <why> | $<usd> more: <why> | agrees]   — with --prices,
#            before the time line (#597): the context line's buckets added as printed, so the same requests (each message
#            id once, the subagents', what ran before a compaction or a resume) at the same prices; for one session with
#            a cost line, how far that line (the CLI counter) is from it, both to the fourth place; with unpriced above 0
#            no cause is given: `$<usd> less|more, unpriced=<n>: the requests of a model not in the prices file are not priced here`
#   context  under100k=<requests>/<tokens> 100-200k=… 200-400k=… 400-700k=… over700k=…   — the last line wherever
#            a transcript is read (#342): the requests (each message id once) by their context, input + cache read +
#            cache write (100000 is in 100-200k, 700000 in 400-700k), tokens as the total line sums them; with
#            --prices <file> (coordinator/prices.txt's format, as run-stats reads it; unreadable: exit 2) each bucket
#            adds /$<list-price cost> and the line ends unpriced=<requests of a model not in the file: counted, no cost>
# The status file's token fields are the LAST request's usage, not the session's, so they are ignored.
# Exit 1 when nothing is found or a prefix is ambiguous, 2 on a usage error. Reads the JSON as text.
# --cost-only <session id | id prefix>: the cost line alone, from the status file only (no transcript read: a running
#   session's line as the full run prints it; watch-sessions' OVER, #831); exit 1 when there is no status file or no cost in it.
set -eu
pr="" co=""; a=(); while [ $# -gt 0 ]; do case "$1" in --prices) [ $# -ge 2 ] || exit 2; pr="$2"; shift ;; --cost-only) co=1 ;; *) a+=("$1") ;; esac; shift; done
set -- ${a[@]+"${a[@]}"}; [ -z "$pr" ] || [ -r "$pr" ] || { echo "cannot read the prices file $pr" >&2; exit 2; }
[ $# -ge 1 ] && [ $# -le 2 ] || { sed -n '2,49s/^# \{0,1\}//p' "$0"; exit 2; }
arg="$1"
# an empty or blank id would match every session as a prefix (#209)
[ -n "$(printf '%s' "$arg" | tr -d ' \t')" ] || {
  echo "empty session id: give a session id, a prefix, an agentId or a transcript (CLAUDE_CODE_SESSION_ID may be unset in this tool)" >&2; exit 2; }
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"   # Claude Code's own override of ~/.claude
dir="$cfg/coordinator/sessions"
# scost <status file>: its total_cost_usd to the fourth place (LC_ALL=C: under a decimal-comma locale the BSD awk reads
# 0.0071 as 0; + 1e-12: a midpoint rounds half up, as the record's cost does); nothing when it has none
scost() { LC_ALL=C awk '{ s = s $0 }
    END { if (match(s, /"total_cost_usd"[ \t]*:[ \t]*[0-9.eE+-]+/)) {
            t = substr(s, RSTART, RLENGTH); sub(/^[^:]*:[ \t]*/, "", t); printf "%.4f\n", t + 1e-12 } }' "$1"; }
if [ -n "$co" ]; then   # the header: the status file only, by the full id or a unique prefix
  [ $# -eq 1 ] || exit 2
  s="$dir/$arg.json"
  if [ ! -f "$s" ] && [ -d "$dir" ]; then
    found="$(find "$dir" -maxdepth 1 -type f -name "$arg*.json" 2>/dev/null || true)"
    if [ "$(printf '%s' "$found" | grep -c .)" -gt 1 ]; then
      echo "ambiguous id $arg:" >&2; printf '%s\n' "$found" | sed 's|.*/||; s|\.json$||' | LC_ALL=C sort >&2; exit 1
    fi
    [ -z "$found" ] || s="$found"
  fi
  [ -f "$s" ] || { echo "no status file for $arg (the status line draws it)" >&2; exit 1; }
  c="$(scost "$s")"; [ -n "$c" ] || { echo "no total_cost_usd in the status file of $arg" >&2; exit 1; }
  printf 'cost\t$%s\n' "$c"; exit 0
fi
# rects(line): the record's own timestamp, outside "message": the first on the line when it comes
# before "message" (Claude Code 2.1.296 writes it there), else the last; a tool input inside the
# message may carry others. "" when the line has none. Shared by count and span.
rects='function rects(s,   p, ts, r) { p = index(s, "\"message\":"); ts = ""
    if (match(s, /"timestamp":[ \t]*"[^"]*"/) && p > 0 && RSTART < p) ts = substr(s, RSTART, RLENGTH)
    else { r = s; while (match(r, /"timestamp":[ \t]*"[^"]*"/)) { ts = substr(r, RSTART, RLENGTH); r = substr(r, RSTART + RLENGTH) } }
    sub(/^"timestamp":[ \t]*"/, "", ts); sub(/"$/, "", ts); return ts }'
# sums assistant messages from stdin per model, each message id once (its largest output count);
# with SINCE set, only messages whose timestamp is at or after it (compared to the second, UTC)
count() {
  SINCE="${SINCE:-}" PRICES="$pr" LC_ALL=C awk "$rects"'
    BEGIN { since = substr(ENVIRON["SINCE"], 1, 19); pf = ENVIRON["PRICES"]   # the prices: `<model> <in> <out> <read> <write>…`, $ and / as blanks
      while (pf != "" && (getline l < pf) > 0) { gsub(/\r/, "", l); if (l ~ /^[ \t]*(#|$)/) continue; gsub(/[$\/]/, " ", l); $0 = l; if (NF >= 5) { PI[$1] = $2; PO[$1] = $3; PR[$1] = $4; PW[$1] = $5 } } }
    function num(k,   t) { if (!match(u, "\"" k "\":[ \t]*[0-9]+")) return 0
                           t = substr(u, RSTART, RLENGTH); sub(/^[^:]*:[ \t]*/, "", t); return t + 0 }
    /"type":[ \t]*"assistant"/ && /"usage":[ \t]*[{]/ {
      if (since != "") {
        ts = rects($0)
        if (ts == "") next
        if (substr(ts, 1, 19) < since) next
      }
      if (!match($0, /"id":[ \t]*"msg_[^"]*"/)) next
      id = substr($0, RSTART, RLENGTH); sub(/^"id":[ \t]*/, "", id)
      m = "unknown"
      if (match($0, /"model":[ \t]*"[^"]*"/)) { m = substr($0, RSTART, RLENGTH); sub(/^"model":[ \t]*"/, "", m); sub(/"$/, "", m) }
      if (m == "<synthetic>") next   # placeholder messages of the CLI, all zeros
      # the message usage is the last on the line (a tool input in its content may hold another)
      r = $0; u = ""
      while (match(r, /"usage":[ \t]*[{]/)) { u = substr(r, RSTART); r = substr(r, RSTART + RLENGTH) }
      o = num("output_tokens")
      if (!(id in out) || o > out[id]) { out[id] = o; mod[id] = m; inp[id] = num("input_tokens")
        rd[id] = num("cache_read_input_tokens"); wr[id] = num("cache_creation_input_tokens"); w5[id] = num("ephemeral_5m_input_tokens") }
    }
    function line(n, i, o, r, w) { return sprintf("%s\t%.0f\tin=%.0f out>=%.0f cache_read=%.0f cache_write=%.0f", n, i + o + r + w, i, o, r, w) }
    END { for (id in out) { m = mod[id]; seen[m] = 1
            MI[m] += inp[id]; MO[m] += out[id]; MR[m] += rd[id]; MW[m] += wr[id]
            I += inp[id]; O += out[id]; R += rd[id]; W += wr[id]
            # the context bucket (#342), and the cost at the model line - exact, else the longest prefix of the model
            c = inp[id] + rd[id] + wr[id]; b = c < 100000 ? 1 : c < 200000 ? 2 : c < 400000 ? 3 : c <= 700000 ? 4 : 5; BN[b]++; BT[b] += c + out[id]
            k = ""; for (p in PI) if (p == m || (index(m, p) == 1 && length(p) > length(k))) { k = p; if (p == m) break }
            if (k == "") np++; else BC[b] += inp[id] * PI[k] + out[id] * PO[k] + rd[id] * PR[k] + (wr[id] - (x = w5[id] > wr[id] ? wr[id] : w5[id])) * PW[k] + x * PI[k] * 1.25 }   # a 5-minute write costs 1.25 x input, the rest the 1-hour line
          for (m in seen) print line(m, MI[m], MO[m], MR[m], MW[m]) | "LC_ALL=C sort"
          close("LC_ALL=C sort")
          print line("total", I, O, R, W)
          split("under100k 100-200k 200-400k 400-700k over700k", N, " "); s = "context"
          for (b = 1; b <= 5; b++) { v = sprintf("%.4f", BC[b] / 1e6 + 1e-12); S += v; s = s (b > 1 ? " " : "\t") N[b] "=" BN[b] + 0 "/" sprintf("%.0f", BT[b]) (pf != "" ? "/$" v : "") }
          # the priced line (#597): the buckets as printed, added - they sum to it to the fourth place
          if (pf != "") printf "priced\t$%.4f\tthe context buckets together (the same requests, at the prices file)\n", S
          print s (pf != "" ? " unpriced=" np + 0 : "") }'
}
# the time line from the records on stdin: each record's own timestamp (YYYY-MM-DDTHH:MM:SS[.fff],
# read as UTC) to milliseconds since 1970, and each tool call from its tool_use to its own tool_result
# (the id's first tool_use record to its last record naming it in tool_use_id); sorted by time, records
# before the tool calls' starts and ends at the same millisecond; then the span and its idle gaps. Every
# start and end is itself a record's time, so a call spans a gap between two records whole or not at all.
span() {
  LC_ALL=C awk "$rects"'
    # days since 1970-01-01 of a date (the civil calendar; no mktime in the BSD awk)
    function days(y, m, d,   e, yoe, doy) { y -= (m <= 2); e = int(y / 400); yoe = y - e * 400
      doy = int((153 * (m > 2 ? m - 3 : m + 9) + 2) / 5) + d - 1
      return e * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy - 719468 }
    { ts = rects($0)
      if (ts !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) next
      f = ""; if (substr(ts, 20, 1) == "." && match(substr(ts, 21), /^[0-9]+/)) f = substr(ts, 21, RLENGTH)
      ms = ((days(substr(ts, 1, 4) + 0, substr(ts, 6, 2) + 0, substr(ts, 9, 2) + 0) * 24 + substr(ts, 12, 2)) * 60 + substr(ts, 15, 2)) * 60 + substr(ts, 18, 2)
      ms = ms * 1000 + substr(f "000", 1, 3)
      # the fourth field marks a file-history-snapshot record: its time is the one inside its snapshot, not its own (#597)
      printf "%.0f\t0\t%s\t%s\n", ms, substr(ts, 1, 19), ($0 ~ /"type":[ \t]*"file-history-snapshot"/ ? "s" : "")
      # the tool calls this record starts (parallel ones too) and the results it carries
      r = $0; while (match(r, /"type":[ \t]*"tool_use",[ \t]*"id":[ \t]*"[^"]*"/)) {
        id = substr(r, RSTART, RLENGTH); r = substr(r, RSTART + RLENGTH); sub(/^.*"id":[ \t]*/, "", id)
        if (!(id in use) || ms < use[id]) use[id] = ms
        # a tool that asks a person: its name (right after the id) ends in AskUserQuestion
        if (match(r, /^,[ \t]*"name":[ \t]*"[^"]*AskUserQuestion"/)) ask[id] = 1 }
      r = $0; while (match(r, /"tool_use_id":[ \t]*"[^"]*"/)) {
        id = substr(r, RSTART, RLENGTH); r = substr(r, RSTART + RLENGTH); sub(/^"tool_use_id":[ \t]*/, "", id)
        if (!(id in res) || ms > res[id]) res[id] = ms } }
    # a call as its start and end events: 1 and 2 for work, 3 and 4 for a question to a person
    END { for (id in use) if ((id in res) && res[id] > use[id]) { q = (id in ask) ? 2 : 0
            printf "%.0f\t%d\n%.0f\t%d\n", use[id], 1 + q, res[id], 2 + q } }' |
  LC_ALL=C sort -t "$(printf '\t')" -k1,1n -k2,2n |
  LC_ALL=C awk -F '\t' '
    $2 == 1 { calls++; next }   # a tool call running
    $2 == 2 { calls--; next }
    $2 == 3 { asks++; next }    # a question to a person open
    $2 == 4 { asks--; next }
    { if (n++ == 0) { first = $1; start = $3 }
      else { g = $1 - prev
        if (calls > 0) { if (g > 1800000) idle += g - 1800000 }   # a tool call: work, up to 30 minutes a gap
        else if (asks > 0) idle += g                              # waiting for the owner, at any length
        else if (g > 300000) idle += g }                          # over 5 minutes, no call: nobody worked
      if ($4 == "" && own == "") own = $3
      prev = $1; end = $3 }
    # minutes, rounded to the nearest, a half up
    END { if (n) printf "time\twall=%.0fm active=%.0fm start=%sZ end=%sZ%s\n", int((prev - first + 30000) / 60000), int((prev - first - idle + 30000) / 60000), start, end, (own != "" && own != start ? " first=" own "Z" : "") }'
}
# the session's own totals from the transcript on stdin: Claude Code appends a "cost-state" record
# (totalCostUSD, and modelUsage: one flat object per model) when its process exits normally, a stop
# included (seen on 2.1.296; the name is internal). The LAST record counts, and only when no assistant
# message comes after it (the session has not run since). Prints the model lines (exact output, and
# thinking), the total line and the cost line; nothing when there is no such record, or it holds no
# modelUsage. Keys in any order; the line is read as text.
record() {
  LC_ALL=C awk '
    function num(o, k,   t) { if (!match(o, "\"" k "\":[ \t]*[0-9]+")) return 0
                              t = substr(o, RSTART, RLENGTH); sub(/^[^:]*:[ \t]*/, "", t); return t + 0 }
    /"type":[ \t]*"cost-state"/ { rec = $0; after = 0; next }
    /"type":[ \t]*"assistant"/ && /"usage":[ \t]*[{]/ { after = 1 }
    function line(n, i, o, r, w, t) { return sprintf("%s\t%.0f\tin=%.0f out=%.0f cache_read=%.0f cache_write=%.0f thinking=%.0f", n, i + o + r + w, i, o, r, w, t) }
    END { if (rec == "" || after || !match(rec, /"modelUsage":[ \t]*[{]/)) exit
      s = substr(rec, RSTART + RLENGTH)
      # each model: "<name>":{...} with no object inside
      while (match(s, /^[ \t\r,]*"[^"]*":[ \t]*[{][^{}]*[}]/)) {
        o = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
        m = o; sub(/^[ \t\r,]*"/, "", m); m = substr(m, 1, index(m, "\"") - 1); seen[m] = 1
        MI[m] += num(o, "inputTokens"); MO[m] += num(o, "outputTokens"); MR[m] += num(o, "cacheReadInputTokens")
        MW[m] += num(o, "cacheCreationInputTokens"); MT[m] += num(o, "thinkingTokens") }
      for (m in seen) { print line(m, MI[m], MO[m], MR[m], MW[m], MT[m]) | "LC_ALL=C sort"
        I += MI[m]; O += MO[m]; R += MR[m]; W += MW[m]; T += MT[m] }
      close("LC_ALL=C sort")
      print line("total", I, O, R, W, T)
      if (match(rec, /"totalCostUSD":[ \t]*[0-9.eE+-]+/)) {
        # + 1e-12: a midpoint such as 1.89075 (1.8907499... as a double) rounds half up, as the .ps1 does
        t = substr(rec, RSTART, RLENGTH); sub(/^[^:]*:[ \t]*/, "", t); printf "cost\t$%.4f\n", t + 1e-12 } }'
}
case "$arg" in
  --prune)
    [ $# -eq 1 ] || exit 2
    # older than 7 x 24 hours to the minute (-mtime +7 would keep a file up to 8 days old)
    [ -d "$dir" ] && find "$dir" -maxdepth 1 -type f -name '*.json' -mmin +10080 -print -delete
    # the status line's temp file, left when it was killed between writing and moving it
    [ -d "$cfg/coordinator" ] && find "$cfg/coordinator" -maxdepth 1 -type f -name 'statusline.*.tmp' -mmin +60 -print -delete
    exit 0 ;;
  --since)
    [ $# -eq 2 ] || { echo "usage: --since <UTC time, e.g. 2026-10-05T17:00:00Z, or Unix seconds>" >&2; exit 2; }
    since="$2"; bad="--since needs YYYY-MM-DDTHH:MM:SS in UTC (Z or nothing after it) or Unix seconds, got $2"
    case "$since" in
      '' | *[!0-9]*)
        re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?Z?$'   # no other offset
        [[ $since =~ $re ]] || { echo "$bad" >&2; exit 2; } ;;
      *)
        # Unix seconds (the status line's resets_at): GNU date reads @<n>, BSD date -r <n>
        [ ${#since} -le 10 ] || { echo "$bad" >&2; exit 2; }
        if date --version >/dev/null 2>&1; then since="$(date -u -d "@$since" +%Y-%m-%dT%H:%M:%S)"
        else since="$(date -u -r "$since" +%Y-%m-%dT%H:%M:%S)"; fi ;;
    esac
    [ -d "$cfg/projects" ] || { echo "no transcripts in $cfg/projects" >&2; exit 1; }
    find "$cfg/projects" -name '*.jsonl' -type f -exec cat {} + | SINCE="$since" count
    exit 0 ;;
esac
[ $# -eq 1 ] || exit 2
main=""
if [ -f "$arg" ]; then main="$arg"; elif [ -d "$cfg/projects" ]; then
  # the full id, else a unique prefix (claude --bg and claude agents print 8 characters)
  main="$(find "$cfg/projects" -maxdepth 2 -name "$arg.jsonl" 2>/dev/null | head -n 1)"
  if [ -z "$main" ]; then
    found="$(find "$cfg/projects" -maxdepth 2 -name "$arg*.jsonl" 2>/dev/null || true)"
    if [ "$(printf '%s' "$found" | grep -c .)" -gt 1 ]; then
      # ids only: the folder names would show other projects
      echo "ambiguous id $arg:" >&2; printf '%s\n' "$found" | sed 's|.*/||; s|\.jsonl$||' | LC_ALL=C sort >&2; exit 1
    fi
    main="$found"
  fi
  if [ -z "$main" ]; then
    # a subagent's agentId (the Agent tool's result): its transcript sits in its parent's subagents/ folder
    found="$(find "$cfg/projects" -mindepth 4 -maxdepth 4 -path '*/subagents/*' -name "agent-$arg*.jsonl" 2>/dev/null || true)"
    if [ "$(printf '%s' "$found" | grep -c .)" -gt 1 ]; then
      echo "ambiguous id $arg:" >&2; printf '%s\n' "$found" | sed 's|.*/agent-||; s|\.jsonl$||' | LC_ALL=C sort >&2; exit 1
    fi
    main="$found"
  fi
fi
sid="$arg"
if [ -n "$main" ]; then sid="$(basename "$main" .jsonl)"
elif [ ! -f "$dir/$arg.json" ] && [ -d "$dir" ]; then
  # no transcript: a status file by a unique prefix
  found="$(find "$dir" -maxdepth 1 -type f -name "$arg*.json" 2>/dev/null || true)"
  if [ "$(printf '%s' "$found" | grep -c .)" -gt 1 ]; then
    echo "ambiguous id $arg:" >&2; printf '%s\n' "$found" | sed 's|.*/||; s|\.json$||' | LC_ALL=C sort >&2; exit 1
  fi
  [ -z "$found" ] || sid="$(basename "$found" .json)"
fi
status="$dir/$sid.json"
rec=""
if [ -n "$main" ] && [ -f "$main" ]; then
  sub="${main%.jsonl}/subagents"
  # the session's own record (its subagents included) when it has stopped since it last ran; else the sums
  rec="$(record < "$main")"   # the sums always: the context line (the last) comes from the transcript, never the record
  all="$({ cat "$main"; [ -d "$sub" ] && find "$sub" -maxdepth 1 -name '*.jsonl' -exec cat {} + ; true; } | count)"
  if [ -n "$rec" ]; then printf '%s\n' "$rec"; else printf '%s\n' "$all" | sed -e '$d' -e '/^priced/d'; fi
elif [ ! -f "$status" ]; then
  echo "no transcript or status file for $arg" >&2; exit 1
fi
# the record's cost when it has one, else the status file's
cost="$(printf '%s\n' "$rec" | sed -n 's/^cost.[$]//p')"
if [ -f "$status" ] && [ -z "$cost" ]; then
  cost="$(scost "$status")"
  [ -z "$cost" ] || printf 'cost\t$%s\n' "$cost"
fi
if [ -n "$main" ] && [ -f "$main" ]; then
  # the priced line, and how the cost line (the CLI counter) differs from it: both as printed, to the fourth place (#597)
  # with unpriced requests the difference has no one cause: they are named, the counter is not
  printf '%s\n' "$all" | LC_ALL=C awk -F '\t' -v c="$cost" '$1 == "priced" { p = $0; v = substr($2, 2) } $1 == "context" { u = $0; sub(/^.* unpriced=/, "", u) }
    END { if (p == "") exit; d = c - v; a = sprintf("%.4f", d < 0 ? -d : d); w = d < 0 ? " less" : " more"
      print p (c == "" ? "" : a + 0 == 0 ? "; the cost line agrees" : "; the cost line is $" a (u + 0 > 0 ? w ", unpriced=" u ": the requests of a model not in the prices file are not priced here" : d < 0 ? w ": the CLI counter is not kept when a process of the session ends without a stop" : w ": the CLI counter also holds requests the transcript does not")) }'
  { cat "$main"; [ -d "$sub" ] && find "$sub" -maxdepth 1 -name '*.jsonl' -exec cat {} + ; true; } | span
  printf '%s\n' "$all" | sed -n '$p'
fi
