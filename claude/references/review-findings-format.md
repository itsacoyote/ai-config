# Review Findings Format

The one layout for review output. Every review agent returns it, and every skill that shows
review results to the developer shows it. Link here; do not copy it. Severity words are
defined in [`review-agent-contract.md`](review-agent-contract.md).

An agent prints no result. The orchestrator writes the `Result:` line, as set out in
[the gate rule](../skills/validate/SKILL.md#gate-rule). Order: optional summary sentence,
`Re-check:` list, findings (most severe first), agent extras, last line.

## Findings

Findings are a numbered list. CRITICAL, HIGH, and MEDIUM start with a header line,
`N. <emoji> <SEVERITY> · <location>`:

| Emoji | Severity |
|---|---|
| 🔴 | CRITICAL |
| 🟠 | HIGH |
| 🟡 | MEDIUM |
| 🟢 | LOW |

Under the header, each field is on its own line, in this order: `What:` the problem,
`Impact:` what goes wrong if it is not fixed, `Fix:` the change to make, `Evidence:`
(optional, see below). LOW is one line: `N. 🟢 LOW · <location> — <problem>. Fix: <fix>.`

In a PR review, every finding also has a `Comment:` line (a LOW finding gets it as a second
line). It is the text to post. It follows
[pr-review's Comment style](../skills/pr-review/SKILL.md#comment-style). It has no emoji, no
finding numbers, and no result wording.

## Evidence

One `Evidence:` line, after `Fix`, in one of two forms:

- `Evidence: <shell command>`: the proof is a command the agent ran (a suite, a script). A
  fix is confirmed by running it again.
- `Evidence: driven — <what was done>`: the proof is the agent driving the running app. A fix
  is confirmed by spawning the same agent again with only those findings.

## Re-check and agent extras

When the dispatch gives findings to confirm, print a `Re-check:` list first, one line per
finding given: `<identity> — fixed | not fixed | cannot confirm from the code`.

An agent may add its own lines between the findings and the last line: `qa-review` prints
`Suites:`, `E2E:`, and `QA:`; `plan-review` prints `Re-Define:`. Extras never replace a field.

## Last line

Every review ends with `Not checked: <what was not checked> | nothing`. Nothing follows it.
No findings: the optional summary sentence, then this line. A lens that does not apply is the
same; put the reason in `Not checked`.

When there is nothing to review, an input is missing, or the head ids differ, print only
`Could not review: <reason>`. An empty diff is `Could not review: nothing to review`, checked
before the lens check.

## Location

- Use one repo-relative `path:line` at the PR head or working tree. No line ranges, absolute
  paths, leading `/`, or `..`.
- If the subject is not a file line, use a named thing: a bead ID, a spec section, a URL. A
  missing test points at the untested source line.
- In a PR review, the header location is a head-side line inside the diff hunks. The Comment
  is posted there. If the real problem is on another line (for example a caller), `What` names
  that `path:line`. With no line in the hunks, the Comment goes in the review body.

## Identity

A finding's identity is its location plus the first sentence of `What` (for a LOW finding,
of the problem). Use it to match findings across passes. Do not use the number: numbers
restart in each output. If a fix moved the line, match on file and first sentence.

## CI

Reviews never report CI check results as findings ("test X fails in CI"). CI belongs to the
PR owner. A missing test ("branch Y has no test") is a coverage finding and is allowed. A
reviewer may read CI status to avoid re-running test suites.

## How agents get this file

Every orchestrator passes this file's absolute path in each review dispatch (a skill
resolves it as `${CLAUDE_SKILL_DIR}/../../references/review-findings-format.md`). An agent
with no path passed reads `~/.claude/references/review-findings-format.md`. An agent reads
this file before it writes output.

## Bead titles

A bead filed from a finding uses the severity word only, with no emoji.

## Examples

```
Reviewed the retry change in the upload client.

1. 🟠 HIGH · src/upload/client.ts:88
What: The retry loop has no delay, so it re-sends at once after each failure.
Impact: A provider outage turns into a burst of requests from every client.
Fix: Before each retry, wait longer each time, up to a maximum.
Evidence: npm test -- upload/retry

2. 🟢 LOW · src/upload/client.ts:20 — `MAX_TRIES` is exported but only used here. Fix: remove the `export`.

Not checked: behavior against the real provider
```

PR review adds a line to finding 1:

```
Comment: This retries with no delay. During an outage every client re-sends at once. Wait longer before each retry.
```

No findings:

```
Reviewed the config loader change.

Not checked: nothing
```
