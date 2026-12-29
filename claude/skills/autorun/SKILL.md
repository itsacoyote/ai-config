---
name: autorun
description: Use after Define to carry an approved spec through Research → Plan → Implement → Validate → Document to a ready-for-review PR — supervised but not re-steered. Implements one task at a time in fresh subagents with permissions enforced; stops at the PR and never merges or submits an approving review. Run from the main session.
disable-model-invocation: true
allowed-tools: Read Write Skill Bash(*) Agent
---

# Autorun

Supervised autonomous feature execution. Given an **approved spec** (gate 1, from `define`),
autorun drives the rest of the workflow — Research → Plan → Implement → Validate → Document —
to a **PR that's ready for human review** (gate 2), with no further semantic steering in
between. autorun reasons autonomously; you supervise *execution* by approving the permission
prompts its actions surface. It is the in-session, permissions-on path — **not** a headless
or overnight loop.

See `feature-workflow` for how the manual steps fit together; autorun is the automation that
runs them after Define.

## Before you run

- **Preflight (required).** Verify beads is set up:
  `sh ${CLAUDE_SKILL_DIR}/../../references/beads-preflight.sh`. If it exits non-zero, **stop** — do not
  proceed without beads — and tell the user to run the `setup-beads` skill, then retry.
- An **approved spec must be in context** (a beads epic from `define`). If there
  isn't one, stop and point the user at `define` — autorun does not replace gate 1.
- **Run from the main session.** autorun spawns the `implementer` and `plan-review` agents,
  `reviewer` and `design-review` for a task labelled `risk:review-per-task`, and the agents
  `validate` spawns at the end — subagents can't spawn subagents.
- **Two human gates only:** Define (already done) and the **PR review** at the end.
  A frontend change adds one developer wait inside `validate`: the report on the
  [manual walkthrough](../../references/manual-walkthrough.md). It is not an exception-stop;
  `skip` and `broken` are handled inside `validate`. A change with no frontend file does not pause.
  Everything between is autonomous reasoning + *supervised execution* (you approve permission
  prompts) + exception-stops. Keep permissions **on** — a recommended allowlist keeps the
  prompts manageable (see "Permissions").

## When NOT to use

- Trivial changes — just make them. autorun is for real features where the loop earns its keep.
- When you can't supervise. autorun keeps permissions on and pauses on prompts; it is not an
  unattended runner.

## The run

