# The retro report for the core — the coordinator measured

Part of the coordinator core, read when the report runs. Same authority as `CORE.md`; the hard rules of
CORE §1 apply — §1.13 (an issue in claude-coordinator is public) above all.

The owner's goal for the coordinator: code written **cheaper, faster, with higher quality, more
predictably and more stably** than plain distributed sessions. On the owner's word the report measures
each of the five on this project over a period and files it anonymously for the core's own retro.

## 8. The retro report for the core

One anonymous report per project of how useful the core was **since its last report** (the first one:
since the coordinator was installed): a fixed template the script fills with the numbers and a checker
guards, the coordinator adds only short anonymous lines, and it reaches claude-coordinator as one issue.
The core's own retro then judges every feature from real use (#142, #303). It is data, not a bug report.

- **When:** only on the owner's word to the project's coordinator ("a report for the core's retro", in
  any wording) — never by itself (#242), and never before the init quiz is complete (CORE §1.12). The
  first one is offered once, at the next "update the core" after the core added it (one-time step
  `core-retro-report`, ONE-TIME); a `declined` there is never offered again, and later reports come only
  on the owner's word. It is always shown first.

**The steps:**

1. **Generate**, after the missing rows (#332: `scripts/runs.sh check --log coordinator/RUNS.tsv --root <project
   root> --self <the coordinator's session id>`, Windows `runs.ps1 check`; each `MISSING` run gets its row with
   `scripts/runs add`, CORE §7), `coordinator/core/scripts/retro.sh coordinator/RUNS.tsv --core-report --id <id>`
   (Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File coordinator/core/scripts/retro.ps1
   coordinator/RUNS.tsv -CoreReport -Id <id>`), into a file outside the project's git. `<id>` is the
   *Settings* row **Self-improvement id** (none yet: `retro.sh --new-id`, recorded there). The period runs
   to today (UTC) from `--since <YYYY-MM-DD>` when the owner names a start, else from the day after the
   end of the *Settings* row **Last core report**, else from the first line of `coordinator/CHECKLIST.md`.
   The script fills: the core commits of the period (the CHECKLIST commit in use on its first day, then
   those of its lines in the period; else the commit in the *Settings* row **Core**), the period and the
   id; the profile it can read (strictness, spend level and work mode from *Settings* — only the
   vocabulary word the Value starts with, `swarm` / `standard` / `strict`, `lean` / `balanced` /
   `thorough`, `by task` / `batch`, never the rest of the Value; none: `<fill>` —, and the machine's OS);
   the five axes over the period (below); the run log's rows of
   the period by role (no task rows, probes or self-tests); the guard's reasons and the refusal sources of
   the period's transcripts (blocks, retried, worked around, changed, stopped — through `session-insights
   --skip-tests --project <root>|<worktree roots>|<root>/.claude/worktrees`, roots from `PROJECT.md` *Worktree
   roots*); `CORE-FINDINGS.md`'s rows dated in the period by their status (`fixed upstream` counts as
   fixed) and the local edits of the core copy (the *Settings* row **Core**); and one row per feature id
   of the core's `FEATURES.md`, generated, never typed by hand. Every cell left to the coordinator is
   `<fill>`. **The five axes** (a run-log cost cell by its leading number, a result by its first word, `done`
   and `pass` approved; `—` is too little data: under 3 tasks, merged tasks or forecasts, under 100 tool
   calls, no transcripts, journal or escapes file):
   - *cost* (dollars at API list price, CORE §7a): tasks, merged tasks (#490: first-parent subjects ending
     `(#n)` in the project's git log, no fetch — a stale local origin undercounts: fetch first —, else the task rows), the median per task, the total with the
     coordinator's own lines, the cost per merged task;
   - *speed*: the medians of time to ready and of work, and the owner wait apart, never mixed in;
   - *quality*: the rework, escalation and failure rates of the tasks with runs, escaped bugs (CORE §12)
     and per 10 merged tasks;
   - *predictability*: per cost, work and time to ready, the tasks with a forecast, the share inside it and
     the median of actual over forecast — the logged `estimate` / `estimate_time` (CORE §7: a range, its
     midpoint for the ratio; one number `n`, in range from `2n/3` to `3n/2`) as `_logged`, else rebuilt as
     `run-stats` gave it before the task (25th–75th percentile, CORE §7a) as `_rebuilt`;
   - *stability*: failed runs, guard blocks and deny rules, blocks worked around (worth a look, never a
     finding), guard false positives (when the owner says a block was not needed, the coordinator journals at
     once `<date> guard false positive: <the block's reason>`, a path as `<path>`; a block the owner confirms gets
     no line, one only suspected is not one; a line counts by its own date, else the last date above it), guard errors (the guard's hook failing
     instead of blocking), other refusals, tool errors and their rate, cache rewrites per task, minutes
     waited on a person, rereads. Probe and self-test sessions and rows are already out.
2. **Fill** each `<fill>` with a short anonymous line from the journal, the run log and the coordinator's
   own knowledge of the period:
   - *stack class* — a class, not a product, exactly one of `game engine`, `web`, `mobile`, `CLI`,
     `library`, `data`, `other`; *solo or team* — `solo` or `team`; a strictness, spend level or work mode
     left `<fill>` gets its vocabulary word (as above); every Profile cell holds only a word of its
     vocabulary (the OS: `windows`, `macos` or `linux`);
   - per feature: **Used** and **Trusted** (its numbers or its result were relied on) — **only** `yes`,
     `no` or `unknown`, never `n.a.` or `n/a` (the path and the file-name rules below would refuse them);
     **How often** (`every task`, `every session`, `weekly`, `once`, `never`); **Decision changed** — one
     short line, or `none`; **Friction** — one short line, or `none`;
   - the top three that helped most and got in the way most (`none` where there are fewer), and the
     proposals, one per row, at most three (`none` when there is none).
   A line never names a project, product, client or person, a path, a file other than the core's own, a
   branch, code, a commit, a task number of the project or task text (an issue `#<n>` of claude-coordinator
   may be named); it holds no link, e-mail or `@handle`, and at most 160 characters. A dotted word such as
   `e.g.` reads as a file name — write "for example".
3. **Check** `coordinator/core/scripts/retro.sh --check-core-report <file> --project <the project root>`
   (Windows `-CheckCoreReport <file> -Project <the project root>`) until it passes: exit 0 and nothing
   printed. It refuses a body that is not the template (a missing, renamed or extra line or section, a
   feature row not in `FEATURES.md`, more than three proposals, a `<fill>` left, an HTML comment `<!--`
   after the first line, a Profile cell outside its vocabulary) and anything that could identify a
   project or a person — a URL or a Markdown link, an e-mail (also written with `[at]` or `(at)`), an
   `@handle`, an IP address, an IPv6 address (a `::` next to a hex group — `fe80::1ff:fe23:4567:890a`,
   `::1` — or 6 or more colon-separated groups of 1–4 hex digits; a time `12:30:45` or a ratio `1:2:3`
   passes), an HTML character reference (`&#<digits>;`, `&#x<hex>;` or `&<letters>;` — GitHub renders
   `&#64;` as `@` and `&period;` as `.`; a lone `&` and `R&D` pass), a path (a drive letter, `/x/y`,
   `x\y`), a dotted name anywhere in a word — a host (`name.com's`, `name.com:8080`) or a file name — that
   is not one of the core's own file names, a commit id (a hex token of 7 or more digits, any case,
   holding a decimal digit; one of decimal digits only is named "a long number or a commit id"), the
   project folder's name as a whole word in any case, a free-text cell over 160 characters; each refusal
   names its line. The line is rewritten, never the rule. Not refused (they rest on the owner's review of
   every body): an address in plain words (`user [ at ] host`, "at … dot"), a full-width `＠` or `。`, an
   IDN host, the project folder's name written with `_` or a space.
4. **Show the owner** the whole body; **the owner's yes files it** — nothing is filed without it. A body
   the owner edits passes the check again before it is filed.
5. **Title** `[retro-report] <id> <from>..<to>`. **One per project-period:** first `gh issue list -R
   Arziburst/claude-coordinator --state all --search "\"<id> <from>..<to>\" in:title"`; one found →
   nothing new is filed.
6. **File** with the owner's own gh login: `gh issue create -R Arziburst/claude-coordinator --title
   "<title>" --body-file <file>`. No label is set here (a label for `[retro-report]` titles is the
   owner's separate decision).
7. **Book-keep:** once filed, the *Settings* row **Last core report** set to the period `<from>..<to>`
   (`owner, <date>`); one journal line — `core retro report <from>..<to>: filed #<n>` (or `shown, not
   filed`) —, a commit in `coordinator/`. A report not filed leaves the row as it was, so the next one
   covers its period again.

**What leaves the machine:** only what the template holds — the numbers above, the core's own names (its
feature ids, the guard's reasons and refusal sources as fixed keys, the roles, the findings' statuses),
the anonymous id, the dates, the core commits, and the short lines the checker passed.
