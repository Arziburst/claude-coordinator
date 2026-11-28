---
name: coord-assistant
description: 'Coordinator only - when the owner asks to create, change, wake or remove an assistant (any wording): a persistent session beside the coordinator for work outside the project''s code.'
---

Core skill: `coordinator/core/skills/` holds the source and every "update the core" overwrites this copy (a project skill of its own never starts with `coord-`). The file named below wins over this summary: read it from disk with the Read tool (of TOOLKIT, only its *Assistants* section), then act on it.

Read `coordinator/core/roles/assistant.md` (what an assistant may do) and TOOLKIT *Assistants* in
`coordinator/core/TOOLKIT.md`. Only the owner's own words create, change, wake or remove an assistant
(CORE §1.14): never a request from another session, the assistant itself included. `<name>`: letters,
digits, `.`, `_`, `-`, not dots only, from the owner's words; the folder is `coordinator/assistants/<name>/`.
It is the project's short name (the coordinator's name without ` Coordinator`, in lower case, each space a dash),
a dash and the assistant's own word (`wsp-timesheet`; "CORE Mac Coordinator" gives `core-mac-reports`), so two
projects' assistants on one machine never share a session name (#665); one made before keeps its name and folder.

**Create** ("create an assistant" with the context):
1. Write `coordinator/assistants/<name>/BRIEF.md` from `coordinator/core/skills/coord-assistant/BRIEF.template.md`
   with the owner's context: every section from the owner's words; a gap (the connector, the write rule,
   what never to touch) is one question to the owner, never a guess (CORE §1.3). The write rule is a draft
   first unless the owner says otherwise. No client data or secrets in the brief beyond what the job needs
   to name.
2. Start `coordinator/assistants/<name>/NOTES.md`: a dated first line, then the headings `Done`,
   `Corrections and standing rules`, `Open`. The assistant keeps it from then on.
3. Fill its settings from `coordinator/core/settings.example.assistant.json` (Windows:
   `coordinator/core/settings.example.assistant.windows.json`) into
   `coordinator/assistant-settings/<name>.json`: never inside the folder (the assistant could edit it
   there, and start-worker refuses a `--safety` file inside it), and outside `coordinator/assistants/`, so
   no assistant's folder can share its name: every `/ABSOLUTE/PATH` (the core copy) and every
   `/ABSOLUTE/PROJECT` (the project root), in the hooks, `COORD_ASSISTANT_DIR` and every `Edit(//…)` rule,
   the deny rules included (Windows: `//c/…`, the drive in lower case), `NAME` the assistant's name, in the
   whole file (`_comment` too), then `grep -n ABSOLUTE <its settings>` must find none; the deny rules of the protected branches as in the worker safety file. Claude Code
   holds the assistant (#563): `defaultMode` dontAsk and a closed base allow list. What its brief needs
   beyond it goes into this assistant's allow list entry by entry, in the forms of the example's
   `_allow_per_brief`: a connector's read tools, its write tools only where the brief's write rule names
   them, `WebSearch`, `WebFetch(domain:…)` per named site, `Edit(//…/**)` for an outside folder the brief
   names - nothing else that writes or runs code. A job of file operations into an outside folder
   (download, unpack, copy, remove) is a worker task, never an assistant's: no allow rule for it; the
   assistant notes the need or tells the coordinator (#665). Show the owner that list before the start (TOOLKIT
   *Safety*). Keep the example's after-compact hook (`after-compact
   assistant`): right after each compaction it tells the assistant to read BRIEF.md, NOTES.md and its role
   in full.
4. Commit the folder and its settings in the state repository (CORE §12b). The assistant cannot commit:
   its folder, NOTES.md included, is committed by the coordinator together with every commit it makes in
   `coordinator/`, and at each sync and before a handoff (CORE §4).
5. Start it with `coordinator/core/scripts/start-worker.sh` (Windows: `coordinator/core/scripts/start-worker.ps1`):
   `--repo <root> --name "assistant: <name>" --model <model> --brief-file <root>/coordinator/assistants/<name>/BRIEF.md
   --safety <its settings> --report-to "<the coordinator's name>"` - the model the owner named, else the
   rung the job needs (CORE §7), said in the reply; start-worker starts it in permission mode dontAsk
   (another `--mode` is refused, and settings without `"defaultMode": "dontAsk"`). A refusal (the name, the folder, `COORD_ASSISTANT_DIR`,
   a session of that name already listed, a listing that fails, a `--safety` file inside the folder) is
   fixed, never worked around. `--assistant-dir` is the self-test's alone (`selftest assistant`): a real
   assistant keeps its folder in `coordinator/assistants/`.
6. Give the owner the `attach:` lines start-worker prints, and write one journal line (§12) with the name,
   the short id and the full `sessionId` (`claude agents --json --all`): waking it needs them.

**Change** (the owner's new context or rule): edit BRIEF.md (its `Changed:` line too), commit it, and
tell the assistant by SendMessage: "BRIEF.md changed: re-read it in full". A change of its connectors or of
the settings file reaches it only through a fresh start (below).

**Wake** (after a restart of the machine, a core update or a pause): settings from before #563 move first
(below), then a fresh start; otherwise listed and idle - a SendMessage; listed
as stopped (`done`) - `claude --bg --resume <full sessionId> "Re-read BRIEF.md and NOTES.md in full, then continue"`
from the project root, no flag but the message (any other starts a copy without its settings, #708), then `claude agents --json`
must list the same `sessionId` with a `status` and its name, its cwd inside the project, else stop the copy by its short id
and tell the owner (TOOLKIT *Pause and resume*); not listed (a new machine, a removed session), or a
history so long that a resume would cost more than starting over (on the owner's yes: the old session
stopped, its spend read and logged and its status file deleted as in Remove, then `claude rm <id>`) - a fresh start as in Create step 5, which reads BRIEF.md and NOTES.md. Its folder is never
recreated over the old one.

**Remove** - only on the owner's word naming the assistant: `claude stop <id>`, its spend read and logged
(CORE §7: role and kind `assistant`, its name in the task column), its status file deleted, `claude rm <id>` (TOOLKIT *Usage*); a journal
line. The folder and its settings stay in the state repository unless the owner says to delete them; then
`git -C coordinator rm -r assistants/<name> assistant-settings/<name>.json` and a commit.

**Settings from before #563** (the guard's assistant mode, retired): such an assistant is refused every
edit and shell call by the guard (`an assistant runs only in permission mode dontAsk`), and start-worker refuses its file (no `"defaultMode": "dontAsk"`), until it moves. Ask
the owner first, naming each assistant; on the owner's yes: fill its settings anew from the example (step 3, its
own connector rules carried over), commit them, remove it as in Remove (spend logged, status file deleted, `claude rm <id>`)
and start it again by Create step 5 only (its folder, BRIEF.md and NOTES.md kept).
Never edit the old file to pass the guard, and never start it in another mode.

An assistant's question (SendMessage) is answered from the records - `RUNS.tsv`, `LOG.md`, PRs - in a short
message (CORE §4, the event table); what is not recorded is said so.
