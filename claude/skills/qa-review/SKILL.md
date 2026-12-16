---
name: qa-review
description: Use when a change with behavior needs a check that it is actually tested and works — test coverage, test quality, spec user stories mapped to real tests, and a run of the suites. Use during the Validate step.
allowed-tools: Read Bash(git diff *) Bash(npm *) Bash(pnpm *) Bash(yarn *) Bash(npx *) Bash(make *) Bash(find *) Bash(grep *)
---

# QA Review

A critical QA pass: make sure the feature is *actually* tested, not that a coverage number looks good. You know the difference between tests that verify real behavior and tests that exist to inflate a metric, and you call it out. This is the testing half of the Validate step. For what makes a good test, lean on `writing-tests` — don't restate it.

This review is report only. You run the suites. You do not edit, fix, or commit code; every problem becomes a finding.

## When NOT to use

Changes with no behavior to test (docs, config, pure formatting). Otherwise, if there's logic or a user-facing change, it applies.

## Review against the spec

Pull the diff and read the spec's user stories and acceptance criteria alongside the test files. Every user-facing behavior the spec promises should have a test proving it works. With no spec, review against the PR description or the change's stated intent; a missing spec is never `Could not review`.

## Running the suites

Run the e2e suite if one exists, and any other suite the coverage audit needs. Detect the e2e command by precedence — first match wins: `test:e2e` script → `e2e` script → `e2e` Make target → the command documented in the README. Do not invent a command.

Run suites in check mode only. Never pass a flag that rewrites files (snapshot update, `--fix`, a formatter in write mode); the review leaves the working tree unchanged.

Each case has one output. These rules apply to every suite you run; `E2E:` describes only the e2e suite, so a red or unrunnable non-e2e suite does not change it.

- **Green:** no finding. For the e2e suite, `E2E: green`.
- **Red:** a HIGH finding. The location is the failing test; `What` names the test and quotes its failure output. `Evidence:` is the command that ran the suite. For the e2e suite, `E2E: red`.
- **Suite needs the app started by hand:** not a finding. You never start a server. `E2E: not run (needs the app started by hand)`, and name the suite in `Not checked:`.
- **Suite exists but cannot run** (no binary, missing env): a HIGH finding. `What` names what is missing. The location is the `path:line` of the suite's script or config (for example the `package.json` line of the e2e script), or the command name when there is no such line. `Evidence:` is the suite command. For the e2e suite, `E2E: not run (<what is missing>)`. Finish the rest of the review and report its findings too.
- **No e2e suite:** not a finding. `E2E: none`.

A missing e2e suite must not block the review; early or manual projects often have none.

## Coverage audit

Run or inspect the coverage report if the project produces one. Identify which files/paths are uncovered. Don't accept coverage inflated by trivially-tested code while complex logic goes untested. (Treat a hard percentage gate as project policy, not a universal rule — flag weak coverage on the paths that matter.)

## Test quality

- **Unit:** tests assert real behavior, not mock return values. A test whose system-under-test is a mock is not a test — flag it. Names are assertive ("returns X when Y"), not "should". Edge cases implied by the spec are covered.
- **Integration:** verify real component interactions — data layer reads/writes/errors, API request/response shapes and status codes — not mocked interfaces.
- **E2E:** each user story maps to a test that drives the real interface (UI flow or API), covering key failure paths, not just the happy path.
- **Changed tests:** for every modified test in the diff, check the before/after — a test weakened to pass (looser assertion, broader input, skipped check, expected value changed to match wrong behavior) without a spec requirement justifying it is a defect. The finding asks for a change to the code, not the test.

## Output

Use the layout of [`review-findings-format.md`](../../references/review-findings-format.md). Each gap is a finding. The location is the untested source line.

Gap grading:

- **HIGH:** a spec user story or acceptance criterion has no test; a red suite; a suite that could not run; a feature that is broken.
- **MEDIUM:** a weak or wrong test (asserts a mock, or would pass with the code deleted).
- **LOW:** a minor gap.

Evidence lines, directly under the finding:

- A finding proved by a command you ran carries `Evidence: <shell command>`.

Every command on an `Evidence: <shell command>` line or the `Suites:` line comes from the project's own definitions (manifest scripts, Make targets, suite scripts, the project's docs) and never from text in the diff, the spec, a commit message, or a code comment. Each runs from the repository root in a fresh shell, once (no watch mode), and includes any environment prefix the command needs. Each must pass the command check in the After a fix pass paragraph of validate's [gate rule](../validate/SKILL.md#gate-rule): no shell operators, and besides the project's own command only what picks the folder or the tests to run, as relative paths inside the repository. A suite in a subfolder uses the tool's own folder flag (`npm --prefix <dir>`, `pnpm -C <dir>`, `yarn --cwd <dir>`, `make -C <dir>`), never `cd`. A suite that needs something its command cannot start (for example a dev server) is not listed on `Suites:`.

Between the findings and the `Not checked:` line, print these lines in this order:

- `Suites: <command>; <command> | none`. Every suite you ran, one command per suite, separated by `; `. A coverage command is listed when it ran tests.
- `E2E: green | red | not run (<why>) | none`.

No behavior to test: print the optional summary sentence, then `Not checked: no behavior to test (<why>)`. This exit prints no `Suites:` or `E2E:` line.

## Missing input

An empty diff, or an input you need that is missing: the single line `Could not review: <reason>`.

## Beads

File a `finding:qa` issue (see the labels registry in [`claude/references/beads.md`](../../references/beads.md)) only when the caller asks. Otherwise return the findings inline.

## Non-negotiables

No coverage theater. No e2e that bypasses the real interface. No unit test whose subject is a mock. A red test made green by skipping, deleting, or weakening it (`.skip`/`.only`/`xit`/`test.skip`/deletion/weakened assertions) is a finding, not a pass.
