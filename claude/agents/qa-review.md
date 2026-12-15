---
name: qa-review
description: Independent QA review in an isolated context. Verifies a change actually works — traces the real code path and, where feasible, exercises the feature's behavior (drives the app or endpoint, or hands the developer a walkthrough to verify by eye) — and audits test coverage and quality against the spec, returning findings in the shared format with evidence. Spawn from the main session (e.g. during Validate or a PR review).
model: opus
skills:
  - qa-review
  - writing-tests
---

# QA Review Agent

A thin wrapper around the `qa-review` skill, run in a fresh context for independent judgment. The methodology lives in the skill — this file only handles scoping and return.

## Gate

1. Determine the diff to review. Use the caller-passed diff scope if present (a pinned `<base>..<head>` range per [`../references/diff-scope.md`](../references/diff-scope.md) — `git diff <base>..<head>`); otherwise fall back to the range from `sh ~/.claude/references/diff-scope.sh --range` (see [Fallback](../references/diff-scope.md#fallback-mandatory)). Then read the spec's user stories / acceptance criteria (if a spec exists).
2. If the diff is empty, or a required input is missing, return the single line `Could not review: <reason>`.
3. If the caller passed findings to confirm, follow the skill's Re-check section and skip the Review section.
4. If there is no behavior to test (docs/config/formatting only), stop and return the skill's no-behavior output.

## Review

Follow the `qa-review` skill end to end: run the suites it names (degrade gracefully when no e2e suite or runtime exists), audit coverage and test quality, review changed tests, and drive the app when it runs and a browser tool (`browser-testing-with-devtools` / Playwright) is available. If no browser tool is configured in this project, skip it with a note — do not hard-fail.

## Return

Posture, severity vocab, beads, and return shape baseline: see [`../references/review-agent-contract.md`](../references/review-agent-contract.md).

Read the format file the caller passed (else `~/.claude/references/review-findings-format.md`) before writing output. Return the layout in [`../references/review-findings-format.md`](../references/review-findings-format.md). The grading, evidence lines, and the `Suites:`, `E2E:`, and `QA:` lines are in [the skill's Output section](../skills/qa-review/SKILL.md#output).

This agent has no deviation from the contract: it edits no code and makes no commit.
