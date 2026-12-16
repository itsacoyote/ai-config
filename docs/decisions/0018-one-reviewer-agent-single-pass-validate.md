# 18. One shell-less reviewer agent with lenses, and a single-pass validate

Date: 2026-12-09

Status: Accepted

Amended by: [ADR 0019](0019-pr-review-lenses-and-manual-walkthrough.md) — pr-review runs the reviewer with code-quality, tests, and security lenses; drops pr-context, pr-security, pr-tests, and automated QA driving.

Tracking: beads epic for branch `feat/cleanup`

Supersedes: [ADR 0015](0015-vendor-ponytail-review.md), [ADR 0017](0017-gates-decide-from-findings.md).
Amends: [ADR 0016](0016-shared-review-findings-format.md).

## Context

The review stack grew one reviewer at a time. By 2026-12-09 it had nine review agents, a
228-line findings format, and three places that review the same code: after each task, at
validate in four serial rounds, and again in PR review.

Anthropic's "Unhobbling agent harnesses" (2026-12-08) names the patterns that newer models no
longer need and that now add cost: pre-defined specialist sub-agent roles, intermediate
review steps, and fixed step order where order does not matter. It says to keep one check on
the finished work with limited retries, required approvals, and tools that enforce a boundary.

The maintainer's own session transcripts for the previous 30 days were measured (36 autorun
sessions, 39 PR-review sessions):

| Measure | Value |
|---|---|
| Share of autorun subagent tokens spent on review | 54% (validate 25%, per-task 19%, plan-review 9.5%) |
| Default per-task pass (`efficiency-review`), runs with a HIGH or CRITICAL finding | 0 of 109 |
| `security-scan` runs that returned "changes needed" (per-task and validate) | 0 of 64 |
| Senior re-reviews that only confirmed the fix | 28 of 35 |
| Senior re-reviews asking for more, where the fix caused the new problem | at least 5 of 7 |
| Runs where code changed after the last senior review, with no senior re-run | 18 of 40 |
| Senior validate rounds finished within 2 fix loops | 39 of 40 |
| `senior-review` and `ponytail-review` on the same 5 scopes (low confidence) | senior 30 findings (6 MEDIUM); ponytail 9 (all LOW), 4 unique |
| Reviewer runs that returned `NEEDS_CONTEXT` or `BLOCKED` | 0 of about 700 |
| PR-review findings posted, by severity | HIGH/MEDIUM 56–58 of 60; LOW about 95 of 156; INFO 7–9 of 53 |
| `plan-review` first reviews with a HIGH finding | 27 of 40 |
| Built-in `/code-review` on 3 past pull requests, against the 11 non-test comments posted on them (one run each, low confidence) | built-in reported 5; `senior-review` had raised 9 |

Separately, a tracked defect showed that `Bash(...)` patterns in an agent's `tools:` line do
not restrict commands: a reviewer with a read-only pattern list ran `git checkout` in the
developer's worktree. A reviewer that has the shell is not read-only.

The maintainer's stated goals for the cleanup: lower cost, fewer findings to read, less to
maintain. Missing real bugs was not named as a current problem.

## Decision

- **One `reviewer` agent.** Its tools are `Read`, `Grep`, and `Glob` only. The caller passes
  a lens (the path of a skill file), a file holding the diff and its commit messages, and the
  spec when there is one. The agent cannot run a command.
- **Two lenses in this change.** Code quality is the `senior-review` skill. Security is the
  `security-scan` skill, always as its own spawn. The agents `senior-review`,
  `efficiency-review`, `ponytail-review`, and `security-scan` are deleted. `pr-review` runs
  its senior pass through `reviewer` with the code-quality lens and drops its ponytail pass.
  The lens skills take the change from the caller's file and name no command to run.
- **One script writes the review input file.** `claude/references/review-input.sh` writes the
  file the reviewer reads (range, head commit id, uncommitted-changes flag, changed files,
  commit messages, diff) and, given a beads id, the spec file. No caller writes it by hand.
- **Ponytail and efficiency-review are removed as passes.** `senior-review` takes over three
  rules from ponytail, written in this repo's own words (read the callers of changed code,
  state the assumed load, a concrete failing case for every correctness finding, and the exact code for every other finding), and the
  simplification criteria from `efficiency-review`. The vendored skill and its notice are
  deleted.
