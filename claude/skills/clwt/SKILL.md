---
name: clwt
description: Use when the developer asks to create, open, list, or tear down a git worktree, or wants a Claude session running in one — and whenever you are about to reach across directories with `git -C`. Explains the clwt CLI and why the launching subcommands must be run by the developer, not by Claude.
---

# clwt

`clwt` manages this repository's worktrees and launches Claude Code inside them. It lives at
`claude/scripts/clwt` and installs onto the developer's `PATH` with `clwt install`.

## You are already in the right worktree — use plain git

**Never use `git -C <path>`.** When a session was started by `clwt`, its working directory *is*
the worktree it is meant to operate on. `git status`, `git add`, `git commit` all act on the
right tree with no path argument. Reaching across directories re-derives a path on every call,
silently succeeds against the wrong tree when that path is stale, and makes every relative path
a skill computes wrong.

This is a convention, not a blocked call: the settings **template** carries a
`Bash(git -C *)` deny, but the installer deliberately flags it do-not-migrate (a global deny
is absolute — it can't be re-allowed per project, and would break legitimately scoped
`git -C` use elsewhere). Treat reaching across directories as a sign something has gone
wrong upstream, not as a wall to route around. If you genuinely believe you need another
worktree's state, say so and let the developer decide.

To find out where you are, use the `reground` skill or
`bash ${CLAUDE_SKILL_DIR}/../../scripts/worktree-status.sh` — both report across all
worktrees with plain git.

## You cannot run the launching subcommands

`claude` has no "start in directory" flag; it inherits its working directory from whatever
launched it. So `clwt` works by `cd`-ing into the target and `exec`-ing `claude` there — which
only a shell outside Claude can do. **Claude cannot relaunch itself into a new directory.**

For `new`, `branch`, `open`, `pr`, and `root`, your job is to **recommend the exact command** and
let the developer run it. Do not try to run them yourself, and do not simulate them with
`git worktree add` — a worktree made that way is unmanaged, missing the `.worktreeinclude` copy,
and `clwt` will decline to manage it later.

`list`, `remove`, and `prune` do not launch anything, so you may run those when asked.

## Commands

| Command | What it does |
|---|---|
| `clwt` / `clwt list` | list this repository's managed worktrees, flagging unmanaged ones |
| `clwt new <type>/<slug>` | branch from the *current* origin default, create the worktree, launch |
| `clwt branch <branch>` | check out an existing local or origin branch, launch |
| `clwt open <branch\|n>` | launch in an existing managed worktree, by branch or pull request number |
| `clwt pr <number> [--force] [--no-review]` | check a pull request out into a worktree, launch |
| `clwt root` | launch in the primary checkout |
| `clwt remove <branch> [--delete-branch]` | remove a clean managed worktree |
| `clwt prune [--yes]` | sweep worktrees whose branch has an already-merged PR; dry run without `--yes` |
| `clwt install` | symlink onto `PATH` |

`--yolo` on any launching subcommand adds `--dangerously-skip-permissions`. Arguments after `--`
pass through to `claude`: `clwt new feat/x --yolo -- --model opus`.

`remove <branch> --delete-branch` deletes the branch with `git branch -d` when git sees it as merged (no `gh` needed). Otherwise, if GitHub reports a MERGED pull request for the branch whose head commit equals the local branch tip (a squash merge), it deletes with `git branch -D` and names the PR; this needs an authenticated `gh`. Any other case refuses and removes nothing; drop `--delete-branch` to remove only the worktree. If the branch gains a commit while the check runs, the worktree is still removed but the branch is kept. A pull request merged into a non-default base branch also counts as merged. `clwt` looks pull requests up with `--repo owner/repo`, so it asks github.com, or the host in `GH_HOST`, not the origin host; same-named pull requests from forks are never accepted.

Every launching subcommand also passes `--name` to `claude`, naming the session after the PR
number (`PR-<n>` for `pr <n>` and `open <n>`), branch, or the primary checkout's current branch for `root` — branch names with
slashes as dashes, and no name on a detached HEAD. A developer's own `--name`/`-n` after `--` overrides it.

`clwt open <n>` looks up PR #n's head branch with `gh` and launches the worktree that already
has it checked out; it never fetches or changes the checkout. An all-digit argument is always a
PR number. It refuses a fork PR (use `clwt pr <n>`), and a worktree recorded for a different PR
(open it by name with `clwt open <branch>`). With no worktree yet, it names the
`clwt branch <branch>` command to create one.

Worktrees live at `~/github/.worktrees/<owner>/<repo>/<branch-with-slashes-as-dashes>/`.

A local branch left over from an earlier `clwt pr` (the PR merged, or its head force-pushed)
resets automatically when `clwt` can prove it holds no commits of its own — otherwise the
branch is left untouched, and a failed checkout points at `clwt pr <n> --force` to reset
explicitly. Recommend that exact command when a developer hits the refusal; see `clwt help`
for the full wording.

