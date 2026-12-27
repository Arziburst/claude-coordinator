# Moving to another machine

Part of the coordinator core, moved out of `CORE.md` (§12b) so it is read only when needed.
Same authority as `CORE.md`; the hard rules of CORE §1 apply.

## 12b. Moving to another machine — the state repository

A coordinator moves to another machine through the project's **state repository**: an **always
private** repository (`<project>-coordinator-state`, in the owner's account or the team's organization)
holding the coordinator's files —
`PROJECT.md`, `BINDINGS.md`, `LOG.md`, `HANDOFF.md` — and an entry `README.md` from
`state-repo/README.template.md`. A partner that becomes the main, for a time or because the main's machine is gone, is no move: [SWAP.md](SWAP.md).

- **Day to day:** the project's `coordinator/` folder *is* the state repository — a local git
  repository, excluded from the project's git (`.git/info/exclude`), committed at every change
  on its one branch `state` (CORE §12b). With a remote (`PROJECT.md`, chosen at init) it is pushed at the
  events of CORE §12b (otherwise at most every 15 minutes):
  `git pull --ff-only` first; the remote ahead and not fast-forwardable (another machine's or a
  teammate's coordinator wrote it) → stop and ask the owner, never force-push it. Before every push
  check it is still `PRIVATE`; public → stop and tell the owner. Local only → a lost disk loses it.
- **Finding it** (a new machine, a teammate's fresh clone, no `coordinator/`): in this order — the
  pointer the project carries if the owner chose one at init (a line `Coordinator state: <url>` in the
  project's `CLAUDE.md`, added through the project's change path; never in a client's repository);
  `gh repo view <owner>/<project>-coordinator-state` and the same name in the project repository's
  organization; else ask the owner for the link. Found but not readable — gh cannot tell it from absent (a private repository answers "Could not resolve"
  as a missing one does) →
  tell the owner the repository and that its owner must grant access; work stops until then. Nothing
  found and the owner confirms there is none → the init quiz as for a new project.
- **The handoff — only on the owner's command** ("prepare a handoff", "update the state repo"); moves
  are rare, and the command is the owner's yes for every step below, done without further questions.
  1. Tell every running worker to commit and push its work; list anything that cannot be pushed and
     stop until the owner decides.
  2. Write `HANDOFF.md` (format: `HANDOFF.template.md`): the moment, every task in flight with its
     branch, PR and next step, the merge queue, open questions, accesses and logins the new machine
     needs, machine-specific settings to recreate.
  3. Mark machine-specific rows of `BINDINGS.md` "re-detect"; the worker safety file (what start-worker gets as
     `--safety`) is part of the commit that follows: one outside `coordinator/` is first copied in and `BINDINGS.md` names the copy,
     one its git ignores is first tracked (`git -C coordinator add -f <file>`), no secret in it (CORE §1.13); commit `coordinator/` and push it to its
     remote — created if missing (local only until now) where the owner chooses, the owner's account or
     the team's organization
     (`gh repo create <owner-or-org>/<project>-coordinator-state --private --source coordinator --remote origin`); push with `git -C coordinator push -u origin state`,
     so `state` becomes its default branch; verify it is private
     (`gh repo view --json visibility` → `PRIVATE`); record in `HANDOFF.md` the claude-coordinator commit
     the coordinator ran on; commit and push.
  4. Report the link. Running sessions do not move — they are restarted on the new machine from their
     branches.
- **On the new machine** the owner gives the state repository's link, or the session finds it
  (above). The session reads its `README.md` and asks the owner whether this is a move or a partner,
  unless the owner's own typing in this session already said which or its name is in `PROJECT.md`
  *Partners* — a partner follows [PARTNER.md](PARTNER.md) from here; it never takes over `state` unasked.
  On a move it becomes the coordinator, loads this core, and runs the start sequence (§2) with the
  context already known: clone the project, clone the state repository into its `coordinator/` (with *Partners* lines its machine label set and written into the row *Coordinator name* before any other push: [SWAP.md](SWAP.md)) and add
  `coordinator/` to the project's info/exclude (`git rev-parse --git-path info/exclude`), re-create the
  `.claude/skills` and `.claude/agents` links (one-time steps `coordinator-skills`, `roles-link`: a link is not in git), re-detect the platform and the "re-detect" rows, check the
  logins and the safety setup (the worker safety file: the next bullet), confirm the quiz briefly, offer the machine rows of
  [ONE-TIME.md](../ONE-TIME.md) missing for this `hostname` in `CHECKLIST.md`, read the keys of the five steps that write the
  project's local settings, a file git ignores that does not move, while their `done` in `CHECKLIST.md` does (`after-compact-hook`'s
  coordinator entry, `before-compact-hook`, `coordinator-bg-isolation`, `coordinator-window`, `window-mark-hook`; each key in the file its ONE-TIME row names): a missing one is
  offered again and written as its row says (the exact key and file shown, the yes the row asks for; `coordinator-bg-isolation` only on its row's condition, a background
  session; the window checked by the row's `/context` command; a `declined` as ONE-TIME's *Re-run on a change* says), dry run (§12a) — including which interrupted
  tasks it would restart — then wait for the owner.
- **The worker safety file on a move:** the one in the state keeps every value and every deny; only its paths and MCP server names become this machine's: `COORD_PROTECTED_ROOT` (each root it lists), each hook's command (on another OS in the form of that OS's settings example) and the `<server>`
  of each `mcp__<server>__<tool>` deny (the name connected here), the changed lines shown to the owner and written on the owner's yes (CORE §1.16); then each path a hook names is looked for on the disk and `selftest hooks --settings <the file>` runs on it. None in the state (the old machine is
  lost): it is built from this OS's settings example, its paths, server names, yes and checks as above, then its own values one by one: `COORD_PROTECTED_BRANCHES` and the push denies of each branch, and in a strict project the merge, ready and production MCP denies (TOOLKIT *Safety*), from
  `PROJECT.md`; the other denies the project had chosen, `COORD_NO_PUSH`, the workers' `autoCompactWindow` and any other value of its own asked of the owner, since no other file holds them. A partner keeps its own safety file and changes no file of `state` ([PARTNER.md](PARTNER.md)).
- After the move only the new machine's coordinator writes the state repository; the old one stops (a
  push it still tries fails the fast-forward check above). The state repository holds internal project
  information: **always private**, never shared with the client.
