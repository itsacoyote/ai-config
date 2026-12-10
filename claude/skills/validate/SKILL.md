---
name: validate
description: Use after implementation, before a change ships, to review it once in parallel, fix what the review finds in at most two passes, and confirm each fix. The Validate step of the feature workflow, and the home of the gate rule other review gates link to.
disable-model-invocation: true
allowed-tools: Read Write Bash(*) Agent
---

# Validate

The last gate before a change ships: one parallel review, one merged list, at most two fix passes, each confirmed by a re-check. Findings are not softened and steps are not skipped because the implementation looks mostly fine.

Run this from the main session. It spawns agents, and subagents cannot spawn subagents. Independent reviewers that did not write the code are the point of the gate.

`autorun` runs this at the end of its loop by reading and following this skill directly (it cannot invoke a `disable-model-invocation` skill through the Skill tool). It reuses the fix loop for a per-task review of a risky task.

**Preflight (required).** Before doing any workflow work, verify beads is set up:
`sh ${CLAUDE_SKILL_DIR}/../../references/beads-preflight.sh`. If it exits non-zero, stop and tell the user to run the `setup-beads` skill, then retry.

## When NOT to use

Trivial changes (typo, copy, config) do not need the gate. Write the review input file as in step 2 and invoke `senior-review` in-session on it. Use `validate` for real features and risky changes.

## Steps

1. **Mechanical checks.** Run [`project-checks`](../project-checks/SKILL.md) over the change and fix anything red first. A review of a tree that fails lint or tests spends reviewer effort on noise the pipeline would reject.

2. **Input and spec files.** Pick a folder outside the repository: the session scratchpad folder, or a new one from `mktemp -d` (run it as its own command). The script refuses a folder inside the repository. Run, with every id from the first command as its own `--spec`:

   ```bash
   bd list --parent <epic-id> --all --json | jq -r '.[].id'
   sh ${CLAUDE_SKILL_DIR}/../../references/review-input.sh --out <folder> --label validate --spec <epic-id> --spec <child-id> --spec <child-id>
   ```

   The epic's own text lists child tasks by title only, so the child ids carry the acceptance criteria. Without `--json` the list prints the epic first. The script prints `Input:`, `Head:`, and `Spec:`; copy these paths and the head into every dispatch (see [diff-scope](../../references/diff-scope.md#writing-the-review-input-file-caller-side)).

   When the input file says `Uncommitted changes: yes`, the diff and the working tree disagree. Commit the work that belongs to the change (`Skill(git-commit)` first) and run the script again. A file written before a commit is never used for a spawn. If the new file still says `yes`, the leftover paths do not belong to the change: name them in the result's `Not checked:` and continue.

   Also run `sh ${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh` for the `Diff scope:` line that `qa-review` and `design-review` take. Its changed-file list decides whether step 3 includes `design-review`.

3. **One parallel spawn.** Send all `Agent` calls in one turn:
   - `reviewer`, code-quality lens: lens path `${CLAUDE_SKILL_DIR}/../senior-review/SKILL.md`, Scope `branch`.
   - `reviewer`, security lens: lens path `${CLAUDE_SKILL_DIR}/../security-scan/SKILL.md`, Scope `branch`, with a Focus hint. The focus is the ids from `bd list --parent <epic-id> -l security-sensitive --all --json | jq -r '.[].id'` and each task's owned files, the paths under `Files likely touched` in its body (`bd show <id>`). `--all` includes closed tasks. With no such task, pass no Focus.
   - `qa-review`.
   - `design-review` in static mode, only when the changed-file list has a frontend file: `.tsx`, `.jsx`, `.vue`, `.svelte`, CSS, SCSS, Tailwind config, HTML, or a template. Static mode, because `qa-review` may drive the app at the same time and only one agent can.

   Both `reviewer` dispatches carry, as absolute paths: the lens, the input file, the `Head:` value, the spec file, the Scope, and the format file `${CLAUDE_SKILL_DIR}/../../references/review-findings-format.md`. `qa-review` and `design-review` carry the `Diff scope:` line, the format path, the spec file, and (for `design-review`) the mode.

   A runtime design review runs only when the developer asked for it at launch. Spawn it after `qa-review` returns, and add its findings to the list in step 4.

   If a required reviewer cannot be spawned (for example its agent is not installed in `~/.claude/agents/`), stop and report a setup defect. Review is never done inline: the same context may have written the code, and a missing agent is fixed by installing it.

