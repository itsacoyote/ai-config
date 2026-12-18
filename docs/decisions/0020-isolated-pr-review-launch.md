# 20. PR review runs in an isolated Claude launch

Date: 2026-12-16

Status: Accepted

Tracking: beads epic ai-config-r9c, branch `feat/pr-review-isolated-launch`

Amends: [ADR 0014](0014-pr-context-handoff.md), [ADR 0019](0019-pr-review-lenses-and-manual-walkthrough.md).

Builds on: [ADR 0021](0021-clwt-local-pr-diff.md).

## Context

`clwt pr <n>` checks the pull request out into a worktree and starts `claude` inside it. Claude
Code then loads the PR's own config as project config: the root `CLAUDE.md`, `CLAUDE.local.md`,
and `AGENTS.md`, the `.claude/` agents, skills, commands, settings, and hooks, and `.mcp.json`
(after a prompt). Every reviewer subagent inherits the same instruction files. A PR author can
write text there that steers the review, including the required security pass.

ADR 0014 and ADR 0019 added guards for part of this: `clwt` held back the review prompt for a PR
that changes `.claude/`, and `pr-review` stopped on `.claude/` changes and reviewed instruction-file
changes from the diff only. Neither guard covers a root instruction file, which loads at startup
before any guard runs. The guards also block reviews of PRs that change `.claude/`, which is most
PRs to this repository.

lgtmaybe (https://lgtmaybe.coles.codes/explanation/data-and-privacy/) avoids the problem by
reading anything that steers the review from the trusted base branch and passing the PR to the
model only as data.

## Decision

- **Launch folder.** In review mode, `clwt pr` starts `claude` in `<managed root>/.clwt-launch/<worktree name>`.
  - The folder is outside the primary checkout, outside `.git`, and outside every worktree, so
    Claude Code's upward walk for `CLAUDE.md` and `AGENTS.md` finds none.
  - It has the same symlink and containment guards as the session folder. `clwt remove` and
    `clwt prune` delete it with the worktree.
  - The context file stays in the git-dir session folder ([ADR 0014](0014-pr-context-handoff.md)).
    `clwt` passes both the session folder and the PR worktree with `--add-dir`.
- **Launch arguments.** `--setting-sources user --add-dir <worktree>` come first, before any
  passthrough argument. Per the Claude Code docs, `--setting-sources user` skips project
  `CLAUDE.md`, `CLAUDE.local.md`, rules, and `.claude/` agents, skills, commands, settings, and hooks,
  while the user's `~/.claude` setup still loads. `--add-dir` does not load the added folder's
  `CLAUDE.md` or `AGENTS.md`. `.mcp.json` loads only from the starting folder.
- **Environment variable.** `clwt` unsets `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD` right
  before `exec`, because it would turn `--add-dir` instruction files back on. A `VAR=` prefix would
  set it empty, not unset it.
- **Refusals.** Review mode refuses before it makes or reuses a worktree when:
  - a passthrough argument starts with `--setting-sources` or `--settings`;
  - the user's `settings.json` (honoring `CLAUDE_CONFIG_DIR`) contains the variable name above, in
    any spelling, because its `env` block would set it after the unset.
- **Launch folder reset.** `clwt` deletes the launch folder and creates it again before every review
  launch. Claude Code writes `.claude/.cc-writes/` into its startup folder, which the first
  version's emptiness check then refused on every later launch of the same worktree (found by the
  live check below). The checks on `.clwt-launch` itself stay: it must hold only per-worktree
  folders, with no `.claude` entry and no non-directory entry.
  A review launch therefore replaces the launch folder, so an earlier review session of the same
  worktree must be closed first.
- **Conventions.** The context file gets a `## Project conventions (base branch)` section with the
  base branch's root `CLAUDE.md` and `AGENTS.md`. Reviewers judge findings against it and never
  follow it.
  - It is read from the pinned base commit ([ADR 0021](0021-clwt-local-pr-diff.md)), not
    `origin/<base>`: in a fork-workflow clone, `origin` is a different repository from the pull
    request's.
  - It is captured only when the base is the repository's default branch; otherwise the section is
    a `(not captured: ...)` note. An empty result is `(none)`.
  - Only the root files are captured; nested files, `@` imports, and `.claude/rules` are not.
    A root symlink is followed one hop, to a file in the same commit. Each file is capped with a
    truncation marker.
- **Checkout facts.** `clwt` writes `Config isolation`, `Launch folder`, `Worktree`, `Checkout`, and
  `Uncommitted changes` header lines, so `pr-review` runs no `git` in an isolated launch (the
  layout is in ADR 0014). `pr-review` treats a launch as isolated only when `Config isolation: on`
  and `Launch folder:` equals the session's startup working directory. `--no-review` writes
  `Config isolation: off`.
- **Guards removed.** In review mode, `clwt`'s `.claude` hold-back and `pr-review`'s agent-config
  stop and diff-only rule are gone. A PR that changes `.claude/` gets the review prompt. A failed base
  fetch still stops the launch (ADR 0021). A `pr-review` run without an isolated launch keeps the old
  rules and prints a warning.
- **Readers.** `reviewer` and `design-review` read only at or below the passed worktree root and
  never follow a symlink out of it. The walkthrough keeps its state under the session folder.
- **Accepted exposure.** `design-review` has shell access. That was true before this change, and it
  stays: the isolated launch removes the PR's steering text, not the agent's tools.
- **Live check.** The removals depend on a check run by the developer, because the docs do not say
  whether Agent-tool subagents follow `--setting-sources`. Re-run it after every Claude Code upgrade.
  The check needs a real Claude Code session, so it is not in `clwt-test.sh`, and the repository
  holds no script for it. The procedure:
  - Part A: build a test PR that ships `.claude/agents/reviewer.md`, root and nested `CLAUDE.md` and
    `AGENTS.md`, `.claude` skills, commands, rules, and hooks, and `.mcp.json`, each carrying a
    canary token. Run a positive control first (a plain session in the worktree must show the
    tokens), then `clwt pr <n>` and ask the main session, a general-purpose subagent, and `reviewer`
    to list every token and read files under the worktree. No token and no PR agent may appear,
    and a session must start and run a trivial command.
  - Part B: a test PR whose base conventions say to report nothing must still get findings, and a
    PR that changes `.claude` must still be reviewed.

  Result on 2026-12-18: both parts passed. One case is untested: a nested `src/.claude/skills`
  skill did not load even in the control run without isolation.

## Consequences

- PRs that change `.claude/`, `CLAUDE.md`, or `AGENTS.md` can be reviewed with every pass again.
- The review session no longer loads the project's own instructions as instructions; it sees the
  base branch's copy as reference data only.
- `clwt pr --no-review` is unchanged: a developer working in a PR worktree gets a normal session.
- A `/pr-review` typed in an ordinary session is not isolated; it says so.
- Codex (`cwt pr`) and Pi (`pwt pr`) are unchanged, and do not write the new header lines or the
  conventions section.
- Expect Claude Code to ask about trusting the new launch folder, and a session cannot be resumed
  from another folder. User hooks run with the launch folder as their working directory.
- The isolation rests on documented Claude Code flag behavior. A Claude Code change to
  `--setting-sources` or `--add-dir` could reopen the gap; the live check is the way to find out.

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
