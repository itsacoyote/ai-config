# 15. Vendor ponytail's review skill instead of installing the plugin

Date: 2026-12-07

Status: Superseded by [ADR 0018](0018-one-reviewer-agent-single-pass-validate.md)

Tracking: beads epic for branch `feat/ponytail`

## Context

[ponytail](https://github.com/DietrichGebert/ponytail) (MIT) is a prompt-based ruleset for
"the least code that works", plus a review skill, `ponytail-review`, that checks a change for
bugs, risk, behavior at the expected load, risky code without a test, speed, and code to cut,
and writes each finding as *what this is / problem / fix / if we skip it*.

Its Claude Code distribution is a plugin. The plugin registers `SessionStart`,
`SubagentStart`, and `UserPromptSubmit` hooks (Node) that inject the ruleset into every
session and every subagent, a "band" that writes a per-turn row to
`~/.config/ponytail/band/<project>.csv` by default, and an offer to replace the statusline.
The ruleset tells the model to end every reply with what it skipped, and to mark deferred
limits with `shortcut:` comments.

That collides with this library: the reply contract in `claude/CLAUDE.md` (last line is
`**Your move:**`), `claude/rules/commenting.md` (no "revisit if" tails — file an issue), the
custom statusline, and the reviewer subagents that would all receive the injected ruleset.
The plugin also lives in Claude's plugin cache, outside git and outside `link.sh`
(ADR 0013).

## Decision

- Copy upstream `skills/ponytail-review/SKILL.md` into `claude/skills/ponytail-review/`,
  body unchanged, pinned to a recorded upstream commit, with the MIT license and attribution
  beside it. Only the frontmatter is rewritten: the description in this repo's "Use when…"
  form, plus local `allowed-tools` and `license` fields.
- Wrap it in a thin read-only `ponytail-review` agent.
- Run it where the workflow already reviews: per task (in place of `efficiency-review`, which
  stays as the home of the simplification criteria `senior-review` links to), in
  `validate` Round 1 in parallel with `senior-review`, and as a pass in `pr-review`. The
  workflow skills stay the orchestrators.
- Do not install the plugin, its hooks, band, statusline, or the always-on `ponytail`
  ruleset. Updating means copying the skill again at a new commit, by hand.
- Claude only; Codex and Pi are unchanged (ADR 0006).

## Consequences

### Positive

- The review runs only where the workflow puts it; other sessions and subagents are
  unaffected.
- The text is versioned and reviewable in git and ships through `link.sh` like every other
  skill.
- No Node dependency, no per-turn ledger, no settings changes.

### Negative / trade-offs

- Upstream improvements arrive only when someone re-vendors.
- The implementer does not get the "smallest change" ruleset while writing code; it gets the
  review after each task instead.
- Per-task reviews cost more than `efficiency-review`, because ponytail reads callers, not
  only the diff.

## Alternatives considered

- **Install the full plugin and call `/ponytail-review` from the workflow skills.** Rejected:
  the always-on hooks change every session and subagent, conflict with the reply contract,
  commenting rule, and statusline, and put a workflow dependency outside the repo.
- **Fold ponytail's ideas into `senior-review` and `efficiency-review`.** Rejected: no
  separate, nameable pass, and no clean way to take upstream updates.
- **Install the skills only (`npx skills add`).** Rejected: still outside git and `link.sh`,
  and it brings the always-on `ponytail` skill and the commands this library does not use.
