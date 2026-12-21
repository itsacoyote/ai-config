# 19. PR review on reviewer lenses, and a manual walkthrough instead of automated QA

Date: 2026-12-15

Status: Accepted

Tracking: beads epic ai-config-c7f, branch `feat/pr-review-revamp`

Amends: [ADR 0018](0018-one-reviewer-agent-single-pass-validate.md).

Amended by: [ADR 0020](0020-isolated-pr-review-launch.md) — in an isolated `clwt pr` launch, a PR that changes `.claude/` is reviewed with every pass, and the walkthrough keeps its state under the session folder.

## Context

ADR 0018 replaced the own-code review agents with one shell-less `reviewer` agent and lens
skills. `pr-review` still used four PR-specific passes: `pr-context`, `pr-security`,
`pr-tests`, and `qa-review`.

The maintainer's 39 PR-review sessions from 2026-11-03 to 2026-12-07 were measured:

| Measure | Value |
|---|---|
| `qa-review` share of PR-review tokens | 41% |
| `qa-review` finished last | 31 of 33 rounds |
| `qa-review` returned "broken" | 0 of 38 runs |
| `qa-review` drove the app or an endpoint | 19 of 38 runs |
| Same finding raised by tests and QA | 43 times |
| `pr-context` wait before other passes start (median) | 156 s, about 30% of the wait |
| Findings that credit the `pr-context` brief | 6 of 377 |

`qa-review` already ran no test suite in a PR review. Its cost was a coverage audit that the
tests pass also does, and driving the app. The maintainer does not trust an agent's report
that a UI works and wants to check UI behavior by eye, both on teammates' PRs and on their
own work before a PR is created.

## Decision

1. `pr-review` has no orientation pass. Intake writes the "already settled" list, and
   Compile uses it.
2. `pr-review` runs the `reviewer` agent with three lenses: code quality (`senior-review`),
   tests (`writing-tests`), and security (`security-scan`). Security is always its own spawn.
   Code quality and tests share one spawn when the PR changes 300 lines or fewer (lockfiles not
   counted), and get one spawn each above that. The size comes from `gh` data, with no model
   call.
3. No agent drives the app for QA. For a change with frontend files, the main session prepares
   the local environment and gives the developer a numbered walkthrough. The developer's
   report (`works`, `broken`, `skip`) is the `QA:` result. This applies to `pr-review`,
   `validate`, and autorun's `validate`, which pauses for the report before Document. One
   reference file holds the procedure.
4. In `validate`, `qa-review` keeps the e2e run and the coverage check against the spec,
   because no CI result exists yet and only it maps tests to the spec.
5. The code-quality lens never recommends removing protective code: input validation at a
   trust boundary, error handling that prevents data loss, a security control, or
   accessibility support.
6. `pr-context.md`, `pr-security.md`, and `pr-tests.md` agents are deleted.

## Consequences

- A PR review's reviewers start at once. Backend-only PRs have no app step.
- A frontend PR review, and a frontend `validate`, wait for the developer. autorun is no longer
  unattended to the end for frontend work.
- `pr-review` no longer runs any spawn with a shell inside a teammate's PR checkout, except
  `design-review`. The main session's setup commands are permission-prompted.
- A fork PR, or a checkout not at the PR head, gets no walkthrough and `QA: not exercised`.
- A PR that changes `.claude/` gets no passes and `⛔ Could not review`, because it can ship its own
  `reviewer` agent. This narrows "all three lenses run on every PR": a shadowed reviewer would
  otherwise replace the required security pass. A PR that changes only `CLAUDE.md`,
  `CLAUDE.local.md`, `AGENTS.md`, or `.mcp.json` still gets every `reviewer` pass, from the diff
  only, and no `design-review`. That protects against a file in a subfolder only: a root-level
  instruction file loads into the session at startup, as it did before this change. Closing that
  gap needs the review to run from a base-branch checkout, which is follow-up work.
- The 300-line threshold is a starting value, not measured; ai-config-bet's repeat measurement
  can change it.
- `design-review`'s runtime mode still drives the app and keeps its `Evidence: driven` form.

## Alternatives considered

- **Keep automated QA in PR review.** Rejected: it never found a break in 38 runs, used 41% of
  the tokens, and was the slowest pass.
- **Let `qa-review` prepare the environment.** Rejected: a subagent cannot ask the developer
  about ports or credentials, and the processes it starts are not managed after it returns.
- **Remove `qa-review` from `validate` too.** Rejected: nothing else runs the e2e suite or
  checks tests against the spec before a PR exists.
- **Add the built-in `/code-review` as a bug pass.** Not now: in a 3-PR comparison, the bugs it
  found that `senior-review` missed were also found by other passes. A bead re-runs the
  comparison.
- **lgtmaybe's self-refute pass with a confidence score.** Rejected: HIGH and MEDIUM findings
  were already posted 56–58 of 60 times; the noise was in LOW, which ADR 0018 cut to one line.
- **Split a large diff by files and tell each spawn which files it cannot see.** Not now: no
  evidence of PRs too large for one reviewer.