An already-open PR worktree is stricter. `clwt pr <n>` verifies its canonical PR URL, exact
GitHub head commit, clean working tree, and last verified head before refreshing it. It
fast-forwards when possible and resets rewritten history only when the current commit still
equals that last verified head. `--force` never bypasses these reuse checks. Ignored local
files such as `.env` survive; if the new PR tree would replace one, `clwt` refuses the refresh.
For an older markerless PR worktree, verified native Git tracking permits only a fast-forward;
rewritten history is refused because there is no last-verified head to trust yet.

`clwt pr <n>` always fetches the pull request's context into `pr-context.md` in a session
folder alongside the worktree (not inside it, so it never shows in `git status`), granting
Claude read access to that folder with `--add-dir`; unless `--no-review`, it also sends a
one-line `/pr-review <n> <path>` startup prompt — the review is already running when the
session opens, no typing needed. `clwt remove`/`clwt prune` delete the session folder with
the worktree. `--no-review` skips the prompt but still writes the file; a context-fetch
failure then only warns instead of refusing to launch. `clwt pr` builds the `## Diff`
section with local git from the merge base, and makes no `gh pr diff` call, so a pull
request over GitHub's diff size limit can be reviewed. It first fetches the pull request's
base branch, also under `--no-review`, from the remote whose URL is the pull request's own
repository (`origin` when it matches). A missing matching remote, a failed base fetch, or a
failed merge base or diff is a failed context fetch: review mode exits non-zero, and
`--no-review` warns and launches with no context file. The reasons are in
[ADR 0021](../../../docs/decisions/0021-clwt-local-pr-diff.md). A failing command's own error
text is shown, only on failure.

Review mode (no `--no-review`) is an isolated launch. `clwt` starts `claude` in an empty launch
folder, `<managed root>/.clwt-launch/<worktree name>`, outside the primary checkout and every
worktree. It passes `--setting-sources user --add-dir <worktree>` before any passthrough argument and
unsets `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD`. The PR's own `CLAUDE.md`, `AGENTS.md`, and
`.claude/` config do not load, so a PR that changes `.claude/` is reviewed like any other. The
context file records `Config isolation`, `Launch folder`, `Worktree`, `Checkout`, and `Uncommitted
changes`, and holds the base branch's root `CLAUDE.md` and `AGENTS.md` in a `## Project conventions
(base branch)` section, read from the pinned base commit. Review mode refuses a passthrough
`--setting-sources*` or `--settings*`, and refuses when the user `settings.json` names that
variable. `clwt` deletes and recreates the launch folder before every review launch, so close any
earlier review session of the same worktree first. `clwt remove` and `clwt prune` delete the launch
folder. The reasons and the live check to re-run after Claude Code upgrades are in
[ADR 0020](../../../docs/decisions/0020-isolated-pr-review-launch.md).

`--no-review` starts a normal session in the worktree, with the PR's own config loaded. Treat a
fork PR's `pr <n> --no-review` launch with the same caution as running any of its code; the fork
warning `clwt` prints at launch is the signal.

Tab completion autoloads in bash but not in zsh. If a zsh developer reports that `clwt <Tab>`
does nothing, the fix is two lines in their `~/.zshrc` (see `docs/clwt.md` in the ai-config
repo) — `~/.zshrc` is theirs to edit, so hand them the snippet rather than editing it.

## What to recommend, when

- **Starting unrelated work** while on a mid-flight branch → `clwt new <type>/<slug>`. One
  worktree = one feature; don't recycle.
- **Returning to existing work** → `clwt branch <branch>`, or `clwt open <branch>` if the
  worktree already exists. For the developer's own open PR, `clwt open <n>` works without
  the branch name.
- **Branch already checked out somewhere** → `clwt` reuses an ordinary managed branch
  worktree. For a PR it first performs the verified refresh above. It refuses with a distinct
  message when the branch is in the primary checkout (use `clwt root`) or an unmanaged
  worktree.
- **Branch merged** → `clwt remove <branch>`, or `clwt prune` to sweep everything merged at once.

## The issue tracker stays central

Every `clwt`-launched session gets `CLWT_REPO_ROOT` pointing at the primary checkout, so a
tracker can find its one database there.

`bd` does not need it — it resolves through the git common dir already — but the rule that makes
that work still binds: **never `bd init` in a worktree, and never copy `.beads/` into one.**
`clwt` refuses to copy `.beads/` even when `.worktreeinclude` matches it. See
[`../../references/beads.md`](../../references/beads.md).

## When NOT to use

- **Single-worktree repositories**, or a quick edit on the branch you are already on. Making a
  worktree for a two-line fix is overhead.
- **Repositories without an `origin` remote** — `clwt` derives its paths from it and will refuse.
- **Deciding *where you are*** — that is `reground`'s job. This skill is about acting on that
  answer, not producing it.
- **Any worktree outside the managed root.** `clwt` deliberately will not touch those; use plain
  git and expect none of clwt's guarantees.
