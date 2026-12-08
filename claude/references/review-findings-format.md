# Review Findings Format

The one layout for review output. Every review agent returns it. Every skill that shows
review results to the developer shows it. Agents and skills link here; they do not copy it.

Severity words are defined in [`review-agent-contract.md`](review-agent-contract.md). Status
values are defined in [`subagent-status-protocol.md`](subagent-status-protocol.md).

## Findings

Findings are a numbered list. Most severe first.

Each finding starts with one header line:

`N. <emoji> <SEVERITY> · <location>`

| Emoji | Severity |
|---|---|
| 🔴 | CRITICAL |
| 🟠 | HIGH |
| 🟡 | MEDIUM |
| 🟢 | LOW |
| ⚪ | INFO |

Under the header, each field is on its own line, in this order:

- `What:` the problem.
- `Impact:` what goes wrong if it is not fixed.
- `Fix:` the change to make.

In a PR review, each finding with an in-hunk location also has a `Comment:` line. It is the text to post. It follows
[pr-review's Comment style](../skills/pr-review/SKILL.md#comment-style). It has no emoji, no
finding numbers, and no Result wording.

Optional: one summary sentence above the findings.

An agent may add its own extra lines between the findings and the closing block. Extras never
replace a field.

No findings: the optional summary sentence, then the closing block with `Result: ✅ Pass`,
`Blocking: none`, and `Not blocking: none`.

## Location

- Use one repo-relative `path:line` at the PR head or working tree.
- No line ranges. No absolute paths. No leading `/`. No `..`.
- If the subject is not a file line, use a named thing: a bead ID, a spec section, a URL.
- A missing test points at the untested source line.
- In a PR review, the header location is a head-side line inside the diff hunks. The Comment
  is posted there. If the real problem is on another line (for example a caller), `What` names
  that `path:line`.
- A finding with no line inside the hunks goes in the review body, not in a Comment.

## Identity

A finding's identity across rounds is its location plus the first sentence of `What`. Use it
for overrules and carry-over. Do not use the number: numbers restart each round. If a fix
moved the line, match on the same file and the same first sentence.

## Closing block

Every review output ends with this block. Fields in this order:

```
Result: ✅ Pass | 🔴 Changes needed | ⛔ Could not review (reason)
Blocking: #<number> <SEVERITY>, ... | none
Not blocking: #<number> <SEVERITY>, ... | none
Not checked: <what was not checked> | nothing
STATUS: <status from the protocol>
```

Rules:

- CRITICAL, HIGH, and MEDIUM findings block. LOW and INFO do not.
- Findings decide `Pass` or `Changes needed`. If the Result line disagrees, the findings win.
- `Could not review` always stands. Findings never turn it into `Pass`.
- A gate passes only on `Result: ✅ Pass`.
- `STATUS:` is the last line. Nothing follows it.
- Choose the status:
  - `DONE`: `Pass` or `Changes needed`, with no other concern.
  - `DONE_WITH_CONCERNS`: `Pass` or `Changes needed`, plus a concern that is not a finding
    (for example a risk outside the diff). Say the concern in `Not checked`.
  - `NEEDS_CONTEXT`: `Could not review`, and the caller can supply what is missing (for
    example the spec or the diff scope).
  - `BLOCKED`: `Could not review`, and a re-dispatch will not help (for example an empty diff
    or a tool denial).
- No closing block means `Could not review`. Re-spawn the agent once.
- An empty diff is `Could not review` with the reason "nothing to review". Check for an empty
  diff before the lens check below.
- If the lens does not apply (for example no frontend files) or there is no behavior to
  test, the result is `Pass`. Put the reason in `Not checked`.
- In a PR review, `Pass` means nothing blocking was found. It is not an approval. The closing
  block is never posted.
- In a PR review, the combined `Result` shown to the developer reads `✅ Pass (can approve)`,
  `🔴 Changes needed (do not approve)`, or `⛔ Could not review (<reason>) (do not approve yet)`.
  The approval decision stays with the developer.

## Combining results

An orchestrator that runs several reviewers shows one combined result per round.

- One merged findings list, renumbered. A header may end with `· <reviewer>`.
- `Result` precedence: `Could not review`, then `Changes needed`, then `Pass`.
- `Not checked` is the union, each entry prefixed with the reviewer name.
- `STATUS` is the worst agent status, in this order: `DONE` < `DONE_WITH_CONCERNS` <
  `NEEDS_CONTEXT` < `BLOCKED`.
- Optional line `Overruled:` names each overruled finding by its identity, not its number.

Any combined result (a round, or the final-state summary after fix rounds) keeps fixed and
overruled findings in the list and ends each one's header with `(fixed)` or `(overruled)`. A
marked finding is listed in neither `Blocking` nor `Not blocking`, and the rule "the findings
win" does not count it.

## CI

Reviews never report CI check results as findings, and never list them in the closing block.
CI belongs to the PR owner. A reviewer may read CI status to avoid re-running test suites.

- Not allowed: "test X fails in CI". This is a CI finding.
- Allowed: "branch Y has no test". This is a coverage finding.

## How agents get this file

- Every orchestrator passes this file's absolute path in each review dispatch. A skill
  resolves it as `${CLAUDE_SKILL_DIR}/../../references/review-findings-format.md`. The passed
  path comes first.
- An agent with no path passed reads `~/.claude/references/review-findings-format.md`.
- An agent reads this file before it writes output.

## Bead titles

A bead filed from a finding uses the severity word only, with no emoji.

## Example

```
Reviewed the retry change in the upload client.

1. 🟠 HIGH · src/upload/client.ts:88
What: The retry loop has no delay, so it re-sends at once after each failure.
Impact: A provider outage turns into a burst of requests from every client.
Fix: Before each retry, wait longer each time, up to a maximum.

2. 🟡 MEDIUM · src/upload/client.ts:112
What: A failed upload with status 413 is retried, though a retry cannot succeed.
Impact: Three wasted requests per oversized file, then the same error.
Fix: Return the error at once for 4xx statuses other than 429.

3. 🟢 LOW · src/upload/client.ts:20
What: `MAX_TRIES` is exported but only used in this file.
Impact: A wider public surface than needed.
Fix: Remove the `export`.

Result: 🔴 Changes needed
Blocking: #1 HIGH, #2 MEDIUM
Not blocking: #3 LOW
Not checked: behavior against the real provider
STATUS: DONE
```

PR review: the same finding with a `Comment`.

```
1. 🟠 HIGH · src/upload/client.ts:88
What: The retry loop has no delay, so it re-sends at once after each failure.
Impact: A provider outage turns into a burst of requests from every client.
Fix: Before each retry, wait longer each time, up to a maximum.
Comment: This retries with no delay. During an outage every client re-sends at once. Wait longer before each retry, up to a maximum.
```

No findings:

```
Reviewed the config loader change.

Result: ✅ Pass
Blocking: none
Not blocking: none
Not checked: nothing
STATUS: DONE
```
