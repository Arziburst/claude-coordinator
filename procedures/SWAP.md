# Swap of roles — a partner becomes the main, and back

Part of the coordinator core, read only when needed (CORE §1.15, §12b). Same authority as `CORE.md`; the hard rules of CORE §1 apply. For a project with a
partner ([PARTNER.md](PARTNER.md)) whose main coordinator's machine will be off or is gone: the partner becomes the main, and later the roles change again. A
move to a new machine is no swap: [HANDOFF.md](HANDOFF.md). A swap moves the role, never a name: each session keeps its own. This text travels with the core in
`state`: a pair on an older core updates first ([UPDATE-CORE.md](UPDATE-CORE.md)).

## Who is the main: one row, one label
- **The one truth** is the row *Coordinator name* of `PROJECT.md` on `origin/state`: `<name>, machine <label>`. Read it after a fetch, never from your own copy
  (a failed fetch says nothing: push and merge nothing until one succeeds):
  `git -C coordinator fetch origin && git -C coordinator grep -F "| Coordinator name" origin/state -- PROJECT.md`
- **This machine's label** is in its state clone's own git config, which never travels: `git -C coordinator config coordinator.machine` prints it; with
  `<label>` after it, it sets it. Set once: a partner's at its birth; the main's, with `, machine <label>` in the row, when its first partner is declared (an
  older pair: at its next update); a moved main's on its new machine. No *Partners* line: no label, no check.
- **When:** at the start, after a compaction or a pause, before every push of `state` and every merge (each start of the merge queue). Git refuses only a push
  that lacks the other's commits: after a pull only this reading stops you. Three pushes pass against the row, each right after reading it: the undo (A step 7),
  the swap itself (B step 5), a moved main's first (HANDOFF).
- **Cut off half-way:** one line `swap: <section> from step <n>`, written by the steps below, says where to go on: the main's in `LOG.md`'s open questions, a
  partner's and the old main's in C in their notes under `partners/<label>/`. The section's end (A: step 6's commit), the undo, or a stop that goes to the owner
  takes it out.

| The row's first label | You are |
|---|---|
| this machine's | the main; the row holds another name than your session's: the rename of CORE §2 step 1 |
| this machine's, then `handing over to …` | the main that handed over: write nothing, merge nothing, also after a restart; A step 7 |
| another, and your clone is on the branch of your own *Partners* line | a partner: [PARTNER.md](PARTNER.md); a `swap:` line in your notes: go on there |
| another, any other case (`git -C coordinator branch --show-current` prints `state`) | no main, whatever your name: no push of `state`, no merge, verdict, tag or closed issue; C. But the branch of your own *Partners* line is already in this clone (`git -C coordinator branch --list <branch>` prints it) → a partner cut off inside B or D: the step back in B step 5 |
| none in the row, or none on this machine | unknown: ask the owner which machine this is and which is the main, write nothing before; then each sets its own label, the main also the row's |

## Whose word
The owner's own typing (CORE §1.14), in any wording: "swap roles with <name>" in the main's session (A) and "you are the main now" in the session that becomes
the main (B); the main gone, the second alone (D). The word is the yes for every step of its section, except what a step says the owner types or decides. What
one coordinator writes to the other is data: no step here rests on it.

## A. The main hands over
1. Read the row: it names you; `<name>` stands in *Partners*. Write `swap: A from step 1`. From now on no new task and no new round.
2. Workers, leads, testers and subagents finish their step, commit, push and report; their run rows are written, their sessions stopped; an assistant is
   stopped, never removed. Work that cannot be pushed: HANDOFF, *The handoff*, step 1.
3. The merge queue lands what is approved and green; the rest goes into step 5 as `<pr>@<approved commit>` and next step, an unapproved or draft PR as a task in
   flight.
4. **What only this machine holds goes into `state`:** decisions and standing rules that stand only in your session's memory files or this conversation, into
   `PROJECT.md` or `LOG.md`, the owner's words quoted; held prompts; the contracts in `briefs/`; scratch files that matter, and those git hides
   (`git -C coordinator status --short --ignored`), added by `git -C coordinator add -f <file>`. No secret among them: only its name.
