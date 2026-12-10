# Review Agent Contract

Shared baseline that all review agents (`reviewer`, `qa-review`, `design-review`,
`plan-review`, `pr-security`, `pr-tests`) adhere to. `reviewer` runs the `senior-review` and
`security-scan` skills as lenses. Each agent's
file cites this reference and then states its own deviations inline — don't duplicate here
what's stated there.

A review "lens" is a skill that `reviewer` runs. It is not a research lens agent (see
[`lens-agent-contract.md`](lens-agent-contract.md)).

## Posture

**Read-only on code.** Review agents do not fix, edit, commit, or push code. They review and
report; the caller (or the orchestrator) applies fixes and re-invokes.

## Severity vocabulary

Use this fixed vocab, most severe first, in all findings lists:

`CRITICAL` / `HIGH` / `MEDIUM` / `LOW`

Present findings ordered by severity. The emoji for each word and the finding layout are in
[`review-findings-format.md`](review-findings-format.md).

## Status protocol

Review agents print no `STATUS:` line. They end with the `Not checked:` line, or with the
single `Could not review:` line, as set out in
[`review-findings-format.md`](review-findings-format.md).
[`subagent-status-protocol.md`](subagent-status-protocol.md) is for work subagents.

## Beads

Record findings per the beads contract in [`beads.md`](beads.md) **only when the caller
asks**; by default just return them inline. The orchestrator files the findings that remain.
A filed issue carries the lens label `finding:<lens>` from the labels registry in
[`beads.md`](beads.md) — e.g. `finding:security` for a `security-scan` finding.

## Return shape

Every review agent returns the format in [`review-findings-format.md`](review-findings-format.md).
An agent's **Return** section links there and keeps only its own extras.
