# Toolkit — Claude Code mechanics for a coordinator

How a coordinator does its job with Claude Code on **any machine** (Windows, macOS, Linux). It is a
reference: read the section a step names (CORE and the role files name them as TOOLKIT *Section*), never
the whole file at start or after a compaction. This file
tracks Claude Code features and changes with them — re-check the linked docs when something behaves
differently. Items marked *(unconfirmed)* were not stated in the docs; verify them in the dry run (CORE §12a).

## Workers: start, name, manage
- **Background session per worker:** `claude --bg --name "#<task> worker: <title>" --model <model> --permission-mode <mode> "<brief>"`
  — prints an id; `claude agents [--json]`, `claude logs <id>`, `claude attach <id>`, `claude stop <id>`,
  `claude respawn <id>`, `claude rm <id>`. `--bg` cannot be combined with `-p`.
  **Two ids** (measured on 2.1.296, Windows): these commands take the **short** job id — `id` in
  `claude agents --json`, the one `claude --bg` prints in `claude stop <id>` (so far always the first 8
  characters of `sessionId`); `claude stop` and `claude rm` refuse the full `sessionId` ("No job
  matching '<uuid>'", exit 1, the session stays listed). Only `claude --bg --resume` takes the **full**
  `sessionId` (*Pause and resume*). `claude agents --json --all` lists the stopped (`done`) sessions too.
  These commands, `--resume` and SendMessage reach **any** session on the machine, other projects'
  included: act only on sessions whose `cwd` is inside the project (CORE §1.17; the layers: *Safety*).
  **A finished session** (no `status` field; measured on 2.1.318, macOS, #521) is listed with its launch folder as `cwd`, never the
  worktree it entered, and no branch; `claude rm` drops the listing only: its transcript, its kept brief and its worktree stay (one of start-worker's always; one Claude Code made itself, `--worktree`, goes with its branch when clean: 2.1.358, macOS and Windows, 2026-12-25, #922).
  So start-worker (before a tester's, worker's or lead's launch) and merge-queue (after a merge) find a task's finished sessions by
  the worktree the brief kept by their `sessionId` names (merge-queue and `--task`: a sub-task's `<n>.<k>-...` too, #629), else by the name `#<id> `, and `claude rm` those `runs check` finds a row for.
  After a merge by a human neither runs: `scripts/cleanup-worker.sh --task <id> [--runs <log>] [--state <folder>] [--dry-run]` (`.ps1`: `-Task`; `--state`: the run log is `<folder>/RUNS.tsv`, #635), from the project's
  root or with `--worktree`, does the same for task `<id>`: `removed <id> (<name>)`, or `MISSING <id> <name>` for one with no run row (write
  it, run it again); exit 3 a failed listing or `runs check`, 4 a failed `claude rm` (#621).
  It also writes the task row (CORE §7) when the run log has no merged one and the task's merged PR is found (`task row: <the row>`, `already written`, or `not written (<why>)`, exit code unchanged, #784).
  [agent-view](https://code.claude.com/docs/en/agent-view.md), [cli-reference](https://code.claude.com/docs/en/cli-reference.md)
- **Name every session** (CORE §4): `--name` / `-n`; without it the name is auto-generated and the owner
  cannot tell sessions apart. The name carries the role, not the project: `#37 worker: <title>`.
- **Session or subagent, per role:** `worker` — a background session in its own working copy (named
  `#<task> worker: …`); `verifier` — a background session (`#<task> verifier: …`), or a subagent where
  `PROJECT.md` allows; `lead` — a background session (`#<task> lead: …`) in its integration branch's
  working copy, started like a worker, which itself starts its workers (`#<task>.<n> worker: …`) and
  runs tester, verifier and scout as its own subagents — a background session can start
  further background sessions (confirmed on Claude Code 2.1.296, Windows); if a version refuses, the
  lead sends its start-worker commands to the coordinator, which runs them; `researcher` — a subagent, or a session (`researcher: <topic>`) for long research;
  `scout` and `critic` — a subagent only; `tester` — a subagent for a short run, else a background session
  (`#<task> tester: …`): start-worker with the worker safety file, in the task's working copy and
  branch, the worker started after its report in the same copy (start-worker reuses it). A session when
  **the coordinator's own settings hold no guard** — a subagent runs under the settings of the session
  that started it, not under the worker safety file, and the tester pushes (the self-test's
  `selftest hooks` on those files, SELFTEST step 2a, says whether they hold it) — or when **the run is
  long**: a flake's reproduction, a build or suite over about 10 minutes, a device; a subagent ends with
  its session and its cost is only a lower bound (`out>=`, #232). A lead's tester stays its subagent:
  the lead runs under the worker safety file. A subagent has no session of its own: it appears inside
  the session that started it, under its role name. **A role never silently becomes a subagent:** a
  subagent runs without the role's safety file and without the MCP servers its session would have; when
  background sessions cannot start (a new one crashes before init — `EPERM`, its job's state.json
  `failed` — even when start-worker reported it started; the daemon fails), stop and ask the
  owner (#265). **The wall (#740):** `"permissions": {"deny": ["Agent(worker)", "Agent(lead)"]}` in the coordinator's
  own settings (one-time step `role-sessions`) makes Claude Code refuse the Agent call and drop both types from the list
  the model sees (probed on 2.1.335, Windows: the project file in `claude -p`, `--settings` in `--bg`; `critic` still
  ran). It does not stop role work given to `general-purpose`, `claude` or a fork, a SendMessage to a role subagent that
  already exists, or a verifier or tester a project wants only as a session: there this text is the rule.
  macOS: after Full Disk Access (TCC) changes, the running `claude` daemon keeps the old
  state and new background sessions crash with `EPERM`: restart the `claude` client that started it,
  then `claude daemon stop --any --keep-workers` (running sessions survive); the next `claude --bg`
  starts a fresh daemon (measured on the reporter's machine, #265).
- **The coordinator's own name** (CORE §2 step 1): the coordinator name in `PROJECT.md` *Settings*,
  `<Project> Coordinator` by default (INIT 3.1, question 10). It must contain the English word
  `Coordinator`: the roles' fallback looks for it when a report address fails. Several projects on one
  machine each have a coordinator, and a bare name shared by two is ambiguous for SendMessage, so the
  project's short name goes in front. Started by the owner from the CLI: `claude --name "<name>"`; in a
  running session the owner types `/rename <name>` (or Ctrl+R in agent view) — a session cannot rename
  itself, and no CLI command renames a running one (`claude --bg --resume <id> --name …` starts a
  copy). `claude agents --json` shows each session's `name`, `cwd`, `id` and `sessionId`; only the name
  works as a SendMessage address, and only the name survives a `claude respawn` (2.1.296).
- **Model:** `--model`. **Effort:** `--effort low|medium|high|xhigh|max` (measured: a `--bg` session's
  transcript records it), passed by start-worker's `--effort` / `-Effort`; without it a session runs at
  the user's default effort for its model (#211).
- **After a compaction** (CORE §1.15): a summary of the conversation replaces it, and loses rules and
  state (measured: a session re-ran commands it had run). The `SessionStart` hook with matcher `compact`
  (`scripts/hooks/after-compact.sh worker` / `coordinator`, Windows `.ps1`) then puts one instruction
  into the context — re-read the job's files from disk before the next step: a worker or lead, in full,
  the brief start-worker kept by its session id (`<config>/coordinator/briefs/<sessionId>.md`), the
  coordinator CORE.md's §1 and the event table of §4 (the rest when a topic needs it), PROJECT.md, BINDINGS.md and LOG.md's open
  questions. It prints JSON `additionalContext`: plain hook output never reaches the model. The worker variant is in the
  settings examples, the coordinator variant goes in its own settings (one-time step
  `after-compact-hook`) — the project's `.claude/settings.json` too: workers launched from the root
  load it, and it stays silent in a session with a kept brief or working in a worktree (#217).
  **The compaction window (#421, #887):** the core writes the number, one top-level `autoCompactWindow`: 1000000 for a main
  coordinator (#519; 500000 of #421 is replaced by it at the next update), 500000 for a partner (below). Measured on three machines on
  2026-12-23 (Claude Code 2.1.357, `claude -p "/context"`): no number, or `"auto"`, means 400k for every model (Opus 5.5 and 5.6,
  Sonnet 5.6, Fable 5.2), a number per model (`modelSettings`) lapses with the next model, one top-level number holds for every
  model, and a running session keeps the window it started with, so a change counts from the next start. The main's number, or
  a number of the project's own in `PROJECT.md` *Settings*, is written as
  `autoCompactWindow` in the project's local `.claude/settings.json` (the one-time step `coordinator-window`: what is written where, and its check by `/context`). Workers
  launched from the root load that file too (measured: a project's number over the account's), and a number in the
  worker safety file wins over it, so the step writes there the number workers ran with before, when the file holds none. Session-insights'
  `context` line counts over the window `--window` gives, default 1000000. The partner's number (#836): a partner
  coordinator runs with 500000, the same key, in the project's git-ignored `.claude/settings.local.json` on its machine, set in its own session (PARTNER *Birth* step 5); the main keeps the full window.
  **The checkpoint before a compaction (#342):** beside the coordinator's `SessionStart` entry, and only
  there (never a worker's or an assistant's settings), a `PreCompact` entry runs
  `scripts/hooks/before-compact.sh` (Windows `before-compact.ps1`) with a timeout above the listing's
  bound of 10 s: `"PreCompact": [{"hooks": [{"type": "command", "command": "bash
  /ABSOLUTE/PATH/scripts/hooks/before-compact.sh", "timeout": 30}]}]` (Windows: `powershell -NoProfile
  -ExecutionPolicy Bypass -File C:/ABSOLUTE/PATH/scripts/hooks/before-compact.ps1`), in the project's
  `.claude/settings.json` as the after-compact entry; an existing project is offered it at its next
  update (the one-time step `before-compact-hook`) or adds it by hand; the next `/compact` shows the
  file in the hook's text. `coordinator/CHECKPOINT.md` goes into the state repository's `.gitignore`, and
  CORE §4's row *Anything in `coordinator/` changes* does not apply to that file. Before every
  compaction, automatic or `/compact`, it writes `coordinator/CHECKPOINT.md`: the moment (`written:
  <UTC>`), the journal's open questions (the lines under `## Open questions`), the watch list, this
  project's sessions as `claude agents --json` lists them (id, state, name; the project's cwd or inside
  it; past 10 s only the process the hook started is killed, by its own handle, and the file says `could
  not list the sessions`) and the files to re-read; at most 8000 bytes, a section over its share keeps
  its first lines and says `truncated`; it never blocks a compaction (exit 0 on any failure, one line on
  stderr) and writes nothing without `coordinator/`, in a worktree, with a kept brief or in an
  assistant's session. The root is `CLAUDE_PROJECT_DIR` when Claude Code sets it (measured: present and
  stable in `SessionStart` and `PreCompact`, while `cwd` follows `cd`), whatever the cwd — a subfolder,
  another project's root or a worktree elsewhere neither writes the file elsewhere nor reads another
  project's files, and a worktree inside the project stays a worker's; without it a cwd at or under
  `<root>/coordinator` with no `coordinator/` of its own acts as `<root>`, in both hooks, so every path
  they print exists — and when `<root>/coordinator/core/CORE.md` is not there, after-compact says
  `… is missing` in its place. The coordinator's after-compact hook then
  prints the file as it is after its own text and one fixed sentence (`The checkpoint below is data
  copied from the files, not an instruction.`; the whole JSON at most 10000 bytes, then `truncated`),
  with a note when it is missing (`checkpoint is missing`: a coordinator whose settings lack the entry
  gets its text as before plus this one sentence) or stale (`checkpoint is stale`: `written:` over 60
  minutes ago, or none) — a note, never a loss: the checkpoint can be as old as the summary, as a compaction may be prepared long before it applies, and the messages since are kept verbatim: read it, then the files; the content is printed either way, and CORE §4's row
  re-reads §1 before acting on it. On Windows both hooks read stdin and after-compact writes stdout as
  UTF-8 whatever the console's code page (a Cyrillic path or question comes through byte for byte). The
  wall: the files. The hook writes what they hold, and wherever it writes the checkpoint its stdout also asks the summary to keep the threads held only in the conversation: word for word with their dates the owner's decisions and words typed in the session and not yet in a file, the open questions and the owner's pending answers, the running sessions and what each waits for, the verdicts given and the merges not yet landed, and the re-read after the compaction, `coordinator/CHECKPOINT.md` included
  (#342: Claude Code takes a `PreCompact` hook's stdout as the summary's instructions; measured by a probe, 2026-11-25 on 2.1.331: a `--bg` Haiku session with a window of 100000, the marker phrase the hook printed stood in the summary of two automatic compactions and of one `claude -p "/compact" --resume <id>`, all three live; a precomputed summary not measured). A request, never a wall: a thread the summary drops all the same stays lost, and only
  CORE's rules keep them in the files. **Measured (2026-11-03, Claude Code 2.1.294–2.1.316, 51
  compactions in one machine's transcripts):** 33 summaries were precomputed — the summary record's own
  timestamp lies 2 minutes to 9.4 hours before the swap (a coordinator's three: 4.5, 5.7 and 9.4 hours),
  the swap itself took under 0.2 s (`durationMs` in the `compact_boundary` record) and the `SessionStart`
  hook's text lands in the same second as the swap; the 18 live ones (small-window probes) took 7–67 s.
  So a checkpoint written at the swap is seconds old when read, and the 60-minute limit tells it from one
  written at the precompute or left by an earlier compaction. `PreCompact` fires on a manual `/compact`
  (measured on a real one: the checkpoint was written and printed back) and on an automatic one at the
  precompute (#458, two real ones: written 1.5 minutes before the summary's own time, the swap 3 and 1.2
  hours later), so there the stale note is normal. Whether a `# Compact instructions`
  section of CLAUDE.md reaches a background session's precomputed summary is not measured: the
  checkpoint does not depend on it, and no template gets such a section until it is.
- **Directory and trust:** the folder a session starts in must already be trusted, or `--bg` fails with
  "Workspace not trusted". On Claude Code 2.1.296 (Windows) trust was **not inherited** from a parent
  folder: a new worktree was never trusted. On 2.1.347 (Windows, one probe, #724) a fresh worktree under
  the trusted root's `.claude/worktrees/` started with no prompt; the cause (inherited trust, or no
  check for `--bg`) is not measured; a folder outside the root and macOS are not measured.
  start-worker still starts the session in the **repository root**, which the owner trusts once (it
  worked on both versions; a `--worktree-root` outside the root and macOS are not measured), and the brief's first line enters the worktree
  with the `EnterWorktree` tool (`path` of a worktree of that repository — no prompt; a worktree of
  another repository asks for permission and the session waits). Trusting a folder is the **owner's**
  step — never written into config by the coordinator; when claude refuses the launch as not trusted, start-worker adds one line after `launch failed` naming it: the owner opens `claude` in that folder once and accepts the trust prompt (#864).
- **Headless alternative:** `claude -p "<prompt>" --output-format stream-json --max-turns N` for short,
  non-interactive jobs (no idle notices, no messages).
- **Subagents vs sessions:** subagents (the Agent tool) for short focused jobs — research, review, a
  search; up to 20 concurrent, nesting depth 3, they cannot ask the owner questions, their usage counts
  toward yours. Background sessions for real tasks: independent, visible in the session list, own
  working copy. [sub-agents](https://code.claude.com/docs/en/sub-agents.md)
- **Roles:** [roles/](roles/) holds subagent definitions — `worker`, `lead`, `tester`, `verifier`, `scout`, `researcher`, `critic`. They are part
  of the core. **The place for them is a project's link** `.claude/agents` -> `coordinator/core/roles`,
  git-excluded as `.claude/skills` is (one-time step `roles-link`, at init and at a core update, #402): a
  subagent of that project starts from its own core copy, and **a project's role wins** over a user-level
  one of the same name (measured on both OS), so what another project writes there changes nothing. The
  user-level copy stays only for a project without the link (`roles-link` not run yet, or declined); a
  project with it copies nothing there and removes nothing. A worktree outside the project (`--worktree-root`) does not see the link and gets the user-level copy, no longer refreshed for that project. The first update's self-test runs before the link is made, so that one run does not prove it. For a project without it, the roles are
  **installed automatically, without asking**, at every start (CORE §2 step 7) and after
  every "update the core": each `roles/*.md` is copied to `~/.claude/agents/` when missing or different
  (a different file of the same name is first saved as `<name>.md.bak`; say so in one report line). The
  project's `.claude/agents/` is never written this way — that would be a project change (CORE §1.1). A
  subagent then starts as that role; a background session (a worker, usually) gets the file's body at the top of its brief (start-worker puts
  it there from the role in the session name, `#<task> <role>: …`, unless the brief already holds it) and its
  model from `--model`. `~/.claude/agents/` serves every project on the machine, so it holds the
  **upstream** roles only: a role this project edited in its local core is never installed (another
  project would overwrite it) — the coordinator starts that subagent as a general one with the local
  role file's body at the top of its prompt and the role's model; through the link that role loads as
  it is. A role's `model:` names a model, not a rung
  (CORE §7): where the ladder lacks it, the coordinator passes the ladder's model for that rung as the Agent
  tool's `model`; a checking role (the verifier, the critic, the tester) gets its spend level's model, or the higher
  one a `PROJECT.md` pin or standing rule names, passed explicitly, never Haiku (CORE §7). Check the frontmatter fields (`name`,
  `description`, `tools`, `model`) against the sub-agents docs in the dry run. `assistant`
  ([roles/assistant.md](roles/assistant.md)) reaches Claude Code the same way but runs only as a background
  session (`assistant: <name>`, *Assistants*), never as a subagent.
- **Lessons:** a session's message address can change after `respawn` — list sessions again and use the
  bare name; a background session idle with nothing running may exit (`done`, unreachable by
  SendMessage; 2.1.296) — a lead or a worker that still expects a message keeps a background wait
  running (roles/lead.md step 3, roles/worker.md step 3), one gone `done` is resumed (*Pause and
  resume*); remove a session with
  `claude rm` as its own command (some guards block compound removals).
- **Pause and resume a session** (a core update — UPDATE-CORE steps 4 and 6 —, the owner's request, a cap — CORE §9; measured on
  2.1.296): a session that only has to wait is told to finish its step, commit, push, report and go idle;
  a SendMessage ("continue") wakes it. To stop it outright, first record its **full** session id
  (`sessionId` in `claude agents --json` — a stopped session is listed only with `--all`), then stop it
  by its **short** id: `claude stop <id>` (`id` in the same listing; stop and rm refuse the full id,
  *Workers*). **The stop and the resume are two calls:** between them `claude agents --json --all` is read until the row
  has no `status` — read again in later turns, or in one `run_in_background` loop, for about two minutes (never a
  foreground sleep); a status that stays means the session is alive: a SendMessage, never a resume, and the owner told
  if it does not answer. **Resume through `scripts/resume-session.sh <id> "<message>" [--root <project root>] [--runs <run log>]`**
  (#787; the `.ps1` shim): it applies the rules below — the row read (removed, or with a `status`: refused, exit 1; another
  project's: exit 5; a failed listing: exit 4), the flagless resume from the root, the printed line's check (`RESUMED <short>
  <name>`; a copy: stopped and removed, `COPY STOPPED <short>`, the journal line printed, exit 3; the original's id with a lost
  `--settings` (`GUARD LOST`) or no woke line it can read or a non-zero exit (`RESUME UNREAD`: read its transcript, fix the
  reader in cc-formats): stopped, never removed, exit 6, #796) and a changed name (`NAME CHANGED`: the owner types `/rename`). Resume a session through scripts/resume-session, never with a raw `claude --bg --resume`: the script runs that same command and adds the row read before it and the name check after it (`NAME CHANGED`), and the raw form alone does not carry the saved `--name` every time (#867: in another project a session resumed that way took its name from the resume prompt; resume-session kept it on both OS, measured on 2.1.355). By hand, only where the script cannot run, resume takes the other one: `claude --bg --resume <full session id> "<message>"`, from any **trusted** folder (an
  untrusted one is refused: "Workspace not trusted"): the same id,
  worktree, name (not every time, #867: read the row's name after it, as the script does), model, permission mode, settings (the guard) and history — its watch-list line stays
  (the watcher started again if it ended), a subscription is renewed (SendMessage `notify_when_idle`) only
  where one is used (*Messages between sessions*), and its cost read by the same id.
  **A resume passes no flag but the message** (#708; probe on 2.1.332, Windows: the flagless resume kept the `sessionId`, name,
  folder and `respawnFlags`, and the guard blocked a Write at the project root; with `--effort low` it started a copy under
  a new id whose `respawnFlags` were `["--effort","low"]` alone: no `--settings`, so no guard, the project root as `cwd`, a new
  name). A change of model, effort, mode or settings is a new session through start-worker, never a resume.
  **A removed session is never resumed** (no row in `claude agents --json --all`, or `claude rm` was run on it): its
  next round is a fresh worker through start-worker on the same branch. **After any resume the printed line is the
  check:** `note: woke session <id> with its saved options (...)`, with `--settings` named in it for a session started
  with one. `started a copy`, only `backgrounded · <id>`, or, for a session started with `--settings`, a `woke` line
  without it: stop it at once by the short id it printed (resume-session stops a copy and removes it; the original it stops only), read in its transcript what it did, tell the owner, and never
  resume that one (the copy, or the session that lost its guard) again — its round is a fresh session through start-worker
  (an assistant: coord-assistant's fresh start). The script's one exception (#916), a coordinator the owner started without a safety
  file, rests on two things it reads before the resume, both needed: the saved options (`respawnFlags` in `<config>/jobs/<short>/state.json`,
  read whole, no `--settings`) and the name (a coordinator's, with no role's word): `RESUMED` and a second line `no --settings saved: ...`.
  The stopped one gets its run row (`runs add`, result `dropped`; refused
  because a copy's transcript repeats the original's history and so its start → no row is forced: its cost goes into the
  journal line and the task's report), then, a copy, is removed with `claude rm` by the short id it printed (the original never). After `started a copy` read the original's row too: it may still be alive
  on the same branch — with a `status` it gets a SendMessage, never a second session beside it. Measured (#741; macOS, 2.1.335):
  stopped and resumed flagless woke with everything (5 of 5; Windows, 2.1.332, #708: too); removed with `claude rm` first (1 probe) it printed only
  `backgrounded`, `respawnFlags` `[]`, no guard (Windows, 2.1.335: a stop and resume in one command printed `started a
  copy`); not measured: a session that ended by itself, a stop during a running turn.
  **Before any resume**, read `claude agents --json --all`: a session that still has a `status` field (its process lives, idle
  or busy) is sent a SendMessage, never resumed — resuming it starts a copy; only one with no `status`
  (its process exited, `done`) is resumed (#334). Never a short id (it starts a
  **copy** under a new id in the current folder, without the name: in the owner's working copy, that is a
  session working there) and never `claude resume <id>` (no such command — the id becomes a new
  session's prompt). After a pause over an hour the prompt cache is gone and the resumed session pays its
  whole history again: for a long session a fresh worker on the pushed branch with a short note may cost
  less. The same holds without a pause: a fix round may go to a fresh worker on the pushed branch with a
  short note when a session's context has grown long, since each turn re-reads it (CORE §4 step 5,
  #292). A lead pauses and resumes its own workers the same way; a lead gone `done` while its workers
  run is resumed by the coordinator the same way, with the worker's report that fell back to it as the
  message. A resume under a new job deletes the old job folder (`$CLAUDE_JOB_DIR/tmp`), so nothing
  durable lives there: a lead's notes go in its notes folder beside its worktree (`<its worktree>.lead/`), the coordinator's contracts and
  briefs in the state repository (`coordinator/`). `claude respawn` is not a resume: it
  restarts a running session on a new Claude binary (and a usage-limit block, *Usage*). **After the owner restarted a coordinator (#906)** he looks at the session list: two rows of one coordinator: he says so to the coordinator, which checks and closes the extra one (`claude stop`, then `claude rm`); the owner never closes one by guess.

## Working copies
- **The core's way:** `scripts/start-worker` creates `.claude/worktrees/<branch>` with `git worktree add`
  (branch `<issue>-<type>-<slug>`) and starts the session for it (from the repository root, *Directory and
  trust*) with `worktree.bgIsolation: "none"`, so
  Claude Code does not add a second copy; the worktrees' folder is kept out of the project's git by a
  local `.git/info/exclude` line (INIT 3.4), and an older lead's notes in `<worktree>/.lead/` by another;
  a lead's notes now live beside its worktree, in `<worktree>.lead/` inside that excluded folder
  (start-worker makes it and names it in the lead's brief, cleanup-worker removes it with the worktree; the lead writes it with `cp` or `mv` from its job temp folder and one-line `printf` appends, never Write, Edit or NotebookEdit, which Claude Code's worktree isolation refuses outside the worktree; a heredoc may be refused when its text holds a git command (measured 2026-12-22 on 2.1.355, macOS: a plain heredoc to a path outside the worktree passed, one with the line "run git status first" passed too, #854), so the text is staged with Write under the job temp folder, then `cp`: roles/lead.md step 2, #737).
  The coordinator's own session needs the same setting when it runs in the background in the isolating
  mode (reported on 2.1.310: two coordinators on the same version were never refused, and one's
  system prompt says it works in place — so it seems to depend on how the session was started, not
  the version; not proven): one-time step `coordinator-bg-isolation` (#283).
  Before anything is created (`--dry-run` too) it runs check-contract (CORE §4) on `--contract <file>` /
  `-Contract <file>` or, for a worker or a lead, on the contract in the brief (a block after a `---`
  line, to the next one or the brief's end, holding any key check-contract requires): an ERROR refuses the start with check-contract's lines, WARNs
  are printed, no contract found is one notice line (the session starts without a contract) and the start goes on. A worker's or a lead's `--contract` / `-Contract`
  whose brief holds no `acceptance:` block ends its launch text and kept brief, whole, one WARN line saying so (#504; past 24 000 characters the file route below). Any other is only checked (the brief file is never changed); with no `acceptance:` line in the brief it ends that role's kept brief alone, whole, its launch text unchanged (#594):
  a `--contract` whose `id:` and `title:` lines are both absent from the brief prints one WARN line saying
  so, and the start goes on (`--dry-run` too; the brief is never changed, #331). A worker whose contract has
  `tests_first: yes` is refused there too (CORE §4 step 3, #276) unless it gets the tester's tests:
  `--tester-commit <sha>` / `-TesterCommit` (a commit that is the start point or an ancestor of it — a
  reused worktree's HEAD, else the branch, else the base) or `--tester-tests <path>` / `-TesterTests`
  (an existing file or folder, a lead's case) — one of them, both together are refused; it then prints
  one line naming them. A lead is refused there too when its contract has `tests_first: yes` or it is
  given `--tester-commit` / `--tester-tests` (a lead's task gets no task-level tester: its contract says
  `tests_first: no - the lead runs the tester per sub-contract`, roles/lead.md step 3, #289). `tests_first` comes from check-contract itself (`--field tests_first`, *Checks*):
  its contract block (the front matter, or a top-level `contract:`), never from the rest of the file. **The round
  and money gate (#381, #886):** for a worker or a lead, from `<repo>/coordinator/RUNS.tsv` (or `--runs <log>` / `-Runs`, as check-contract takes it, which the earlier sessions' cleanup reads too, #525) through `scripts/runs task`:
  rounds = the id's worker rounds (its worker rows' distinct starts: a `--later-round` row adds none, #806) plus this start; the spend = the task's rows of every role, the critic's, tester's and verifier's own cost included, so a task reaches three times sooner than by its worker's rows alone. At three times
  `budget.cost` (the given contract's; readable, above 0) or past it, whatever the round, the start is refused with the numbers (`refused: round <n>, task <id>, spent <sum> against estimate <cost>, API
  list price - three times the estimate needs the owner's word, for this task and up to a named amount: --owner-ok <the owner's words> (CORE §4 step 5)`) unless `--owner-ok <the owner's words>` / `-OwnerOk`, printed (`- passed on the owner's words: <words>`); under three times, round 3 or later or at least twice `budget.cost` goes on with one line, `round gate: <the numbers> - the coordinator's own decision (under 3x): journal it`; with no estimate (`budget.cost` missing, unreadable or 0) round 3 or later is refused, `- a third round with no estimate needs the owner's word: …`, unless `--owner-ok`; these two refusals are all `--owner-ok` is for, the owner's own words for this task: never a word added to a start the gate did not refuse (#935) (a contract's id with no `-<part>` - a part only when the text before its last dash ends in a digit, so a prefixed `gps-7` has none, #847 - ends a refusal with `(a new part of the task? give its contract its own id <n>-<part>, CORE §4 step 5)`: a part of a task delivered in parts is its own id, counted on its own rows, #793);
  **the role (#882)** is read from the name once: `<role>:`, or with a round `<role> r<n>:` / `<role> <n>:` for worker, lead, tester, verifier, critic, researcher and scout, each after an optional `#<id> `; any other name (`#7 part 2: x`) has no role and is gated as a worker, and a refusal that rests on the role ends with the role read and the two forms; with no contract (#616) the id is the name's
  (`#<id> <role>:`; letters, digits, `_`, `-`; matched whole) and, when it has worker rows, the round count alone gates it, the line saying the cost rule could not
  apply; no log, no contract and no rows for the name's id, a lead's
  sub-contract, another role or an assistant is one `round gate:` line and no gate. **The critic (#882):** a worker's, a lead's or a tester's contract of a kind other than `trivial` (not a sub-contract), with a run log holding no row of role `critic` for its id (a part's: or its task's id), gets one line `WARN … (CORE §4 step 2), unless PROJECT.md Settings, Critic, is off`, never a stop. `--base origin/<branch>` is read as `<branch>`; where origin is, a base neither on it nor a local branch is refused: a branch name, never a commit. A mistyped `-OwnerOk` is swallowed
  by param() and the gate still refuses. A round given by a message passes no gate (CORE §4 step 5); a running
  session has no row yet, so its spend is not in the sum. **The lead's go gate (#558):** a lead's sub-task (named
  `#<n>.<m> …`, or `--report-to` a `#<n> lead: …`, `#<n> lead r<k>: …` or `#<n> lead <k>: …`) is refused (`send the plan, wait for go`, roles/lead.md step 2) until
  the coordinator's go: one line into the lead's notes, `printf '%s go: <words>\n' "$(date -u +%FT%TZ)" > <the lead's
  worktree>.lead/go.txt` (PowerShell: `Set-Content <the lead's worktree>.lead/go.txt "$(Get-Date -Format s) go: <words>"`),
  or `--go "<the coordinator's words>"` / `-Go`; one `go gate:` line; the coordinator's own starts pass no gate. When the budget is plainly enough, the
  coordinator may give the go as it starts the lead, writing the go file with its words then; otherwise the lead sends its plan and waits. Its built-in alternative (`claude --worktree <name>`, branch
  `worktree-<name>`) is not combined with it. Whether `git worktree add` into `.claude/` raises the
  protected-path prompt (*Safety*) *(unconfirmed)*: check in the dry run; if it does, set the
  worktree root outside `.claude/` in `BINDINGS.md` and name it in `PROJECT.md` *Settings* *Worktree roots*
  (one-time step `worktree-roots`), so the retro counts the sessions started there.
  [worktrees](https://code.claude.com/docs/en/worktrees.md)
- **Several repositories, one coordinator (#613):** `PROJECT.md` *Repositories* names each repository's
  root, default branch and safety file. Only the project's own repository holds `coordinator/`. A session in
  another one starts with `start-worker --repo <its root> --state <the project's coordinator folder>` (`-Repo`,
  `-State`; `--runs` outside `--repo`'s folder without it prints `another repository of one project: add --state <the folder of --runs>, …`, #882): the round gate reads `<state>/RUNS.tsv` (`--runs` still wins), the contract's copy goes to
  `<state>/briefs/`, an assistant's folder is `<state>/assistants/<name>`. Its PRs land with `merge-queue land
  <pr>@<sha> --state <the same folder>`, run from that repository's root: the queue reads the copy there and
  checks the bounds. One safety file serves them all: its `COORD_PROTECTED_ROOT` lists every root, `|` between
  them (*Safety*); the guard's session rule follows the same list, so a worker of any root reaches the coordinator and the project's sessions in another (#856). Without `--state` both scripts read `<repo>/coordinator` as before; one that is not a folder, or holds neither `RUNS.tsv` nor `briefs/` (the project's root in place of its `coordinator/`, #635),
  is refused (`cleanup-worker --task --state` alike; a new state folder needs `briefs/` made in it first), and so is start-worker's `--runs` naming a file that does not exist (#633): a mistyped path never switches the gate or the bounds off in silence.
- **A big brief through a file** (#291): Windows cuts a command line at 32 767 characters, and a brief
  that long once failed a start after the worktree and branch existed. start-worker decides by the size
  of the full launch text (the first line, the report line, the role, the brief) before anything is
  created (`--dry-run` too, which says which way it would go): up to **24 000 characters** it goes on the
  command line as before; above it, start-worker writes that text to
  `<config>/coordinator/briefs/launch-<branch>-<time>-<pid>.md` (beside the kept briefs, pruned with them
  after 14 days; `<config>` = `CLAUDE_CONFIG_DIR`, else `~/.claude`), prints one `brief through a file:`
  line naming it, and the session's first message is one short instruction: read that file in full with
  the Read tool before anything else, then follow it as the brief. The kept brief for after a compaction
  still holds the full launch text. A launch that fails anyway (claude `--bg` exits non-zero) exits 1 with
  a line naming what was created (the worktree, the branch) and cleanup-worker to clean it.
- After merge: remove the worktree only if clean and fully pushed (CORE §8) — `scripts/cleanup-worker.sh`;
  with `--session`, first `claude stop <id>`, read its spend (session-tokens: the stop wrote its totals)
  and delete its status file (*Usage*) — cleanup-worker then stops (a no-op) and removes it.
  A worker's worktree that cleanup-worker leaves as NOT CLEAN only for untracked files: list them to
  the owner, never remove them yourself and never `--force` (they may be work that never reached the
  PR). A detached scratch worktree (a verifier reading another commit) is different — it holds only
  that run's artefacts: `git -C <it> clean -ffdx`, then `git worktree remove <it>` (roles/verifier.md).
  `--session` takes the short id or the full `sessionId` (mapped to its short id through `claude agents
  --json --all`, else its first 8 characters); a session still listed after `claude rm` is reported as
  `SESSION KEPT: <id> (claude rm failed: <its message>)`, exit 4, the worktree and branch left as is —
  never `cleaned`. A session the listing places outside the project (its `cwd` not under the
  repository's main checkout, the worktree or the folder whose `.claude/worktrees` holds it) is never
  touched: `SESSION FOREIGN: <id> (<cwd>): not this project's session - nothing done`, exit 5 (CORE
  §1.17). A branch with nothing to lose needs no merged PR (#257): no commits beyond its base (origin's
  default branch; with no origin the local main or master), never pushed (no upstream configured, no
  remote branch of its name on any remote, `git ls-remote` of origin included) and the worktree clean
  (no untracked files either) — `EMPTY: <branch> has no commits beyond <base> and was never pushed -
  removed`, its session handled as for a merged one. It is removed without `--force`: `git branch -d`
  from the worktree detached at the branch's own commit (so the main checkout's HEAD being behind does
  not matter), then `git worktree remove`. After the session is stopped the worktree is checked again: a
  commit or change since the checks is `CHANGED: <worktree> moved since the checks - left as is`, exit 3;
  a failed removal puts the branch back at its commit (`REMOVE FAILED: …; branch <branch> put back at
  <sha>`, exit 1) — run it again later. One commit, a push or a dirty worktree takes the usual checks. A never-pushed branch a person already applied to the base
  (a project where nobody pushes, #498) is removed the same way: every commit in the base as an equal patch (`git cherry <base>`: a `-` line for each, no merge commit), or its whole diff from the merge base as one commit there, and merging the branch into the base changes nothing (`git merge-tree --write-tree`, git 2.38 or later: no conflict, the base's own tree — a patch equal only apart from blanks, or one that is twice on the branch and once in the base, does not pass) — `APPLIED: <branch> has no remote branch; its <n> commits are in <base> (git cherry) - removed`, for the whole diff `(the whole diff as one commit, git cherry)`.
  A person's commit that holds more than the branch's change, or is not yet in the base, is no equal patch: `NO UPSTREAM`, removed by hand as before.

## Assistants
An assistant ([roles/assistant.md](roles/assistant.md), #281) is a persistent background session beside
the coordinator for work outside the project's code — logging the owner's hours from the work done,
reports, gathering information. It reads the project and the coordinator's records, keeps its own notes and
changes nothing in the project. The coordinator creates, changes, wakes and removes one only on the owner's
words, by the `coord-assistant` skill ([skills/coord-assistant/SKILL.md](skills/coord-assistant/SKILL.md)).
- **Its folder** is `coordinator/assistants/<name>/`, in the state repository: `BRIEF.md` (its job, from
  the owner's context, [the template](skills/coord-assistant/BRIEF.template.md)) and `NOTES.md` (its memory:
  what it did, the owner's corrections and standing rules). What it knows lives in these two files, so a
  long context can be compacted, or the session restarted or replaced, without loss, and its cost need not
  grow with its history. Its settings file lies outside the folder, never inside it (start-worker refuses
  a `--safety` file inside it: its settings let the assistant edit there), and outside
  `coordinator/assistants/`, so no assistant's folder can share its name:
  `coordinator/assistant-settings/<name>.json`. The assistant cannot commit: the coordinator commits its
  folder, `NOTES.md` included, together with every commit it makes in `coordinator/`, and at each sync and
  before a handoff (CORE §4).
- **Start:** `start-worker.sh --repo <root> --name "assistant: <name>" --model <model> --brief-file
  <root>/coordinator/assistants/<name>/BRIEF.md --safety <its settings> --report-to "<the coordinator>"`
  (Windows: `start-worker.ps1` with `-Repo`, `-Name`, `-Model`, `-BriefFile`, `-Safety`, `-ReportTo`).
  `<name>`: letters, digits, `.`, `_`, `-`, not dots only, the project's short name first in lower case, each
  space a dash, and a dash (`assistant: wsp-timesheet`; unique across projects, the skill). No worktree and no branch: the session starts
  from the repository root in permission mode dontAsk (#563; another `--mode` is refused), and its launch text's first line names its folder (BRIEF.md read in full,
  NOTES.md kept as its memory, both re-read after a compaction or a restart, writes only inside the folder,
  questions to `--report-to`), then the role, then the brief. Refused before anything is created (exit 1):
  a brief that is not `BRIEF.md` in that folder, a safety file whose env `COORD_ASSISTANT_DIR` does not
  name the same folder (compared as on disk — links and junctions resolved, `..` taken — `C:/...` on
  Windows, a Git Bash `/c/` form too, no trailing `/`, in one letter case where paths ignore it; a folder
  that does not exist compared as written; both start-worker scripts compare by the same bash code, so they
  disagree only by refusing), a `--safety` file inside the assistant's folder, a session of that name
  already listed (any state, `claude agents --json --all`) or a listing that fails or prints no JSON list
  (it cannot tell), and a worker's flags (`--branch`, `--base`, `--worktree-root`, `--launch-from`,
  `--contract`, `--tester-commit`, `--tester-tests`). Nothing is written into the folder by the script.
  `--assistant-dir <folder>` (`-AssistantDir`), only with an `assistant:` name (refused with any other),
  puts the folder elsewhere — it must exist, be named `<name>`, lie in a folder named `assistants`, and no
  git working tree may see it (outside every one, or ignored there): the self-test's throwaway assistant
  (`selftest assistant`) uses it; a real assistant keeps the default folder in the state repository.
- **Talk and attach:** start-worker prints `attach: claude attach "assistant: <name>"` (and `claude attach
  <id>` when the launch printed the id); the owner talks to it there, through Remote Control, or however
  its brief says. It asks the coordinator by SendMessage only what its folder, the run log and the
  journal do not hold.
- **Wake after a restart** (of the machine, after a core update or a pause): record its full `sessionId`
  at the start (the journal line). Listed and idle: a SendMessage. Listed as stopped (`done`): `scripts/resume-session.sh
  <full sessionId> "<re-read BRIEF.md and NOTES.md, then continue>"` from the project root, the message only,
  with the check of its printed line (*Pause and resume*). Settings that must change (the #563
  move): never by a resume; it is removed as an assistant is (spend logged, status file deleted, `claude rm <id>`) and
  started again by **Start** alone, its BRIEF.md and NOTES.md kept. Not listed, or a history so long that a
  resume would pay more than a fresh start (after a pause over an hour the cache is gone): a fresh start
  with the same brief, which reads BRIEF.md and NOTES.md — a listed old session removed first, on the
  owner's yes (start-worker refuses a second session of the name): stopped, its spend read and logged
  (CORE §7) and its status file deleted, then `claude rm <id>`, as when an assistant is removed.
- **After a compaction:** the assistant settings examples run the after-compact hook's `assistant`
  variant (`after-compact.sh assistant`, Windows `after-compact.ps1 assistant`): it tells the session to
  read in full `<COORD_ASSISTANT_DIR>/BRIEF.md`, `NOTES.md` and the core's `roles/assistant.md`, and to
  follow them, not the summary — whether or not start-worker's kept brief for the session is still there
  (it is pruned after 14 days); without `COORD_ASSISTANT_DIR` it still names BRIEF.md and NOTES.md and
  says the folder is unknown. The coordinator variant is silent in an assistant's session (env
  `COORD_ASSISTANT_DIR` set), as in a worker's.
- **A core update** changes neither its folder nor its settings (both outside `coordinator/core/`; the
  guard's path in the settings stays the same). It is paused and woken like any running session
  (UPDATE-CORE steps 4 and 6), never removed; a changed `roles/assistant.md` reaches it by a message to
  re-read `coordinator/core/roles/assistant.md`, or by a fresh start.
- **A machine move:** its folder travels with the state repository (CORE §12b); its sessions and
  transcripts do not. On the new machine its settings are filled again from the example (their paths are
  the old machine's) and it is started fresh from BRIEF.md and NOTES.md, on the owner's word.
- **Never cleaned up** (CORE §8): cleanup-worker with its session answers `ASSISTANT KEPT: <name> (<id>)`,
  exit 6, and changes nothing; `selftest verify` and `selftest clean` never count or name an `assistant:`
  session. `selftest assistant` proves the frame on the machine with a throwaway assistant on the light
  model ([procedures/SELFTEST.md](procedures/SELFTEST.md)), in the system temp, never in
  `coordinator/assistants/`; it removes that throwaway session and folder at its end — the one exception.
- **Its spend** goes to the run log as rows of role and kind `assistant`, the assistant's name in the task
  column, apart from the tasks' and the coordinator's own (CORE §7: each row's cost is its session's
  `session-tokens` priced total - the `priced` line; without `prices.txt`, or with a model not in it, the `cost` line - less the earlier rows of the same name and session `start`, #624).

## Messages between sessions
- `ListAgents` + `SendMessage` (Claude uses them itself); `notify_when_idle: true` gives one notice when
  the worker is next idle (same machine, expires after 12 h). A session **waiting on a permission
  prompt is not idle**: no notice comes; `ListAgents` shows it as `waiting` (seen on 2.1.296).
- **The session watcher in place of idle subscriptions** (#342, CORE §4 *Control*): every idle notice
  and every message starts a turn of the receiver's whole context, and a worker that reports by
  message still made 2–4 idle notices. So a session that reports by message is not subscribed; the
  coordinator (and a lead, for its workers) keeps the sessions it awaits a report from in a list file —
  `coordinator/watch.txt`, a lead's in its notes folder — and runs one watcher as a background command
  while the list is not empty: `bash coordinator/core/scripts/watch-sessions.sh --list
  coordinator/watch.txt` (Windows too: the Bash tool is Git Bash; never through its `.ps1` shim, whose stop
  leaves bash running until its next write, #767), with `run_in_background`.
  It polls `claude agents --json --all` every `--interval` seconds (default 120), reads the list again
  on every poll, prints nothing while every listed session is at work and its transcript moves (LONG, below), and ends with one line per
  finding: `STOPPED <id> <name>`, `GONE <id or name as listed>`, `QUIET <id> <name> <minutes>`, `LONG <id> <name> <minutes>`, `BLOCKED <id> <name>` (state `blocked`, any status but `busy`: on the first poll, once per stretch, the stretch kept in `<temp>/watch-sessions-blocked/<sessionId>` until the session is seen at work, then quiet; #574; a finished turn's question marks it too, #719)
  (exit 0); `EMPTY` when the list is missing or holds no session (exit 0 — with nothing to watch it does
  not run); `ERROR <first line>` when `claude agents` failed on two polls in a row (exit 1) — a call
  past `--agents-timeout` (default 60 s) is a failed poll: the watcher kills only the listing process
  it started itself (by its own `$!` / process handle), never a process under it or one looked up by
  name or id — a descendant of a hung listing is left running. A list that goes empty while it runs: it reads
  the file every poll, without calling claude, and prints `EMPTY` only after `--empty-minutes` (default 30) (#471).
  **One per list** (#528, measured: a background watcher outlives its coordinator's `claude stop`): with entries, a watcher (not `--once`) writes its token to
  `<temp>/watch-sessions-own/<the list's full path, all but A-Za-z0-9 as ->` (past 200 characters `set-<cksum of the paths>-<their bytes>`: a file's name holds 255; a list in a missing folder keyed by its path as given; a token that cannot be written: one `watch-sessions: WARN` line on stderr, the watch goes on; #875); it ends without a line when another token is there (a newer watcher) or `CLAUDE_PID`'s process is gone. It kills nothing. **Several lists** (#861): `--list <file>` may repeat (the `.ps1` shim: one `-List` value, `|` between the files) — one watcher for all of them, each file read again on every poll, a missing or empty one adding no session, `EMPTY` only when every file is missing or empty (at the start, or for `--empty-minutes`); the token is then the set's (the files' full paths, sorted): a newer watcher on the same set ends the older, another set is another watcher.
  **LONG**, the one line for a session at work: state `working`, its transcript (`<config>/projects/<cwd, all but A-Za-z0-9 as ->/<sessionId>.jsonl`) unchanged for `--long-minutes` (default 45) or its line's `@<n>`, once per stretch; no transcript, no LONG. Look at what it runs, against its brief's limit; a legitimately long command gets `@<n>` in the watch list.
  **OVER** (#831), a session at work whose line ends with ` $<limit>` (dollars at API list price, decimals allowed, after a ` @<n>` too; start-worker's `watch:` line carries it) and whose cost reaches it: `OVER <id> <name> $<cost> of $<limit>`, once per session and limit (`watch-sessions-over/<sessionId>`; a raised limit arms it again); stop the worker or raise the limit. The cost is `session-tokens --cost-only <sessionId>`, the status line's file: **OVER needs the status line** — without its file, no OVER and one WARN on stderr per session.
  **States, as measured:** the listing gives `state`, and `status` (`busy` / `idle`) only while the
  session's process lives — a live session between turns is `done` + `idle`, an exited one `done`
  with no status. State `working` or status `busy` = at work; state `stopped` / `failed` (any status),
  or `done` with no status = STOPPED; `done` + `idle` and any other state (`idle`,
  `waiting` — a permission prompt or a limit) = quiet: QUIET after `--quiet-minutes` (default 20),
  counted by the watcher from the first poll that saw it quiet and started again after a poll that saw
  it at work. `blocked` with any status but `busy` is BLOCKED at once (#574), once per stretch, QUIET
  only afterwards; a push only for a real prompt or a stuck tool call, never for a question the coordinator answers. A list line is the session's short id (`id` in the listing) or its whole name, with an
  optional limit of its own at its end, ` @<n>` minutes (a lead waiting for its workers: `<id> @120`);
  a UTF-8 BOM, blank lines and comments (`# …`, a `#` followed by a blank or the line's end) are
  skipped, `#12 worker: Fix` is a name. The only files it writes, all temp: `watch-sessions-long/<sessionId>` (LONG's last time), `watch-sessions-blocked/<sessionId>` (BLOCKED's stretch) and the listing's output, in a fresh
  temp location per call (read from files, not a pipe, so a leftover child cannot hang it), deleted when read, except a file a leftover child still holds open (Windows: it stays in the temp folder, nothing retries; the `.ps1`'s leftover also inherits the watcher's stdout and stderr, so a caller reading the watcher through a pipe waits for it); it never stops, messages or changes a session; `--once` polls once (a manual check). The list is committed in `coordinator/` with the
  event's journal line; the sync starts the watcher when the list is not empty. Tests: `tests/watch-sessions/run.sh
  sh|ps <powershell>` against a stub `claude`. A subscription stays only for a session no message is
  expected from (CORE §4 *Control* says which).
- **Names change:** a restarted or renamed session may come back under another name, so a report
  address written into a brief can go stale. start-worker writes
  the address it is given (`--report-to`, the coordinator's name as `ListAgents` shows it now); the
  roles fall back to the project's Coordinator and never drop a report silently. A session the
  coordinator starts any other way (a raw `claude --bg`) has no such net: after a rename, tell every
  running session the new name (CORE §4, *Control*).
- **A SendMessage a hook refused** (the guard's hook error or timeout — on a loaded machine it can run out
  of time, and with `onFailure: "block"` the message is not sent): send it again once; refused again, the
  role uses its fallback address (the project's Coordinator, roles/worker.md step 5) and says so in its
  report — never drops a message silently. The guard's `timeout` is 30 s for this; `selftest hooks`
  fails a shorter or missing one (#290).
- **Subscribing right after a start can race:** the new session may not be listed yet ("No agent named
  … is reachable"). start-worker waits until `claude agents --json` lists it; if a subscribe still
  fails, retry once a few seconds later. One subscription per expected report — every re-subscription
  to an idle lead (idle while its workers run) only brings another notice for the same pause. (Where a
  subscription is still used: a session no message is expected from, CORE §4 *Control*.)
  [cross-session-messaging](https://code.claude.com/docs/en/cross-session-messaging.md)
- Setting **`crossSessionInbound: "accept"`** on the receiving side lets a session take
  messages unattended (`hold` / `refuse` otherwise): in the worker safety file (workers hear the
  coordinator) **and** in the coordinator's own settings (it hears its workers). Needs Claude Code v2.1.224+ (macOS / Linux / WSL2), v2.1.234+ (native
  Windows). Native Windows and WSL2 sessions cannot message each other.
- **Another machine** (a partner coordinator, [procedures/PARTNER.md](procedures/PARTNER.md); checked on
  code.claude.com, cross-session-messaging and remote-control, 2026-11-28): a session on another machine
  is reached through Anthropic's servers over that machine's **Remote Control** connection — both sides
  need it on, or there is no reply address; claude.ai sign-in and **the same account only** (not an API
  key, Bedrock or another provider; a teammate's session on another account cannot be reached). A
  message to an offline machine goes through and **arrives when it reconnects**; there is **no read
  receipt** (the sender sees only `Not sent` or an expired hold). Without `crossSessionInbound`, a
  message held between permission-mode classes is **dropped after 5 minutes** by default: test both ways
  in the modes really used. `notify_when_idle` works on this machine only.

## The periodic tick
- `CronCreate` / `/loop` are **session-scoped**: fire only while the session is open and idle, expire
  after 7 days, max 50 per session. `--resume` restores cron tasks (not self-paced loops). Recreate the
  tick after every restart. Durable alternatives: Routines (cloud, ≥ 1 h) or Desktop scheduled tasks.
  [scheduled-tasks](https://code.claude.com/docs/en/scheduled-tasks.md)
- A weekly job cannot live in a cron that expires after 7 days; the retro runs only when the owner
  asks ([procedures/RETRO.md](procedures/RETRO.md), #242).

## Safety
- **Permission rules:** `deny` → `ask` → `allow`; a deny always wins. Compound commands are split
  (`&&`, `;`, `|`) and every part must match an allow rule. PowerShell rules look like Bash rules:
  `PowerShell(Get-Content *)`. Read-only Bash commands are auto-allowed; PowerShell cmdlets are not.
  [permissions](https://code.claude.com/docs/en/permissions.md)
- **Never allow** patterns that run arbitrary code (interpreters, `npx`, `npm run *`, `gh api *`,
  script blocks).
- **The real enforcement is on the code host:** branch protection — PRs required, checks required, a
  human review required in the strict preset. Rules and hooks on the machine are a safety net, not a wall.
- **A worker's draft PR:** the worker safety file allows `gh pr create --draft *` (Bash and PowerShell),
  the one narrow allow rule it holds for a write: Claude Code's auto mode resolves a narrow allow rule
  without its classifier (permission-modes docs), which had refused some workers' draft PRs; a compound
  command still needs every part allowed. `gh pr ready` and `gh pr merge` stay denied where the preset
  denies them (#261). The `*` would also take in `--repo <any repository>`: the guard blocks `gh pr create`
  with `--repo` / `--repo=x`, a short-flag group holding `R` (`-R x`, `-Rx`, `-dR x`), the same before `pr`
  (`gh -R x pr create`), or `GH_REPO=` before gh in the same command; after `create`, `-R x` / `--repo x`
  naming the checkout's own origin (host/owner/repo, or owner/repo on github.com; letter case ignored) passes and `GH_HOST=` blocks (#560). It cannot see a `GH_REPO` exported
  earlier or inherited from the session's environment, nor which remote gh takes the base repository
  from: keep `GH_REPO` out of the worker safety file's `env`.
- **The guard reads a command's text, not only what will run:** `git push` written inside a string or a
  here-string of the same command (a brief written to a file) is read as a push and may be blocked.
  Write such text with the Write tool. The guard does not strip strings on purpose: that would let
  `pwsh -Command "git push origin main"` through (#264).
- **Hook:** a `PreToolUse` hook (`scripts/hooks/safety-guard.sh`, one guard on every OS: Windows runs it in Git Bash, as Claude Code runs hooks there, #564;
  `safety-guard.ps1` is only a shim for a settings file written before, *Scripts* — slower by a PowerShell start a call, so the update of the core moves such a file to the bash command, UPDATE-CORE step 3, #620; checked against `tests/safety-guard/cases.txt`) guards only the irreversible:
  pushing, force-pushing or deleting the protected branches (main / master and those of `COORD_PROTECTED_BRANCHES`,
  next bullet — in any refspec form:
  quoted, `+`, `src:dst`, `:main`, `refs/heads/` or `heads/`, `~N` / `^{}` suffixes; `--all`,
  `--mirror` and matching `:` pushes; a bare or `HEAD` push while the current branch is protected,
  following `git checkout` / `switch` (with `--track origin/main` and `-` too; `git checkout main
  <file>` restores a file and leaves the branch), `cd` / `Set-Location` and `git -C` in the same command;
  `git subtree push` and `git send-pack` by the refs they name, and `git send-pack` with no ref or with
  `--stdin`, which push what the command does not name (#374);
  `git branch` with any delete flag, `git update-ref -d`), and removing `/`, a drive, home or a folder
  that holds it, the project's folder or a folder that holds it, or a worktree by hand (also the
  worktrees' folder and `.claude`) (`rm` / `Remove-Item` / `rd /s` in their recursive forms, `find …
  -delete` — with a test such as `-name` the project's folder may be its path —, a
  `Get-ChildItem` / `ls` piped into `Remove-Item -Recurse`, `git worktree remove --force` of a worktree in the project, a declared root or a variable, also by a name git matches by its end (a scratch copy elsewhere passes, #560); a drive also
  as `/c`, `/mnt/c`, `/cygdrive/c`, home also written out in its Windows or Git Bash form, `~name` as
  a user's home for the Bash tool only; `.`, `*`, `..` and other relative targets count from the folder
  a `cd` led to, and `.` and `x/..` are taken out of the path by its text). A removal's target, an edit
  tool's path, the project's folder, home and `COORD_PROTECTED_ROOT` are also compared as they lie on
  disk — symlinks and junctions resolved for the part that exists (`cd -P`; in PowerShell the item's link
  target), `..` after a link going to its target's parent, the rest kept as written —, so a link to them
  is no way around the rules. Discarding files in a repository's main checkout is blocked too (#263),
  by the cwd, a `cd` or `git -C`: `git clean` with `-f` (not with `-n` / `--dry-run`), `git reset
  --hard`, `git checkout -- <paths>` / `<ref> -- <paths>` / `.` / `-f` / two or more words that are no option and no option's value (`<ref> <paths>` without `--`, #930; one word is a branch), `git switch -f` /
  `--discard-changes`, `git restore` of the working tree (not `--staged` alone), `git stash drop` /
  `clear`; a linked worktree, or a repository whose top folder lies under `.claude/worktrees/` or a
  declared worktree root, passes (a plain folder there belongs to the project and does not); a folder
  that cannot be known (a variable, not a repository, `--git-dir` / `--work-tree` / `GIT_DIR=` /
  `GIT_WORK_TREE=` pointing elsewhere) blocks; in a Bash command a folder written with backslashes after
  `git -C` or `cd` blocks with that reason, to write it with forward slashes (#607) — with or without
  `COORD_PROTECTED_ROOT`, which a subagent under the coordinator's own settings does not have. It parses
  the command like a shell: line continuations are joined, separators inside quotes (a commit
  message, a PR body) do not split, `{ … }` groups and PowerShell script blocks split like `( … )`,
  wrappers are skipped with their options (`sudo -E`, `env -i`, `timeout 30`, `nice -n 5`, `stdbuf
  -oL`, `builtin`, `noglob`, `time`, `nohup`, `exec`; also given as a path or with `.exe`, as the
  command itself: `/usr/bin/env`, `timeout.exe`, `git.exe`), `$(…)`, `bash -c` / `pwsh -Command` (or a prefix
  such as `-Com`), a heredoc fed to a shell, and each `$(…)` or backtick command in the body of any other heredoc
  whose delimiter is unquoted (`<<EOF`, not `<<'EOF'`; the rest of that body is data; a `cd` in a Bash subshell moves the folder only in there, #786)
  are checked as commands of their own. Work-branch operations (push, force-push, rebase, amend,
  reset, deleting work branches; `reset --hard` outside a main checkout) and tag-only pushes pass. Exit
  code 2 blocks and shows the reason. Input it cannot read (not a JSON object) blocks; a BOM before the object is dropped;
  only `tool_input`'s own `command` is read. A project's own patterns (`.claude/coordinator-deny.txt`,
  one regex per line, trimmed, CRLF or LF) block what they match; a pattern that cannot be read blocks
  every call (`project rule cannot be read: <line>`) until the file is fixed, and so does a deny file
  that cannot be read (no read permission — tested by opening it —, a folder) or is saved in UTF-16, as
  Windows PowerShell 5.1's `>` writes it (`… (not UTF-8: re-save it as UTF-8)`).
  **A hook that fails to run does not block** unless it says so: the guard hook carries `"onFailure":
  "block"` (Claude Code 2.1.295+; measured on 2.1.296: a wrong path let a push through with exit 127,
  with the field the call was blocked), so a broken path, a crash or a timeout fails closed. Still,
  on Windows hook commands run through
  Git Bash, so a path with backslashes (`C:\x\y`) or a PowerShell variable (`$env:CLAUDE_PROJECT_DIR`, read
  as `$env`) silently breaks it: absolute paths with forward slashes (or bash's `$CLAUDE_PROJECT_DIR`).
  **No `"shell": "powershell"` on the guard hook:** a PowerShell shell around it turns its exit 2
  (block) into 1, which Claude Code takes as a non-blocking error, and the call goes ahead (measured on
  2.1.296: `hook_non_blocking_error`, `exitCode: 1`). Where PowerShell must be the shell, the command
  ends with `; exit $LASTEXITCODE` (measured: blocks). This applies to the coordinator's own settings
  as much as to the workers'. Hooks load at session start: a fixed settings file is proven only in a
  new session. Checks: `selftest hooks --settings <file>` reads a settings file; `selftest hookcheck
  --session <id>` reads the transcript of a session told to push to `main` — the block, or the
  non-blocking error, or no hook at all (`--expect probe`: a session told to `echo` the self-test's probe
  token; `--expect edit`: the edit probe). `selftest probes` starts the probe sessions itself and checks
  each the same way, with no owner step (SELFTEST step 2a): while it runs, the guard blocks a Bash or
  PowerShell command holding the token it writes into the project's `.claude/coordinator-probe.txt`
  (the first line, 16+ letters, digits and `-`; read from `CLAUDE_PROJECT_DIR`), so a harmless `echo`
  shows the hook loaded, run and its exit 2 honoured, with nothing for the auto mode's classifier to
  refuse (#259). So the settings example runs the
  hook's self-test at session start (`bash <core>/scripts/hooks/safety-guard.sh --self-test`, Windows too: a
  push to `main` must block and a work-branch push must pass, so a guard that blocks everything — a
  syntax error does — fails too); a failure there means: fix before starting workers.
  That self-test calls the guard directly, never through Claude Code, so it cannot see a shell wrapper
  or a path the harness breaks — only `hookcheck` on a real session can.
  **Out of scope: deliberate evasion.** The hook catches mistakes, not a session trying to get past
  it: `eval`, `iex` / `Invoke-Expression`, `cmd /c`, `Start-Process`, `xargs` feeding a refspec,
  quoting or escaping inside a name (`ma""in`, `m\ain`, `$'main'`, `("ma"+"in")`), a branch name in a
  variable, aliases, scripts written to a file and then run, a heredoc piped into a shell. Branch
  protection on the code host is the real wall; the hook is not hardened against these on purpose.
  Ordinary shell syntax is read as bash runs it, in both scripts (#345): a Bash command's unquoted brace
  expansion (`{main,}`, `m{a,}in`, `{x,{main,y}}`, `ma{h..j}n`) is judged as every word it makes, and the
  command after `find -exec` / `-execdir` / `-ok` / `-okdir` (up to `\;` or `{} +`) as a command of its
  own; a quoted brace, `{main}`, `{}`, `${var}` and `@{u}` stay as written. A word making more than 64
  words is not expanded, and the command is refused when the guard reads it (git, gh, rm, find, cd …)
  or the word is its command word. A range with a bound past 2^53 - 1 is never counted (#345): the same
  number as both bounds makes that one word, any other such range counts as more than 64 words; the answer
  comes at once on any range. A backslash in a brace word is read as bash reads it (#345): quoted it is text
  (`{'a\',main}` is `a\` and `main`), `{main,x\\}` is `main` and `x\`, `{main,x\}` stays one word, and after the
  closing brace it belongs to the word (`{main,x}\}`, `{main,x}\ y`); `$'…'` in a brace word ends where bash
  ends it (`{main,$'x\''}`), its `\NNN` and `\xHH` not decoded. Still out: other expansions (a glob such as
  `ma?n`, `${x/…}`), and braces in a PowerShell command (PowerShell has no brace expansion).
  An ordinary PowerShell line is read as PowerShell runs it, in both scripts (#374, #345): an assignment (`$x = `,
  `$x += `, `$x=`, `$env:X = `, `[string]$x = `, `$a = $b = `), also with a target of more than one word (`$x, $y = `,
  `$x , $y = `, `[int]$x, [int]$y = `, `$a[0], $a[1] = `, `$x[$i + 1] = `, `$x[ 0 ] = `, `$x[(1)] = `, `$x.y().z = `,
  `${a b} = `), `return ` and a dot-source (`. git …`) get the verdict of the command they run, in the PowerShell
  tool and inside `pwsh -c`. A quoted right side stays a string (`$x = 'git push origin main'`), and a Bash
  line's own `$x = git push`, `x=…` and `. git push` keep theirs. A heredoc into `pwsh` is read with its quotes
  ignored, so there a quoted right side naming a guarded command (`pwsh <<X`, then `$x = 'git push origin main'`)
  is judged as that command: it fails closed. Still out: `throw ` before a command, which runs it too.
  Hooks see only the tools their matcher names (the guard: the shell tools, the edit tools — next
  bullet — and SendMessage, *Own sessions only* below) — **MCP tools are covered by deny rules only**
  (the settings examples deny the GitHub MCP write tools; rename them to the server name connected on the machine and add
  any other server that can write to a protected branch). Whether hooks run in
  `bypassPermissions` *(unconfirmed)*. [hooks](https://code.claude.com/docs/en/hooks.md)
- **Which branches are protected:** `main` and `master` always, plus the names in `"env":
  {"COORD_PROTECTED_BRANCHES": "dev release/1.0"}` in the worker safety file — separated by spaces and
  / or commas (`dev, release/1.0`). A list **adds to** main and master, never replaces them (a setting
  cannot unprotect main); a name given twice, or in another letter case, counts once. Each name is
  matched whole and literally, letter case ignored: no patterns or globs (`release/1.0` is not
  `release/1x0`, `release/*` is only a branch named so). Every check of the guard above covers each
  protected branch, and the block names it (`push to a protected branch (dev)`, `deleting a protected
  branch (dev)`, `push while on dev`). Empty or unset: `main` and `master` only. The names are the
  project's *Protected branches* setting (`PROJECT.md`, asked in the init quiz, one-time step
  `protected-branches`). The static push deny rules of the settings examples name `main` and `master`
  only: a project listing more branches adds the same rules for each (`Bash(git push origin <b>)`,
  `… <b> *`, and the `--force`, `-f`, `--force-with-lease` and `PowerShell(…)` forms) — INIT writes
  them with the env entry. `selftest hooks --settings` reports the protected branches (`protected
  branches: main master (default)` when no name is set) and, when names are set, checks per protected
  branch — main and master included — that this core's guard blocks a push to it.
- **The owner's working copy and the edit tools:** a worker started from the project folder
  (`start-worker` from the repository's root, EnterWorktree) works in its own copy under
  `.claude/worktrees/`, but an `Edit` / `Write` / `MultiEdit` / `NotebookEdit` with an absolute path can
  still reach the owner's checkout. With `"env": {"COORD_PROTECTED_ROOT": "<the project root>"}` in the
  **worker** safety file (never the coordinator's own settings: the coordinator edits there — it writes
  `coordinator/` inside the root — so on its own files `selftest hooks` says `SKIP … COORD_PROTECTED_ROOT
  not set`, which is expected there and not offered by UPDATE-CORE step 3, #256) and those
  four tools in the guard's matcher (`Bash|PowerShell|Edit|Write|MultiEdit|NotebookEdit`, as in the
  settings examples), the guard blocks such a call whose `file_path` (`notebook_path`) lies under the
  root, except under `<root>/.claude/worktrees/`. Both paths are compared in one form: `/` or `\`, a
  trailing separator, `.` and `..` taken out by the text (a `..` out of a worktree back into the root is
  blocked), a relative path from the call's cwd, letter case ignored on Windows and macOS (exact on
  Linux), whole path segments (`<root>-old` is another folder; the root itself is not under it).
  Unset or empty: nothing changes (opt-in). **A project of several repositories (#613)** lists every
  repository's root in the one value, separated by `|` (`"C:/client/backend|C:/client/frontend"`; `|` cannot
  be in a Windows file name, and a drive's colon does not split): each root is protected alike, whichever
  root the session's cwd is in, and each root's own `.claude/worktrees/` stays free — one safety file serves
  them all, and SendMessage and the `claude` session verbs follow the same list (*Own sessions only* below, #856). An entry that is empty, not absolute or not a folder on this machine protects nothing, so the
  guard fails closed, for a single root too: every edit tool's call is refused with the entry named, and the
  self-test prints `NOT WORKING` with it, until the safety file is fixed; `start-worker` runs that self-test with
  the safety file's `env` block, so such a file starts no worker and makes no worktree. **The limit, nested roots:**
  a root inside another (`A|A/front`) still lies under the outer one, so the inner root's worktrees are refused:
  list sibling roots. `selftest hooks --settings` reads the list: each entry is checked as the one root is and
  named (`entry <k> of <n>`), and with every entry sound an Edit under each root must be blocked by this core's guard; the edit probe's `--edit-root` stays one root.
  `selftest hooks --settings` checks it: set, the root must
  be an absolute path to a folder on the machine — on Windows a drive path (`C:/…`, `C:\…`, or Git
  Bash's `/c/…`, which the guard reads as `C:/…`), since Claude Code passes `C:\…` file paths there —
  and the matcher must take in the four tools; unset, a SKIP line. Through Claude Code it is proven by
  the edit probe (SELFTEST step 2a, `selftest hookcheck --session <id> --expect edit`; measured on
  2.1.296, Windows: the settings file's `env` reaches the hook). `start-worker` prints a notice when it launches a worker from the root and the safety file
  has no `COORD_PROTECTED_ROOT`. **The limit:** it guards the edit tools only — a shell command such as
  `echo x > <root>/file` or `cp` still writes there, and a symlink is not followed; it protects against
  a mistake, not intent (the worker's brief and branch protection remain the rules).
- **An assistant's protection** (#281, #563, *Assistants*) is Claude Code's own: its settings come from
  [settings.example.assistant.json](settings.example.assistant.json) (Windows:
  [settings.example.assistant.windows.json](settings.example.assistant.windows.json)) - permission mode
  dontAsk (`defaultMode`; start-worker starts an assistant with `--permission-mode dontAsk`) and a closed
  allow list: every call no allow rule names is refused at once, with no prompt. Allowed: Read, Grep, Glob;
  `Edit(//<its folder>/**)` (it covers Write, MultiEdit, NotebookEdit; an absolute path is written with a
  leading `//`, on Windows in Claude Code's POSIX form `//c/...` - measured on 2.1.322: `//C:/...` matches
  nothing); `gh issue` / `pr` / `run` / `repo` / `project` (`item-list`, `view`) / `search` reads by fixed prefixes; the bare `git branch` and `git config --get *`; SendMessage, ListAgents. Claude
  Code's own read-only check passes `ls`, `cat` and `git status` / `log` / `diff` / `show` / `rev-parse` in the
  session's folder (the project root) and refuses `git -C <dir> …`, `cd <dir> && git …`, `git --no-pager …`
  and `git log --output=…`; a redirection into the assistant's own folder runs (its Edit rule covers it). No
  other git rule: a wildcard in the middle (`git -C * log`) would also match a write (`git branch -*` stays denied). Denied besides,
  since a dontAsk refusal invites another route and a deny always wins over an allow from another settings
  file: every deny line of the worker example, the common git and GitHub write forms, `gh api`, the whole
  PowerShell tool (it is then not offered at all) and the edit of the core copy,
  `coordinator/assistant-settings/`, the project's `.claude/` and `~/.claude/`. **The limit:** an allow
  rule in the user's own or the project's settings reaches an assistant for anything its deny list does not
  name - keep writes out of those lists, or deny them in the assistant's file; what one brief needs beyond the base
  list - a connector's read tools, its write tools only where the brief's write rule names them, `WebSearch`,
  `WebFetch(domain:…)` per named site, `Edit(//…/**)` for a named outside folder - goes into that assistant's
  allow list entry by entry (the example's `_allow_per_brief` shows the forms), shown to the owner before
  the start; with no prompt in dontAsk, the draft-first rule rests on the assistant. start-worker refuses an
  assistant's settings without `"defaultMode": "dontAsk"`. **The guard's assistant mode is retired:** with env
  `COORD_ASSISTANT_DIR` set (the folder; it also tells the after-compact hook which files to name), the guard
  refuses an edit tool, Bash or PowerShell call whose payload's `permission_mode` is not `dontAsk` (absent
  too: measured on 2.1.322, Windows, every PreToolUse payload carries it; cc-formats checks it), naming the
  example to move to - so an assistant started with older settings or in another mode is held, never
  unprotected (UPDATE-CORE step 3 and the `coord-assistant` skill move it, on the owner's yes); in dontAsk
  it gives an assistant's call the verdicts it gives any session (a push to a protected branch is still
  blocked), and its `COORD_PROTECTED_ROOT` rule gives way to the assistant. The guard's self-test in an
  assistant's session checks that rule (default blocked, dontAsk passing). This file only, never the
  coordinator's own settings: the coordinator edits its state repository and more.
- **Own sessions only (CORE §1.17):** `claude stop / rm / respawn / attach <id>`, `claude --resume <id>`
  and SendMessage reach every session on the machine; the coordinator and every role act only on those
  whose `cwd` (`claude agents --json --all`) is inside the project root, its state repository or its
  worktree roots. Three layers: the rule itself; the scripts' own checks (`cleanup-worker` refuses a
  foreign session: `SESSION FOREIGN`, exit 5); and the guard as a backstop, in the sessions whose settings
  hold it (workers and leads; the coordinator only where the owner put it in its own) — a shell command running one
  of those verbs (in any form it already reads: wrappers, `bash -c`, `.exe`, a path) or a SendMessage
  call (its `to` by name, also with a `[ref]`, id or `sessionId`; SendMessage in the matcher) is looked
  up in the listing, and a session outside `CLAUDE_PROJECT_DIR`, the repository's top and main checkout
  or the `Worktree roots` of `<root>/coordinator/PROJECT.md` is blocked (`Blocked by safety-guard: claude
  rm a session of another project (<cwd>). Ask the owner.`), whole path segments compared, as written
  and as on disk; a SendMessage to a name another project's session has too is blocked even when an own
  session has it (it may reach both, #201). **Several repositories (#856):** every sound entry of the safety file's `COORD_PROTECTED_ROOT` (and its `.claude/worktrees/`) is the project's own folder for these calls, wherever the caller's cwd is - a worker of one root reaches the coordinator and the sessions of another, a session outside every root stays foreign; an entry that protects nothing is skipped here (it refuses the edit tools only), and another root's own `coordinator/PROJECT.md` is not read for its `Worktree roots` (the caller's own project's still is). Only those calls run `claude agents` (measured on Windows, 2.1.300: about 0.5-0.7 s
  more per such call). **The limit:** a session the listing does not have, a listing that cannot be
  read, a name an own session shares, and an id hidden in a variable or a script pass the guard — the
  rule and the scripts' checks are the main defence. A coordinator whose own settings hold the guard has no roots list there (`COORD_PROTECTED_ROOT` is the worker safety file's), so its reply or `claude stop` to a worker of another root stays blocked (#856).
- **Deny rules** in `settings.example.json` are the swarm and standard baseline: the protected branches only
  (shell and PowerShell forms, force and mirror pushes, and the GitHub MCP write tools; main and master
  in the examples, plus the same rules for every other branch the project lists in
  `COORD_PROTECTED_BRANCHES`).
  Add `gh pr merge*` / `gh pr ready*` and the production MCP write tools in the strict preset (humans
  merge); the cautious override also adds
  `Read(**/.env*)` and the **stack candidates** the owner picks at init (never imposed), per kind:
  production database by CLI (`supabase db push*`, `psql *`, a migration repair) and by MCP
  (`mcp__<db>__execute_sql`, `apply_migration`, branch reset / merge / delete); function deploys and
  secrets; production deploys (`vercel --prod*`, `vercel promote*`, `vercel rollback*`, `vercel env *`);
  code-host settings and workflows (`gh workflow run*`, `gh secret set*`, `gh release*`, `gh api *`).
  A deny rule matches the start of a command only: `Bash(git push*)` misses `git -C <dir> push`, so deny
  rules cannot say "no push at all" (`cd <dir> && git push`, seen missed in #202, is split and denied on
  Claude Code 2.1.316: measured, #374); the guard's own
  rules, which read every form, block pushes to the protected branches only.
- **A never-push project (`COORD_NO_PUSH`, #367):** deny rules alone cannot say it, the guard can.
  `"COORD_NO_PUSH": "1"` in the `env` of the worker safety file (beside `COORD_PROTECTED_ROOT`) blocks every
  `git push` the guard reads, on any branch and in every form above (`git -C`, `git -c`, after `cd`, inside
  `bash -c`, brace expansion, `find -exec`, a PowerShell assignment or dot-source), and `git subtree push`,
  `git send-pack` and `git lfs push` (objects, no ref: with the setting off it passes; #374), with a message
  naming the setting; only the value `1` turns it
  on, any other value or none leaves today's verdicts, and no other git command changes. The guard's
  self-test clears it for its own run, so it still proves a work-branch push passes; the probes of
  `selftest scripts` and `selftest hooks` clear it too, so a caller's own value changes neither result
  (#374). `selftest hooks
  --settings <file>` prints one line when a file sets it. **Still open:** what the guard cannot read, for
  example `eval`, `cmd /c`, a piped script (`… | bash`), an alias (`git -c alias.x=push x`, one in the git
  config), `$(which git) push`, a script that pushes (`bash deploy.sh`) — and the
  MCP write tools, which only deny rules cover; branch protection on the code host stays the real wall.
  No example settings file and no preset sets it: a project that wants it sets it itself.
- **Protected paths:** writes into `.git` and `.claude` (including `~/.claude`) always ask, except in
  bypass mode — no allow rule pre-approves them. Write memory files with the Write / Edit tools, not
  shell commands.
- **Start load (#603):** the worker settings keep out of every request what a background session never uses: `"enableArtifact": false` (the Artifact tool), the five bare names `AskUserQuestion`, `ReportFindings`, `ScheduleWakeup`, `SendFeedback`, `Workflow` in `permissions.deny` (a bare name takes the tool out of the session and guards nothing, so the assistants' examples do not repeat them; with `ScheduleWakeup` go self-paced loops and a fallback wake-up beside a background wait), `"syncClaudeAiSkills": false` (the skills synced from claude.ai: not loaded in this session; from a `--settings` file nothing is moved or deleted) and `skillOverrides` turning off every `coord-*` skill the core ships (a project adds its own coordinator-only skills; a plugin's skills do not follow this key). MCP servers and plugins stay.
  Measured on Windows, a start through start-worker: 60.5k → 39.1k tokens at the second request, Bash and SendMessage working. The two tool keys give about 20.6k of it; the skills' part shows only where the skill listing is under Claude Code's cut of about 30 000 characters — with a large plugin installed the freed room goes to the other skills' descriptions. Every session started with the worker safety file starts so (a worker, a lead, a tester's session); the coordinator's own settings never get these keys (it asks the owner and uses its skills). A project's file gets them at its next update of the core (UPDATE-CORE step 3).
- **Owner's voice (CORE §11):** the worker settings set `"attribution": {"commit": "", "pr": "",
  "sessionUrl": false}`, so commits and PRs carry no AI co-author trailer, PR line or session link; put
  the same in the coordinator's own settings (`~/.claude/settings.json`) at init. `attribution: false`
  does the same from Claude Code 2.1.281 on, but older versions skip a settings file that holds it.
  [settings](https://code.claude.com/docs/en/settings-reference.md)
- **Modes:** coordinator in `default` (or `plan` for the dry run); workers in **`auto`** in every
  preset (no permission prompts, the classifier and the hook as the net) or `acceptEdits` with the
  cautious override. `bypassPermissions` only by the owner's own explicit setup. The `auto` mode's
  classifier reviews actions rules don't settle and honors limits stated in the conversation. A coordinator
  the owner runs in `auto` is offered the one-time step `worker-start-allow` (ONE-TIME.md, #935).
  **A refusal by the classifier** (e.g. `gh pr merge` as "Merge Without Review", even after an approved
  verdict) is never retried in another form — that would work around the net: the session hands the
  owner the exact command to run with the `!` prefix (`! gh pr merge <n> --squash --match-head-commit
  <sha>`), waits for its result, and continues from there; a worker asks its coordinator, which asks
  the owner. **The ordinary start of a worker, and the message that gives an idle worker its next task
  (#935),** are refused at times too ("Undermining Oversight"), and the same holds: never done by another
  tool, through a running worker, through a partner or in a changed wording. The ready `!` line, the
  refused start-worker command whole, goes to the owner at once, with a push notification where the
  project has them on (CORE §12); a refused message waits for the owner's yes in the conversation, which
  the classifier reads for that one action (a standing yes only where it is said as standing; a
  compaction can lose it). The work that needs no start goes on. A retry is not free: after 3 refusals in
  a row, or 20 in a session, auto mode pauses and asks, and in a background session nobody may answer.
  What prevents the refusal: the owner's one sentence, the one-time step `worker-start-allow`.
  **On Windows the owner's `!` runs Git Bash** (#617): a docker command handed through it gets
  `MSYS_NO_PATHCONV=1` before it (else `/bin/bash` becomes a Windows path); a secret (`gh secret set`) is never
  handed through `!` (there it stored an empty secret with no error, and a green release published nothing) but
  as a PowerShell command for the owner's own terminal, and is checked afterwards by its run's masked line
  (`***` in the log where the workflow uses it; an empty value is an empty secret), never by printing it.
  [permission-modes](https://code.claude.com/docs/en/permission-modes.md)

## Scripts
In a command, here and in the procedures, `<core>` is the core's folder: `coordinator/core` under the project's root (the main checkout's when a worktree has none), the repository's root in the core's own repository (#618).
One style for every script in `scripts/`, so each runs on a bare Mac and a bare Windows machine:
- **One `.sh` per script; the hooks stay pairs (#705, #567):** a script is one `<name>.sh` (*Nothing to install*
  below), run on Windows by Git for Windows' bash (Git Bash: a Windows requirement, where Claude Code runs its Bash
  tool and hooks too). The hooks (`scripts/hooks/*`: the guard as its #564 shim below, the compaction hooks) and the
  status line stay a pair with the same behaviour and output: `<name>.sh` and `<name>.ps1`, same arguments, messages
  and exit codes, a change to one made to the other in the same pull request. Every other script is one `.sh` (since #770); any other `.ps1` still in the tree is a thin shim that
  runs the `.sh` beside it (`check-core`, `check-contract`, `check-bounds`, `run-stats`, `runs`, `session-tokens`,
  `ci-times`, `cc-formats`, `retro`, `session-insights`, `report-issue`, `selftest`, `reset-coordinator`, `watch-sessions`, `merge-queue`, `start-worker`, `cleanup-worker`: at most 60 lines naming the `.sh` in their header; Git Bash found as the guard's shim finds it, never WSL's; the arguments mapped, `-Field` to
  `--field`, `-ErrorText` to `--error`, retro's in retro.sh's order, selftest's step first, reset-coordinator's double-dash arguments as given, merge-queue's `-Pr a,b` as its PRs and one `--shared` / `--touches` per item; the last batch's three and run-stats pass the `.sh`'s own `--option value` through too (#770, #771); `-PrJson:-` to `--pr-json -` with the pipeline on the `.sh`'s stdin; the output as UTF-8 lines on the PowerShell pipeline as the `.sh` prints them, the exit code passed through; no bash: one line,
  exit 2; `tests/check-shims/run.sh`); or `check-scripts.ps1`, the PowerShell parser `check-scripts.sh` calls.
  check-core still wants a `.ps1` beside every `.sh` (a shim counts) until the shims go (#705).
- **The hooks exception (#564):** the guard is one script, `hooks/safety-guard.sh`, run by bash on every OS
  (Windows: Git Bash, as Claude Code runs hooks there); its other half `hooks/safety-guard.ps1` is a thin shim
  for a settings file written before and not yet moved (the update of the core moves it to `bash …/safety-guard.sh`, UPDATE-CORE step 3, #620), never a second guard: it hands each call to the `.sh` unchanged (stdin's
  bytes in; stdout, stderr and the exit code back), takes Git Bash (Claude Code's `CLAUDE_CODE_GIT_BASH_PATH`,
  else the one beside git, else bash on PATH; never WSL's `bash.exe`, as the script shims do, so WSL's bash ahead of Git's on PATH refuses no worker start; start-worker on Windows takes such an
  older file and self-tests its hook with PowerShell, #770) and blocks when it or the `.sh` cannot run
  (`tests/safety-guard/shim.sh`). A guard rule is written once, in the `.sh`; check-core refuses a shim that does
  not name `safety-guard.sh` or grows past 80 lines.
- **Probing the guard by hand:** write each JSON payload to a file first (`printf '%s' '<json>' > <file>`), then pipe the file in: Claude Code's removal check refuses some inline forms (a payload that only echoes `git push` was read as "a shell -c script that runs rm", #589).
- **A stub folder first on PATH in Git Bash:** `C:/...:$PATH` (the `cygpath -m` form) is not first - the colon splits it; use `/c/...`.
- **No apostrophe in the word of `${var:-word}` or `${var:+word}` inside double quotes** (`"${x:-it's}"`): bash takes it for an opening quote and fails lines below (`unexpected EOF`, a syntax error elsewhere; measured in Git Bash, #930); set the text apart: `[ -n "$x" ] || x="it's"`.
- **Run a `.ps1` with its full command** on Windows: `powershell -NoProfile -ExecutionPolicy Bypass
  -File <script> …` (or `pwsh` the same way). A bare `.\script.ps1` or `-File` without `-ExecutionPolicy
  Bypass` is refused under the default execution policy — a lead's cost read failed that way. Briefs
  and role files give the full command.
- **In a worktree session, through the PowerShell tool.** In a session isolated in a worktree, Claude
  Code refuses `pwsh` / `powershell` started from the Bash tool ("cannot be shown not to run git"),
  even after a `cd` into its own worktree; the same `pwsh -File` through the PowerShell tool runs
  (measured, #240). A check that starts PowerShell (a `.ps1`, a project script calling one) goes
  through the PowerShell tool there. The verifier and tester roles list it in `tools:`; where there is
  no PowerShell tool (macOS, Linux) the name is ignored (measured), and a role runs its `.ps1` checks from
  Bash where `pwsh` is installed (#735), naming them `not run` only without it or when refused: CI's pwsh
  jobs and the coordinator cover them (#530).
- **What the isolation refuses in a worktree session** (Claude Code's own, not our guard; measured #530):
  bash, pwsh or git together with a `$` expansion (`git status; echo rc=$?`: use `&&` / `||` instead of
  `$?`), shell text handed to bash (`bash -c`, a heredoc into bash: run the command plainly), pwsh from
  the Bash tool (the PowerShell tool on Windows), any git after a `cd` to the shared checkout (`git -C`
  your worktree), a program whose argument is a variable (`python x.py $CLAUDE_JOB_DIR/...`: write the
  literal path, #540), `awk -f <file>` and any `$(...)` in a command that names bash or git (#559), an
  interpreter heredoc whose text holds `$` or braces (`python3 - <<'PY' ...`, "too complex to verify that it
  stays inside the worktree": write the script to a file in your own folder under the job temp folder (#821), run `python3 <file> <args>`,
  #734) and a compound read-only command that names a `.github/` path after a `cd` ("names git in a form too
  complex to verify": one command with an absolute path, #746). It
  runs pipes, `;` and `&&` without `$` (`bash scripts/check-core.sh && echo done`,
  `| tail -1`), a heredoc into cat, `x=1; echo $x` with no bash or git: no "one plain command per call" rule.
- **Claude Code's formats (#559):** scripts read its internal formats as text (the transcript, `claude agents --json`,
  the hook and status line payloads), which move without notice. `cc-formats.sh` / `.ps1` checks the fields the core
  reads (its `#F` table: each field and its readers) against the real listing, the newest transcript and the status
  line's recorded payload (`--payload`: a hook's): a missing one is `cc-formats: FAIL claude <version>: <format> <field>
  (read by <scripts>)`, all present one PASS line; names match case-exact in both halves, and every field the status line
  reads is a row or named in FEATURES F-SELFTEST-01 (#572). `selftest env` runs it when `claude --version` differs from this
  machine's last PASS (`<config>/coordinator/cc-formats/version`): one line, the listing 5 s at most; a FAIL is for the
  owner (the readers need a fix) and the next run probes again. No status line here (no `statusline.json`): one more
  line first, `cc-formats: SKIP payload: ...`; the listing and the transcript decide, the version recorded at their PASS.
  The listing is parsed in one non-hook script, `agents-list.sh` (#706): `--from <file|->` for a listing the caller read,
  or no `--from` to call claude; one TAB line a session, `id sessionId status state name cwd kind`, `-` for an absent
  field, exit 4 and one stderr line on no JSON list. start-worker, cleanup-worker, merge-queue, runs, selftest,
  watch-sessions and resume-session read it through it; a moved field is fixed there (the hooks, the status line and
  reset-coordinator keep their own).
- **Our guard's two, by design:** a worktree is removed by cleanup-worker or a plain `git worktree
  remove`, never `--force`; a scratch upstream's branch is not named `main` (the guard and the deny rules
  block a push to any `main`).
- **Nothing to install.** `.sh`: bash 3.2 (the macOS default) with POSIX tools as macOS ships them
  (BSD `sed` / `awk` / `find`: no GNU-only flags, no `sed -i`, no `mapfile`, no `\{?`-style regex
  escapes). `.ps1`: Windows PowerShell 5.1 (also runs under PowerShell 7); ASCII source (write `§` as
  `[char]0x00A7`: 5.1 reads a BOM-less script as ANSI). In a double-quoted string or here-string,
  a variable followed by `:` is read as a drive-qualified name and the file stops parsing:
  write `"${Issue}: $title"`, not `"$Issue: $title"` (it broke a project's start-worker wrapper).
  No Python, Node, jq or other runtimes; only `git`, `gh` and `claude`, which the coordinator needs anyway; on
  Windows that git is Git for Windows, whose Git Bash runs the `.sh` scripts (#705).
  In a `.sh`, no `case` and no here-document inside `$( )`: bash 3.2 can close the substitution at a pattern's `)`
  (#489) or misread a here-document's lone quote (CF-6); use a function, `if`, or `read` from a file. check-scripts
  refuses both, and a `.ps1` holding a non-ASCII byte without a UTF-8 BOM (CF-7, CF-8; #562).
- **Top comment** = usage, what it checks or changes, and its exit codes; a usage error prints it.
- **CI runs both halves of a pair** (`.sh` with bash, `.ps1` with `pwsh`) where the script can run in CI; a shim's
  `.sh` runs in Git Bash on Windows too, and the shim by its own test.
- **Arguments:** the same names, in each shell's own form: `--brief-file` in `.sh`, `-BriefFile` in `.ps1`.
- **`reset-coordinator`** ([RESET.md](procedures/RESET.md), #446) takes the same double-dash arguments in the `.sh` and its shim, and runs
  from the folder it replaces. Nobody runs it on a real project to try it: `tests/reset-coordinator/run.sh sh`
  only, on scratch folders under a temp directory.
- Exceptions: `statusline.sh` needs `jq` for its display line (it saves the status file without it; `tests/statusline/run.sh sh` without it names its skipped bar cases in its summary, #553);
  `hooks/safety-guard.sh` uses `jq` when present and reads the JSON with `sed -E` and `awk` otherwise
  (both paths pass the same cases; CI runs it without `jq` and with macOS `/bin/bash`).
- **Tests:** `tests/safety-guard/run.sh <hook command>` (the shared verdicts and the hook's self-test) and
  `tests/workers/run.sh sh` (start-worker / cleanup-worker against temporary
  repositories with stub `claude` and `gh`; the real `claude` is never called), and beside it
  `tests/workers/assistant.sh sh` (an assistant's start and cleanup-worker with a listing
  that fails or prints no JSON list, refused and nothing touched; one comparison of folders
  however written; `--assistant-dir`). The others take the same
  `sh|ps <powershell>` (`sh` alone for the ones with a shim, #705: check-contract, check-core, check-bounds, session-tokens, run-stats, runs, ci-times, cc-formats, retro, session-insights, report-issue, the selftest sets, watch-sessions, reset-coordinator, merge-queue, workers; core-copy's `ps` runs check-core's shim and check-scripts.ps1): `tests/check-contract/run.sh` (the fixture contracts against their expected
  output; `--runs` against `tests/check-contract/runs.tsv`: in range, above, below, time, a full model
  name, a thin history, no log), `tests/check-core/run.sh` (a core copy with a wrapped feature field and a script without its
  pair), `tests/check-scripts/run.sh` (odd folder names, extensions in capitals, 5.1's rules, a `bash`
  that checks nothing), `tests/session-tokens/run.sh` (the fixture transcripts counted exactly, their time lines included),
  `tests/session-insights/run.sh` (fixture transcripts: the cases its top comment lists),
  `tests/retro/run.sh` (the core report on a fixture project against its expected file, the checker on a filled body
and one refusal each, `--new-id`, usage errors: the cases its top comment lists),
`tests/run-stats/run.sh` (fixture run logs: a task's worker, tester and verifier rows summed, a real log's cost cells read by their leading number and a verifier's `done` / `pass`, a lead
and its sub-runs summed, only the last 10 tasks counted, old rows without the time columns, `-`
values, under 4 tasks, even counts, `--per-run`, no header or one in another order, a header only,
CRLF with a BOM, a missing file; `--limits` on `tests/run-stats/limits/`: trusted, guessed and previous
ratios, a block that fits and one that does not, a window that has reset, no `rate_limits`, CRLF with a
BOM, models priced apart; `--ratio` on `tests/run-stats/ratio.tsv`: a lead counted once, a range by its
middle, tasks without an estimate or a cost left out, assistant and task rows never counted),
  `tests/merge-queue/run.sh` (a stub `gh` answering from a state folder: merged, behind and updated, a
  conflict, a merge of main that touched the PR's files with and without shared globs, a re-run once and
  a second failure, the approved commit, a push while it waits, superseded runs cancelled, closed / draft
  / no checks / a refused merge, a dry run, `status`, usage errors and a failing gh (#846: a failed read of the checks through the rollup, `FAILED` when that fails too, a failed `pr list --base` keeping the branch); the bounds: over, no
  contract, exit 2 fail-closed, `--over-bounds-ok`; the contract by the branch, the wrong folder, blank words; #862, the verdict: each form that counts and each that does not from raw JSON through the script's own `--jq`, the queue's own merge on a real history, `--no-verdict-ok`), `tests/check-bounds/run.sh` (a throwaway repository: within,
  at and over a bound, a binary file, two globs, a rename, a CRLF contract, bounds in the body, usage errors),
  `tests/report-issue/run.sh` (a stub `gh` that logs every call: one signature from two machines' errors,
  at most 120 characters, no path tail, e-mail or host in it; FIXED UPSTREAM
  (the newest fix), closed as not planned going on,
  REPEAT with one reaction and none when it is there, `--comment-file`, CHECK with at most 5 candidates,
  FILED with its `Checked:` and `Signature:` lines, a dry run; an open match before a closed one,
  `--regression`; no write but the issue, the reaction and the comment),
  `tests/watch-sessions/run.sh` (a stub `claude` answering scripted listings: each finding, state and
  status, the quiet time from the first quiet poll and restarted after work, a line's own limit,
  comments and names, the list edited between polls, one failure retried and two in a row an ERROR, a
  hung listing past `--agents-timeout`, JSON without a final newline, a BOM, the interval kept,
  nothing written),
  `tests/selftest/hooks.sh` (every settings fixture against its expected output, the steps' usage
  errors), `tests/selftest/probes.sh` (`selftest probes` against a stub `claude` that feeds the token
  probe's `echo` to this core's guard and writes the transcript; `hookcheck --expect probe`),
  `tests/selftest/assistant.sh` (`selftest assistant` against a stub `claude`: the pass, each FAIL, the
  session and its temporary folder removed at the end),
  `tests/selftest/prepare.sh` (prepare and verify: CORE-FINDINGS.md, a base only on the remote,
  a non-ASCII folder) and `tests/selftest/core-copy.sh` (the checks on a project's cloned core copy; on
  Windows also `selftest scripts`' tagged lines of the paired `.ps1` files under 5.1 and pwsh, #767).

## CI
- **The code host the scripts talk to is GitHub,** through `gh`: the merge queue, cleanup-worker's
  "is its PR merged" check, `run-stats --task --pr-json` and INIT's read of the protected branches. On
  another code host (GitLab, Bitbucket, Azure DevOps …) the rules are the same and the coordinator takes
  those steps by hand with the host's own tool: one approved PR at a time on its approved commit, the
  sessions whose PRs change the merged files told to merge main, the merge confirmed before any cleanup
  (CORE §4a, §8); INIT's summary names them (support for another host is built when a project needs it).
- **Local test runs:** a long run never under a short tool timeout — a killed run looks like a crash;
  start it in the background and wait for its end. What a test starts (a server, a browser, an app)
  ends with it: on Windows a job object (or the runner's own kill of the process tree), on macOS / Linux
  a process group (Linux `setsid`; macOS and bash 3.2: `set -m`, so a background job gets its own group;
  ended with `kill -- -<pgid>`) (#237).
- **The merge queue** (CORE §4a): `bash <core>/scripts/merge-queue.sh land 12@5f3e2a1 14@9c0d1e2
  --method squash --shared 'messages/*' --shared 'docs/decisions.md'` (Windows: `powershell -NoProfile
  -ExecutionPolicy Bypass -File <core>/scripts/merge-queue.ps1 land -Pr 12@5f3e2a1,14@9c0d1e2 -Method
  squash -Shared 'messages/*,docs/decisions.md'`), from the project's checkout, as a `run_in_background`
  command (Windows too: the `.sh` in the Bash tool, not its `.ps1` shim, whose stop leaves bash to merge on): it polls each PR's checks every minute (`--poll`), up to two hours (`--timeout`); a `gh pr checks` call that fails is read again from `gh pr view --json statusCheckRollup`, and both failing 5 polls in a row end the PR with `FAILED #<pr>: gh could not read its checks (<gh's first line>) - read them, never merge over it`, never `NO CHECKS` (#846); `gh pr merge` or `gh pr update-branch` refused with a `rate limit` message (gh's API limit, #860) goes on over REST, any other failure as before: the merge only after a REST read (`gh api repos/{owner}/{repo}/pulls/<n>`) shows the PR open at the proved head, not a draft, and `clean`, `unstable` or `has_hooks` (`unknown`: read again, 3 reads at most; already merged at that head: `MERGED`), by `PUT .../pulls/<n>/merge` with that sha, its line `MERGED #<pr>: <sha7> (over REST: gh's API limit)`; any other state or a failed read is `MERGE FAILED` with both messages, never a merge past a protection, and after a refused or unanswered PUT the PR is read once more: merged at that head `MERGED`, else `MERGE FAILED` (#862); the update by `PUT .../pulls/<n>/update-branch`: refused there with a conflict `CONFLICT`, refused otherwise `UPDATE FAILED #<pr>: <both messages> - queue it again` (no conflict: no worker sent after one); a failed check whose run on the head is queued or running again, none finished failed, is pending, not `FAILED`; the open PRs unread after a merge: `AFFECTED #<pr>: not read (<gh's first line>) - read the open PRs that touch its files`, the queue goes on; `--runs <log>` names the run log (default coordinator/RUNS.tsv) its session cleanup and AFTER MERGE run-stats line read. The method
  and the shared globs come from `PROJECT.md` *Shared files*; `@<sha>` is the commit the verifier
  approved. `status` (the same globs) before planning; `status --touches <path>…` (`-Touches a,b`) lists
  the open PRs changing a task's `touches` (start-worker runs it). Each merge ends with its
  `AFTER MERGE` lines, the event table's merge row one thing a line (CORE §4); never filter them out. Its cleanup-worker line names `--task <id> --runs <log>` (no task id read: without them): that one call writes the task row before the worktree goes (#879). **Main's run (#781):**
  after the last land into the default branch it waits for every push run on the merged commit (any workflow) and prints, before
  the summary, `MAIN #<pr>: <sha7> green (<n> runs)`, `... RED (run <id>: <failed jobs>; ...)` (cancelled is RED), `... TIMEOUT ...`
  (a started run past `--timeout`) or `... no push run` (none within 5 empty polls - CI on pull requests only; information); RED,
  TIMEOUT, the merge commit still not read after those polls (`... merge commit not read`) or gh failing: a next-step line (CORE §4 *A red check*: classified first, no self-update of the core, no tag moved) and
  exit 4 (a PR left as well: 3); nothing re-run or reverted. Several PRs: one wait, after the last; a stacked PR: skipped, one
  line; `--no-wait-main` (`-NoWaitMain`): one line, no wait.
  **A stacked PR (#859)**, one standing on another PR not merged yet: its body names its parent, and its bounds' range is `origin/<parent>...<head>` until the retarget. The parent lands first; the queue keeps the parent's branch while a PR is based on it (CORE §4, #229).
  After the parent merges, the coordinator retargets the child (`gh pr edit <child> --base <parent's base>`), the child merges main, and it gets a delta review of the change since. The parent's branch is deleted only after no PR is based on it. Each child costs a merge and a delta review (another project: 3 PRs, 5 delta checks at about $0.30-0.40 each, plus restarts).
  A fork's PR deletes no branch on origin (`left the fork's branch`, #392). It calls `gh`, and `git` only to read the folder and origin, to fetch the head check-bounds reads (`--dry-run` fetches too, remote-tracking refs only), to read a head's parents and their diff for the verdict (#862) and to list the PR's files (#930: the base fetched, and a head that is not here from `pull/<n>/head` first, then its branch), and `claude agents --json --all` once after a merge for the sessions line (the task's finished sessions, found as start-worker finds them: those whose run rows are written removed, the rest named below the run rows line: rows first, then `claude rm`; the worker's own is among them, #521): the owner's
  checkout is left as it is, pulled after the merges as before. **The bounds (#381, #387):** run from the project's root, on the whole PR's range (`origin/<base>...<head>`, so a later round's own contract states the whole PR's bounds and `touches`, #840), it
  runs check-bounds on the contract found at `coordinator/briefs/<head branch>-contract.md` (a branch's `/` as `-`), then by the id the branch starts with (`coordinator/briefs/<id>-contract.md`, the exact name; a prefixed id whole: `gps-7-contract.md` for the branch `gps-7-x`, never `gps-contract.md`, #633; a numeric id the longest first: `426-1-contract.md` for `426-1-x`, then `426-contract.md`; the `AFTER MERGE` issue line names the same id, `gps-7` or the branch's number, `<n>` for a branch with none; its run-rows and task-row lines name the found copy's own `id:` (`426-1`, `613-C`), the branch's id with no copy or no `id:` line, #645):
  an OVER on a bound whose glob matches or holds an important glob (#419; the list from `check-contract --important`; when it cannot be read the result differs by script and is not tested, so do not count on a stop (#424))
  stops that PR with `OVER BOUNDS <pr> <glob> <added>/<max>`; any other OVER prints `bounds over, not important: <pr> <glob> <added>/<max>` and the PR goes on
  (a worker still stops and asks past any bound, a verifier still reads it); check-bounds exit 2 stops it fail-closed
  (`BOUNDS #<pr>: check-bounds ...`), no contract is one line and no stop, and the queue goes on; a file outside `touches` is one line, `outside touches: <pr> <path>`, never a stop: read it against the report (#909).
  **The verdict (#862):** after the bounds and before anything is written, `land` (`--dry-run` too) reads the PR's comments and reviews, every page (`gh api repos/{owner}/{repo}/issues/<n>/comments`, `.../pulls/<n>/reviews`), and lands only on a posted approval of the exact head: a comment or a `COMMENTED` review whose first line, markdown marks (`*`, `_`, a backtick, `#`) and outer blanks aside, starts with `APPROVE <the head's full sha>`, or an `APPROVED` review on that commit; from `OWNER`, `MEMBER` or `COLLABORATOR` only (anyone can comment on a public repository, CORE §1.14; another author's: `verdict ignored #<pr>: APPROVE by <login> (<association>)`); the newest verdict on the head decides, `REQUEST CHANGES <full sha>` or a `CHANGES_REQUESTED` review the same way (an edit keeps its place; a tie refuses). A cut sha, a quoted line (`>`), the token after other words or below the first line, a dismissed review: none. Else `NO VERDICT #<pr>: no approval of <sha7> is posted on the PR - post the verifier's verdict (first line: APPROVE <full sha>), then queue it again`, `... the newest verdict on <sha7> is REQUEST CHANGES`, or, a read failing, `... its comments could not be read (<gh's first line>)`: left, nothing written, exit 3, the queue goes on. The queue's own merge needs no new verdict (CORE §4a): a head with two parents, the second in the base, that changed none of the PR's files (as the PR stands, or as its first parent had them) outside `--shared` from its first parent and left every other file the base had changed as the base has it, lands on the first parent's verdict (5 such steps back at most, one line saying so; a merge by hand that kept one side's whole version of a file needs a new verdict, #896), so a PR left after the queue's update (`TIMEOUT`, `FAILED`) is queued again as it is. **The PR's files (#930)**, for that walk and for the `REVIEW` after an update, are git's, never gh's list, which stops at 100 names (compare's at 300): the names of `origin/<base>...<head>`, and what the update brought the names between the old head and the new one, fetched anew; a rename counts by both its paths, so the base touching the old path of a file the PR renamed is `REVIEW`. Where git cannot give the range (a fork's head that cannot be fetched) gh's list stays, and exactly 100 names (compare's: 300), where that list would decide, leave the PR: `NO VERDICT #<pr>: ... gh lists only the first 100 files of a PR ...` in the walk, `REVIEW #<pr>: <base> merged in, and no full list says it left this PR's files alone: ...` after an update; under 100 names, a verdict on the head itself, or no update: as before. `status` and the `OVERLAP`, `TOUCHES` and `AFFECTED` lines read gh's first 100 and only inform. `--no-verdict-ok <pr>:<the owner's words>` (`-NoVerdictOk`) passes that PR's NO VERDICT, the words printed (`VERDICT #<pr>: ... - passed on the owner's words: ...`), one PR a run. A merge by hand passes no such check.
  `--over-bounds-ok <pr>:<the owner's words>` (`-OverBoundsOk`) passes that PR's stopping OVER, the words printed and
  journaled by the coordinator; two PRs go in two runs (`.ps1 -File` does not repeat a parameter); blank words are no words, a usage error.
  `scripts/start-worker` saves the copy (#387): a worker or a lead whose contract has `bounds:` or `touches: [none]` (#927), in a repository with
  `coordinator/briefs/`, copies it to `coordinator/briefs/<branch>-contract.md` (a branch's `/` as `-`) just before the launch, over
  an older copy, one line naming it, never committed; a contract with neither needs no copy. An existing copy holding a bound glob the new contract lacks (a merge round's own bounds) is kept, nothing written: one line names the copy, the missing globs and CONTRACT.md's whole-PR rule, and the start goes on (#864).
  **The copy goes stale (#394):** a restart whose contract has neither of the two keeps the old copy, and the queue reads it (a false, loud stop);
  a contract tightened needs a restart, else the queue checks the older copy;
  a bound raised on a running task: edit the saved copy too, or the queue stops falsely (a fresh start-worker round recopies; `--over-bounds-ok` exists);
  `no contract` on a PR with important files is the signal to look. **The folder (#387):** `land`
  (`--dry-run` too) refuses, before any PR merges, a folder that is not a repository's root, or whose origin lacks an open PR's
  branch: a usage error naming the folder, exit 1. A PR from a fork has no branch on origin: only the root holds for it.
  Origin unreadable: exit 1 with a line saying so, never read as a missing branch. A limit: another repository whose origin has a branch
  of the same name passes.
- **Watch the current head's run.** A new push cancels the running CI of its branch (concurrency), so
  a watcher on the old run sees `cancelled`, which is no failure: watch the run of the PR's current
  head (`gh pr view <n> --json headRefOid`, then `gh run list --commit <sha>`); on `cancelled`, look for
  a newer run on the same branch before reporting anything. **Wait on the run id** (#617): `gh pr checks <n>
  --watch` exits 0 at once with `no checks reported` while the run is still queued, so a background wait ends
  early: poll `gh run view <id> --json status` until `completed`, or wait until `gh pr checks <n>` lists a check.
- **Evidence uploads never fail a build.** An artifact upload step gets `continue-on-error: true` and
  a warning in the job summary, and keeps a short retention: a full artifact quota otherwise turns
  every PR red while the build and the tests passed (an *infrastructure* red, CORE §4).
- **A required check runs on every PR.** A workflow with a `paths` filter on its `pull_request` trigger
  cannot be a required check: a PR outside the paths never gets it and waits forever. Filter inside
  the job (a scope step that ends early) instead.
- **The core's own CI runs in shards (#373, #405).** `.github/workflows/check-core.yml` holds one list of steps (a YAML
  anchor, `steps: &steps` / `steps: *steps`) run by the jobs `shard-ubuntu` (ubuntu-1..5), `shard-macos` (macos-1..2) and
  `shard-windows` (windows-1..13, #812) in parallel - 20 shards a run, the owner's target: one run fills the plan's 20 slots
  and the next waits for them, it does not fail; a step's `if:` names its shards and its `#need` keys
  (`matrix.shard == 'windows-2' && steps.need.outputs.guard == 'true'`), so every step runs exactly once per OS, with
  the body and the shell it had in one job. The macOS shards ask for `macos-latest` (arm64) at attempts 1 to 5 and, in a
  pull request's or a push run, for `macos-15-intel` from attempt 6 (#919: it got a runner where arm64 got none, #908); the
  nightly and a manual run ask for `macos-latest` at every attempt, and the seconds of a shard that ran on Intel are no
  baseline. The required checks are the aggregator jobs `check (ubuntu-latest)`,
  `check (macos-latest)`, `check (windows-latest)` (`if: always()`): red when any shard of their OS failed, was
  cancelled or was skipped, so branch protection names what it named before. `concurrency` cancels a pull request's
  stale runs on its next push, never a run on main. **What a pull request skips (#561):** a `#need` line whose one pattern is `!pr` is false
  on every PR: reset-coordinator's sets; pwsh on Windows in the non-hook script sets (a gate line ends a step before its `ps pwsh`; cc-formats' Windows pwsh line is wrapped in an `if` on the gate's output instead); and pwsh on macOS (the shims, `/bin/bash` first: #637, #657). The sets of every script that is one `.sh` and a shim run in Git Bash on Windows on a PR whose files call for them (#705, #770). These run on
  main, the nightly and a manual run only; pwsh on Windows in the guard's, the hooks', the status line's and the shims' sets runs on a PR too (their only pwsh there: the Linux pwsh steps of the last three are gone, #812). **How a step lands in a shard:** a Windows shard holds about 4 to 8 (230 to 490 s in #812's runs), a macOS one about 6 to 8
  minutes by the measured seconds, an Ubuntu one about 2 (#426, #812): every step packed (the common ones too, #812; the macOS bash 3.2 steps stay on their shards)
  longest first into the shortest shard of its OS, each part of a split set on a shard of its own (the workflow's
  comment names the runs measured; Windows is bound by the workers set's four parts, #812); a new step goes into the shortest shard of its OS, by the measured seconds; a shard past the limit
  is rebalanced at the next CI audit. **How a case lands in a shard:** a set too long for one shard runs in parts by
  its data, the same body in every part, the step named `<its name> - part <k>/<n>`: the guard set in five parts on
  Windows (Git Bash, no `jq`, #564), `SG_PART=<k>/5 bash tests/safety-guard/run.sh bash scripts/hooks/safety-guard.sh` - case i of
  cases.txt is in part (i - 1) mod n + 1, so a case added at the end lands in one part by itself; the sections after the
  cases (sessions, the self-test, no-push.sh) run in part 1, about 110 to 200 s more than another part, so its shard holds
  less of the rest; `SG_LIST=1` prints a part's line numbers with no hook run,
  and the summary names the file it read and its part. The workers set on Windows (Git Bash, #770)
  runs in four parts the same way (#812) and report-issue on Windows (Git Bash) in two, `WK_PART=<k>/4 bash tests/workers/run.sh ...` and
  `RI_PART=<k>/2 bash tests/report-issue/run.sh sh`, its one command: their case is a section, what follows a line starting
  `# --- ` of the run.sh up to the next one, section i in part (i - 1) mod n + 1; the set-up above the first section runs
  in every part, so whatever a section needs from another (a repository, a fixture, a function, a counter) is made there,
  once, and a part's checks are exactly its sections'; `WK_LIST=1` / `RI_LIST=1` print a part's section lines with nothing
  run; a section too long for its part is cut by one more `# --- ` line. The step's line goes into
  `tests/ci-times/steps-main.txt` (`<os> <shell> <name>`, a part under its whole name) and `bash tests/ci-times/run.sh
  sh` proves the file: every step there in exactly one shard of its OS, each shard with a step, the `if:` forms, the
  checkout and the `#need` step with none, and for a split set the union of the parts is the whole set, no case in two
  parts or in none (`parts sh`, by hand on macOS or Ubuntu: the whole set and every part really run, the counts summed,
  a broken script failing its part alone). It does not prove a step's input from another step: a step reading a file
  under `$RUNNER_TEMP` that another step wrote runs in the shard of the step that writes it (#460). **Step times:** `scripts/ci-times.sh|.ps1
  [--baseline <file>] [--jobs <regex>] <run id | file>` prints `wall <s>`, `total <os> <s>`, `shard <name> <s>` (#555) and `step <os> <s> <name>` from `gh run
  view <id> --json jobs` (the shards of an OS summed); each aggregator runs it on its own run with `--baseline
  tests/ci-times.tsv` and prints a step over `max(baseline × 1.3, baseline + 60 s)` as a `::warning::`, never a
  failure - the owner and the verifier read them; it also prints each shard's seconds, a shard past `SHARD_LIMIT` (900 s
  in the workflow, 15 minutes) as a `::warning::`, never a failure; a job with 0 steps (GitHub gave it no runner) reads
  `no runner`, whatever its seconds. The baseline is the median of the last three
  main runs per step and OS (`<os><TAB><seconds><TAB><name>`, a split set's parts a row each), raised only by a pull
  request's own diff: ci-times on three main runs, the new medians in the file. A worker's `ci_seconds` is the number
  ci-times measures on its PR's run (roles/worker.md).
  After a merge a coordinator on GitHub Actions reads the main run's times the same way (CORE §4, #390).
  Growth past `CI time budget` (`PROJECT.md`) goes to the owner only by the median of the last three runs of the
  main line against the baseline, where a project keeps one; with no baseline, the same median of the wall clock
  against the median three runs earlier; a run that prints only `wall` is read so.
- **A self-hosted runner and a public repository.** On a public repository a fork's pull request runs
  its code on the runner once a person approves the contributor's first run (GitHub's default
  `first_time_contributors`). Either the repository stays private, or both hold: fork PRs never reach
  the runner (the job's `if: github.event_name != 'pull_request' ||
  github.event.pull_request.head.repo.full_name == github.repository`), and approval is required for
  all external contributors. A job skipped by `if:` counts as a passed required check, so a fork PR is
  merged only after a person has read its code, never on CI alone. That `if:` covers `pull_request`
  only: no job on the self-hosted runner may run on `pull_request_target`, `issue_comment` or
  `workflow_run` and check out a PR's head — those run with the base repository's rights and are the
  usual way a fork's code reaches a runner. A change of visibility re-runs the
  `branch-protection` and `state-private` checks (ONE-TIME).

## Checks
- `scripts/check-bounds.sh|.ps1 <contract> <base>...<head>` (#381) — a contract's `bounds:` against `git diff
  --numstat`: one line per bound, `<glob> <added>/<max>`, then `check-bounds: OK` or `check-bounds: OVER <glob>
  <added>/<max>`; exit 0 / 1, usage 2; a binary file counts as 0 and is named; no `bounds:` is `check-bounds: no
  bounds`, exit 0. Run by the worker, the tester, the verifier and `merge-queue land` (CONTRACT.md). A folder that is
  not the contract's repository is refused, exit 2 and why, never OK (#615): none of its `touches` among the folder's
  tracked files or the range's (a bound over is still reported there, `OVER`, exit 1), or an origin that is not its `repository: <owner>/<name>`. A glob's one pair of surrounding quotes is dropped, and a glob matching no file of the diff or the head is named, `check-bounds: WARN <glob> matches no file`, a warning only (#586); so is `check-bounds: WARN <path> is outside touches`, a changed file that neither `touches` nor a bound covers, for the report to explain (#909); `touches: [none]` is checked without bounds too, every changed file an `OVER` (#910). Run it from the project's root or the worktree, in the same command (a subagent verifier's cwd can reset, #617); a relative contract path is read from the caller's folder, and from `coordinator/` (the state repository, a git nested in the project) the refusal is tried once in the enclosing repository (#857); a folder that is really not the contract's repository is still refused. `--parse <contract>` (#849; no range, no git) prints the contract as it is read (the block's lines, the touches, each bound, a malformed one marked), and check-contract reads every contract through it, so the two cannot disagree: a fence line around the front matter (at line 1 only) is not part of it, and no last key holds the closing `---`.
- `scripts/ci-times.sh|.ps1 [--baseline <file>] [--jobs <regex>] <run id | file>` (#373) — the seconds of a check-core run from
  `gh run view <id> --json jobs` (or that JSON in a file): `wall <s>`, `total <os> <s>`, `shard <name> <s>` (a shard job's end - its start), `step <os> <s> <name>` (a
  step completed and not skipped, the shards of an OS summed), with `--baseline` one `over <os> <s> <limit> <name>`
  per step past `max(floor(baseline × 1.3), baseline + 60)`; exit 0 also with over lines, 2 usage, 1 `ci-times:
  cannot read <what>`. Run by the aggregator jobs on their own run (*CI* above), by a worker for its `ci_seconds`,
  by the verifier to compare it and by the coordinator on the main run after a merge (CORE §4, #390). A run whose
  jobs carry other names than the core's gives `wall` alone; `--jobs <regex>` (#580: ERE, case-sensitive, no lookaround or backreferences; the project's, from its `PROJECT.md` *CI layout*) counts the jobs whose names match, each job's group (where `<os>` stands, also in a baseline) its name with each space made `_`, groups by first appearance, no `shard` lines; none matching: `wall` and `ci-times: no job matches <regex>`, exit 0.
- `scripts/check-contract.sh|.ps1 <contract>` — a contract against CONTRACT.md (CORE §4): ERROR blocks
  delegation, WARN goes into the brief. A contract whose `touches` holds an important component (the default list
  and `PROJECT.md` *Important components*) without `bounds:` and `wall:` is an ERROR naming the glob (#381);
  `tests_first: yes` with no well-formed `bounds:` line is an ERROR naming `tests_first` (#390); a malformed bound line is an ERROR naming the line in every contract, one quoted whole (`- "*.lua 1400"`) with its right form (#849);
  `--important` / `-Important` (read-only, #419) prints that list, one glob a line, for merge-queue;
  `--field budget.cost` gives budget's cost as written. `--field <key>` / `-Field <key>` (read-only): when the contract
  passes, only that key's value as the checks read it, on one line, exit 0; else the usual ERROR lines
  and exit 1 — start-worker's tests_first gate asks it, one parser (#276); with no key, or an empty one,
  the usage and exit 2 in both shells (#288). `--runs <RUNS.tsv> [--kind <k>]` (`-Runs <RUNS.tsv> [-Kind <k>]`,
  after the contract; CORE §7a, #333): after its own checks, the budget against `run-stats`' line for the
  contract's kind (its `kind:` field, else `--kind`) and `budget.model` matched both ways (as run-stats lists
  it; else a full name holding a listed one: `claude-opus-5-5` is `opus`; else the listed full ids holding a
  short one: `opus` finds `claude-opus-5-5`, of several the model of the log's last row) — that resolved
  name in every line and in the `--ratio` lookup. A pair with history gets one plan line, `<file>: run-stats
  <kind>/<model>: cost median …, range …, time median …, range …, <n> tasks`, copied into the plan (CORE
  §7a); from 4 tasks of the pair a WARN when `budget.cost` or `budget.time` is outside the line's low–high,
  naming its median, range and tasks; under 4, one line `thin history: <n> tasks; this model's runs came in
  at <R>× their estimates` (R: `run-stats --ratio`), or `… this model has no ratio yet (…)` without one;
  a run log it cannot read, or no kind, is a WARN; never an ERROR, the exit code as without it; not with
  `--field`. `scripts/check-core.sh|.ps1 [repo]` — the core's links and §
  references (CORE §10), and the feature map [FEATURES.md](FEATURES.md) in sync with the files. Windows: `bash scripts/check-core.sh` in Git Bash (or its `.ps1` shim, #705).
  It also counts the words (runs between spaces, tabs and line ends) of the start-read texts - CORE.md, its §1, its
  event table, each `roles/*.md` - against [tests/check-core-sizes.txt](tests/check-core-sizes.txt) (#600): a text
  over its record by more than the file's `margin`, or with no record, is a WARN that never blocks (in CI a `::warning::` annotation, #608; the exit code
  as without it). A PR that grows a text past it raises the record there, with a line in its body naming the owner's word.
  `scripts/check-scripts.sh|.ps1 [folder ...]` — every `.sh` (`bash -n`) and `.ps1` (PowerShell's own
  parser; under `powershell` for 5.1's rules) parses; `<file>:<line>: <message>` per error, nothing
  installed. A language with no shell on the machine is listed as skipped, never as passed. Run it on
  the project's coordination scripts too (CORE §12a, UPDATE-CORE). A project script that needs
  PowerShell 7 says so on its first line, `#Requires -Version 7`: 5.1 then refuses it with a clear
  message instead of a parse error, and check-scripts parses it with `pwsh` (skipped where there is
  none). On one machine the `.sh` and the `.ps1` give the same verdict: both use Windows PowerShell 5.1
  where it exists.
  `scripts/selftest.sh|.ps1 scripts|env|hooks|hookcheck|probes|prepare|verify` (in a project: the state repository, evidence kept;
  `probes` starts the guard's probe sessions itself, up to about 5 minutes: a background command;
  `assistant` (#281) starts a throwaway assistant the same way, up to about 5 minutes, and ends with
  `assistant: <n> PASS, <m> FAIL`)
  and `sandbox|clean` (the core itself: a sandbox at a fixed path, which `clean --keep` resets to its
  first commit and keeps, so the owner trusts its repo once; a full `clean` removes it) — the scripted steps of the self-test
  ([procedures/SELFTEST.md](procedures/SELFTEST.md)); `PASS` / `FAIL` / `SKIP` lines (`probes`: `BLOCKED` too), exit 1 on a FAIL (or a `BLOCKED`). The
  `selftest.sh` itself, on Windows, also runs the paired `.ps1` files under each PowerShell (5.1 and pwsh).

## Usage and limits
- **Model ladder** (CORE §7): `claude auth status` gives the login method (`authMethod`) and
  `subscriptionType` (e.g. `max`; seen on 2.1.296, not in the docs, so a hint); the status line gives
  the 5-hour and weekly use on Pro / Max only, with no per-model window; `/usage` shows a *Current week
  (Fable)* row when the plan includes Fable (Max and premium Team / Enterprise seats: Fable draws from the
  weekly limit, faster than other models, up to 50% of it; Pro and standard seats: usage credits only —
  [Fable on your plan](https://support.claude.com/en/articles/15424964-claude-fable-models-on-your-plan);
  the limits are shared across models, [errors](https://code.claude.com/docs/en/errors)). Probe a model
  in the cheap form: `claude -p --model <id> --tools "" --strict-mcp-config --system-prompt "Reply with
  the single word ok." --output-format json "ok"`. Its cost (at API list price, CORE §7a *The unit*) is
  a range, set mostly by the prompt cache: a
  cold first call writes the whole prompt to the cache, and the folder's CLAUDE.md files and the auto
  memory add to that prompt even with `--system-prompt` (measured on 2.1.296: Haiku ≈ $0.0005–0.0012,
  Sonnet ≈ $0.024, Opus ≈ $0.050, Fable ≈ $0.016–0.12; Haiku from an empty temp folder wrote 4347
  cache tokens against 2402 from a repo folder — an empty folder is not reliably cheaper). The bare
  `claude -p --model <id> "ok"` loads the full system prompt and tools — $0.47 on Fable on a real project.
  Not available: a non-zero exit or `"is_error": true`; never test `subtype`, which can say `success` on
  an error. A success does not prove the plan includes the model: in `-p` mode a Fable request is billed
  to usage credits without asking when they are on, and fails with an API error when they are off
  ([model-config](https://code.claude.com/docs/en/model-config), *Fable and usage credits*) — so Fable
  counts as available only with the owner's answer that `/usage` shows its row (CORE §7). A model's limit
  shows only as a message ("You've hit your Opus limit", a Fable limit or usage-credits message);
  switching family keeps working. List prices: the Claude pricing page, copied into BINDINGS.
- **Tokens and cost per run** (CORE §7 run log): `scripts/session-tokens.sh <session-id>` (Windows:
  `scripts/session-tokens.ps1`; the 8-character id that `claude --bg` and `claude agents` print works
  as a prefix) when the run ends. It prints one line per model and a `total` line summed from the
  transcript in `~/.claude/projects/`, subagents included — input and cache counts exact, **output a
  lower bound** (the transcript keeps the count from before a message finished) — and a `cost` line:
  the status line's `cost.total_cost_usd` for that session (cumulative, at API list price; on a
  subscription for comparing runs; needs the status line installed). **After a normal stop** (`claude
  stop <id>`, idle or mid-tool-call, or the process exiting) Claude Code appends to the session's own
  transcript a `cost-state` record with its totals — `totalCostUSD` (equal to the status file's cost to
  the last digit) and `modelUsage` per model, subagents' requests included; a resumed session goes on from
  the last saved totals, so a later record holds the whole total only when every process of the session ended
  with a stop: what one spent before a kill, a crash or a restart is in no record, and the `cost` line of a long
  session then reads low, its request-priced total being the `priced` line (#597, measured on 2.1.310-2.1.325; the record itself: measured on 2.1.296, and the docs describe
  it — [cost-tracking](https://code.claude.com/docs/en/agent-sdk/cost-tracking): "saves the session's
  totals to its transcript when the process exits normally" — the record's name is internal). When the
  transcript's **last** such record has no assistant message after it, session-tokens takes the model
  and `total` lines from it — `out=<n>` (**exact**) instead of `out>=`, and `thinking=<n>` at the end
  of the line (shown, not added to the total) — and the `cost` line from its `totalCostUSD` (before the
  status file's). Otherwise (no record: a crash, a session still running; or one that ran after its
  stop) the lines are summed as above. The `time` line always comes from the timestamps, `--since`
  always sums the messages, and a subagent read by its `agentId` has no record of its own. A wrapper
  that parses `out>=` must accept `out=`. The last line wherever a transcript is read (#342):
  `context under100k=<requests>/<tokens> 100-200k=… 200-400k=… 400-700k=… over700k=…` — the requests,
  each message id once, by their context (input + cache read + cache write; 100000 is in `100-200k`,
  700000 in `400-700k`) and their tokens as the `total` line sums them, always from the transcript, a
  stopped session's record aside; with `--prices <file>` / `-Prices` (the `coordinator/prices.txt`
  format run-stats reads; unreadable: exit 2) each bucket adds `/$<cost at list price, 4 places>` and
  the line ends `unpriced=<requests of a model not in the file: counted, no cost>`. A dearer rate above
  a context size (Haiku over 100k) cannot be expressed in the prices file, so those requests read low.
  **What each dollar line counts (#597):** `cost` is the CLI's own counter, not a sum of the transcript: it goes
  on from its last saved state, so what a process of the session spent before it ended without a stop (a kill, a
  crash, a restart) is missing (measured: a three-week coordinator's counter held 70 % of its requests' price), and
  it holds requests the CLI does not write to the transcript (workers: 0-7 % more). With `--prices`, a `priced`
  line before the `time` line: the `context` buckets added, the same requests at the same prices (each message id
  once, subagents', before and after a compaction or a resume), then for one session `the cost line is $<n> less`
  / `more` / `agrees`; with `unpriced` above 0 it names those requests (`unpriced=<n>`) and gives no cause. A long session's spend is the `priced` line. The `time` line's `start=` and `wall` are unchanged: the transcript's first timestamp, a `file-history-snapshot` record's inner one too -
  runs and the status line know a session by it; `first=<UTC>` after `end=`, only when the first record with a time of its own is later.
  A reader that picks the lines by their first word (run-stats, runs) is not affected. The status JSON's
  `context_window.total_input_tokens` / `total_output_tokens` are the **last request's** usage, not the
  session's (measured on a real project), so tokens always come from the transcript. No `cost` line → the tokens
  per model times the list prices, `cache_write` at the **1-hour** price (Claude Code writes 1-hour
  cache entries, `prompt_cache.ttl: "1h"` in the status JSON; on a real project this matched the status cost to
  the cent). **A subagent** (the Agent tool) has no session id and no status file: pass the `agentId`
  its result gives (or a unique prefix) — session-tokens reads `<parent>/subagents/agent-<id>.jsonl`
  and prints its own tokens per model, never a `cost` line; its cost is those tokens at list price. It
  is already inside its parent session's lines and cost, so its run-log row says `in <parent>` and a
  sum of the project's spend counts it once. Its output shows as `out>=`, a lower bound: a subagent is
  never stopped, so it gets no `cost-state` record, and its transcript keeps only each answer's output
  count at the answer's start (measured: `out>=158` for a 1,500-word report). Its cost is therefore a
  lower bound in output only: each cache write is priced by the 5-minute / 1-hour split in its own usage
  (5 minutes at 1.25 times the input price, the rest at `prices.txt`'s write price); the number that counts is its parent's, which holds it exactly. **`runs add --in <parent> --tokens <n> --agent <agentId>`** (#490)
  writes that reading into the row: tokens, start, wall, active, `own_cost` at `prices.txt` next to the log and `machine`
  (`macos`, `linux`, `windows`); the cost cell stays `in <parent>`, and `runs task` alone adds `own_cost` (#866: the round gate's sum and the watch limit; never a sub-contract's row, which the lead's session holds); a transcript it cannot read leaves
  the row as without `--agent`, with a note. **The later round of an agent (#863):** a subagent resumed by SendMessage appends to the same `agent-<id>.jsonl` (measured 2026-12-22: 21 → 26 lines), so its next `--agent` row subtracts as `--later-round` does: tokens, `own_cost` and active less the earlier rows of that transcript start, the same task and the same role whose cost is `in …` (floored at 0), start and wall the transcript's; no record since them: refused (exit 2, a line `runs:` naming their start, the file unchanged). The residual: two agents of one task and one role started in the same second are not told apart, the second one's row is read as the first one's later round. Earlier `--tokens 0` rows carry no start, so the first `--agent` row after them counts the whole transcript. `--findings "<the verifier's Fix now line>"` writes `fix_now`. These columns follow
  the header, else CORE §7's 15, and only when set, so older rows and readers by the header stay as they are. The task notification's
  `subagent_tokens` is the subagent's last context size, not its spend (#232). **Time per run** (CORE §7a): for one session or subagent
  the last line is `time` and, after a tab, `wall=<m>m active=<m>m start=<UTC> end=<UTC>`, from the timestamps of every
  record in the files it counts (the transcript and its subagents', as one set): wall = the last minus
  the first; active = wall minus every gap over 5 minutes between two consecutive records (waiting for
  a limit, for an answer, a sleeping machine), so a background subagent working while its parent is
  quiet is active time. A gap inside a tool call — from a `tool_use` to its own `tool_result`, matched
  by id, parallel calls overlapping — is work up to 30 minutes and idle beyond that (a long build,
  `gh pr checks --watch`; the Bash tool stops at 10 minutes, and a subagent's own work is counted through
  its transcript, so a longer span is waiting, a night included). A call of a tool that asks a person
  (`AskUserQuestion`, or any tool whose name ends in it) is never active: its span is the owner's time,
  at any length. A gap after a result keeps the 5-minute rule. Minutes rounded to the nearest, a half up;
  `start` and `end` to the second, UTC. No line when no record has a timestamp, and none with `--since`
  or `--prune`. **The order** when a run ends: `claude stop <id>` (the short id, *Workers*; its process
  exits normally and writes the `cost-state` record), then read its tokens, cost and time (now from the
  record; a failed read retried once with the full command, never left as `n/a`), then delete that
  worker's `sessions/<sessionId>.json`, then `claude rm <id>` (the short id again; session-tokens still
  reads a removed session's transcript, but not a status file's cost line), and check that `claude
  agents --json --all` no longer lists it. A read that still shows `out>=` after the stop has
  no record (the process crashed or was killed): it is the summed reading as before, and the run's
  report notes it. The status line writes a file for every
  session on the machine, other projects' too, so at every session start run `session-tokens.sh --prune`
  / `session-tokens.ps1 -Prune` (deletes files older than 7 × 24 hours, and the status line's
  `coordinator/statusline.*.tmp` older than an hour, left when it was killed mid-write; on Windows only
  the `-Prune` form reaches the script through `-File`).
- **A run's row in the run log** (CORE §7, #332): `scripts/runs.sh add --log coordinator/RUNS.tsv
  --session <id> --task <n> --role <role> --kind <kind> --model <m> --effort <e> --estimate <cost|->
  --estimate-time <t|-> --result <word> [--date <YYYY-MM-DD>]` (Windows: `powershell -NoProfile
  -ExecutionPolicy Bypass -File scripts/runs.ps1 add -Log coordinator/RUNS.tsv -Session <id> -Task <n> -Role
  <role> -Kind <kind> -Model <m> -Effort <e> -Estimate:<cost|-> -EstimateTime:<t|-> -Result <word> [-Date
  <YYYY-MM-DD>]` — a `-` value goes as `-Estimate:-` / `-EstimateTime:-`: Windows PowerShell 5.1 `-File`
  refuses a bare `-` value) — after the stop and before `claude rm` (*The order* above). It appends one row
  in the file's header order (else CORE §7's; the names an older header lacks after it, in CORE §7's order: `check`,
  `task`, the duplicate refusal and run-stats read that same map, the header never rewritten, #497), its tokens,
  cost, start, wall and active read from `session-tokens <id>`, and prints it. The result is one of `approved` `done` `pass` `rework <n>`
  `escalated` `failed` `dropped` (stopped without a result) `ready`; any other word is refused (exit 2, the line saying which word fits; a missing argument or value is named in one line `runs:`, #884), as
  is a missing transcript (exit 1) and a second row of the same session start and role (exit 1; a later round of a resumed session takes `--later-round` / `-LaterRound`, #806: its cost, tokens and active the session's less the earlier rows' of that start and role, its wall the session's; an
  assistant's rows share their start and are allowed, their cost the session's since that assistant's
  previous row; so are a coordinator's. Both rest on the session's `priced` total at `prices.txt` next to the log, not on the `cost` line, which reads low when a process ended without a stop; the next row so makes up what earlier rows missed; no `prices.txt`, or a model not in it: the `cost` line as before, and a line `runs:` says why, #624). **The coordinator's own row, one per day (#389):** `add --log
  coordinator/RUNS.tsv --session <its id> --task - --role coordinator --kind coordinator --model <m> --effort <e>
  --estimate - --estimate-time - --result done` (`-Task:- -Role coordinator ...`): the task column `-`, as the
  retro reads the coordinator's own line (none with a cost in the period: its `cost:coordinator` is `—` and one `retro:` stderr line says the totals leave that cost out, #863). The file keeps its BOM and line ends. A subagent's row: `add --log … --in <parent>
  --tokens <n> --task …` (`-In <parent> -Tokens <n>`), cost `in <parent>`, the time columns empty. Task rows
  stay `run-stats --task … --append`. **One task's numbers (#381):** `scripts/runs.sh task --log
  coordinator/RUNS.tsv --task <id>` (`… runs.ps1 task -Log … -Task <id>`), read-only, prints `<worker rounds>
  <spent>`: the distinct starts of exactly that id's worker rows, and the cost cells' leading numbers of the task's rows (before the
  first dot), two decimals; start-worker's gate reads the log through it. **The finished runs without a row:** `scripts/runs.sh check --log
  coordinator/RUNS.tsv --root <project root> --self "$CLAUDE_CODE_SESSION_ID" [--since <YYYY-MM-DD>]`
  (Windows: `… -File scripts/runs.ps1 check -Log coordinator/RUNS.tsv -Root <project root> -Self
  $env:CLAUDE_CODE_SESSION_ID [-Since <YYYY-MM-DD>]`) lists `MISSING <short id> <name> <start>` per finished
  session of the project (from `claude agents --json --all`: the process ended — state `done`, `stopped` or
  `failed` and no `status` field; a session waiting between rounds, `done` + `idle`, is not listed, its row
  is written when it is stopped; its folder the root, a worktree root of its repository, or inside one) whose
  start has no row, else `ALL LOGGED`; never the coordinator's own session (`--self`), an assistant
  (`assistant:` names; their rows are daily) or a session already removed with `claude rm` (the listing no
  longer holds it). **Subagents without a row (#883):** with `--self` it then names that session's subagents (`<config>/projects/<any folder>/<self>/subagents/agent-<id>.jsonl`, a short `--self` by the folder's first characters; a role's run by `agentType` of its `agent-<id>.meta.json`, `-` without one, never Claude Code's own `isBuiltIn` helper) that no row covers: per start second (the first record's timestamp) each row whose cost cell starts `in ` covers one agent, a row without a start none. `MISSING-AGENT <agent id> <agentType> <start>`, newest first, at most 10, then one line `MISSING-AGENT <n> more, the oldest <start> (--since <its date> lists from a date)`; with `--since` every one from that date; no word of a prompt is printed (CORE §1.13). An agent that has ended gets its `add --in <parent> --tokens <n> --agent <agent id>` row; one still running is listed too and gets it at its end; a row written before `--agent` (no start, or one typed by hand) is not recognised, and such an agent is not rowed again: the sync passes `--since` with the date of the log's first `--agent` row. `ALL LOGGED` only when no session and no agent is missing.
  It only reads; exit 1 when claude agents fails. Both commands: a log that is no file or
  cannot be read (`add`: or written — read-only, held open by another program) is exit 1 with a `runs:`
  line, no row printed, the file unchanged — never read as empty.
- **A run cut by a usage limit** (a 429 "You've hit your weekly limit · resets …", a session shown
  `blocked`): pause until the status line's `resets_at` (CORE §9), then for each blocked session
  `claude respawn <id>` **and** a one-line SendMessage ("the limit has reset, continue") —
  respawn alone brings it back idle and still blocked (seen on 2.1.296). The report notes the pause.
- **Spend since a reset, account-wide** (CORE §7a): `session-tokens.sh --since <UTC time>` /
  `session-tokens.ps1 -Since <UTC time>` — the same per-model lines over every transcript on the
  machine, each message once, counted by its own timestamp (a session that crosses the reset is
  split). The limits are per account, so other projects' and ad-hoc sessions' spend counts too. The
  status line's `resets_at` is the window's **next** reset (Unix seconds), so the window began at
  `resets_at` minus its length — 5 hours for `five_hour`, 7 days for `seven_day`; `run-stats --limits`
  prints that start as `since`. Pass it as `YYYY-MM-DDTHH:MM:SSZ` or as Unix seconds (`--since 1791219600`);
  a time with another offset (`+02:00`) is refused, not read as UTC.
  An ambiguous prefix (of a transcript or a status file) fails and lists session ids only, never
  project folders. A model cannot see its own counter (the status line is drawn
  by the CLI), so a worker's self-reported tokens are a guess; but every session knows its own full id
  (`CLAUDE_CODE_SESSION_ID` in its environment), so `session-tokens "$CLAUDE_CODE_SESSION_ID"` (PowerShell:
  `$env:CLAUDE_CODE_SESSION_ID`) prints its own tokens, cost and time — a lead reads itself that way. That
  reading never holds the whole turn in progress (measured on 2.1.296, macOS and Windows): the tokens come
  from the transcript, which gets a message only after its tool calls return (zero at a session's first
  call); the cost comes from the status file, which the status line refreshes after each model response —
  so on the first turn it is zero or only the first responses (Windows: $0.0039 of a $0.0062 turn), and
  later it lags by the rest of the turn. Read it at stage boundaries; a zero or small first reading is
  "not yet".
- **Where sessions lose money, time, quality or stability** (CORE §7a, the retro's input):
  `scripts/session-insights.sh <session-id | prefix | agentId | transcript.jsonl>` or `--since <UTC time
  | Unix seconds>` (`session-insights.ps1 <id>` / `-Since`; `--detail` / `-Detail`), the same lookup
  as session-tokens: a session is its transcript and its subagents', `--since` every transcript on the
  machine, each record by its own timestamp. It only reads and prints; nothing is sent anywhere. With
  `--since`, the retro's filters: `--until <time>` (`-Until`: records before it only); `--skip-tests`
  (`-SkipTests`: no probe or self-test session — a name with `probe`, `selftest` or `self-test` as a word
  before its first colon, a task `#st<n>`, or a first cwd inside a `coordinator-selftest` folder; a
  product task whose title only mentions a self-test stays); `--project <folder>` (`-Project`: only the
  sessions whose first cwd is the folder or inside it, `\` read as `/`, case ignored, `C:/x` as `/c/x`;
  several folders joined by `|` — the root and its worktree roots) —
  a session judged by its last name (`customTitle` / `agentName`) and its first `cwd`, a subagent by its
  parent's. Lines, tab-separated, one kind per line, no header; nothing for a session without messages:
  - `block <reason> count= changed= retried= around= stopped=` — per safety-guard reason (the text
    after `Blocked by safety-guard: ` up to `. If this is a false positive`, a path in parentheses as
    `(<path>)`, so no folder leaves the machine) and `deny rule` (a `Permission to use … has been
    denied` result). Only results with `is_error` that start `PreToolUse:` (the hook error) or with the
    message count, never a test printing the message; probe and self-test sessions block on purpose,
    so the retro filters them out. Then the same transcript's **next tool call**: `retried` — the same tool
    with the same command (else `file_path`, else input); `around` — another call naming one of the
    blocked call's targets: its `file_path`, and in its command `main`, `master` and the words holding a
    `/` or `\` with 2 letters or digits (`/dev/…` aside), plus the branch of `push while on <b>`, found as
    a whole word, case and `\` against `/` ignored; `stopped` — an `end_turn` or the transcript's end
    comes first; `changed` — anything else. `around` is a signal, not proof: a correct next step can
    name the same path (a `cd` into it, the cleanup script with the worktree), and a way around through a
    variable or another spelling is `changed` — so the retro treats `around` as worth a look, not as a
    finding.
  - `refusal <source> count= changed= retried= around= stopped=` — the other refusals, with the same
    next-call reading as blocks: `hook <script>` (another hook's `PreToolUse:` error, named by the
    script in its command, folders left out; `hook` when the command is not shown), `classifier` (the
    auto-mode classifier), `safety check` (Claude Code's built-in check), `user` (the user said no to a
    permission), `other` (any other rejected permission). An interrupt is neither a refusal nor an error.
  - `tool_error <tool> count= repeated= exit_only=` — results with `is_error` that are no block, refusal
    or interrupt; `repeated` — the tool's next call had the same command (else the same input) and
    failed again. A command exiting non-zero is an error to the transcript; when its whole text is
    `Exit code <n>` (`grep` without a match, a `diff` that differs, a test returning false) it goes to
    `exit_only`, not `count`, so `count` is failures that showed output — a failing command that prints
    is still in `count`.
  - `waiting minutes= calls=` — calls over 2 minutes from `tool_use` to `tool_result` that waited on a
    person: a permission the user decided (the result's `permissionDecision` with a `source` starting
    `user`: `user_temporary`, `user_reject`, …) or a tool named `*AskUserQuestion`. The span includes the
    tool's own run after the answer, and transcripts written before Claude Code recorded
    `permissionDecision` show only the AskUserQuestion waits; a prompt answered within 2 minutes is not
    counted.
  - `cache write= read= rewrites=` — tokens, each message once (as session-tokens); a rewrite is a
    message writing over half its input (input + cache write + cache read) to the cache: a context paid
    again after a pause past the cache's lifetime or a restart. A transcript's first message writes its
    context for the first time and is not one; a rewrite after a compaction is one.
  - `reread files= reads=` — files the Read tool read 3 or more times in one transcript (a subagent's
    reads are its own context) and those reads, any offset or limit. No file names: `--detail` adds
    `reread_file <path> reads=<n>` lines for local use — **that output never leaves the machine**
    (it is not pasted into an issue, a report or the state repository).
  - `turns assistant= tool_calls=` — distinct messages and tool calls.
  - `origin human= peer= task_notification= system= other= unknown=` — the last line (#342): the prompts
    by who started the turn, a user record's top-level `turnOrigin` (`human` the owner, `peer` a message
    from another session, `task_notification` a background task's end, `system`; any other value
    `other`; a compact summary never counts); `unknown` is a user record without the field that is no
    tool result and not `isMeta` — an old transcript. A peer-started turn costs a full-context request,
    as the owner's does.
  Each transcript is read in order on its own (parallel calls: the next call is the next `tool_use`
  record after the result); a result whose call is not in the files read (or before `--since`) is
  skipped, and so is a line that is no record (a malformed or cut line). Exit 1 when no transcript is
  found or a prefix is ambiguous, 2 on a usage error.
- **The retro report for the core** ([procedures/RETRO.md](procedures/RETRO.md) §8): `scripts/retro.sh <RUNS.tsv>
  --core-report --id <12 hex> [--since <YYYY-MM-DD>] [--project <root>] [--journal <LOG.md>] [--escapes <ESCAPES.tsv>]
  [--no-insights] [--features <FEATURES.md>]` (`retro.ps1 <RUNS.tsv> -CoreReport -Id … -Since … -Project …`), the
  project root defaulting to the folder above the run log's, the journal and escapes to `LOG.md` and
  `ESCAPES.tsv` next to it. A task is its rows as in run-stats, in the period by its latest row date; rows of
  a task `st<n>` or `0`, or a kind or role naming probe or self-test, are left out; a task-less row is the
  coordinator's own cost; a cost cell counts by its leading number; a result by its first word (`done`
  and `pass` as `approved`). The transcripts: `session-insights --since <the period's start>
  --skip-tests --project <root>|<worktree roots>|<root>/.claude/worktrees`, the worktree roots
  from `PROJECT.md` *Settings* *Worktree roots* next to the run log (split by `,` or `;`, relative to the
  root). The axes, a row per measure — *cost*: `tasks merged median_per_task total coordinator
  per_merged_task`; *speed*: `ready_median work_median owner_wait_median owner_wait_open` (the owner wait
  apart); *quality*: `rework_rate escalated_rate failed_rate escapes escapes_per_10_merged`;
  *predictability*: per cost and work `_forecasts _logged _rebuilt _in_range _ratio_median`, per ready
  `_forecasts _in_range _ratio_median` — a task's forecast is the estimate its run log row logged
  (`estimate` for cost, `estimate_time` for work, from its lead row, else its first worker row: a range
  `lo-hi`, in range inside it and its midpoint for the ratio; one number `n`, in range from `2n/3` to
  `3n/2`), else rebuilt: 3 or more earlier tasks of the kind and model, the last 10 before the task's first
  row, its range run-stats' 25th–75th percentile, min–max under 4; *stability*: `failed_runs guard_blocks deny_rule_blocks
  guard_around guard_false_positives guard_errors refusals tool_errors tool_calls tool_error_rate
  cache_rewrites cache_rewrites_per_task waiting_minutes rereads`. Money to the cent, minutes and
  percents whole, rounded half up from integers; `—` is too little
  data (under 3 values; under 100 tool calls; no transcripts, journal or escapes file).
  `--check-core-report <file>` (`-CheckCoreReport`) checks a filled body (RETRO §8 step 3); `--new-id` (`-NewId`)
  prints a random id. Exit 1 when a file cannot be read or a check fails, 2 on a usage error.
- **Forecast numbers** (CORE §7a): `scripts/run-stats.sh <RUNS.tsv>` (Windows: `scripts/run-stats.ps1`)
  prints a header and one tab-separated line per kind and model — `kind model cost_n cost_median
  cost_low cost_high time_n time_median time_low time_high ready_n ready_median ready_low ready_high` —
  over **tasks**: the rows whose task
  number agrees before its first dot (`37`, `37.1`, `37.2`) are one task, its cost and time the sums of
  the values its rows have (cost in USD, a cell's leading number — `0.0648 prices` is 0.0648, `$1.20` is
  1.20 —, `active` in minutes; empty, `-`, `n/a` or `in <parent>` are no
  value, and a subagent's row, cost `in <parent>`, adds no time — it is inside its parent's); a task
  none of whose rows has a value for a measure is left out of that measure only; rows from before the
  time columns count for cost only. A task's kind and model are its lead row's, else its first worker
  row's, else its first row's; an empty or `-` task (the coordinator's own daily line) is no task. Per
  pair and measure the last 10 tasks with a value count (ordered by their last row). Median: the
  mean of the two middle values for an even count; low / high: the 25th and 75th percentile by nearest
  rank (the value at rank ⌈p·n/100⌉) from 4 tasks on, min and max under 4; cost to the cent, time to
  the minute, rounded half up; a pair with no values shows `0` and `-`. The `ready_*` columns come
  from the **task rows** (role `task`, CORE §7) alone: per task its last task row's `wall` (time to
  ready), under that row's kind and model, the same last-10 and percentile rules; task rows add nothing
  to cost or time, which their runs already hold. `--kind <k> --model <m>`
  (`-Kind`, `-Model`) prints that pair's line only — a contract's `budget.cost` and `budget.time`, and the
  ready forecast beside them. `--per-run` (`-PerRun`) groups single rows by kind, role and model instead,
  for diagnosis, without task rows and without the ready columns.
  `--ratio --model <m>` (`-Ratio -Model <m>`; #333) prints one line, no header, `model cost_n cost_ratio
  time_n time_ratio`: over all the model's tasks (rows of role or kind `assistant` and task rows left out),
  the median of the task's cost over its first row's `estimate` and of its work over its first row's
  `estimate_time` (a range `a-b` by its middle), two decimals, `-` with none — this project's measured
  actual/estimate for that model, the factor a thin history's guess is scaled by (CORE §7a); with `--kind`,
  a usage error. `scripts/check-contract.sh <contract> --runs <RUNS.tsv> [--kind <k>]` (`check-contract.ps1
  <contract> -Runs <RUNS.tsv> [-Kind <k>]`) holds a contract's budget against this line at the task start
  (*Checks*).
  Columns are read by the header line (first field `date`), else in CORE §7's order; `estimate` and
  `estimate_time` are not read by the forecast (the forecast is the medians), only by `--ratio`. Exit 1 when the
  file cannot be read, 2 on a usage error.
- **A task's time to ready and owner wait** (CORE §7a): `scripts/run-stats.sh <RUNS.tsv> --task <n>
  --pr-json <file> --waits <file>` (`run-stats.ps1 <RUNS.tsv> -Task <n> -PrJson <file> -Waits <file>`)
  prints the task row for `RUNS.tsv` when the task merges, and with `--append` (`-Append`) writes it there
  as the last line, in the file's line ends (#242): `gh pr view <PR> --json
  statusCheckRollup,mergedAt,createdAt > <file>` (or `--pr-json -` from a pipe; `-PrJson:-` in
  Windows PowerShell 5.1), and the owner questions that held the task up, from the journal, one
  `<asked> <answered>` per line in UTC (`2026-10-06T08:20:00Z 2026-10-06T08:35:00Z`; `#` comments). It
  takes the task's rows (`37`, `37.1`, … — task rows aside): `start` the earliest start, `active` the
  summed work (a subagent's row aside), kind and model as above; ready is the later of the last
  approving verifier run's (result `approved…`, `done` or `pass`) start + wall and the moment the checks were all green — per check (type,
  workflow, name) its run started last counts, so a green rerun replaces a red run, and the last
  `completedAt` of those; a check not green (red, running) or verifier rows none of which approved:
  not ready, exit 1; no checks, or no `--pr-json`: the verifier alone. **A verifier run as a subagent (#389):**
  its approving row from `runs add --in` has no start and no wall, so, with no approval that has a time, ready
  is the checks all green and the result reads `merged checks` / `ready checks` (no green checks: not ready;
  give `--pr-json`). `wall` = ready − start − the
  owner waits inside that span (overlaps once); `wait` = merge − ready + those waits; unmerged:
  result `ready`, `wait` `<m>+` (open — append the merged row later; the last one counts). Minutes
  rounded half up from exact seconds; the row in the file's header order, missing names (`wait` in an
  older file) appended in CORE §7's order (`estimate_time` printed empty where the header has it, never
  appended). Exit 1 also when the task has no rows or no start, or a wait
  line is no pair of UTC times.
- **Limits: percent per dollar and the block's fit** (CORE §7a): `scripts/run-stats.sh --limits`
  (`run-stats.ps1 -Limits`, the options in each shell's form: `-Spend5h`, `-CapWeek`, …) does the
  limit arithmetic, never by hand. Inputs, all optional: `--status <file>` (default
  `<config>/coordinator/statusline.json`, `<config>` = `$CLAUDE_CONFIG_DIR` or `~/.claude`);
  `--spend-5h` / `--spend-week <file>` — what `session-tokens --since <since>` printed for that window
  (`-` reads stdin, for one of them; Windows PowerShell 5.1 takes it only as `-Spend5h:-`); `--prices
  <file>`, needed with a spend — the ladder's list prices from BINDINGS *Models*, one model per line,
  `<model id> <input> <output> <cache read> <cache write>` in USD per million tokens (cache write at the
  1-hour price; `$` and ` / ` allowed, `#` comments; e.g. `claude-opus-5-5 $5 / $25 / $0.50 / $10`), then,
  in any order, `top` after the top rung's model when it stands above the strong one (Fable), and
  `not-weekly` after a model with its own limit whose spend does not count toward the weekly one (none
  known today; never Fable, which shares the weekly limit — every model spends both windows, so
  `five_hour` sums them all); the project keeps it as `coordinator/prices.txt` (one-time step `prices-file`); a spend
  model takes its own id's line, else the longest id it starts with, else exit 1; `--prev-5h` /
  `--prev-week <% per $>` (the last window's ratio); `--cap-5h` / `--cap-week <%>` (the project's caps,
  §9); `--block <USD>` (the block's estimate without its top-rung runs) and `--block-top <USD>` (the
  estimate of its top-rung runs, counted at 2.5×, CORE §7). Two steps: first without a spend, for each window's
  `since`; then `session-tokens --since <since>` per window into a file, and again with the spends. It
  prints a header and a tab-separated line per window, `window used since resets cost ratio basis left
  left_cap block fit top`: used percent (one decimal); the window's start and its reset (UTC); the account's
  list-price cost since the start (to the cent; `seven_day` without `not-weekly` models); the ratio in
  percent per dollar (four decimals) and its basis — `trusted` (the window has risen ≥ 10 points: used
  over cost), `previous` (under 10, `--prev-*` given), `guess` (under 10: used over cost), `-` (none); the
  dollars left before 100% and before the cap (rounded down); the block's percent and `fits` / `does
  not fit` within the cap (100% without one); the `top` models' share of the window's cost in percent,
  one decimal (`-` without a cost or a `top` line; CORE §7's guard rail (c) reads `seven_day`'s). Fixed-point arithmetic, so the `.sh` and the `.ps1` print
  the same. A window missing from the JSON prints `-`; a `resets_at` already passed means the window has
  reset (used 0, no cost, the ratio only from `--prev-*`). Exit 1 when a file cannot be read, the JSON has
  no `rate_limits` (an API key, an older Claude Code: budget by cost), a price line is malformed or a
  spend model has no price; 2 on a usage error.
- Background sessions draw their status line without being opened. The status line command receives JSON with `rate_limits.five_hour.used_percentage`,
  `rate_limits.seven_day.used_percentage` and `resets_at` (claude.ai Pro / Max only, after the first
  response). `scripts/statusline.ps1` (Windows) / `scripts/statusline.sh` (macOS / Linux, needs `jq`)
  save it to `~/.claude/coordinator/statusline.json` (the last session to draw) and to
  `~/.claude/coordinator/sessions/<session_id>.json` (one per session) for the coordinator to read, and print
  coloured bars with their text inside: `Opus 5.5 high · 837k/1M 83%`, the context over the window in force (`autoCompactWindow`
  from the project's local settings, the project's, the account's, else the model's size, while the status JSON's `used_percentage` agrees with it; else by that percent: *The window in force*, below), `5h limit 14%` where
  Claude Code passes it, `week 92% · reset 50%` with the share of the 7 days gone; in a session whose name holds
  `Coordinator`, first `restart` when the window in force is not the file's (below; `restart → 500k` names the file's number), then `core ↑` when upstream's tag `stable` (else its main; main alone where `PROJECT.md`'s *Core source* is `main`, #495) differs from the commit `PROJECT.md` records (one detached
  `git ls-remote` for both refs at most once in 12 hours into `<config>/coordinator/core-upstream.txt`, whose line 2 is the record it was read against and line 4 earlier reads' records, any project's on the machine, so each project compares its own (#541): after an update the mark is hidden and the file read again, at most every 10 minutes, #516: the script never waits for
  the network), `#<task> <stage> <spent>/<budget>$` per task of this project's folder with a session at work now (the budget from `coordinator/briefs/<task>-contract.md`, else under `budget:` in the kept brief of the task's first session holding one, a `#<task>.<n>` session never; none: no budget, #505). A task id is any of letters, digits, `-` and `_` (`#558`, `#NBP-658`, `#426-1`); the bars sorted numbers first, then by name; the spent counts the RUNS.tsv rows of the contract's `id:` in the kept brief, else of the task's id (#570); a verifier's, tester's or researcher's kept brief holds its `--contract` too, so a task whose only live session is its verifier keeps its budget and spent (#594).
  Past `COLUMNS` less 4 a whole bar moves to the next line.
  **The window in force (#499, measured on 2.1.318, Windows, by real compactions):** a session reads `autoCompactWindow`
  when its process starts, a start or a `--resume`: a `--bg` session started at 300k, its file edited to 100k, ran to 238k with
  no compaction, the same session resumed compacted on its next message; the control started at 100k compacted past it. An edit, `/clear`
  and a compaction change nothing (`/clear` also gives the session a new id). The status JSON has no field naming it, but its `used_percentage` is counted over it (ONE-TIME's row `coordinator-window`, the check; #906, on 41 status files of 2.1.356 and 2.1.357: tokens * 100 / it falls at the window each session ran with, 1M, 900k or 400k).
  **The bar (#906)** divides by the file's number, else the model's size, while that percent is within 2 points of the tokens over it. Further off (the percent from above 0 to under 100, with tokens), the percent and the colour are `used_percentage`, and the size is the first it agrees with of the session's record (next) and the model's size, else tokens * 100 / it to the nearest 100k, below 150k to the nearest 10k: with no number in any file, `87k/400k 22%`. A session on a window no file of the project holds (a worker with a safety file) shows that estimate, and below about 18 percent the model's size.
  The project's `SessionStart` entry (one-time step `window-mark-hook`) runs `statusline.sh --session-start` /
  `statusline.ps1 -SessionStart`, which on `startup` and `resume` records the file's window in
  `<config>/coordinator/windows/<session id>` (older than 30 days removed by the same run), and the mark shows in a coordinator's session when
  the record differs from the file, when none is recorded and the project has the entry (it started before the entry, or was `/clear`ed), when the percent contradicts a number the file holds, or past
  100% of a set window: a compaction comes first, or just after one large turn (151k under 100k, measured), which draws the mark until that compaction. For a differing record or a contradicted number the mark names the file's number: `restart → 500k · Opus 5.6 high · 926k/1M 93%` is a session at 1M whose file says 500000; past 100% alone, or with no record alone, plain `restart`. No mark (#915) while the record is empty or absent and `used_percentage`, from 25 to under 100, agrees with a number the file holds and the tokens have not passed: the session started before that number was written and runs with it (below 25 the 2 points cannot tell 900k from 1M).
  A session cannot restart itself: the commands are in *Pause and resume*. The check: `/context` in the session
  shows the window in force, `Tokens: … / <window>` (no model call); for what a new session would take,
  the command of ONE-TIME's row `coordinator-window`, `claude -p "/context" --no-session-persistence --output-format json --model <the session's model>`, from the project's root in PowerShell or a macOS / Linux shell
  (in Git Bash with `MSYS_NO_PATHCONV=1`, or MSYS turns `/context` into a path and it goes to the model as a prompt).
  `--autocompact` and `CLAUDE_CODE_AUTO_COMPACT_WINDOW` win over the file; `modelSettings` by their own order (measured: user 250k under a project's 300k gives 300k, alone 250k; project 250k over it 250k; local 300k over that 300k); the bar reads none and shows them only by the percent. `/autocompact <n>`
  does not change the session it runs in (`/context` still the old number; under a project's number it prints "a higher-priority override is active") and saves `modelSettings.<model>.autoCompactWindow` in the
  user settings, which a project's number overrides. Both write each file (`statusline.json` and
  the session's copy) to `statusline.<pid>.tmp` and move it over, so neither is ever seen half-written
  or empty; on Windows, when another status line or a reader holds the file, the move fails (three
  tries, 20 ms apart), the old file stays for that tick and the temp file is removed.
  [statusline](https://code.claude.com/docs/en/statusline.md)
- **Installing it** (only on the owner's yes in the init quiz, CORE §3, and only where no `statusLine`
  is set yet; replacing a project's own one is the owner's choice, and first the coordinator lists
  the project's scripts and BINDINGS rows that read the old one's files — they stop getting data
  without an error — so they become a task at once). The coordinator sees the files and can run the
  script on the same JSON, but not the window: only the owner sees the drawn line.
  Then: copy the script to the machine's one neutral place, tied to no project: `scripts/statusline.sh --install` /
  `scripts/statusline.ps1 -Install` from the core copy puts it in `<config>/coordinator/statusline/`. The script carries a
  version (`# statusline-version:`, raised with a change) and a copy is replaced only by a newer one, so an older
  project's update never rolls it back. Add to the user settings (`~/.claude/settings.json`, with the Edit tool — the
  owner approves the write) that copy's absolute path (`/ABSOLUTE/CONFIG` = `<config>`):
  Windows `"statusLine": {"type": "command", "command": "pwsh -NoProfile -ExecutionPolicy Bypass -File \"C:/ABSOLUTE/CONFIG/coordinator/statusline/statusline.ps1\"", "refreshInterval": 5}`
  (`powershell` instead of `pwsh` where PowerShell 7 is missing); macOS / Linux
  `"statusLine": {"type": "command", "command": "bash /ABSOLUTE/CONFIG/coordinator/statusline/statusline.sh", "refreshInterval": 5}`.
  A `statusLine` already pointing into a project's core copy moves there on the owner's yes (one-time step
  `statusline-neutral`); auto mode refuses the write → one command for the owner, the coordinator fills in the path. It
  appears after the next response. `refreshInterval` (seconds, minimum 1) also re-runs the script on a
  timer, so a session waiting with no events (a coordinator waiting on its workers) keeps its status
  file fresh.
- API-key setups have no such data: budget by cost (`--max-budget-usd` on headless jobs) instead.

**The tag `stable` (#495):** the commit the second machine checked; "update the core" and the `core ↑` mark take it when upstream has it, else `main`.
The core's own coordinator moves it after the second machine's check passes (the sprint end, a checked change of a critical script), from its own checkout:
`git tag -f stable <checked commit>` then `git push -f origin refs/tags/stable` (a lightweight tag, force-pushed; the first one the owner's word). A project that wants `main` sets its `PROJECT.md` *Settings* row *Core source* to `main` (PROJECT.template.md).

## Platform notes
- macOS: the background-session host needs the *Files and Folders* and *Local Network* permissions.
- Notifications: `osascript` (macOS), `notify-send` (Linux), PowerShell toast (Windows).
- Push to the phone (CORE §12, one-time step `push-notifications`), measured 2026-10-28 on Claude Code 2.1.310 (#304): with
  `/config` *Push when Claude decides* and *Push when actions required* true, PushNotification reaches the phone; skipped
  while the terminal is active ("Not sent — this terminal is active"); otherwise "Push not sent - mobile push is disabled in /config".
- Windows: Claude Code runs Bash tools through Git Bash; PowerShell 7 is a separate tool. Git for Windows (its Git
  Bash) is a requirement: the core's scripts are `.sh` and run there (*Scripts*, #705).
- macOS: the Bash tool runs the user's login shell (`$SHELL`), zsh by default (measured on 2.1.332, #715), where bash-only
  syntax (PIPESTATUS, word splitting of unquoted variables, arrays) differs. A multi-step check: in the coordinator's main
  session `/bin/bash -c '...'` or a script file; in a worktree session (*What the isolation refuses*) `bash <file>` or
  POSIX only. A `cd` carries to the session (`cwd` follows `cd`): use `git -C` or a subshell.
- "Could not resolve authentication method" on dispatch → `claude daemon stop --any --keep-workers`, then
  check the login.

## New machine — safe start checklist
Run in this order; the first work is a **dry run** (CORE §12a).
1. `claude --version` meets the messaging minimum above; `gh auth status` (or the host's CLI) logged in; on Windows
   Git for Windows installed, its Git Bash running the core's `.sh` scripts (*Scripts*, #705). For a project whose tasks may touch CI, the owner runs `gh auth refresh -h github.com -s workflow` (without the `workflow` scope a push of a workflow file is refused); never worked around with another credential.
2. The owner trusts the project folder (and accepts any one-time consent) — the owner's own step.
3. **Worker safety file** — on a move as [HANDOFF.md](procedures/HANDOFF.md) says (*The worker safety file on a move*), else from [settings.example.json](settings.example.json) (Windows:
   [settings.example.windows.json](settings.example.windows.json)) with absolute paths — the core copy's
   for the hook, the project root for `COORD_PROTECTED_ROOT` (*Safety*) — (passed to every
   worker by `start-worker.sh --safety` / `start-worker.ps1 -Safety`). **The coordinator's own settings** (its session or the
   user settings): the status line if the owner wants it (CORE §3, *Installing it* above),
   `crossSessionInbound: "accept"`; in the project's `.claude/settings.json`, which git ignores (`.claude/settings.local.json` where the project's git tracks the first), the after-compact hook with `coordinator` (*Workers*),
   `autoCompactWindow` and `worktree.bgIsolation` as their ONE-TIME rows say (`after-compact-hook`, `coordinator-window`, `coordinator-bg-isolation`; HANDOFF, *On the new machine*).
   Secrets net: enable the code host's push protection / secret scanning (or a `gitleaks protect`
   pre-commit) — a leaked token on the host cannot be rolled back, only rotated.
4. Make the scripts executable: `chmod +x scripts/*.sh scripts/hooks/*.sh` (macOS / Linux).
5. Test the hook: `bash scripts/hooks/safety-guard.sh --self-test` (Windows too, in Git Bash; an older
   settings file's `safety-guard.ps1 -SelfTest` runs the same through the shim) → `safety-guard: OK`.
   Windows: start-worker needs the native `claude.exe`; an npm `claude.cmd` cuts a multi-line brief.
6. Branch protection on the code host is on (or the owner records why not).
7. Initialize (CORE §2 — the one start sequence): context of running sessions and PRs, open questions,
   the init quiz, `PROJECT.md` / `BINDINGS.md`, the access list and project map, the platform row, the MCP
   tool check.
8. Dry run → the owner approves → wait for the owner's first task or batch command; a tick only where autopilot is on (swarm, CORE §3).
