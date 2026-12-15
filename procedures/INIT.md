# Initialization procedure

Part of the coordinator core, moved out of `CORE.md` (§2 details and §3) so it is read only when needed.
Same authority as `CORE.md`; the hard rules of CORE §1 apply.

## Details of the start sequence (CORE §2)

- **Existing project with its own rules** (other agents' formats — `.cursor/rules`, `AGENTS.md`, rule
   files, memory notes, a previous coordinator): the coordinator **defines the project rules** in its
   layers, for **Claude only**:
   - collect every existing rule, rate its importance, find duplicates, contradictions and stale ones,
     and contradictions between docs;
   - propose the merged `PROJECT.md` / `BINDINGS.md` to the owner, item by item where it matters;
   - after the owner's yes, the Claude layers are the single source; retiring the old formats is a
     refactor task the owner approves.
- **Platform:** detect the operating system (Windows, macOS, Linux) and the shells available
  (PowerShell, bash, zsh) on this machine; record them in `BINDINGS.md`. Use that platform's commands,
  paths and tools; never assume another OS. Where a project runs on several machines or OSes, bindings
  give each command per OS, and scripts meant for everyone are written to run on all of them (or say
  which they need). The core itself stays OS-neutral; on Windows its scripts need Git for Windows (its Git Bash
  runs their `.sh`, TOOLKIT *Scripts*). Detect too whether the project has git, a code
  host and a tracker; anything missing → say so in one line and use the mode in
  [SOURCES.md](SOURCES.md) §3. Then install the core's roles (TOOLKIT *Workers*, Roles) —
  automatic, no question: a project with the link `.claude/agents` (3.4, one-time step `roles-link`) has
  them already; one without gets them in `~/.claude/agents/`.
