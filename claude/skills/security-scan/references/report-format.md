# Security Findings Guidance

Security findings use the shared layout in
[`review-findings-format.md`](../../../references/review-findings-format.md). This file adds
only what is specific to security.

## Dependency and secrets findings

Dependency and secrets findings are ordinary findings in the same numbered list, ordered by
severity with the rest. They have no separate section.

- Dependency: `What` names the package, version, and CVE. `Fix` names the version to upgrade to.
  For a LOW finding, the one-line problem text names them.
- Secrets: `What` names the kind of secret. Never print the secret value. `Fix` says to rotate
  it, remove it from source, and check the commit history.

## Patch text

Patch text goes in `Fix`. Show the vulnerable line and the fixed line. Give patches for
blocking (CRITICAL, HIGH, MEDIUM) findings. Never apply a patch in a review.

## Confidence

Confidence is part of `Impact` (for a LOW finding, of the problem text). State it in words
when it is not high: what you could not trace, and why the finding may be a false positive.

| Confidence | When to use |
| ---------- | ----------- |
| High | The vulnerability is unambiguous. Sanitization is clearly absent. |
| Medium | It likely exists but depends on runtime context, config, or a call path you could not fully trace. |
| Low | A suspicious pattern that may be a false positive. Flag it for human review. |

## Scope and coverage

This is a static scan. It cannot find all runtime vulnerabilities. Name what was not scanned
in the last line, `Not checked:`.
