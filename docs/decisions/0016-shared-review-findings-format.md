# 16. One shared output format for review findings

Date: 2026-12-07

Status: Accepted

Amended by: [ADR 0018](0018-one-reviewer-agent-single-pass-validate.md) — removes INFO, the
closing block, and the combining rules; adds the `Evidence:` line.

Tracking: beads epic for branch `feat/review-findings-format`

## Context

Nine review agents return findings in five shapes. `senior-review`, `efficiency-review`,
`design-review`, and `plan-review` return severity / where / what / fix. `security-scan` adds a
Why field and a status line. `pr-security` and `pr-tests` add Why and comment text and use
absolute paths. `ponytail-review` returns four plain-English parts and two verdict lines, with
repo-relative paths. `qa-review` returns Approved / Gaps / Blocked with no severity.
`review-agent-contract.md` said on purpose that there is no shared return shape.

On PR #92 the real `ponytail-review` drifted from its own rules (severity only on group
headings, line ranges, comment text on 2 of 4 findings), and the calling session then
reformatted it again. The developer saw no HIGH / MEDIUM / LOW and no single pass or fail line.
The developer reads every review; a layout that changes per reviewer has to be re-learned on
each read.

## Decision

- A new reference, `claude/references/review-findings-format.md`, defines the one format: a
  numbered list, most severe first; each finding has a header line (number, severity emoji and
  word, one repo-relative `path:line`) and the fields What, Impact, Fix, plus Comment in PR
  review only.
- Every review output ends with a closing block: Result (Pass / Changes needed / Could not
  review), Blocking, Not blocking, Not checked, Status.
- CRITICAL, HIGH, and MEDIUM block a pass; LOW and INFO do not.
- Reviews never report CI results. CI belongs to the PR owner.
- Each agent's Return section links to the reference and keeps only its own extras. Skills
  that show review results to the developer use the same format and do not reformat an agent's
  output.
- Comments posted on a PR keep pr-review's short Comment style.
- The vendored `ponytail-review` skill body stays unchanged (ADR 0015); its agent maps the
  output.

## Consequences

- Review output reads the same from every reviewer, and one line says whether it passes.
- Reviewers with richer native output (ponytail's four parts, security's exploit path) fold it
  into What and Impact; some wording is lost.
- `qa-review` gaps now carry a severity, which the agent must choose.
- MEDIUM now blocks in validate's security round, plan-review, and design-review, so those
  rounds may need more fix iterations.
- LOW and INFO findings no longer block anywhere. Before, validate Round 1 fixed every
  senior-review finding and Round 4 blocked on every QA gap; LOW-only results now pass.
- One file to change when the format changes; every agent follows it.

## Alternatives considered

- **Ponytail's four parts for every agent.** Easiest to read per finding, but a long list
  becomes a wall of text.
- **A short format for agents and a long one for the developer.** The conversion step is where
  #92 drifted.
- **The format inside `review-agent-contract.md`.** Mixes behavior rules with an output layout
  in one long file.
- **A copy in each agent file.** Breaks the single-source rule; the copies would drift.
