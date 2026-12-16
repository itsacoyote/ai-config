# 21. `clwt pr` builds the review diff with local git

Date: 2026-12-16

Status: Accepted

Tracking: beads issue ai-config-d5s, branch `fix/clwt-large-pr-diff`

Amends: [ADR 0014](0014-pr-context-handoff.md).

## Context

ADR 0014 says the context file's `## Diff` section holds `gh pr diff` text. GitHub refuses
that request for a large pull request. The case seen on 2026-12-16 was HTTP 406, "the diff
exceeded the maximum number of files (300)". `clwt pr` then stopped with "gh pr diff failed",
and the developer could not see why, because `clwt` discarded `gh`'s error text. A bare
`/pr-review <n>` failed on the same request.

`clwt pr` already has the commits it needs. It fetches the pull request's head and checks the
worktree out at it. Its `.claude` guard fetches the base branch and runs a local `git diff`
from the merge base, because `gh`'s diff is not tied to the head commit `clwt` verified.

## Decision

1. `clwt pr` does not call `gh pr diff`. The `## Diff` section holds the text of a local
   `git diff` from the merge base to the head commit. The head commit is the one in the file's
   `Head commit:` line. The merge base is computed between that commit and
   `refs/remotes/origin/<base>`.
2. `clwt pr` fetches the base branch before it computes the merge base, from the primary
   checkout. A failed base fetch, merge base, or diff is a failed context fetch under
   ADR 0014: it stops the launch, and under `--no-review` it only warns.
3. The diff command sets its own output options, so the developer's git configuration does
   not change the text.
4. The section's heading, fence rule, and `(none)` line do not change. Readers of the file
   need no change.
5. When a command fails while `clwt pr` builds the context file, the message includes that
   command's error text.
6. A bare `/pr-review <n>` keeps `gh pr diff`. When GitHub refuses the diff as too large, the
   skill prints `gh`'s error, prints `⛔ Could not review` with `clwt pr <n>` as the way to
   review that pull request, and posts nothing.
7. `cwt pr` and `pwt pr` keep `gh pr diff` for now. Harness trees are not synced (ADR 0006).
8. `pr-review` gets no new size rule in this change.

## Consequences

- `clwt pr` prepares a review for a pull request of any size.
- The diff describes exactly the head commit the worktree has checked out.
- `clwt pr --no-review` now fetches the base branch too, because it writes the context file.
- A clone where git cannot compute a merge base (for example a shallow clone) fails the
  context fetch. `gh pr diff` did not need local history.
- The local diff's hunks can differ from GitHub's in rare cases. GitHub rejects a review
  whose inline comment is on a line outside its own hunks.
- The three writers no longer share one diff source. `cwt pr` and `pwt pr` still fail on a
  pull request over GitHub's limit.
- `## Changed files` still comes from `gh`, which caps the list. On a large pull request the
  list is marked `(truncated at N)`.
- A reviewer may not be able to read a very large diff to its end. The gate rule then gives
  `⛔ Could not review`, never a pass.

## Alternatives considered

- **Call `gh pr diff` first and use local git only when it fails.** Rejected: two code paths,
  and the fallback would run only on rare large pull requests.
- **Keep `gh pr diff` and only show its error.** Rejected: large pull requests stay
  unreviewable.
- **GitHub's list-files API.** Rejected: it is paginated, stops at 3000 files, and omits the
  patch of a large file.
- **A local diff in a bare `/pr-review <n>`.** Rejected: the skill is read-only and cannot
  fetch, so a stale `origin/<base>` would give a wrong diff with no warning.
- **A size cap or a split by file groups in `pr-review`.** Not now: no diff over GitHub's
  limit has reached a reviewer yet. A follow-up measures one first.
