# "Update the core"

Run only on the owner's command ("update the core", "обнови ядро", any wording). The project's own rules
(`PROJECT.md`, `BINDINGS.md`) are never rewritten by an update; they keep winning over the core's defaults.

1. **Which core.** Read the claude-coordinator commit recorded in `PROJECT.md` for `coordinator/core/`.
   No `coordinator/core/` (an older remote core) → the report is one line, "a new init is needed", and
   nothing is applied.
2. **What changed upstream:** clone claude-coordinator to a scratch folder; **the source** is the tag `stable` (the
   commit the core's second machine checked, TOOLKIT *Usage*) when the clone has it (`git -C <clone> rev-parse -q --verify
   refs/tags/stable`), else `main`; a project whose `PROJECT.md` *Settings* row *Core source* is `main` takes `main` (#495).
   Check out the source's commit; the commits and files since the recorded commit up to it. "The latest commit" in step 1 is that commit.
   The recorded commit already holds it (`git -C <clone> merge-base --is-ancestor <source> <recorded>`) → the report says "nothing to update, the core is ahead of <source>" and nothing is applied. The core is the whole repository except `.git/`, `.github/` and `CLAUDE.md` —
   `tests/` included: the self-test reads it, so a copy without it fails its own checks. `CLAUDE.md`
   never: it tells a session it is the coordinator, and Claude Code loads it into every worker that
   reads the core's roles (`selftest scripts` fails on it).
3. **Impact report to the owner, before changing anything:**
   - its first lines: `source: stable <commit>` or `source: main <commit>` (`main`: no tag upstream, or the project asks for it); a project with no *Core source* row also gets "now `stable`; the row *Core source* `main` keeps main";
   - per change: what it does and what it changes in this project's work (briefs, review, models, init);
   - every line of `PROJECT.md` / `BINDINGS.md` that now overlaps or disagrees with the new core — the
     project rule still wins, but never below CORE §7's floors: a kept rule that puts a check below a floor has no effect, the floor wins (the owner's
     one-time word aside, CORE §1.16); the owner decides whether to keep, adapt or drop it;
   - each upstream change that conflicts with a local edit, and the proposed resolution;
   - **Settings the new core's checks fail:** `selftest hooks --settings` of the scratch clone on the worker
     safety file and on each of the coordinator's own settings files that holds the guard (one without it
     is "no guard: the owner's choice", CORE §1.16, never a FAIL; #223), before anything is merged — each FAIL is a change
     the project makes with the update (e.g. the guard hook's `timeout` under 30 s or missing, as the old
     10 s: a guard that runs out of time on a loaded machine blocks the call and loses a SendMessage — the
     file's guard entry gets `"timeout": 30`, as in the current settings example, #290), and each SKIP on the worker safety file a protection it does not
     use yet, offered to the owner (e.g. `COORD_PROTECTED_ROOT` not set: the working copy is not kept from
     workers' edit tools — the file gains the env value and the edit tools in the guard's matcher,
     TOOLKIT *Safety*). **Each SKIP on the coordinator's own settings files** is offered the same way,
     so the file is brought to the current guard matcher (e.g. a matcher without SendMessage: the
     coordinator's own messages to other sessions are not guarded, CORE §1.17 — the matcher gains the tools
     of the current settings example) — **except `COORD_PROTECTED_ROOT`**: it does not apply to the
     coordinator, which writes `coordinator/` inside the root (TOOLKIT *Safety*), so that SKIP is expected
     on its own files and not offered (#256). Auto mode refuses the coordinator's own edit of its settings
     ("Self-Modification"), so on the owner's yes the coordinator writes the **complete** new file in its
     scratch folder — from the target's current content, right before the command (another project may
     share it: the user's `~/.claude/settings.json`), the diff shown to the owner — and gives the owner one
     command to apply it — `! cp <prepared file> <target>` in the
     coordinator's prompt, or the same in their own terminal (PowerShell: `Copy-Item <prepared file>
     <target>`) — then re-runs `selftest hooks --settings <target>` in a **new** session (hooks load at
     start: the running session keeps the old guard). **A Windows file whose guard names `safety-guard.ps1`**
     (written before #564) keeps working: that file is now a shim that runs `safety-guard.sh` in Git Bash, the
     same verdicts, and blocks when it cannot — at the price of a PowerShell start on every guarded call (about 830 ms against 390, more on a loaded machine, #620). So the update moves it,
     as a step of its own, covered by the owner's yes to the update, never offered separately: every safety file the update checks — the worker safety file and the project's other role files (a reviewer's, a lead's), the assistants' `coordinator/assistant-settings/*.json`, and the user-level `~/.claude/settings.json` and the project's `.claude/settings.json` and `.claude/settings.local.json` where they name the guard —
     whose two guard commands name `safety-guard.ps1` is named in this report, and step 4 moves both
     commands to `bash <core>/scripts/hooks/safety-guard.sh` (`<core>`: this project's core path, in a shared user-level file too; `--self-test` on the SessionStart one), as in the
     current settings example, nothing else in the file changed; the coordinator's own files by the prepared file and the owner's one command, as above.
     A file the update could not move keeps working through the shim and is named in the report as not moved;
   - **The worker's start load** (#603): a worker safety file written before the current settings example sends every worker, on every request, tools and skills a background session never uses (measured: about 21k of a 60k-token start). So the update brings it to the example, as a step of its own, named in this report and covered by the owner's yes to the update, never offered separately (as the guard's move above, #620): the worker safety file that lacks any of them gains `"enableArtifact": false`, `"syncClaudeAiSkills": false`, the five bare names `AskUserQuestion`, `ReportFindings`, `ScheduleWakeup`, `SendFeedback`, `Workflow` in `permissions.deny`, and `skillOverrides` turning off every `coord-*` skill of the new core (the example's list, so a skill the core added since joins it), nothing else in the file changed.
     The worker safety file only: never the coordinator's own settings files (the coordinator asks the owner and uses its skills) and never an assistant's; no MCP or plugin key. What a worker loses is named with it: publishing a page on claude.ai, a question to a person (its questions go to the coordinator), the code-review skill's typed output, self-paced loops and a fallback wake-up beside a background wait, feedback drafts, multi-agent workflows, and the skills: the `coord-*` ones and those synced from claude.ai (docx, pdf, pptx, xlsx, browser);
   - **Assistants' settings from before #563** (`coordinator/assistant-settings/*.json` without
     `"defaultMode": "dontAsk"`): the new guard refuses such an assistant every edit and shell call (the
     guard's assistant mode is retired; Claude Code's permission mode dontAsk with a closed allow list holds an
     assistant now). Named per assistant in this report and asked, never assumed: on the owner's yes each file
     is filled anew from the new `settings.example.assistant(.windows).json` (its own connector rules carried
     over; every `/ABSOLUTE/PATH` and every `/ABSOLUTE/PROJECT` replaced in the whole file, the deny rules
     and `_comment` included: `grep -n ABSOLUTE <the file>` finds none), committed, and the assistant is started fresh in step 6 (start-worker starts it in dontAsk), as the
     `coord-assistant` skill says; on a no it stays paused - start-worker refuses its old file and the guard any call of it in another mode;
   - **Breaking for project wrappers:** every upstream commit since the recorded one whose message has
     a line **starting** with `Breaking for project wrappers:` (`git log <old>..<new> --grep '^Breaking
     for project wrappers:'` — anchored, so a commit that only mentions the rule does not match), and for each script it names, every call to it in the project's coordination scripts
     (BINDINGS; `grep -rn <script name>`): the wrapper is fixed through the project's change path
     **before** the update is applied, or the first worker start after it fails; one that broke anyway
     (its fix needs a worker, or waits behind a red main line) does not stop the work: workers start through
     the core's start-worker directly, the brief built as the wrapper would (BINDINGS *fallback*), until its fix lands;
   - **Not done yet:** every row of the new core's [ONE-TIME.md](../ONE-TIME.md) with no line in
     `coordinator/CHECKLIST.md` for this project (a `project` row) or this machine (a `machine` row,
     by `hostname`), every row whose newest line is `failed`, and every `done` row that ONE-TIME's *Re-run on a change* says is offered again (the re-run is a condition to read, not a status a list can match). A setting is asked with its default
     first; a check is offered as "run now? yes/no". `coordinator-window` is neither: the core writes the coordinator's window (#519, #887). A project whose files lack the key of its role (ONE-TIME's row and its *Re-run on a change*: also over an earlier `declined`, once), or whose `PROJECT.md` *Settings* names a number of its own (Source `owner`) not yet written, gets the row's one line in this report,
     with the exact key and file and the window measured now beside it (the row's check, before anything is written); a project whose local `.claude/settings.json` holds `autoCompactWindow` 500000 with no number of its own in `PROJECT.md`
     gets that line for its replacement by 1000000: that key only, the window mark's hook
     kept, a row of 500000 not from the owner reset to its default. A partner's key is offered in its own session, never by the main's update (PARTNER *Birth* step 5). The owner's yes to step 4 runs it, as the settings files above when auto mode refuses the edit. When only the PreCompact hook is due, the line names the hook, not the window (the window is not set then); when both are due, it names only the window. `window-mark-hook` likewise, by its own line.
   - **No `CHECKLIST.md` yet** (a project initialized before it existed): build it first. A step whose
     value `PROJECT.md` or `BINDINGS.md` already holds is listed as *found*, with the file and the line
     it comes from, and confirmed by the owner in one summary; everything else goes into *Not done
     yet*.
   - **No Settings block in `PROJECT.md`** (written before it existed): offer once to move its
     settings rows into the block at the top ([SETTINGS.md](SETTINGS.md)) — values unchanged, Source
     `owner` or `preset` as found, Since the date of the move — on the owner's yes.
   - **Core findings** ([CORE-FINDINGS.md](CORE-FINDINGS.md) §3): every `sent` row of
     `coordinator/CORE-FINDINGS.md` whose issue a commit of this update closes, and every local edit made
     as its workaround that the update makes unnecessary; after the update each is proven here and
     marked `fixed <commit>`, or goes back to `new`. A project that kept its core problems in another
     form gets the template's file, its rows converted, on the owner's yes.
   - **In auto mode** Claude Code's classifier may refuse step 4's changes to the coordinator's own
     configuration (the safety and settings files, `~/.claude/agents/`) as "Self-Modification", even a
     read next to them (#221). Say so in the report and ask the owner before step 4: they approve those
     changes in a mode that asks, or add an allow rule for them, or (a settings file) run the one command
     that applies the file the coordinator prepared (above); a refusal mid-update is raised, never
     worked around (CORE §1.16).
4. **On the owner's yes,** first **pause** every running session of this project (CORE §1.17), so none
   works under the old rules and scripts while they change: record each one's full session id, then
   each finishes its step, commits, pushes, reports and goes idle; one that does not is stopped by its
   short id (TOOLKIT *Pause and resume*). Then merge the upstream files into the local copy, keeping the agreed local edits.
   **Files deleted upstream** (#827): every file `git -C <clone> diff --no-renames --name-status --diff-filter=D <old>..<new>`
   (`<old>`: the copy's commit before this update, kept before `PROJECT.md`'s *Core* row is rewritten; `<new>`: the new one) lists (a rename shows its old path; never `.git/`, `.github/`, `CLAUDE.md`) is compared with its version at
   `<old>` in the clone's checkout form (`git -C <clone> cat-file --filters <old>:<path> | cmp -s - <copy>/<path>`; `git show` prints LF, a Windows copy holds CRLF): identical → removed from the copy by its literal
   path, and a folder that leaves empty by `rmdir <its literal path>`; different (an agreed local edit) → named to the owner and kept until the owner answers. Then the copy is
   compared with `<new>` both ways: no file different but the agreed local edits, no file extra but the files the
   project added as agreed local edits (`PROJECT.md` *Core*); any other extra file (an old `examples/` too) is handled
   the same way against its version at `<old>` (none there: named and kept). Then
   record the new commit in `PROJECT.md`, commit in `coordinator/`, and re-read the core. If the
   scripts changed, re-run the hook's self-test and `selftest hooks --settings` on the worker safety file and
   the coordinator's own settings files that hold the guard (SELFTEST step 2a). **Windows, the guard to bash** (#620): move the two guard commands of every file step 3 named,
   then run `selftest hooks --settings` on each moved file (the coordinator's own: after the owner's command, in a new session); a file not moved, or whose check fails and is put back, stays on the shim and is named to the owner. **The worker's start load** (#603): add the keys step 3 named to the worker safety file, then run `selftest hooks --settings` on it; workers started after it start lighter, a running one keeps its tools. Always run `scripts/check-scripts` on the core copy
   and on the project's coordination scripts (the wrappers that call the core: BINDINGS), and one
   start-worker dry run on a real task (CORE §12a): an update can break a project wrapper that nothing
   runs until the next worker is due. Then the **full self-test** at the new commit
   ([SELFTEST.md](SELFTEST.md)), after every update (a `declined` CHECKLIST line: offered, never run silently): its branches in the state repository are the
   evidence that this commit works here; its CHECKLIST line names the commit. A declined full self-test
   still runs `selftest probes` when they are due (the same due-rule as SELFTEST step 2a), so they never
   stay due (#331). Then
   install the roles (TOOLKIT *Workers*, Roles: the one-time step `roles-link` first, when it is *Not done yet* and the owner said yes; then a project with the link has them at the new commit, one without gets them in `~/.claude/agents/`) and refresh the core's skills — every
   `coordinator/core/skills/coord-*` copied over `coordinator/skills/`, a `coord-*` the core no longer has
   removed, the project's own skills untouched (CORE §12b), committed in `coordinator/` — automatic, no separate question. Changes to `PROJECT.md` the owner approved are committed in `coordinator/`.
   Where the user settings' `statusLine` points at the machine's neutral copy, run `scripts/statusline --install` from the new core copy — automatic, it replaces that copy only by a newer version (TOOLKIT *Usage*).
   Run the one-time checks the owner said yes to, `coordinator-window` (then its row's check: the window is measured, never taken from the text) and `window-mark-hook`; write a `CHECKLIST.md` line for every *Not done yet*
   and *found* row — `done`, `failed`, `declined` or `n/a` — so a declined step is never asked again
   unless the owner asks, a row whose re-run names `declined` aside (ONE-TIME *Re-run on a change*).
5. **Layout:** `coordinator/` not yet its own git repository hidden from the project's git
   ([INIT.md](INIT.md)) → one line in the report, "a new init is needed"; nothing is migrated.
6. **Resume** every session paused in step 4, after the self-test: an idle one with a one-line
   "continue", a stopped one with `scripts/resume-session.sh <full session id> "continue"` (TOOLKIT *Pause and
   resume*, and its check of each resume's printed line, #741); each is told to re-read its brief's rules only where the update changes them. An assistant
   whose settings moved (step 3) starts fresh instead, by the `coord-assistant` skill.
7. **Journal** the update: the old and new commits, what the owner decided per item, the sessions paused
   and resumed.

**The update's very end** (only when it set or removed the window, the PreCompact hook or the window mark's hook, or moved one of the coordinator's own settings files to the bash guard — hooks load at start, so the running session stays on the shim until then, #620): the coordinator prints the owner
the commands of TOOLKIT *Pause and resume*, as RESET.md step 6 does; a session cannot restart itself. For a foreground coordinator that is `/exit`, then `claude --resume <its session id>` from the project's root; RESET.md's "NEW session, never --resume" is for a reset only. After it the owner looks at the session list: two rows of one coordinator, TOOLKIT *Pause and resume*.
