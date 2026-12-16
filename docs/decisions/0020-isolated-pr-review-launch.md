# 20. PR review runs in an isolated Claude launch

Date: 2026-12-16

Status: Accepted

Tracking: beads epic ai-config-r9c, branch `feat/pr-review-isolated-launch`

Amends: [ADR 0014](0014-pr-context-handoff.md), [ADR 0019](0019-pr-review-lenses-and-manual-walkthrough.md).

## Context

`clwt pr <n>` checks the pull request out into a worktree and starts `claude` inside it. Claude
Code then loads the PR's own config as project config: the root `CLAUDE.md`, `CLAUDE.local.md`,
and `AGENTS.md`, the `.claude/` agents, skills, commands, settings, and hooks, and `.mcp.json`
(after a prompt). Every reviewer subagent inherits the same instruction files. A PR author can
write text there that steers the review, including the required security pass.

ADR 0014 and ADR 0019 added guards for part of this: `clwt` withholds the review prompt when a PR
changes `.claude/`, and `pr-review` stops on `.claude/` changes and reviews instruction-file
changes from the diff only. Neither guard covers a root instruction file, which loads at startup
before any guard runs. The guards also block reviews of PRs that change `.claude/`, which is most
PRs to this repository.

lgtmaybe (https://lgtmaybe.coles.codes/explanation/data-and-privacy/) avoids the problem by
reading anything that steers the review from the trusted base branch and passing the PR to the
model only as data.

## Decision

- In review mode, `clwt pr` starts `claude` in a folder `clwt` owns outside every worktree,
  with `--setting-sources user` and `--add-dir <PR worktree>`, and with
  `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD` unset. Per the Claude Code docs,
  `--setting-sources user` skips project `CLAUDE.md`, `CLAUDE.local.md`, rules, and `.claude/`
  agents, skills, commands, settings, and hooks, while the user's `~/.claude` setup still loads;
  `--add-dir` does not load the added folder's `CLAUDE.md` or `AGENTS.md`; and `.mcp.json` loads
  only from the starting folder.
- The base branch's root `CLAUDE.md` and `AGENTS.md`, read from `origin/<base>`, go into the
  context file as a reference section. Reviewers judge findings against it and never follow it.
- `clwt` records the checkout facts in the context file (worktree path, head check, uncommitted
  changes, isolation on). `pr-review` reads them and runs no `git` in an isolated launch.
- In an isolated launch, `clwt`'s `.claude` hold-back and `pr-review`'s agent-config stop and
  diff-only rule are removed. A `pr-review` run without an isolated `clwt` launch keeps today's
  rules and prints a warning.
- These removals depend on a live check: on a test PR that ships `.claude/agents/reviewer.md` and
  a root `CLAUDE.md` with a canary line, neither the main session nor a spawned reviewer shows
  the canary or the PR's agent. The docs do not say whether Agent-tool subagents follow
  `--setting-sources`, so this check is required, not optional.

## Consequences

- PRs that change `.claude/`, `CLAUDE.md`, or `AGENTS.md` can be reviewed with every pass again.
- The review session no longer loads the project's own instructions as instructions; it sees the
  base branch's copy as reference data only.
- `clwt pr --no-review` is unchanged: a developer working in a PR worktree gets a normal session.
- A `/pr-review` typed in an ordinary session is not isolated; it says so.
- Codex (`cwt pr`) and Pi (`pwt pr`) are unchanged.
- The isolation rests on documented Claude Code flag behavior. A Claude Code change to
  `--setting-sources` or `--add-dir` could reopen the gap; the canary check is the way to find out.

## Alternatives considered

- **Two worktrees** (the session in a base-branch worktree, the PR head in a second one): loads
  the base branch's instructions normally, but needs a second worktree to create, refresh,
  remove, and test, and the dev server still runs in another folder. Rejected for size.
- **Keep the guards as a second layer:** safer if the flags change, but PRs that change
  `.claude/` stay unreviewable. Rejected; the canary check covers flag changes.
- **Leave the base branch's conventions out:** simpler, but reviewers lose project rules.
  Rejected.
- **Let `pr-review` run `git -C <worktree>`:** conflicts with the rule against cross-directory
  git and adds approval prompts. Rejected in favor of facts recorded by `clwt`.
- **Also isolate Codex's `cwt pr`:** the same gap likely exists, but Codex's flags are unknown.
  Out of scope.
