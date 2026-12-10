# Diff Scope Contract

Single source of truth for the **diff-scope** mechanism: how spawners compute it, how
agents consume it, and why it exists. Review agents and the validate/autorun skills point
here instead of restating the model.

## What a diff scope is

A diff scope is a **pinned identifier for the change under review**. A spawner (validate or
autorun) resolves it once — from the current git state — and pins the range for every review
agent in the dispatch. `reviewer` gets the diff in a review input file (see
[Writing the review input file](#writing-the-review-input-file-caller-side)). The range-only
dispatch is for `qa-review` and `design-review`: they receive the scope, not the diff content,
and fetch the content themselves (`git diff <base>..<head>`) against the pinned range.

This matters because:

- Multiple agents reviewing the same commit must pin the **identical base**. Without a
  passed scope each agent re-derives merge-base independently, which can diverge if the repo
  state changes between spawns.
- Pasting diff content into dispatches costs diff×(N+1) tokens and bloats the long-lived
  orchestrator context. Passing only the pinned scope (a few dozen bytes) keeps the
  orchestrator lean.

## Payload format in a dispatch

Include the scope as a single prose line near the top of the agent dispatch:

```
Diff scope: <base-sha>..<head-sha> — changed files: path/A, path/B, …
```

The line carries:
- **base sha** — the already-resolved merge-base (branch scope) or parent commit (per-task
  scope). Full 40-char SHA or a short unambiguous abbreviation.
- **head sha** — the already-resolved tip. Same.
- **range** — the `<base>..<head>` form; agents use this directly.
- **file list** — the `--name-only` output for that range; lets agents skip fetching the
  full diff when a file-list check is enough.

Example:

```
Diff scope: a1b2c3d4..e5f6a7b8 — changed files: claude/references/diff-scope.md, claude/references/diff-scope.sh
```

## How a spawner computes it

A spawner runs **`diff-scope.sh`** (this directory) — the single source of the resolution
logic — and copies the line it prints into the agent dispatch. Do not re-derive the
merge-base inline. The spawner is a skill, so it invokes the script via
`${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh` (substituted to the library's
`references/` at load — works whether the library is project-local or global, from any cwd).

### Branch scope (validate / end-of-run)

Reviewing everything on the current branch relative to the default branch:

```bash
sh ${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh
# Diff scope: <merge-base>..<HEAD> — changed files: …
```

The default branch is resolved from `origin/HEAD` (fallback `main`); override with
`--base <branch>`. The base is the merge-base of HEAD with the local branch or with
`origin/<branch>`: when both exist and one merge-base is an ancestor of the other, the one closer
to HEAD is used, so a local branch that lags `origin` does not pull merged commits into the range.
A `--base` value that is not a branch name, such as a commit id, is used as given.

### Per-task scope (autorun per-task reviews)

When autorun spawns a per-task reviewer after the implementer commits, pin that task's
commit(s):

```bash
sh ${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh --task              # single-commit task (base = HEAD~1)
sh ${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh --task <base-sha>   # multi-commit task: explicit base autorun knows
```

For a multi-commit task, pass the commit before the task's first commit, which is the head
recorded before the task started. The range is `<base-sha>..HEAD`, and a range excludes its
base, so the first commit's own changes would drop out if it were the base.

### Reading the diff yourself (e.g. document)

A caller that consumes the diff directly rather than dispatching agents gets just the range:

```bash
git diff "$(sh ${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh --range)"
```

## Writing the review input file (caller side)

A caller that spawns `reviewer` resolves the range, then writes the review input file with
`review-input.sh` (this directory) before each spawn. The script calls `diff-scope.sh --range`
itself, so the caller does not copy the range by hand:

```bash
sh ${CLAUDE_SKILL_DIR}/../../references/review-input.sh --out <scratchpad-folder> --label validate
sh ${CLAUDE_SKILL_DIR}/../../references/review-input.sh --out <folder> --label task-<id> --task <base-sha> --spec <task-id> --spec <epic-id>
```

- `--out` is the session scratchpad folder or a new `mktemp -d` folder. The script exits 1 for a
  folder inside the repository.
- It prints `Input: <path>`, `Head: <full sha>`, and `Spec: <path>` (only with `--spec`). The caller
  passes these paths to the reviewer.
- Rewrite the file at each spawn. Never reuse a file from an earlier spawn.
- When the file says `Uncommitted changes: yes`, commit the work that belongs to the change and run
  the script again before spawning.

The file holds the header lines `Range:`, `Head:`, `Uncommitted changes:`, then the sections
`## Changed files`, `## Commit messages`, and `## Diff`, in that order. Each section body sits in a
code fence longer than any backtick run in that body (minimum three), so diff text cannot close its
own fence. The diff runs with `--no-ext-diff --no-textconv`.

## Dispatch to agents that keep the shell

`qa-review` and `design-review` keep the shell and read the diff themselves. They are passed:

- the `Diff scope:` line from `diff-scope.sh` for the same range as the input file;
- the format path;
- the spec file path, when one exists;
- for `design-review`, its mode (`validate` and `autorun` use static mode in the parallel spawn).

To confirm findings marked `Evidence: driven`, the orchestrator spawns the agent again with those
findings. The agent drives only those and answers each in a `Re-check:` list (`fixed | not fixed | cannot confirm from the code`),
then prints `Not checked:`.

The sections below apply only to agents that keep the shell (`qa-review`, `design-review`).
`reviewer` reads its input file and runs no git command.

## SHA-resolution boundary

**The spawner resolves all SHAs; the agent only diffs.**

The spawner calls `git rev-parse`, `git merge-base`, and `git symbolic-ref` to produce
already-pinned SHAs. The agent then runs only:

```bash
git diff <base>..<head>           # full diff
git diff --name-only <base>..<head>   # file list
```

`git diff *` is covered by every review agent's existing Bash allowance, so **consuming a
passed diff scope requires no new agent tool permissions**. The rev-parse / merge-base /
symbolic-ref calls stay in the spawner only — or in an agent's self-derive fallback where
they are already present.

## How an agent consumes a passed scope

When the dispatch includes a diff scope line, use the pinned range directly:

1. Parse `<base>` and `<head>` from the scope line.
2. Run `git diff <base>..<head>` (or `--name-only`) — do **not** recompute merge-base.
3. If the diff is empty, return `Could not review: nothing to review` and stop.

The file list in the scope line is a convenience; the agent may re-derive it with
`--name-only` against the same range if needed.

## Fallback (mandatory)

If no diff scope is passed — standalone invocation, ad-hoc use, or a spawner that has not
yet been updated — the agent falls back to its own base-detection. Behavior is identical to
today:

```bash
BASE=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|refs/remotes/origin/||')
git diff $(git merge-base HEAD ${BASE:-main}) HEAD
```

Agents that have `Bash(git merge-base *)` and `Bash(git symbolic-ref *)` in their tool
allowlist use the snippet above. Agents whose allowlist covers only `Bash(git diff *)` may
use the three-dot form instead:

```bash
git diff origin/${BASE:-main}...HEAD
```

Either fallback produces a complete, standalone review with no scope passed.

## Rationale — scope, not content

Each reviewer needs the diff content in its own context regardless; there is no way to avoid
that cost. What **can** be avoided is:

- The orchestrator holding a copy of the diff (bloats the long-lived context for every
  subsequent task).
- N agents each re-deriving the base independently (inconsistency risk, N×symbolic-ref
  calls).
- Pasting the full diff into N dispatch messages (diff×(N+1) token overhead, and still
  doesn't eliminate the per-agent fetch).

Passing only the pinned scope — a single short line — solves all three. The diff content
lands in each reviewer's context when the reviewer fetches it, and nowhere else. Base
detection is canonical here; agents link this file rather than duplicating the logic.

This is why there is no separate ADR: the rationale lives in this file.