1. **Research** — read and follow [`research`](../research/SKILL.md) against the approved spec.
   Following `research` fans out to parallel lens agents — spawn them from this context
   (autorun is already in the main session; subagents can't spawn subagents). The
   `research-history` (prior-art/history) lens is **skipped by default** under autorun:
   it requires an ask-first confirmation that can't be answered unattended.
2. **Plan** — run `planning-and-task-breakdown`: file map + dependency-ordered tasks, each
   with **routing labels** (`risk:review-per-task`, `security-sensitive`) and **skill hints**,
   recorded as beads child issues under the epic.
3. **Plan review** — run the `plan-review` gate below (autonomous, not a human gate) before
   any code is written.
4. **Implement** — the loop below, one task at a time.
5. **Validate** — read and follow [`validate`](../validate/SKILL.md) (the always-run end-of-run review pass). For a frontend change it waits for the walkthrough report before Document starts. The walkthrough never runs in a per-task review.
6. **Document** — read and follow [`document`](../document/SKILL.md): update docs, write the PR, `gh pr ready`. **Stop here.**

`research`, `validate`, and `document` are `disable-model-invocation` skills — autorun **cannot
fire them through the Skill tool** (the model can't invoke a `disable-model-invocation` skill, and
there is no skill-to-skill trigger). Compose each by **reading its `SKILL.md` and following it**
directly — including spawning the agents that skill directs — so its current content always
applies. `planning-and-task-breakdown` is model-invocable
and runs normally.

Advance only when the previous step's output is in hand. An exception-stop (see below) can
halt the run at any point and hand control back to the human.

## The plan-review gate

After Plan and **before** the implement loop, spawn the [`plan-review`](../../agents/plan-review.md)
agent (Agent tool) on the spec + plan — a staff-engineer design review of the approach,
decomposition, interfaces, reuse, risk, spec-alignment, and sequencing, before any code is
written. It reads the spec from the epic and the tasks / file map from its children via beads.
This is the pre-build mirror of `validate`:
**autonomous, not a third human gate.**

Dispatch it with the epic id and the format path
`${CLAUDE_SKILL_DIR}/../../references/review-findings-format.md`. Decide from the severities per
the [gate rule](../validate/SKILL.md#gate-rule); its Plan gate paragraph says how `Re-Define:` and
a missing `Re-Define:` line count.

- **`Re-Define: yes`** → **exception-stop** (see below): halt and surface to the human. Revising
  the plan can't fix a flawed premise, so the human decides. This is the existing safety-halt,
  **not** a new routine human gate.
- **Could not review** (per the Complete output and Plan gate paragraphs of the gate rule) → do
  not proceed.
- **A blocking finding with `Re-Define: no`** (a missing task, a leaky interface, wrong
  sequencing) → **you revise the plan** — adjust the beads tasks / file map (you own the beads
  lifecycle) — and re-spawn `plan-review` after each revision. If the review after the third
  revision has any blocking finding (new or carried), **exception-stop**.
- **No blocking finding** → proceed to the implement loop.

The orchestrator owns the plan revisions; `plan-review` only reviews and reports (read-only on
code and on the plan).

## The implement loop

On (re)invoke, **reclaim stranded work first**: `bd ready` lists only
`open` tasks, so a task claimed (`in_progress`) but not yet closed — the common interruption
point — would otherwise be skipped on resume. Pull it back in before taking new work.

```
# resume: reclaim anything left in progress from a prior run
for each in_progress task under the epic (claimed, not closed):
  read its base: the latest `review-base: <sha>` line from `bd comments <id>`
  no such comment: run `git rev-parse HEAD` and record it with `bd comment <id> "review-base: <sha>"`;
    commits from before the interruption are not in its review (say so in the developer line)
  re-dispatch it (DISPATCH below) and handle the returned status as in the loop below

# then drain ready work
while `bd ready` lists an implementable task (skip the epic / non-leaf issues, and issues labelled `finding:*`, which wait for the developer's decision):
  pick the highest-priority ready task
  bd update <id> --claim
  run `git rev-parse HEAD`, then record it with `bd comment <id> "review-base: <sha>"`
  spawn the `implementer` agent (Agent tool) with the DISPATCH below
  on the implementer's returned status:
    DONE               → per-task review if the task has `risk:review-per-task`; then bd close <id>
    DONE_WITH_CONCERNS → triage: fix correctness first, file follow-up issues for the rest;
                         then per-task review if the task has `risk:review-per-task`; then bd close <id>
    NEEDS_CONTEXT      → supply what's missing, re-dispatch the same task with its recorded base
                         (bounded: 3, then exception-stop)
    BLOCKED            → exception-stop: halt and surface to the human
  continue to the next ready task
```

Find stranded tasks with `bd list --status in_progress` scoped to the epic.

Statuses follow [`claude/references/subagent-status-protocol.md`](../../references/subagent-status-protocol.md).
You own the beads lifecycle (`claim`/`close`) and the terminal push; the implementer only
commits.

### The dispatch (lean + pull)

Hand the implementer **only its task's extracted essentials** — description, acceptance
criteria, named tests, file-map slice, skill hints, routing labels — plus the **beads IDs** of
the task, its dependencies, and the epic. Tell it explicitly: *you may `bd show <id>` to pull
more on a need-to-know basis.* Do **not** paste the whole plan or sibling tasks into the
dispatch — that lean dispatch is the point (it keeps both contexts small). The implementer
pulls anything extra it needs from beads itself.

## Per-task review

**Trigger.** A task is reviewed after it returns DONE or DONE_WITH_CONCERNS only when it carries the
`risk:review-per-task` label (`bd show <id>`). The label is the only trigger autorun applies on
its own. A task without it is covered by the `validate` pass at the end, and there is no
per-task security scan.

**Launch override.** A review instruction the developer gave at launch still applies, with the
same per-task review — e.g. *"review every task"*, *"only validate at the end"*, *"review tasks
3 and 7 individually"*. The end-of-run `validate` runs regardless.

**Dispatch.**
1. Pick a folder outside the repository: the session scratchpad folder, or a new one from
   `mktemp -d` (its own command). Write the files, where `<base-sha>` is the task's recorded
   `review-base`. A task whose range has no commits is not reviewed; say so in the developer
   line. `git rev-list --count <base-sha>..HEAD` prints `0` for an empty range:

   ```bash
   sh ${CLAUDE_SKILL_DIR}/../../references/review-input.sh --out <folder> --label task-<id> --task <base-sha> --spec <task-id> --spec <epic-id>
   ```

   If the input file says `Uncommitted changes: yes`, follow the
   [uncommitted-changes rule](../../references/diff-scope.md#writing-the-review-input-file-caller-side)
   (`Skill(git-commit)` first). Name leftover paths in the result's `Not checked:`.
2. Spawn `reviewer` (Agent tool) with the code-quality lens
   `${CLAUDE_SKILL_DIR}/../senior-review/SKILL.md`, Scope `task`, the input file (named as a
   review input file), its `Head:`, the spec file, and the format path
   `${CLAUDE_SKILL_DIR}/../../references/review-findings-format.md`, all as absolute paths.
3. In the same turn, spawn `design-review` in static mode when the `## Changed files` section of the
   input file lists a frontend file (the filter in [`design-review`](../design-review/SKILL.md)). Pass it
   the `Diff scope:` line from
   `sh ${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh --task <base-sha>`, the format path, and
   the spec file.

**Decide.** Merge and decide per the [gate rule](../validate/SKILL.md#gate-rule). With blocking
findings, run steps 5 to 7 of [validate](../validate/SKILL.md#steps) for this task: you fix and
commit (step 5), at most two fix passes, each followed by a re-check that takes the spec file from
this dispatch; no security reviewer joins the re-check (Commits paragraph of the gate rule).
When nothing blocking is open, control returns here and you run `bd close <id>`. Findings still
open after the second fix pass are filed as step 7 and the Filing paragraph say, then
**exception-stop**.

**Show the developer**, per reviewed task: one line with the task id, the merged list in its
final state, and the result block from the Result paragraph of the gate rule.

## Models (per-role knob)

Each subagent runs on the model best suited to its role, overridable at launch:

- **implementer** → a fast/capable model (the agent defaults to Sonnet).
- **plan-review** → Opus (its own frontmatter default) — the design gate wants the strong model.
- **reviewers** (`reviewer` → Opus, `design-review` → Opus, `qa-review` → Opus) → their own frontmatter defaults.

Override per spawn with the `Agent` tool's `model` parameter (resolution:
`CLAUDE_CODE_SUBAGENT_MODEL` env > per-call > agent frontmatter > session model). If the
user names models at launch, use those.

## Exception stops

An exception-stop is a **safety halt** that hands control back to the human mid-run — distinct
from the two gates. The walkthrough wait in `validate` is neither. Stop and surface — don't grind or guess — when:

- `plan-review` returns `Re-Define: yes`, or the review after the third plan revision still has
  a blocking finding (the plan-review gate),
- a task's review still has blocking findings after two fix passes (its findings are filed),
- a required reviewer (plan or per-task) still could not review after one respawn, or cannot be
  spawned (Complete output paragraph of the gate rule),
- a requirement is unclear and a read-only check does not answer it (the ask-first rule in the
  user's `CLAUDE.md`),
- a second opinion differs from yours on a point that changes a hard-to-reverse decision (the
  second-opinion rule in the user's `CLAUDE.md`),
- the implementer returns **BLOCKED**, or
- an action hits a permission denial it can't proceed past.

Report which task, what happened, what was tried, and your read of the cause (context gap /
oversized task / flawed plan / environment). The human decides; autorun does not retry blindly.

## Permissions

autorun runs with **permissions enforced** — every consequential action (writes, commits,
installs, push) surfaces an approval prompt the human answers. This is what makes it safe
where `--dangerously-skip-permissions` is forbidden. **Never** set
`permissionMode: bypassPermissions` (or `dontAsk`) on the subagents autorun spawns — they
inherit the session's permissions by design.

To keep a supervised run from death-by-prompt, pre-approve the safe, high-frequency operations
in `.claude/settings.local.json` (via `update-config`) — for example:

```
Bash(bd *), Bash(git status*), Bash(git diff *), Bash(git log *), <test runner>, <linter>
```

Leave genuinely consequential actions (file writes, `git push`, installs) to prompt. The
allowlist reduces friction; it does not remove supervision.

## Terminal: PR-ready, never merge

The run ends when `document` has opened the PR and marked it **ready for review**. autorun
**never** runs `gh pr merge`, never submits an approving review, and never auto-merges — PR
approval and merge are always the human's call (gate 2). If the PR can't be readied,
exception-stop instead of forcing anything.

## Status & summary

Progress is the issue states (claimed → closed) and the validation summary on the epic — beads
is the system of record. See [`claude/references/beads.md`](../../references/beads.md) for the full model.

## Resuming

Loop state lives in beads, so the run is **resumable** — if you stop it, deny a permission,
or hit an exception-stop, re-invoking autorun first reclaims any `in_progress` task (claimed
but not closed) under the epic via the resume step in "The implement loop," then continues
with the remaining `bd ready` tasks. Closed tasks stay closed.