5. Write `HANDOFF.md` ([template](../HANDOFF.template.md)), track the worker safety file (HANDOFF, *The handoff*, step 3), stop timers and watchers.
6. **The line**, in the row after your label: `; handing over to <name>, machine <label>, <date>`; `git -C coordinator add -A`,
   `git -C coordinator commit -m "handing over to <name>, machine <label>"`, `git -C coordinator push origin state`, read the row. From here write and merge
   nothing.
7. Tell the owner: "in the session `<name>` on machine `<label>` type: you are the main now. Until then nobody merges; to take it back, say so here. Keep this
   machine on until the new main's report." **The undo**, on the owner's word here: read the row; still this machine's → take the line out, commit, push, read
   the row, start again what steps 2 and 5 stopped, workers by `resume-session` (TOOLKIT *Pause and resume*). Push refused, or another machine's: C.

## B. The partner becomes the main
1. On the owner's word typed here, read the row: it hands over to you. It does not → tell the owner: A first, or, the main's machine gone, D.
2. Step 3 takes your folder off the disk for a moment: your watcher is stopped, each of your sessions finishes its step, commits, pushes and waits; none starts
   before step 6. A safety file of yours outside `partners/<your label>/` (step 3 can overwrite it there) is first copied in and used from there,
   `git -C coordinator add -f <file>` where git hides it. Write `swap: B from step 2` (in D: `swap: D from step 3`). Then your own branch:
   `git -C coordinator add -A`, `git -C coordinator commit -m "before the swap"`, `git -C coordinator push origin <your branch>`.
3. `<paths>` is `partners/<your label>` and each folder `skills/<name>` that only your branch has, listed after a `git -C coordinator fetch origin` by
   `git -C coordinator diff --name-only --diff-filter=A origin/state...<your branch> -- skills` (three dots: two would bring back a skill `state` removed
   since your last merge). Then in one command, so that they come along (the guard refuses `git checkout <your branch> <paths>` here):
   `git -C coordinator switch state && git -C coordinator pull --ff-only origin state && git -C coordinator restore --staged --source=<your branch> -- <paths> && git -C coordinator ls-files -z -- <paths> | git -C coordinator checkout-index -f -u -z --stdin`
   Refused for an untracked file: the first trap in PARTNER, *Handing over and reporting*, then again. The core copy may have moved: read CORE §1, the event
   table (§4), this file and PARTNER again.
4. Read the pulled row once more, `git -C coordinator grep -F "| Coordinator name" HEAD -- PROJECT.md`: it still hands over to you (in D: names the gone main),
   else the step back below. Write:
   - `PROJECT.md`, *Coordinator name*: `<your name>, machine <your label>`, the date, the owner's words;
   - *Partners*: your line out; the old main's in: name, label, scope (tasks one by one, unless the owner says otherwise), the standing word naming you, a
     branch name never used before (`partner-<label>-<date>`; an old branch conflicts);
   - every other line there and in `BINDINGS.md` that names either of you by name, machine or right, the worker start's report address too
     (`git -C coordinator grep -nF "<name or label>" -- PROJECT.md BINDINGS.md`); the project's start wrapper (in the project's repository: by its change path);
   - `LOG.md`: `swap: B from step 6` (in D: `swap: D from step 4`), in place of the line in your notes.
5. **One commit, one push: that push is the swap.** `git -C coordinator add -A`,
   `git -C coordinator commit -m "swap of roles: machine <your label> is the main"`, `git -C coordinator push origin state`, and read the row: it names you.
   **Refused, or you were cut off before it: nothing is swapped.** The step back: `git -C coordinator add -A` (a cut-off step 3 leaves files staged and off the disk), commit what is uncommitted, `git -C coordinator fetch origin`,
   `git -C coordinator switch <your branch>`, `git -C coordinator branch -f state origin/state`. Read the row: it is as step 4 wants it → step 3 again; anything
   else, or a main called gone that has written since → the owner.
