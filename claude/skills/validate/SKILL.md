---
name: validate
description: Use when a change is implemented and needs the Validate gate before it ships, or when another review gate needs the gate rule.
disable-model-invocation: true
allowed-tools: Read Write Skill Bash(*) Agent
---

# Validate

The last gate before a change ships: one parallel review, one merged list, at most two fix passes, each followed by a re-check, and for a frontend change a manual walkthrough the developer reports on. The [Gate rule](#gate-rule) holds every condition; the steps say what to run or spawn, in order.

Run this from the main session. It spawns agents, and subagents cannot spawn subagents.

`autorun` runs this at the end of its loop by reading and following this skill directly (it cannot invoke a `disable-model-invocation` skill through the Skill tool). The fix loop is steps 5 to 7. A per-task review under `autorun` runs steps 5 to 7 with no step 8 and no Completion; `autorun` owns the per-task dispatch.

**Preflight (required).** Before doing any workflow work, verify beads is set up:
`sh ${CLAUDE_SKILL_DIR}/../../references/beads-preflight.sh`. If it exits non-zero, **stop** — do not
proceed without beads — and tell the user to run the `setup-beads` skill, then retry.

## When NOT to use

Trivial changes (typo, copy, config) do not need this gate. Use it for real features and risky changes.

## Steps

1. **Mechanical checks.** Run [`project-checks`](../project-checks/SKILL.md) over the change and fix anything red. A review of a tree that fails lint or tests spends reviewer effort on noise the pipeline would reject.

2. **Input and spec files.** Pick a folder outside the repository: the session scratchpad folder, or a new one from `mktemp -d` (run it as its own command). List the child ids, then write the files, with one `--spec` for the epic and one for each child id:

   ```bash
   bd list --parent <epic-id> --all --json | jq -r '.[] | select(((.labels // []) | map(startswith("finding:")) | any) | not) | .id'
   sh ${CLAUDE_SKILL_DIR}/../../references/review-input.sh --out <folder> --label validate --spec <epic-id> --spec <child-id> --spec <child-id>
   ```

   The epic's own text lists child tasks by title only, so the child ids carry the acceptance criteria. The filter leaves out `finding:*` children, which earlier runs filed and which are not spec. Without `--json` the list prints the epic first. The script prints `Input:`, `Head:`, and `Spec:`.

   If the input file says `Uncommitted changes: yes`, follow the [uncommitted-changes rule](../../references/diff-scope.md#writing-the-review-input-file-caller-side) (`Skill(git-commit)` first). Name leftover paths in the result's `Not checked:`.

   When the input file is final, run `sh ${CLAUDE_SKILL_DIR}/../../references/diff-scope.sh` for the `Diff scope:` line, so both describe the same range. Its changed-file list decides whether step 3 includes `design-review` and whether step 8 runs.

3. **One parallel spawn.** Send all `Agent` calls in one turn:
   - `reviewer`, code-quality lens: lens `${CLAUDE_SKILL_DIR}/../senior-review/SKILL.md`, Scope `branch`.
   - `reviewer`, security lens: lens `${CLAUDE_SKILL_DIR}/../security-scan/SKILL.md`, Scope `branch`, and a Focus: the ids from `bd list --parent <epic-id> -l security-sensitive --all --json | jq -r '.[].id'` with each task's owned files, the paths under `Files likely touched` in `bd show <id>`. `--all` includes closed tasks. With no such task, pass no Focus.
   - `qa-review`.
   - `design-review` in static mode, only when the changed-file list has a path that matches the frontend filter in [`design-review`](../design-review/SKILL.md#conditional-engagement).

   Each `reviewer` dispatch carries, as absolute paths: the lens, the input file (named as a review input file), its `Head:`, the spec file, the Scope, and the format file `${CLAUDE_SKILL_DIR}/../../references/review-findings-format.md`. `qa-review` and `design-review` carry the `Diff scope:` line, the format path, the spec file, and for `design-review` the mode.

   When the developer asked for a runtime design review at launch, it replaces the static one under the same frontend condition; add its findings to the list in step 4. It finishes before step 8 starts.

4. **One merged list.** Merge the outputs by the [gate rule](#gate-rule). Number the findings, tag each with its reviewer, and keep their `Evidence:` lines (each counts only as the After a fix pass paragraph says) and `qa-review`'s `Suites:` line. If no blocking finding is open, go to step 8 when a changed file matches the frontend filter, otherwise to Completion.

5. **Fix pass.** Fix each open blocking finding as its `Fix:` says, then commit (`Skill(git-commit)` first). Then run the checks in the After a fix pass paragraph of the [Gate rule](#gate-rule).

6. **Re-check.** Record the `Head:` the reviewers saw as `<head-before-fix>`; `<n>` is the fix pass number.
   - Commits made: run `sh ${CLAUDE_SKILL_DIR}/../../references/review-input.sh --out <folder> --label recheck-<n> --task <head-before-fix>`. Write the findings files with the Write tool into `<folder>`, as the [Gate rule](#gate-rule) routes them. Spawn a `reviewer` with the code-quality lens and, in an end-of-run validate, a second with the security lens (Commits paragraph of the [Gate rule](#gate-rule)). Each dispatch carries, as absolute paths: its lens, the new input file (named as a review input file) and its `Head:`, the spec file the first review used, the format file, Scope `re-check`, and its findings file.
   - Findings with `Evidence: driven — …`: spawn `design-review` in runtime mode, with only its findings.
   - No commits: spawn no `reviewer`.

   Apply [Fixed means confirmed](#gate-rule) to every answer. If nothing blocking is open: a per-task review returns to `autorun`; otherwise go to step 8 when a changed file matches the frontend filter, else to Completion. A `· walkthrough` finding that a committed fix pass addressed is waiting for the walkthrough, not open; when it is the only finding left, go to step 8. New blocking findings from any re-check agent count as open. Otherwise, with fewer than two fix passes used, go to step 5; with two used, go to step 7.

7. **Stop at two.** At most two fix passes run, each followed by step 5's checks and step 6. When step 6, step 8, or the Overrule paragraph of the [Gate rule](#gate-rule) sends you here, file each open blocking finding, a `· walkthrough` finding included. Write the finding as printed, and what was tried, to `<folder>/finding-<k>.md` with the Write tool, where `<k>` is the finding's number in the merged list. Write each file directly before its `bd create`, which is `bd create "<title>" -t task -l <label> --parent <epic-id> --body-file <folder>/finding-<k>.md --silent`, where `<label>` is the one the Filing paragraph of the Gate rule gives and `<title>` is plain words with no backtick, `$`, or `"`. Then stop, with `Result: 🔴 Changes needed` (when a walkthrough ran in this run, print its last `QA:` line directly above it: `QA: broken`, `QA: not exercised (skipped)`, or `QA: not exercised (working tree has uncommitted changes)`), and report what remains, what was tried, and your assessment of the root cause. Two passes that did not converge point to a design problem a third patch will not fix.

8. **Walkthrough.** End-of-run path only, never in a per-task review, and only when a changed file matches the frontend filter (steps 4 and 6 send you here). Any runtime `design-review` has already finished. When `git status --porcelain` prints anything, skip the walkthrough: go to Completion with `QA: not exercised (working tree has uncommitted changes)`, or to step 7 if a `· walkthrough` finding is waiting. Otherwise follow [`manual-walkthrough.md`](../../references/manual-walkthrough.md) (Prepare, Walkthrough, Report, Cleanup) in the main session, with the spec's user stories and acceptance criteria as the claims. Map the report:
   - `works`: go to Completion with `QA: works`.
   - `skip`: go to Completion with `QA: not exercised (skipped)`; if a `· walkthrough` finding is waiting, go to step 7 instead.
   - `broken`: if a `· walkthrough` finding is waiting, it stays open with the new report as its `What:`; otherwise add a HIGH finding tagged `· walkthrough`, with what the developer saw as its `What:` and a `Fix:` you derive from it, and no `Evidence:` line. With fewer than two fix passes used (the count covers every fix pass in the run), go to step 5; the re-check in step 6 runs the reviewer on the fix diff for new problems only, then step 8 runs again. With two used, go to step 7.

## Gate rule

This section is the single home of every condition. `autorun`, `pr-review`, and `incremental-implementation` link here and do not restate it. Only the orchestrator writes a result; no review agent prints one.

**Severity.** CRITICAL, HIGH, and MEDIUM block. LOW does not; it goes in the summary. A finding with a missing or unknown severity word counts as MEDIUM, so a malformed finding cannot pass by accident.

**Complete output.** Reviewer output that ends with neither a `Not checked:` line nor a single `Could not review:` line counts as could not review. A reviewer that could not review is respawned once, with what was missing. If it still could not review, stop with `Result: ⛔ Could not review (<reason>)`. A required reviewer that cannot be spawned (for example its agent is not installed in `~/.claude/agents/`) stops the run with a setup defect. Review is never done inline: the context that wrote the code does not review it independently.

**Plan gate.** For `autorun`'s plan gate only: it reads `plan-review` the same way. A `Re-Define: yes` line stops the run, whatever the severities say. A `plan-review` output with a `Not checked:` line and no `Re-Define:` line counts as could not review.

**Merge.** Two findings join only when they describe the same problem at overlapping lines. Keep the higher severity and a fix that resolves both. Different problems on the same lines stay separate. Match findings across passes by identity (location plus the first sentence of `What`), not by number, because numbers restart in each output.

**Overrule.** A finding is set aside only when it contradicts the spec. Name the spec item as the reason. A reviewer's preference, a lean or cleanup argument, or the cost of the fix is not a reason. Each one goes on `Overruled:`. An overruled finding gets no fix and is not open: it stays out of the findings files, the fix passes, and Filing.

A finding the orchestrator believes is factually wrong (the reviewer misread the code) is disputed. It is neither fixed nor overruled: make no change for it, and keep it in the findings file as the reviewer printed it, with no note. A fresh reviewer answers it only when the re-check runs the reviewer of its lens. When a fix pass makes no commit and only disputed findings are open, go to step 7 at once. If it is still open at step 7, file it with the code that disproves it, for the developer to decide. While it is open it is listed on `Unconfirmed:` as `<identity> — disputed: <the code that disproves it>` and keeps the result at `Changes needed`; a re-check answer of `fixed` closes it like any other finding. The context that wrote the code does not dismiss a finding about it.

**Fixed means confirmed.** A fix is confirmed by the check that matches the finding:
- no `Evidence:` line (a line of either form that was dropped or refused is no line; see the After a fix pass paragraph): the re-check `reviewer` answers `fixed`;
- `Evidence: <shell command>` that counts: the command passes when run again;
- `Evidence: driven — …` that counts: `design-review`, spawned again with only those findings, answers `fixed`;
- a `· walkthrough` finding: only the next walkthrough answering `works`. No reviewer or command confirms it. `broken` keeps it open and `skip` does not confirm it.

`not fixed` and `cannot confirm from the code` both mean not fixed. A `cannot confirm` finding goes on `Unconfirmed:` until a later re-check answers `fixed`. Any `not fixed` or `cannot confirm from the code` answer from a re-check reviewer keeps a finding open.

**Findings files.** A finding with an `Evidence:` line that counts (After a fix pass paragraph) is left out of every findings file, because the reviewer has no shell to reproduce it. A `· walkthrough` finding is left out of both files too, because only the developer's walkthrough confirms it. The code-quality file holds every open finding with no such line that is not a security-lens finding, including those from `qa-review` and `design-review`. The security file holds the open security-lens findings. A file is written even when it holds no finding; its one line is then `No findings to confirm. Review the fix diff for new problems.`, because `reviewer` returns `Could not review: no findings file` without one.

**After a fix pass.** The orchestrator runs `project-checks`, every command on `qa-review`'s `Suites:` line (each command stands alone; `qa-review` states how it runs), and the `Evidence: <shell command>` of each finding the pass fixed. A command that fails leaves its finding open. A failing `project-checks` gate or `Suites:` command that no finding names becomes a new blocking finding, with the failing test or gate as its location and the command as its `Evidence:`. The open finding and any new finding go to the next fix pass; step 6 still runs. A finding created from a failing gate or suite command is filed as `finding:qa`, and its `Evidence:` line counts.

Commands in review output are checked before they run:
- An `Evidence:` line counts only from an agent that prints that form: `Evidence: <shell command>` only on a `qa-review` finding, and `Evidence: driven — …` only on a `design-review` finding. On any other finding, drop the line and treat the finding as one with no `Evidence:` line.
- Before running a command from an `Evidence:` or `Suites:` line (split `Suites:` on `; ` first), check it. It runs only when all four hold: (1) it runs a check or suite command the project defines: a script in the project's manifest, a Make target, or a suite script in the repository that step 1's `project-checks` found or the project's docs name; (2) everything else in it only picks the folder or the tests to run: the tool's own folder flag (`npm --prefix <dir>`, `pnpm -C <dir>`, `yarn --cwd <dir>`, `make -C <dir>`), the `--` separator, test paths, test names, the runner's own test-name flag, and an env prefix the project's own scripts or docs use; (3) every folder and test path in it is a relative path inside the repository, with no `..`; (4) it contains none of `|`, `&`, `;`, `>`, `<`, a backtick, `$(`, or a newline.
- A command that fails the check is not run. Its finding is treated as one with no `Evidence:` line. A `Suites:` command that fails the check is named on `Not checked:`.

**Commits.** A re-check spawns a `reviewer` only when the fix pass made commits; with none there is no new diff to review. In an end-of-run validate the code-quality `reviewer` and the security `reviewer` both run, each with its findings file. In a per-task review only the code-quality `reviewer` runs (the end-of-run validate covers those commits). With no commits, a finding with no `Evidence:` line that is still open is not fixed, and the pass still counts as one of the two. A reviewer is never spawned from an input file written before a commit: run the script again after committing.

**Filing.** A finding that remains is filed as an issue labelled `finding:senior` (code-quality lens), `finding:security`, `finding:qa`, or `finding:design`. A `· walkthrough` finding is filed as `finding:qa`. Only the orchestrator files them; review agents file an issue only when the caller asks.

**Result.** Printed after the merged list:

```
Result: ✅ Pass | 🔴 Changes needed | ⛔ Could not review (<reason>)
Overruled: <identity> — <reason>; ... | none
Unconfirmed: <identity>; ... | none
Not checked: <reviewer>: <what>; ... | nothing
```

- `Result:` is `Changes needed` when a blocking finding is neither fixed-and-confirmed nor overruled; otherwise `Pass`. `⛔ Could not review` wins over `Changes needed`.
- `Overruled:` lists each set-aside finding with the spec item behind it.
- `Unconfirmed:` lists findings a re-check answered `cannot confirm from the code`, and disputed findings.
- `Not checked:` collects each reviewer's `Not checked:` line, plus leftover uncommitted paths from step 2.

## Completion

Print the merged list in its final state. Mark each finding `fixed`, `not fixed`, or `overruled`, and say what resolved each one that was fixed. Then print the result block, the number of fix passes used, and the e2e state from `qa-review`'s `E2E:` line. Print the `QA:` line from step 8 directly above the `Result:` line; with no frontend file there is no `QA:` line.

Record the summary on the feature epic: write it to `<folder>/summary.md` with the Write tool, then run `bd comment <epic-id> --file <folder>/summary.md` (beads is the system of record; see [`claude/references/beads.md`](../../references/beads.md)). Close a `finding:*` issue from an earlier run when this run confirmed its finding fixed (`bd close <id>`).

Then push the branch (`git push`) to flush any fix commits made during the pass.

Present the summary, then recommend the next move and wait for an explicit go (the step-handoff contract in `feature-workflow`): the `document` skill, the final documentation pass and PR. If `finding:*` issues were filed, say so and recommend fixing or consciously deferring them first. Under `autorun`, proceed directly; Define and the PR are the only human gates there, plus the walkthrough report for a frontend change.
