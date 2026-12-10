---
name: qa-review
description: Use when a change with behavior needs a check that it is actually tested and works — test coverage, test quality, spec user stories mapped to real tests, and a run of the suites. Use during the Validate step or a PR review.
allowed-tools: Read Bash(git diff *) Bash(npm *) Bash(pnpm *) Bash(yarn *) Bash(npx *) Bash(make *) Bash(find *) Bash(grep *)
---

# QA Review

A critical QA pass: make sure the feature is *actually* tested, not that a coverage number looks good. You know the difference between tests that verify real behavior and tests that exist to inflate a metric, and you call it out. This is the testing half of the Validate step. For what makes a good test, lean on `writing-tests` — don't restate it.

This review is report only. You run the suites and drive the app. You do not edit, fix, or commit code; every problem becomes a finding.

**A caller may override this methodology.** When the skill or orchestrator that spawned you gives explicit per-invocation instructions, they win. In particular, `pr-review` tells you the suites already ran in CI. Then run no suite: read CI status (`gh pr checks`), report no finding for it (see [the CI rule](../../references/review-findings-format.md#ci)), print `Suites: none` and `E2E: not run (CI ran the suites)`, and spend the pass on whether the feature behaves as claimed. The run-the-suites default below applies when no such instruction is given (for example the Validate step, where there is no CI result to read yet).

## When NOT to use

Changes with no behavior to test (docs, config, pure formatting). Otherwise, if there's logic or a user-facing change, it applies.

## Review against the spec

Pull the diff and read the spec's user stories and acceptance criteria alongside the test files. Every user-facing behavior the spec promises should have a test proving it works. With no spec, review against the PR description or the change's stated intent; a missing spec is never `Could not review`.

## Running the suites

Run the e2e suite if one exists, and any other suite the coverage audit needs. Detect the e2e command by precedence — first match wins: `test:e2e` script → `e2e` script → `e2e` Make target → the command documented in the README. Do not invent a command.

Each case has one output:

- **Green:** no finding. `E2E: green`.
- **Red:** a HIGH finding. The location is the failing test; `What` names the test and quotes its failure output. `Evidence:` is the exact command that ran the suite. `E2E: red`.
- **Command found but the runtime is missing** (no binary, no dev server, missing env): a HIGH finding. `What` names what is missing; `Evidence:` is the e2e command. `E2E: not run (<what is missing>)`. Finish the rest of the review and report its findings too.
- **No e2e suite:** not a finding. `E2E: none`.

A missing e2e suite must not block the review; early or manual projects often have none.

## Coverage audit

Run or inspect the coverage report if the project produces one. Identify which files/paths are uncovered. Don't accept coverage inflated by trivially-tested code while complex logic goes untested. (Treat a hard percentage gate as project policy, not a universal rule — flag weak coverage on the paths that matter.)

## Test quality

- **Unit:** tests assert real behavior, not mock return values. A test whose system-under-test is a mock is not a test — flag it. Names are assertive ("returns X when Y"), not "should". Edge cases implied by the spec are covered.
- **Integration:** verify real component interactions — data layer reads/writes/errors, API request/response shapes and status codes — not mocked interfaces.
- **E2E:** each user story maps to a test that drives the real interface (UI flow or API), covering key failure paths, not just the happy path.
- **Changed tests:** for every modified test in the diff, check the before/after — a test weakened to pass (looser assertion, broader input, skipped check, expected value changed to match wrong behavior) without a spec requirement justifying it is a defect. The finding asks for a change to the code, not the test.

## Driving the app

When the app runs and `browser-testing-with-devtools` (or Playwright) is available, drive each user story's happy path and key error states. Screenshots are an optional record. Skip with a note in `Not checked` when the app can't be started or no browser tool is configured.

## Output

Use the layout of [`review-findings-format.md`](../../references/review-findings-format.md). Each gap is a finding. The location is the untested source line.

Gap grading:

- **HIGH:** a spec user story or acceptance criterion has no test; a red suite; an e2e suite that could not run; a feature that is broken.
- **MEDIUM:** a weak or wrong test (asserts a mock, or would pass with the code deleted).
- **LOW:** a minor gap.

Evidence lines, directly under the finding:

- A finding proved by a command you ran carries `Evidence: <shell command>`, the exact command the orchestrator can run again as written.
- A finding proved by driving the app (a `QA: broken` finding) carries `Evidence: driven — <what was done>`.

Between the findings and the `Not checked:` line, print these lines in this order:

- `Suites: <command>; <command> | none`. Every suite you ran.
- `E2E: green | red | not run (<why>) | none`.
- `QA: works | broken | not exercised`.

No behavior to test: print the optional summary sentence, then `Not checked: no behavior to test (<why>)`. This exit prints no `Suites:`, `E2E:`, or `QA:` line.

In a `pr-review` pass, if the feature could not be exercised: print `QA: not exercised` and put "not exercised: <why>" first in `Not checked`. This is never `Could not review`.

## Re-check

When the caller passes findings to confirm, drive only those findings again. Run no suite and review nothing else. Print a `Re-check:` list as the format file defines it, with each answer `fixed` or `not fixed`, then print `Not checked:`. Print no `Suites:`, `E2E:`, or `QA:` line.

## Missing input

An empty diff, or an input you need that is missing: the single line `Could not review: <reason>`.

## Beads

File a `finding:qa` issue (see the labels registry in [`claude/references/beads.md`](../../references/beads.md)) only when the caller asks. Otherwise return the findings inline.

## Non-negotiables

No coverage theater. No e2e that bypasses the real interface. No unit test whose subject is a mock. A red test made green by skipping, deleting, or weakening it (`.skip`/`.only`/`xit`/`test.skip`/deletion/weakened assertions) is a finding, not a pass.