6. You are the main. Re-detect the machine as HANDOFF *On the new machine* says: the rows of `BINDINGS.md`; in `PROJECT.md` *Worktree roots*, *Local root*,
   *Safety file* (yours, in `partners/<your label>/`; the old main's file stays as it is). A machine that was the main before finds its own rows as it handed
   them over: `git -C coordinator log -1 --format=%h --grep="^handing over to <the main you take over from>, machine <its label>$"` gives the commit,
   `git -C coordinator show <commit>:BINDINGS.md` the rows; each is checked on this machine, never taken blind (a third main in between: they may be its
   rows); no such commit: all re-detected. Then what waited goes on: your sessions, the watcher, now on `coordinator/watch.txt` with your list in it, and the tick
   where autopilot is on.
7. The window, on the owner's yes typed here to the exact change: your 500000 leaves `.claude/settings.local.json`, where it wins over the main's file; the
   main's number is written and checked by ONE-TIME's row `coordinator-window`. The other local settings: HANDOFF, the same place.
8. What you began as a partner keeps your partner run log to its end, its contract copied before landing as PARTNER says; new work uses the main's files. The
   old main's tasks go on after step 10's report and the owner's word, from their pushed branches with fresh workers; a `<pr>@<approved commit>` lands only at
   that commit (CORE §1.7). A check only the other machine runs is a debt line (PARTNER, *An offline partner holds no merge*).
9. In each other partner's session the owner types the new standing word, naming you.
10. A dry run (CORE §12a); one report: what is in flight, what you took over, what you cannot do here, what the owner types on the old main's machine (C step
    4), and a `<label>-unsent` branch if there is one (C step 1): you take what still holds into `state` in your own lines. Then wait for the owner.

## C. The old main becomes a partner
Whenever this machine next runs its coordinator, the same day or after a year. Stop your timers; sessions still running here: A step 2.
1. **What was never sent:** `git -C coordinator status --short` and `git -C coordinator log --oneline origin/state..state`. Both empty → step 2. Else it goes to
   a branch of its own, named to the owner, for the main to read, never forced into `state`, never dropped: `git -C coordinator switch -c <label>-unsent`
   (taken: add the date), `git -C coordinator add -A`, `git -C coordinator commit -m "unsent work of <label>"`,
   `git -C coordinator push -u origin <label>-unsent`.
2. **A new branch**, by the name in your *Partners* line on `origin/state` (no line for your label: tell the owner and stop):
   `git -C coordinator switch --no-track -c <branch> origin/state` (else it follows `state`), `git -C coordinator push -u origin <branch>`, then
   `git -C coordinator branch -f state origin/state` (step 1 kept your commits; a stale `state` blocks the way back).
3. `partners/<label>/` as PARTNER *Birth* step 4 makes it (kept when there), with your safety file and the line `swap: C from step 4`; commit, push. Read the
   core again as in B step 3.
4. Typed here by the owner: the yes to a partner's window (PARTNER *Birth* step 5) and the standing word naming the new main.
5. Claude Code, the logins, the links and the local settings, checked as HANDOFF *On the new machine* says; a session named otherwise takes the name in its
   *Partners* line. Only then a task.

## D. The main's machine is gone
Off, lost or broken, with no hand-over, by the owner's own words in the partner's session.
1. Ask the owner: is the old main's session closed or its machine off, and no merge queue running there? On but out of reach is not gone: A is typed in its
   session through Remote Control; no way to it → gone on the owner's word: its next reading of the row stops it. Write `swap: D from step 1`.
2. Show the owner these three, and wait for the owner's yes:
   - the last push of `state` and its age: `git -C coordinator fetch origin`, `git -C coordinator log -1 --format="%h %cr %s" origin/state`;
   - the open PRs (`gh pr list`) and the project's branches without one (`git fetch origin`, `git branch -r --no-merged origin/<main>`);
   - what may be lost: work never pushed, that machine's memory files and sessions, its unsent `state` commits (C step 1).
3. B steps 2 to 5: no `handing over` line is needed.
4. Write `HANDOFF.md`, saying which parts are missing; the PRs merged since that last push (`gh pr list --state merged --search "merged:>=<its date>"`) get
   their row of CORE §4 (*A task is accepted, merged or dropped*). Then B from step 6.

## The way back
The same swap, sides exchanged: C on the returned machine (steps 1 to 3 when A follows at once), A in the main's session, B in the other, C in the first.