- **Validate is one pass.** After the mechanical checks: one parallel spawn (code quality,
  security, `qa-review`, and `design-review` when frontend files changed), one merged list,
  one fix pass, then the checks and suites again and one re-check by a fresh `reviewer` that
  confirms each fix and reviews the fix commits. A second fix pass gets the same re-check.
  At most two fix passes; then validate stops, files the remaining findings, and reports.
  In the end-of-run validate both lenses run in the re-check whenever the fix pass made
  commits; a per-task review runs the code-quality lens only.
- **A finding proven by a command carries an `Evidence:` line.** It is confirmed by running
  the command again in the fix pass, not by the reviewer, which has no shell, when `qa-review`
  reported it and the command is a project-defined check with no shell operators; otherwise
  the reviewer confirms the fix. A finding proven
  by driving the app is confirmed by spawning the reporting agent again with only those
  findings.
- **`design-review` runs in static mode in validate.** See the trade-offs.
- **`qa-review` reports only.** It runs the suites; a failing suite is a finding. The
  orchestrator applies every fix.
- **Per-task review in autorun is for risk-labelled tasks only.** No default per-task pass
  and no per-task security scan. The `security-sensitive` label is passed to validate's
  security lens as a focus hint. Validate's beads-based security backstop is removed.
- **The findings format shrinks.** Severities are CRITICAL, HIGH, MEDIUM, LOW. A LOW finding
  is one line and never blocks. Agents print findings and a `Not checked:` line; they print
  no `Result`, `Blocking`, `Not blocking`, or `STATUS` line. The orchestrator writes the one
  result line the developer reads, from the severities. A finding with a missing or unknown
  severity counts as MEDIUM, so it blocks.

## Consequences

### Positive

- An ordinary task gets no per-task review spawn, and validate's reviewers run at the same
  time instead of in four rounds.
- An agent cannot print a result that disagrees with its findings, so the mismatch check of
  ADR 0017 and the overrule rules for lean findings are deleted.
- Every fix is reviewed once, including fixes made for the security, design, and QA findings.
- The code-quality and security reviewers cannot change the checkout.
- Review agent files go from nine to six (four deleted, one added) and two skills are
  deleted; one place to change a reviewer's posture.

### Negative / trade-offs

- A problem in an ordinary task is found at validate, after later tasks were built on it.
- The reviewer cannot run `git log` or `git show`; it sees only the history the caller puts
  in the diff file.
- One merged pass may give each lens less attention than a dedicated agent did. The
  transcript data does not measure this; the same measurement is to be repeated after the
  change.
- The developer no longer sees a per-agent result line, only the orchestrator's.
- No upstream to take ponytail updates from.
- A project that ships its own `.claude/agents/reviewer.md` replaces the shell-less agent,
  because a project agent outranks a personal one.
- After merge, the new agent needs `link.sh` and a session restart. Until then the four
  deleted agents are dangling links and open sessions keep the old agent list.
- The Codex and Pi `pr-review` skill keeps its own severity list. Harness trees are never
  synced (ADR 0006).
- Validate runs `design-review` in static mode by default, because `qa-review` may drive the
  app in the same parallel spawn and only one agent can. A runtime design review is opt-in
  at launch and runs after `qa-review` returns.
- The measurement covers one developer and 30 days. The senior-versus-ponytail comparison
  rests on five scopes.

## Alternatives considered

- **A small fixed set of agents (code, security, QA, design).** Simpler to reason about, but
  the session cannot split a large diff or combine lenses on a small one.
- **Keep one agent per lens and remove only the duplicates.** Smallest change; keeps the
  duplicated findings between passes and most of the format rules that reconcile them.
- **Keep the shell for reviewers and enforce read-only with a hook.** Keeps history lookups,
  but the limit stays unenforced until the hook exists, and the hook is registered by hand.
- **Keep serial rounds with a lower retry cap.** Does not close the gap where late fixes are
  never seen by the code-quality reviewer.
- **Replace the code-quality lens with the built-in `/code-review`.** Compared on three
  past pull requests from another repository, at the reviewed commit. The built-in reported
  2 to 4 behavior bugs per pull request, each with a failing case, including 2 that
  `senior-review` had missed. It reported no duplication, naming, comment-rule, or
  documentation findings, which were 5 of the 11 non-test comments posted, and it takes no
  spec. The two sides ran on different models, so the bug-finding difference is not
  assigned to the recipe.
- **Keep the agent-written closing block.** Keeps a line that can contradict the findings and
  the rules needed to correct it.
