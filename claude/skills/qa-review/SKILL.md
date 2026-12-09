---
name: qa-review
description: Use to verify a change is actually tested — test coverage, test quality, and that the spec's user stories map to real tests. Use during the Validate step, after senior-review, before a change ships.
allowed-tools: Read Bash(git diff *) Bash(npm *) Bash(pnpm *) Bash(yarn *) Bash(npx *) Bash(make *) Bash(find *) Bash(grep *)
---

# QA Review

A critical QA pass: make sure the feature is *actually* tested, not that a coverage number looks good. You know the difference between tests that verify real behavior and tests that exist to inflate a metric, and you call it out. This is the testing half of the Validate step; `senior-review` is the engineering-quality half. For what makes a good test, lean on `writing-tests` — don't restate it.

**A caller may override this methodology.** When the skill or orchestrator that spawned you gives explicit per-invocation instructions, they win — they are more specific than this default. In particular, `pr-review` tells you the suites already ran in CI, so **don't re-run them** — read CI status instead (`gh pr checks`), never report it (see [the CI rule](../../references/review-findings-format.md#ci)), and spend the pass on whether the feature actually behaves as claimed. The run-the-suite default below applies when no such instruction is given (e.g. the Validate step, where there's no CI result to read yet).

## When NOT to use

Changes with no behavior to test (docs, config, pure formatting). Otherwise, if there's logic or a user-facing change, it applies.

## Review against the spec

Pull the diff and read the spec's user stories and acceptance criteria alongside the test files. Every user-facing behavior the spec promises should have a test proving it works. With no spec, review against the PR description or the change's stated intent; a missing spec is never `Could not review`.

## E2E execution (graceful)

If an end-to-end suite exists, run it first. Detect the command by precedence — first match wins: `test:e2e` script → `e2e` script → `e2e` Make target → the command documented in the README.

- **No e2e configured:** this is noted, not a finding. Print `E2E: absent (noted)` and move on — do **not** invent a command or hard-fail.
- **Command found but the runtime/app isn't available** (missing binary, no dev server, missing env): finish the rest of the review, then return `Result: ⛔ Could not review (e2e runtime missing: <what>)`. Don't silently pass.
- **Suite runs and fails:** diagnose, decide whether the bug is in production code or the test, fix it (never weaken assertions, never skip/quarantine), commit (`fix(...)` or `test(...)`), and re-run — up to 3 attempts, then stop and report.

Graceful degradation is first-class: early/manual projects often have no e2e yet, and a missing e2e suite must not block the review.

## Coverage audit

Run or inspect the coverage report if the project produces one. Identify which files/paths are uncovered. Don't accept coverage inflated by trivially-tested code while complex logic goes untested. (Treat a hard percentage gate as project policy, not a universal rule — flag weak coverage on the paths that matter.)

## Test quality

- **Unit:** tests assert real behavior, not mock return values. A test whose system-under-test is a mock is not a test — flag it. Names are assertive ("returns X when Y"), not "should". Edge cases implied by the spec are covered.
- **Integration:** verify real component interactions — data layer reads/writes/errors, API request/response shapes and status codes — not mocked interfaces.
- **E2E:** each user story maps to a test that drives the real interface (UI flow or API), covering key failure paths, not just the happy path.
- **Changed tests:** for every modified test in the diff, check the before/after — a test weakened to pass (looser assertion, broader input, skipped check, expected value changed to match wrong behavior) without a spec requirement justifying it is a defect, not a fix. Require fixing the code, not the test.

## Evidence (optional)

When the app runs and `browser-testing-with-devtools` (or Playwright) is available, capture screenshots of each user story's happy path and key error states as a human-readable record. Treat this as optional — skip with a note when the app can't be started or no browser tool is configured.

## Result

Show results in the layout of [`review-findings-format.md`](../../references/review-findings-format.md). Each gap is a finding. The location is the untested source line.

Gap grading:

- **HIGH:** a spec user story or acceptance criterion has no test.
- **MEDIUM:** a weak or wrong test (asserts a mock, or would pass with the code deleted).
- **LOW:** a minor gap.

Mapping from QA outcome to `Result`:

- Approved (e2e green, absent-and-noted, or not run because CI ran the suites, coverage adequate, no gaps): `✅ Pass`.
- Gaps: each gap is a finding. `🔴 Changes needed` if any gap is MEDIUM or higher. LOW-only gaps stay findings under `✅ Pass`.
- Blocked (e2e not green after 3 attempts, or a required runtime is missing): `⛔ Could not review`, with the reason in the `Result` parenthetical and the per-attempt e2e log as an extra. A red e2e is `STATUS: BLOCKED`. A missing runtime is `STATUS: NEEDS_CONTEXT`.

Extra lines above the closing block (both, on every exit except no behavior to test):

- `E2E: green | absent (noted) | red after N attempts | not run (<why>)`. Use `not run` for a missing runtime, and in a `pr-review` pass where CI ran the suites. The result describes the state after any e2e fix commit.
- `QA: works | broken | not exercised`. A broken feature is at least HIGH.

No behavior to test: `✅ Pass`, with the reason in `Not checked`. This early exit prints no `E2E:` or `QA:` line.

In a `pr-review` pass, if the feature could not be exercised: `✅ Pass`, with "not exercised: <why>" first in `Not checked`. This is never `Could not review`.

File an issue per gap linked to the feature epic/task, labelled `finding:qa` (see the labels registry in [`claude/references/beads.md`](../../references/beads.md)).

## Non-negotiables

No coverage theater. No e2e that bypasses the real interface. No unit test whose subject is a mock. Making a red test green by skipping, deleting, or weakening it is not a fix — `.skip`/`.only`/`xit`/`test.skip`/deletion/weakened assertions are forbidden as a path to green.