4. **One merged list.** Merge the outputs by the [gate rule](#gate-rule). Number the merged findings, tag each with its reviewer, and keep the `Evidence:` and `Suites:` lines. If no finding blocks, go to Completion.

5. **Fix pass.** Fix every blocking finding that is not overruled, exactly as its `Fix:` says, then commit (`Skill(git-commit)` first). Then run, in this order:
   - `project-checks`;
   - every command on `qa-review`'s `Suites:` line, each from the repository root in a fresh shell;
   - the `Evidence: <shell command>` of every finding the pass fixed.

   A command that fails means the finding is not fixed, or the fix broke something; fix it before step 6.

6. **Re-check.**
   - Commits made: run the script again for the fix range, `--task <head-before-fix> --label recheck-<n> --out <folder>`, and spawn from that new file. Write a findings file with the Write tool into the same folder. It holds the blocking findings without an `Evidence:` line, copied as the reviewers printed them. Spawn a fresh `reviewer` with the code-quality lens and Scope `re-check`, passing the findings file. A second `reviewer` with the security lens joins only when a security finding was fixed or the fix diff changed an owned file of a `security-sensitive` task. Each reviewer's findings file holds only its own lens's findings, and the code-quality file holds the rest.
   - Findings with `Evidence: driven — …`: spawn the agent that reported them again (`qa-review` or `design-review`) with only those findings. It drives them again and answers each.
   - No commits: spawn no `reviewer`. A finding without `Evidence:` that is still open is not fixed. A shell-command finding is confirmed by step 5's run.

   Apply the confirmation rules of the gate rule to every answer. Findings that stay open, and new blocking findings the re-check reviewers raise in the fix diff, form the next fix pass.

7. **Stop at two.** At most two fix passes run, each followed by step 5's checks and step 6. If blocking findings remain after the second re-check, file each as a beads issue (`finding:senior` for the code-quality lens, `finding:security`, `finding:qa`, `finding:design`), stop, and report what remains, what was tried, and your assessment of the root cause. A third pass is not attempted: two passes that did not converge point to a design problem a third patch will not fix.

## Gate rule

This section is the single home of the rule. `autorun`, `pr-review`, and `incremental-implementation` link here and do not restate it. Only the orchestrator writes a result; no review agent prints one.

**Severity.** CRITICAL, HIGH, and MEDIUM block. LOW does not; it goes in the summary. A finding with a missing or unknown severity word counts as MEDIUM, so a malformed finding cannot pass by accident.

**Complete output.** Reviewer output must end with a `Not checked:` line or be a single `Could not review:` line. Output that ends with neither counts as could-not-review. Respawn that agent once, supplying anything missing; if it happens again, stop. `Could not review` from a required reviewer after the respawn also stops the run with `Result: ⛔ Could not review (<reason>)`. A required reviewer is never replaced by an inline review.

**Plan gate.** `autorun`'s plan gate reads `plan-review` the same way. A `Re-Define: yes` line stops the run, whatever the severities say. A `plan-review` output with a `Not checked:` line and no `Re-Define:` line counts as could-not-review.

**Merge.** Two findings join only when they describe the same problem at overlapping lines. Keep the higher severity and a fix that resolves both. Different problems on the same lines stay separate. Match findings across passes by identity (location plus the first sentence of `What`), not by number, because numbers restart in each output.

**Overrule.** A finding is set aside only when it contradicts the spec. Name the spec item as the reason. A reviewer's preference, a lean or cleanup argument, or the cost of the fix is not a reason. Each set-aside finding goes on `Overruled:` and is left out of the re-check findings file.

**Fixed means confirmed.** A fix is confirmed by the check that matches the finding:
- no `Evidence:` line: the re-check `reviewer` answers `fixed`;
- `Evidence: <shell command>`: the command passes when run again;
- `Evidence: driven — …`: the agent that reported it, spawned again with only those findings, answers `fixed`.

`not fixed` and `cannot confirm from the code` both mean not fixed; a `cannot confirm` finding also goes on `Unconfirmed:`. When two re-check reviewers run, each gets only its own lens's findings, and any `not fixed` or `cannot confirm from the code` answer for a finding keeps it open. Findings with an `Evidence:` line are left out of the re-check findings file, because the reviewer has no shell to reproduce them.

**Commits.** A re-check spawns a `reviewer` only when the fix pass made commits; with none, there is no new diff to review. A finding without `Evidence:` that is still open then is not fixed, and the pass still counts as one of the two. A reviewer is never spawned from an input file written before a commit: run the script again.

**Result.** Printed after the merged list:

```
Result: ✅ Pass | 🔴 Changes needed | ⛔ Could not review (<reason>)
Overruled: <identity> — <reason>; ... | none
Unconfirmed: <identity>; ... | none
Not checked: <reviewer>: <what>; ... | nothing
```

- `Result:` is `Changes needed` exactly when a blocking finding is neither fixed-and-confirmed nor overruled. Otherwise it is `Pass`, unless a required reviewer could not review.
- `Overruled:` lists each set-aside finding with the spec item behind it.
- `Unconfirmed:` lists findings a re-check answered `cannot confirm from the code`.
- `Not checked:` collects each reviewer's `Not checked:` line, plus leftover uncommitted paths from step 2.

## Completion

Print the merged list in its final state. Mark each finding `fixed`, `not fixed`, or `overruled`, and say what resolved each one that was fixed. Then print the result block above, the number of fix passes used, and the e2e state from `qa-review`'s `E2E:` line.

Record the summary on the feature epic and close out resolved finding issues; beads is the system of record (see [`claude/references/beads.md`](../../references/beads.md)).

Then push the branch (`git push`) to flush any fix commits made during the pass.

Present the summary, then recommend the next move and wait for an explicit go (the step-handoff contract in `feature-workflow`): the `document` skill, the final documentation pass and PR. If `finding:*` issues were filed, say so and recommend fixing or consciously deferring them first. Under `autorun`, proceed directly; Define and the PR are the only human gates there.