- **Safety check:**
  - **The coordinator's own background session** — run in the background in the isolating mode, it is
    refused every Edit / Write into `coordinator/`; one-time step `coordinator-bg-isolation`
    (ONE-TIME.md, #283) asks the owner for the project's local `worktree.bgIsolation: "none"`.
  - **The coordinator's compaction window** — one-time step `coordinator-window` (ONE-TIME.md, #421, #519):
    the core sets none; the coordinator runs with the account's number or Claude Code's tuned window. Only a
    number of the project's own is written, as `autoCompactWindow` in the same local file; workers keep theirs in
    the worker safety file; with such a number one line in the summary (3.5), run on its yes; the window takes effect at the next start, as for an update.
    With the status line installed, one-time step `window-mark-hook` the same way: the bar says `restart` until that start.
  - **Branch protection on the code host** — each protected branch (`PROJECT.md` *Protected
    branches*, question 14; not only the default branch) requires a PR, passing checks and (in the
    strict preset) a human review. This is the real enforcement; missing → ask the owner to enable it
    (or record why it cannot be, e.g. the plan does not offer it). A **self-hosted runner** on a public
    repository: fork PRs never reach it and every external contributor needs approval, or the
    repository stays private (TOOLKIT *CI*). A change of the repository's visibility re-runs this check.
  - **Worker safety settings** (`settings.example.json`, Windows `settings.example.windows.json` → a
    file with absolute paths, written with forward slashes even on Windows — hooks run through Git Bash,
    which drops backslashes — passed to every worker by `start-worker --safety` / `-Safety`; its guard and the
    guard's self-test are `bash <core>/scripts/hooks/safety-guard.sh` on every OS, Windows too, #564; `<core>`: the core's folder, TOOLKIT *Scripts*): the deny rules for the protected branches (the
    examples' main / master rules, repeated for every other branch of *Protected branches*; plus, where
    `PROJECT.md` says humans merge or mark ready, `gh pr merge` / `gh pr ready`), that list in its `env`
    `COORD_PROTECTED_BRANCHES` (names separated by spaces; TOOLKIT *Safety*) and the safety hook,
    whose self-test must pass before any worker starts. Its `env` `COORD_PROTECTED_ROOT` is filled
    with the project root (the owner's working copy, absolute, forward slashes; a project of several
    repositories: every repository's root, separated by `|`, #613): with the edit tools
    in the hook's matcher, the guard then refuses a worker's `Edit` / `Write` / `MultiEdit` /
    `NotebookEdit` there outside `.claude/worktrees/` (TOOLKIT *Safety*) — in this file only, never in
    the coordinator's own settings. `selftest hooks --settings <file>` passes on it
    (`selftest hooks --settings` reads the list, each entry checked and named; `selftest probes --edit-root`
    takes one root)
    and on every settings file of the coordinator's own session that holds the guard (no `"shell":
    "powershell"` without `; exit $LASTEXITCODE`, forward slashes, no `$env:`; TOOLKIT *Safety*); the
    self-test proves both through Claude Code (SELFTEST step 2a). **Stack-specific denies are candidates, not impositions**: offer
    them in the quiz (TOOLKIT *Safety*, the stack candidates) and keep what the owner chooses —
    the coordinator exists to automate, and some "dangerous" actions are exactly what a project needs.
  - **No stalled workers:** workers run in auto mode and do not wait on permission prompts; with the
    cautious override (`acceptEdits`) the owner sets allow rules for routine commands (build,
    lint, test, push to the worker's own branch) at init. If a worker still waits on a prompt, the
    coordinator tells the owner — it never approves a prompt on the owner's behalf.
  - **The worker safety file in this repository is the swarm and standard baseline** (protected
    branches and irreversible removals only); the strict preset adds denies to it (merging, marking
    ready, production write tools), the cautious override more (reading env files, the chosen stack
    candidates). Claude Code's auto mode may refuse to let a session weaken
    permission files by itself — then the owner adds an allow rule for the coordinator's folder
    (`/permissions`) or makes the edit.
  - **Every MCP connector:** list its tools so the owner knows what can write where — in the strict
    preset confirm the production write tools are denied, in swarm and standard they stay available
    (§1.4); every MCP the work depends on has a CLI fallback.
  - **Production backup** (swarm and standard): the backup command and destination are written in
    `BINDINGS.md` before the first production write that git cannot undo; no recorded way to back up →
    ask the owner once, record it, then proceed.

## 3. Setup interview — the init quiz

A **quiz**, run every time the coordinator is initialized in a session. Few questions, many findings:
what only the owner can decide is **asked**; what the project already shows is **found and confirmed**
in one table; the rest is **by default** (the strictness preset, CORE §3, and `PROJECT.template.md`),
not asked, but shown in the summary. The quiz is complete (CORE §1.12) when every question below that
applies has an answer and the owner said yes to the summary.

**How to ask.** Research first: study the project read-only (code, docs, git history, CI, existing
rules and coordinators, connected tools) so every question comes with an informed recommendation. Ask
with the multiple-choice question tool (in Claude Code: AskUserQuestion), in the owner's language; the
owner can always answer in their own words. Keep a list of open questions; an unclear answer goes back
on it.

**The fixed questions — the same in every init, in this order, before anything else.** One setting
per question, never two merged into one; the question and its options as below, translated, never
reworded, added to or dropped; the options keep their order, the recommended one marked
"(Recommended)" with a one-line reason from the research. What the list below says to explain goes in
one short message before the round; the questions stay as written. A question that does not apply (9
with a status line already set) is skipped. Clarifying questions — overridden rows, *Asked only when they
apply*, follow-ups — come only after all of them.

| Round | # | Header | Question | Options |
|---|---|---|---|---|
| 1 | 1a | Strictness | How strict should the coordinator be? (CORE §3) | *swarm* — every queued task runs, many workers, the coordinator merges · *standard* — I propose a block, you approve; I merge, you merge CI, releases and risky changes · *strict* — only tasks you name, one worker, people merge |
| 1 | 1b | Spend | Which way should models and effort lean? No level removes a check. (CORE §7) | *balanced* — Opus by default; Fable for the hardest tasks and research · *lean* — the cheaper choice; Fable only to escalate a failed review · *thorough* — the stronger choice; Fable also verifies risky work |
| 1 | 12 | Work mode | How will you give work? | *by task* — you name a task, it is done and reported, you name the next · *batch* — your command runs the batch recipe over the board |
| 1 | 10 | Name | This coordinator's session name? Workers report to it; it must say which project and contain the English word `Coordinator`. | *`<Project> Coordinator`* · *my own name with `Coordinator`* |
| 2 | 5 | State repo | Where does the coordinator's private state repository live? | *my account, private* · *the team's organization, private* · *local only — lost with the disk* |
| 2 | 14 | Branches | Which branches does no worker ever push to, force-push or delete? `main` and `master` always. | *the found list: <names>* · *`main` and `master` only* · *my own list* |
| 2 | 11 | Core bugs | When the coordinator core itself fails here, send the bug to its maintainer as a public issue under your gh account? Only the core's facts, nothing of the project. | *automatically* · *show me each one first* · *no — keep them here* |
| 2 | 13 | Improve | The text of question 13 below, as written. | *show me each summary first* · *send it* · *only me* |
| 3 | 8a | Caps | Usage caps? Over them only with your permission. | *week 90%, 5 hours 95%* · *my own caps* |
| 3 | 8b | Fable | Does `/usage` show a *Current week (Fable)* row? | *yes* · *no* |
| 3 | 8c | Credits | Are usage credits (paid usage beyond the plan) on? | *yes* · *no* |
| 3 | 9 | Status line | Install the status line? It shows model, context and limits; the coordinator reads its limits from it. | *yes* · *no* |
| 4 | 2, 3, 6, 7 | — | What the research found, one question each: "<found>. Right?" (7 only with a production) | *right* · *correct it* |
| 4 | 4 | Sources | The sources-of-truth table as found: right? | *right* · *correct it* |
| 4 | 15 | Push | Send a push to your phone when work waits for you (a question, an acceptance, a red main line, a limit)? | *no* · *yes* |

The numbered list below says what each answer sets, where it is recorded and what to explain.

### 3.1 Asked — only the owner can decide

1. **1a Strictness — swarm, standard or strict?** Show the presets table (CORE §3) and recommend from the
   research: *swarm* for an own project in a rush; *standard* when the owner wants to approve each block
   and the risky merges; *strict* for client work reviewed by people. In every preset a worker works on
   its own inside its task and returns a finished PR. Which rows, if any, this project overrides is a
   clarifying question, after the fixed ones.
   **1b The spend level** (CORE §7), its own question — any of the nine pairs is valid: *balanced*
   (recommended) · *lean* when limits are tight or the plan is small · *thorough* when mistakes cost more
   than tokens. It leans model and effort choices and sets when the top rung (Fable) is used — lean: only
   to escalate after a failed review; balanced: also the hardest tasks and research; thorough: also
   verifying risky work — never removes a check.
2. **What we build:** the product, for whom, the current milestone and what "done" means for it —
   proposed from the README, the board, a plan document.
3. **Who is who:** solo or team; who owns the scope; who accepts work, how and where (the owner, QA, a
   business analyst, the client; preview, a device).
4. **Sources** ([SOURCES.md](SOURCES.md)): the sources-of-truth table with what was found filled in —
   confirm or fix rows; then "send everything useful you have" for the catalog. **No source of tasks
   found anywhere** (no tracker, no board, no task list in a document — a fresh project, an idea)
   → an optional question, *where will the tasks live?* — *a GitHub Project* (recommended where the
   code is on GitHub: a board with the statuses Backlog / Todo / In Progress / Testing / Done, linked
   to the repository, the team and the owner see it in the browser; needs `gh auth refresh -s project`
   once; in a client's or a team's organization only on the owner's yes) · *`coordinator/TASKS.md`*
   (private, nothing to set up, only the coordinator sees it; SOURCES §3) · *later*. A task source the
   project already has (a document, Jira, a board) stays the source: nothing is proposed then.
5. **State repository — where does it live?** `coordinator/` is always a local git (3.4); the question
   is its remote, **always private**: *the owner's account* (recommended solo) —
   `gh repo create <owner>/<project>-coordinator-state --private --source coordinator --remote origin`, first push `git -C coordinator push -u origin state`; *the team's organization*
   (recommended for a team); *local only* — warn: a lost disk or a move without a handoff loses the
   journal, the rules and the decisions. With a remote: verify `PRIVATE` (`gh repo view --json
   visibility`), push as CORE §12b says, record the link in `BINDINGS.md`, offer a pointer the next
   machine can find (HANDOFF, *Finding it*).
6. **Risky areas:** money, roles and permissions, personal data, audit — what was found in the code
   filled in; confirm (CORE §5).
7. **Production** — only if the project has one: real users or money; the backup before an
   irreversible change (command, destination); release flags for what acts on real users.
8. **Budget**, three questions: **8a** usage caps (default: weekly 90%, short window 95%, over only with
   permission). The ladder is detected (CORE §7) and shown in 3.2, with two questions a probe cannot
   answer (one-time step `fable-on-plan`): **8b** "does `/usage` show a *Current week (Fable)* row?",
   **8c** "are usage credits on?" — explain: on Max and premium Team / Enterprise seats Fable shares the weekly limit, burns it faster and
   may use up to half of it; on Pro and standard seats it runs on paid usage credits only, and a probe
   succeeds there too when credits are on. No row → Fable stays off the ladder; credits on → the
   coordinator says that the guard rail on Fable's weekly share is then the only stop (CORE §7).
9. **Status line** — only when this Claude Code has none (no `statusLine` in the user or project
   settings): show `Opus 5.5 high · 837k/1M 83% · 5h limit 14% · week 92% · reset 50%`, as coloured bars. *Yes* (recommended — the
   coordinator reads its limits from it, §9): install the machine's neutral copy from the core copy (TOOLKIT.md). One
   already pointing into a project's core copy: the one-time step `statusline-neutral`.
   *No:* nothing installed; the coordinator asks about limits when it matters.
10. **The coordinator's name.** Explain: workers, leads and other sessions find this
    coordinator by its session name — they send their reports to it, and when that name is not found
    they look for a session whose name contains `Coordinator` in this project's folder; with several
    projects on one machine, each has its coordinator, so the name must say which project.
    Recommended: *`<Project> Coordinator`*, the project's short name (e.g. `Shop Coordinator`); the
    owner's own name **must contain the English word `Coordinator`** (the fallback looks for it; a
    translated word breaks it). Recorded in `PROJECT.md` *Settings*; then the owner renames this
    session — `/rename <name>` (a session cannot rename itself) — and starts it with `claude --name
    "<name>"` from then on.
11. **Core reports — send the core's bugs to its maintainer?** Explain:
    - **why it matters:** the maintainer can fix only the bugs that reach them. A bug of the core that
      nobody reports stays — in this project and in every other one; a reported one comes back fixed
      with the next "update the core", and this project then proves the fix itself.
    - **what happens:** when the coordinator core itself fails here (a rule, a script, a safeguard), the
      coordinator records it in `coordinator/CORE-FINDINGS.md` and, the moment it is recorded, opens an
      issue in the public repository claude-coordinator with the owner's gh account — unless the same
      issue is already open (then a "+1") or upstream already fixed it (then "update the core").
    - **what it holds:** only the core's own facts — versions, the core file, the error. Nothing of the
      project: no names, paths, code or customers ([CORE-FINDINGS.md](CORE-FINDINGS.md)). The issue is
      public and under the owner's account.
    - **saying no is fine:** nothing is sent; the findings stay in the file and can be passed on by hand.
    Recommended: *automatically*; *show me each one first* for client work; with *no* the owner passes
    them on by hand. Recorded in `PROJECT.md` *Settings*; changed later with "settings".
12. **Work mode — how do you give work?** Explain: the coordinator has no cycle of its own; cleanup,
    syncing the state and core reports run on events in every mode (CORE §4). Recommended: *by task*
    for solo work, *batch* for a team with a board or a tracker — its command is by default "start a
    new cycle", it runs over the runnable work, the recipe is agreed in the summary. In both,
    a single task can be handed over any time. The autopilot (swarm) runs the batch recipe on its tick.
    Recorded in `PROJECT.md` *Settings*.
13. **Help improve the coordinator?** The question, in the owner's language: "Would you like to
    help improve the coordinator? Whenever you ask it for a retro, it would send its repository a short
    anonymous summary — numbers only: what tasks cost and how long they took, how many were reworked,
    where the safety guard got in the way. No code, no file names, nothing of what the tasks were about.
    You can see each summary before it is sent, or turn it off at any time." (Russian: "Хотите помочь
    улучшать координатор? Когда вы попросите разбор (ретро), он будет отправлять в его репозиторий
    короткую обезличенную сводку — только цифры: сколько стоили и длились задачи, сколько было доработок,
    где мешала защита. Ни кода, ни имён файлов, ни содержания задач. Каждую сводку можно посмотреть до
    отправки или выключить в любой момент.")
    Recommended: *show me each summary first* — and for the first week whatever the answer; then the
    owner picks the mode ([RETRO.md](RETRO.md)); *only me*: the retro runs, nothing leaves this
    machine. Recorded in `PROJECT.md` *Settings* with the anonymous id
    (`scripts/retro --new-id`, random, never derived from a name); the retro runs in every mode, when
    the owner asks.
14. **Protected branches — which branches does no worker ever push to, force-push or delete?** The
    recommended answer is prefilled from the research: the repository's default branch, the branches
    protected on the code host (where a gh login exists: `gh api repos/{owner}/{repo}/branches --jq
    '.[] | select(.protected) | .name'`) — `main` and `master` are always protected and need no listing:
    the list adds to them, never replaces them. Exact names, no patterns (`release/1.0`, not
    `release/*`); the state repository's `state` is never one of them (CORE §12b).
    Recommended: *the found list*. Recorded in
    `PROJECT.md` *Settings* (*Protected branches*) and written to the worker safety file (*Safety
    check*): `env` `COORD_PROTECTED_BRANCHES` and the push deny rules for each listed branch.
15. **Push notifications — the last question.** Recommended: *no* unless the owner works through Remote Control from
    another device. On *yes*, the how-to and the test push of the one-time step `push-notifications` (ONE-TIME.md);
    recorded in `PROJECT.md` *Settings* and CHECKLIST; the rule: CORE §12.

Asked only when they apply:
- **Strict preset:** the production actions allowed by name; time estimates and tracking; what the
  client owes (accesses, accounts, approvals — `docs/dependencies.md`).
- **A project tied to a device** (a headset, hardware): what must not run while the owner tests.
- **Language** of the conversation and of artifacts — only if the owner's messages leave it unclear.
- **Worker permission mode** — only if the owner asks for prompts: `acceptEdits` (cautious) instead of
  `auto`.

### 3.2 Found and confirmed — one table

Stack; build / run / test / lint commands; environments and deploy; CI layout (a full suite over about
10 minutes → the CI layout hint of `PROJECT.md` *Testing and CI* proposed); MCP servers and their
CLI fallbacks, with each one's write tools (CORE §1.4); tracker, statuses, labels, hierarchy; branch
and commit format (from history; none → the template's); coding standards (linter configs, docs);
per-worker isolation (working copies and the command that installs a new one's dependencies, ports,
databases, containers; the worktree roots outside
`.claude/worktrees`, one-time step `worktree-roots`); the project's own task kinds mapped to the core's
(`ROUTING.md` `## Kinds`, one-time step `kinds-map`, proposed from the run log); shared resources; serial
identifiers (migration versions); the machine's platform; the model ladder (CORE §7: one cheap probe per model, Fable counted only with the owner's answers of question 8; list prices — written also as `coordinator/prices.txt`, the prices file of `scripts/run-stats --limits`, with `top` after Fable when it is the top rung, one-time step `prices-file`; a price not on the pricing page is asked); first cost and time estimates per model from the project's existing transcripts (one pass of `scripts/session-tokens` over them: the cost and the `time` line's `active` per session, CORE §7a); technologies without a connected MCP server
(code host, tracker, design, database, hosting, docs, browser) — propose the matching servers, the owner
decides what is connected and with which rights; whether git, a code host and a tracker exist
(missing → [SOURCES.md](SOURCES.md) §3), and which code host: not GitHub → the summary names the steps the
coordinator takes by hand there (TOOLKIT *CI*). Existing rules in other formats are merged as *Details of the
start sequence* says, and every place they differ from the core is one line in the summary.

### 3.3 By default — not asked, shown in the summary

Everything else in `PROJECT.template.md`: what follows from the strictness preset (parallel workers,
who merges, review, the approval gate, obvious review comments, autopilot and the tick, code to other
services, reports) and the template's defaults (session names, the batch recipe, commit and PR format,
progress comments, research, the radar list and the expectations checklist (CORE §4b), risk-area
rules, issue fields). The owner changes any of them with one line at the summary or later — except the
flake quarantine: written with its default (on, confirmed), not shown in the summary, changed only
through "Coordinator, settings" (#237).

### 3.4 Set up without asking

- **The core** is always a local copy: clone claude-coordinator to a scratch folder at the source of UPDATE-CORE step 2 (the tag `stable`, else main), copy all its files except
  `.git/`, `.github/` and `CLAUDE.md` (`tests/` included: the self-test reads it; the core's `CLAUDE.md`
  says "you are the coordinator", and Claude Code loads a nested `CLAUDE.md` into any session that reads
  files there — every worker reading its role) into
  `coordinator/core/`, record the commit in `PROJECT.md`. Scripts, the hook and the
  roles run from there; the status line from its neutral copy (TOOLKIT *Usage*). It may be **edited for this project**; upstream changes come in only on "update
  the core" ([UPDATE-CORE.md](UPDATE-CORE.md)). A local edit useful for every project is proposed back
  to claude-coordinator (§10), with the owner's yes.
- **`coordinator/`** is the coordinator's own local git repository (the **state repository**, §12b),
  ignored by the project's git through `.git/info/exclude`, so the project's history, PRs and the client
  see none of it. Create it if missing — `git -C coordinator init`, then `git -C coordinator symbolic-ref HEAD
  refs/heads/state` before the first commit (its branch is always `state`, §12b), add `coordinator/` to the project's
  info/exclude (`git rev-parse --git-path info/exclude`: a linked worktree's `.git` is a file), first commit (layout: [state-repo/README.template.md](../state-repo/README.template.md));
  commit at every change and push per CORE §12b where it has a remote. The owner may choose to commit the
  files into the project instead — recorded in `PROJECT.md`.
- **`coordinator/skills/`** and its link `.claude/skills` (CORE §12b, one-time step `coordinator-skills`):
  where the coordinator's skills live: the core's `coord-*` skills copied from `coordinator/core/skills/`,
  and the project's own when the owner asks for one.
- **The roles' link** `.claude/agents` -> `coordinator/core/roles` (TOOLKIT *Roles*, one-time step
  `roles-link`): the project's subagents come from its own core copy. A real or tracked `.claude/agents`
  is never overwritten: the owner is told and the step's nested link goes inside it.
- **`coordinator/CORE-FINDINGS.md`** from [CORE-FINDINGS.template.md](../CORE-FINDINGS.template.md): the
  record of the core's own failures in this project ([CORE-FINDINGS.md](CORE-FINDINGS.md)).
- **The workers' copies** live in `.claude/worktrees/` inside the project; that folder goes into the same
  `.git/info/exclude` (`/.claude/worktrees/`) unless the project's git already ignores it — start-worker
  checks and adds it before every start, so an older project gets it at its next worker; likewise
  `/.lead/`, where an older lead kept its notes inside its worktree (a lead's notes now live beside it,
  in `<worktree>.lead/` inside `.claude/worktrees/`, roles/lead.md). Never
  `.gitignore`: that is a project file its team and the client would see. Nothing else of the
  coordinator is written into the project's tree but the `.claude/skills` and `.claude/agents` links (excluded the same way) and, on the owner's yes, the local settings of the one-time steps `coordinator-bg-isolation` and `coordinator-window` (a project without the roles' link keeps them in `~/.claude/agents/`, the hook is
  referenced by its absolute path in `coordinator/core/`).
- **The voice** is not asked: artifacts are always in the owner's voice, with no AI co-author lines
  (§11).

### 3.5 The summary

Write `PROJECT.md` (its *Settings* block first, Source per row) / `BINDINGS.md` from the answers, the
findings and the defaults; show one summary
grouped by section — asked, found, by default, and the differences with existing rules; each line of
`PROJECT.md` that narrows or drops a step of the core on a line of its own (CORE §3) — and ask "yes,
or fix these rows". On the yes, write `coordinator/CHECKLIST.md` ([ONE-TIME.md](../ONE-TIME.md)): a line for
every catalog row — the settings as answered, the checks as run in the setup (`done`, `failed`, `n/a`)
or offered and `declined`. Then the dry run (CORE §12a) and the self-test ([SELFTEST.md](SELFTEST.md)).
At init's very end, when it set the window (`coordinator-window` or `window-mark-hook`), print the owner the commands of TOOLKIT *Pause and resume*, as UPDATE-CORE's end does, with or without the status line.

### 3.6 Scenarios

- **An empty folder or just an idea.** Say in one line what is missing (no git, no code, no tracker).
  Ask the fixed questions, then 2 and 3 (the idea may be one line, "an online shop") and "send everything useful you have"
  (a brief, designs, links, a product to copy or replace). Then, **with the owner's yes, research**: one
  or more researcher subagents or sessions (§4b) on how it can be built — candidate stacks,
  architecture, hosting, services, costs and limits — returned as **an options table with a
  recommendation** and the first radar list of competitors and references (CORE §4b); the owner decides,
  and each decision goes into the decision log with its reason.
  Then **propose the infrastructure, one yes each**: `git init` (then the exclude line of 3.4 for
  `coordinator/` — before it there was no project git to hide it from); a private repository on the code host;
  a board for the tasks (a GitHub Project, or `TASKS.md`: question 4); a CI skeleton with the definition-of-done checks; branch
  protection; the state repository (question 5). Risky areas and production (6, 7) wait until there is
  code that has them. The first tasks are the project skeleton, CI and the board's
  first epics — after the dry run, on the owner's word.
- **An existing project without a coordinator.** Read everything first (code, history, CI, PRs, the
  board, README / CLAUDE.md / docs, the project's own workflow and decision documents, connected MCP,
  the platform, any device). One table of findings (3.2) with the project's own conventions kept as its
  rules (e.g. its branch and commit format); then the asked questions with what was found filled in;
  the summary lists where the project's rules and the core differ, one line each.
- **A project with an older coordinator** (rules in the repository, a remote core, no `coordinator/`):
  no full quiz — the migration plan ([MIGRATE-LAYOUT.md](MIGRATE-LAYOUT.md)) for one yes, the old
  answers mapped to a strictness preset (CORE §3), then only what the old rules did not cover (the state
  repository, the sources of truth), and every row of [ONE-TIME.md](../ONE-TIME.md) with no line in
  `coordinator/CHECKLIST.md` (built as UPDATE-CORE step 3 says) — settings as a quiz, checks offered.
- **After a reset** ([RESET.md](RESET.md)): `coordinator/` holds only `.git` and `core/`, no `PROJECT.md`: INIT's full
  quiz, as for a new project. `coordinator/` already being a git repository with a remote is not a new state
  repository: keep them. The core's commit for the new `PROJECT.md` is the `core=<sha>` in the reset's own commit
  message (`git -C coordinator log -1 --format=%B`).
- **A new machine or a teammate** (a state repository exists): find it (HANDOFF, *Finding it*); no
  access → name the repository and whom to ask, stop. With access: ask the owner whether this is a move
  or a partner, unless the owner's own typing in this session already said which or its name is in
  *Partners* (CORE §2 step 3); never take over `state` unasked. A partner: [PARTNER.md](PARTNER.md), no
  quiz. A move: clone it, re-detect the "re-detect"
  rows, and instead of the quiz one "still so?" per section; then the dry run.
- **A coordinator restarted on the same machine** — the session was closed or removed, `coordinator/`
  with its journal is here, and no live session carries the coordinator name from `PROJECT.md`: work
  went on before, and may still go on. A session named in *Partners* keeps its own name and takes over
  only the sessions it started there, never the main's ([PARTNER.md](PARTNER.md)). In this order:
  1. **The name first.** Ask the owner to `/rename <the coordinator name>` (a partner: its *Partners* name)
     before anything else: the running workers' briefs hold that name, so their reports reach this session again.
  2. **The local core's rules.** Re-read `coordinator/core/CORE.md` (and the procedures from there)
     and follow them, not the upstream text the link pointed to: the project is pinned to its copy;
     a newer upstream is only the one line of CORE §2 step 3.
  3. **Take over the running sessions** of this project (`claude agents --json`, its folder, its
     `.claude/worktrees/` and the *Worktree roots* of `PROJECT.md`, CORE §1.17): put each on the watch list (CORE §4 *Control*) — the old
     session's watcher died with it — and match each to its task in the journal and the board.
  4. Then the open questions and one "still so?" per section instead of the quiz; no dry run or
     self-test when the machine and the core commit are the same (CHECKLIST says so).
  5. **Autopilot on** (`PROJECT.md`) → recreate the tick (CORE §9, TOOLKIT *The periodic tick*).
