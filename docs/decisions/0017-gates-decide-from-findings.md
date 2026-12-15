# 17. Gates decide from findings, not the agent's Result line

Date: 2026-12-09

Status: Superseded by [ADR 0018](0018-one-reviewer-agent-single-pass-validate.md)

Tracking: beads epic for branch `fix/ponytail-result-line`

## Context

ADR 0016 gave every review output a closing block whose `Result` line says whether the review
passes. On 2026-12-09 a real `ponytail-review` run printed `Result: 🔴 Changes needed` with one
LOW finding and `Blocking: none`. The format already said "if the Result line disagrees, the
findings win", but no gate applied that sentence: validate, autorun, pr-review, and
incremental-implementation all passed or failed on the literal `Result` line.

A wrong `🔴` wastes up to 3 fix rounds on nothing. A wrong `✅ Pass` with a HIGH finding passes
the gate.

## Decision

- The format states the rule exactly: unless `Result` is `Could not review`, it is
  `Changes needed` exactly when `Blocking` lists a finding.
- A new section, Reading a closing block, is for the orchestrator. It runs a mismatch check on
  each agent's output and shows `Result corrected: <agent> wrote X, findings say Y` when the line
  is wrong. Then it decides the round from the findings, after overrules. The `Result` line
  alone never decides.
- The blocking set is every finding whose header severity blocks, plus every finding the
  `Blocking` line names. An unknown severity word blocks. A `Blocking` entry with no matching
  header makes the block malformed (re-spawn).
- A finding counts as fixed only when a re-run reviewer no longer raises it. The orchestrator's
  `(fixed)` mark never passes a gate.
- validate's gate rule says every `Result` a gate checks, in validate and in skills that link
  its gate rule, is this decided result. Other gates inherit it through their existing links.

## Consequences

- A gate's decision follows the findings in both directions, for every reviewer.
- The rule has one home. No agent file changed.
- The decision fails closed. A LOW finding that an agent itself lists under `Blocking` still
  blocks, so a confused agent can still cost a fix round.
- The decision is prose an orchestrator applies, not a script. A misread is possible; the
  fail-closed rules limit what a misread can let through.

## Alternatives considered

- **Fix only the ponytail agent's wording.** Smallest change, but other agents and the
  dangerous direction (a wrong Pass) stay unguarded.
- **A script that parses closing blocks.** Exact, but a new tool for prose that changes often,
  and the orchestrators read agent output as text anyway.
- **Ignore the `Blocking` line and use header severities only.** Matches the bug more
  literally, but an agent that writes findings in another layout would then pass with a
  correct `🔴`.
