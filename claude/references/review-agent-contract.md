# Review Agent Contract

Shared baseline that all review agents (`senior-review`, `efficiency-review`,
`ponytail-review`, `security-scan`, `qa-review`, `design-review`, `plan-review`,
`pr-security`, `pr-tests`) adhere to. Each agent's
file cites this reference and then states its own deviations inline — don't duplicate here
what's stated there.

## Posture

**Read-only on code.** Review agents do not fix, edit, commit, or push code unless their
individual file explicitly permits an exception. They review and report; the caller (or the
orchestrator) applies fixes and re-invokes.

## Do not fix / commit / push

Never apply patches, stage files, commit, or push — except where an agent's own file
explicitly grants a narrow exception (currently only `qa-review`, which may commit e2e fixes
but never pushes).

## Severity vocabulary

Use this fixed vocab, most severe first, in all findings lists:

`CRITICAL` / `HIGH` / `MEDIUM` / `LOW` / `INFO`

Present findings ordered by severity, blockers first. The emoji for each word and the
finding layout are in [`review-findings-format.md`](review-findings-format.md).

## Status protocol

Every review agent ends with the closing block's `STATUS:` line, which uses
[`subagent-status-protocol.md`](subagent-status-protocol.md) (`DONE` / `DONE_WITH_CONCERNS` /
`NEEDS_CONTEXT` / `BLOCKED`).

## Beads

Record findings per the beads contract in [`beads.md`](beads.md) **only when the caller
asks**; by default just return them inline. When a finding does become an issue (by you or
the spawner), it carries the lens label `finding:<lens>` from the labels registry in
[`beads.md`](beads.md) — e.g. `finding:security` for a `security-scan` finding.

## Return shape

Every review agent returns the format in [`review-findings-format.md`](review-findings-format.md).
An agent's **Return** section links there and keeps only its own extras.
