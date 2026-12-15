# Review Findings Format

The one layout for review output, returned by every review agent and shown by every skill
that shows review results. Link here; do not copy it. Severity words are defined in
[`review-agent-contract.md`](review-agent-contract.md).

An agent prints no result. The orchestrator writes the `Result:` line, as set out in
[the gate rule](../skills/validate/SKILL.md#gate-rule). Order: optional summary sentence (it
has no number; only findings are numbered), `Re-check:` list, findings (most severe first),
agent extras, last line.

## Findings

Findings are a numbered list. CRITICAL, HIGH, and MEDIUM start with a header line,
`N. <emoji> <SEVERITY> · <location>`. The emoji are 🔴 CRITICAL, 🟠 HIGH, 🟡 MEDIUM,
🟢 LOW.

Under the header, each field is on its own line, in this order: `What:` the problem,
`Impact:` what goes wrong if it is not fixed, `Fix:` the change to make. LOW is one line:
`N. 🟢 LOW · <location> — <problem>. Fix: <fix>.`

When a dispatch names two or more lenses, the output is one merged list, numbered once, and each
header ends with ` · <lens>` after the location (`code-quality`, `tests`, `security`); a LOW line
carries the tag before its dash, as `N. 🟢 LOW · src/a.ts:3 · tests — <problem>. Fix: <fix>.` With one lens there is no tag.

Optional lines go directly under the finding, under a LOW line too, in this order:
`Evidence:` (see below), then `Comment:`. In a PR review every finding has a `Comment:`. It is
the text to post. It follows
[pr-review's Comment style](../skills/pr-review/SKILL.md#comment-style). It has no emoji, no
finding numbers, and no result wording.

## Evidence

One `Evidence:` line, in one of two forms:

- `Evidence: <shell command>`: a command the agent ran (a suite, a script). It exits non-zero
  while the problem exists and zero once it is fixed: a test or a suite, not a search. A fix is
  confirmed by running it again.
- `Evidence: driven — <what was done>`: the agent drove the running app. A fix is confirmed by
  spawning the same agent again with only those findings.

## Re-check and agent extras

When the dispatch gives findings to confirm, print a `Re-check:` line, then one line per
finding given: `- <location> <first sentence of What> — <answer>`. The answer is `fixed`,
`not fixed`, or `cannot confirm from the code`; it is the text after the last ` — ` on the
line. New problems found in the fix diff follow the list as normal findings.

An agent may add its own lines between the findings and the last line: `qa-review` prints
`Suites:`, `E2E:`, and `QA:`; `plan-review` prints `Re-Define:`. Extras never replace a field.

## Last line

A review ends with `Not checked: <what was not checked> | nothing`. Nothing follows it. No
findings: the optional summary sentence, then this line. A lens that does not apply is the
same; put the reason in `Not checked`. With two or more lenses, each entry starts with its lens
and every lens that ran is named: `Not checked: code-quality: nothing; tests: callers outside the diff`. A gap every lens shares
(uncommitted changes, checkout not at the PR head) is repeated under each lens.

When the agent cannot review at all, the whole output is the one line
`Could not review: <reason>`. Cases: nothing to review (an empty diff, checked before the lens
check), an input is missing, or the head commit id in the input file differs from the one the
caller gave.

## Location

- Use one repo-relative `path:line` at the PR head or working tree. No line ranges, absolute
  paths, leading `/`, or `..`.
- If the subject is not a file line, use a named thing: a bead ID, a spec section, a URL. A
  missing test points at the untested source line.
- In a PR review, the location is a head-side line inside the diff hunks, and the Comment is
  posted there. If the problem is on another line (a caller, say), `What` names that
  `path:line`. With no line in the hunks, the Comment goes in the review body.

## Identity

A finding's identity is its location plus the first sentence of `What` (for a LOW finding,
of the problem). Use it to match findings across passes. Do not use the number: numbers
restart in each output. If a fix moved the line, match on file and first sentence.

A bead filed from a finding uses the severity word only in its title, with no emoji.

## CI

Reviews never report CI check results as findings ("test X fails in CI"); CI belongs to the
PR owner. A missing test ("branch Y has no test") is allowed. A reviewer may read CI status.

## How agents get this file

Every orchestrator passes this file's absolute path in each review dispatch (a skill
resolves it as `${CLAUDE_SKILL_DIR}/../../references/review-findings-format.md`). With no
path passed, an agent reads `~/.claude/references/review-findings-format.md`. An agent reads
it before it writes output.

## Examples

```
Reviewed the retry change in the upload client.

1. 🟠 HIGH · src/upload/client.ts:88
What: The retry loop has no delay. It re-sends at once after each failure.
Impact: A provider outage turns into a burst of requests from every client.
Fix: Before each retry, wait longer each time, up to a maximum.
Evidence: npm test -- upload/retry

2. 🟢 LOW · src/upload/client.ts:20 — `MAX_TRIES` is exported but only used here. Fix: remove the `export`.

Not checked: behavior against the real provider
```

PR review: `Comment:` comes last, after `Evidence:`.

```
Evidence: npm test -- upload/retry
Comment: This retries with no delay. During an outage every client re-sends at once. Wait longer before each retry.
```

Re-check with no new problems. A review with no findings looks the same, without the
`Re-check:` lines:

```
Re-check:
- src/upload/client.ts:88 The retry loop has no delay. — fixed

Not checked: nothing
```
