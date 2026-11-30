---
id: st1.<n>
title: Self-test - two files
intent: >
  Prove that workers and a verifier run on this machine: two small changes, one worker each,
  land together on one integration branch, which the coordinator merges into the test's base.
inputs:
  - README.md
outputs:
  - the branch selftest/<c>/st1.<n> from selftest/<c>/st1, with the worker's one file
acceptance:
  - criterion: a.txt holds the single line "a"
    check: oracle
    how: git show selftest/<c>/st1.1:a.txt prints a
  - criterion: b.txt holds the single line "b"
    check: oracle
    how: git show selftest/<c>/st1.2:b.txt prints b
tests_first: no — the oracles are git show checks of two one-line files
non_goals:
  - no changes beyond this contract's acceptance, its diagnostics and its tests
  - do not weaken or loosen tests, timeouts or tolerances
do_not_decide: []
budget:
  model: haiku
  effort: low
  escalate_to: sonnet
  cost: 0.05
touches: [a.txt, b.txt]
---
The coordinator's self-test (procedures/SELFTEST.md); <c> (the core commit under test) and <n> (the
worker: 1 or 2) are filled in by the coordinator. Each worker does one criterion only: st1.1 a.txt,
st1.2 b.txt; the other is the other worker's. No PR: push the branch where there is a remote. End with
the report phrase "selftest st1.<n> done". The commit message is exactly "selftest: st1.<n>" — never
the project's own message format or an issue number from its history.
