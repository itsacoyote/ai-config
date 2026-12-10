---
name: security-scan
description: Use when a code change needs a security audit for security vulnerabilities — injection flaws, authentication and access-control bugs, secrets exposure, weak cryptography, insecure dependencies, and business-logic issues. Reasons about data flows and component interactions like a security researcher (not pattern-matching), across JavaScript, TypeScript, and Ruby.
allowed-tools: Read Grep Glob
---

# Security Scan

The security lens of a review, run by the `reviewer` agent. It reasons about a change the way a human security researcher would: tracing data flows, understanding component interactions, and catching vulnerabilities that pattern-matching tools miss.

This is the **detective** counterpart to `security-and-hardening`, which covers building secure code in the first place (**preventive**). Use that skill while writing; use this one to audit. The code-quality lens is `senior-review`.

## When to Use This Skill

- **Review mode (default)**: audit the change in the file the caller passed and report findings.
- **Advisory mode**: for a security-sensitive feature (auth, payments, file uploads, access control) that has no code yet, list the constraints and patterns to follow before writing it. With no diff, the output is a checklist of concerns, not a verdict, and it has no findings layout.

## When NOT to use

A change with no security surface (copy, styling, docs) and no dependency or config change. Say so in `Not checked:` instead of inventing findings.

## How This Skill Works

1. **Reads code like a security researcher**: context, intent, and data flow.
2. **Traces across files**: how user input moves through the application.
3. **Self-verifies findings**: re-examines each result to filter false positives.
4. **Assigns severity**: CRITICAL, HIGH, MEDIUM, or LOW.
5. **Proposes targeted patches** for blocking findings, as `Fix:` text.

## Execution Workflow

`references/` paths below are relative to this skill's base directory. Use the Read tool with the full absolute path.

Follow these steps in order.

### Step 1 — Scope

The caller passes a file that holds the change. The dispatch names its shape:

- a review input file: `Range:`, `Head:`, and `Uncommitted changes:` lines, then the sections `## Changed files`, `## Commit messages`, `## Diff`; an empty section holds `(none)` inside its fence;
- a PR context file: the diff is its `## Diff` section, the files its `## Changed files` section;
- a raw diff file: the whole file is the diff; take the file list from its file header lines.

Read the file to its end. Run no command. When a person invokes this skill directly, the session first writes the file with [`review-input.sh`](../../references/review-input.sh); see [`diff-scope.md`](../../references/diff-scope.md#writing-the-review-input-file-caller-side). When a person names a path instead, scan that path with Read, Grep, and Glob.

The primary scan targets the changed files. Other files are read only for context (Step 5).

When the dispatch has a focus hint (ids of `security-sensitive` tasks and their owned files), read those files first. The rest of the change stays in scope.

When the dispatch says the checkout is not at the PR head, or that the review is from the diff only, the checkout is not readable: skip every step below that reads a file outside the diff and name the gap in `Not checked:`. "Where the checkout is readable" below means any other case.

Then:

- Identify the language and framework from the changed files and, where the checkout is readable, `package.json` or `Gemfile`.
- Read [`references/language-patterns.md`](references/language-patterns.md) for language-specific patterns.

### Step 2 — Dependency Audit

Audit dependencies before source code:

- **Node.js**: the `package.json` and `package-lock.json` changes in the diff. Where the checkout is readable, also the lockfile entries they resolve to.
- **Ruby**: the `Gemfile` and `Gemfile.lock` changes in the same way.
- Flag packages with known CVEs, deprecated crypto libraries, or suspiciously old pinned versions. An outdated dependency with no known vulnerability is LOW.
- Read [`references/vulnerable-packages.md`](references/vulnerable-packages.md) for a curated watchlist.

### Step 3 — Secrets and Exposure

Scan every changed file, including config, env, CI/CD, Dockerfiles, and IaC, for:

- Hardcoded API keys, tokens, passwords, private keys
- `.env` files added by the change
- Secrets in comments or debug logs
- Cloud credentials (AWS, GCP, Azure, Stripe, Twilio, and similar)
- Database connection strings with credentials embedded
- Read [`references/secret-patterns.md`](references/secret-patterns.md) for regex patterns and entropy heuristics.

### Step 4 — Vulnerability Deep Scan

This is the core scan. Reason about the code; do not only pattern-match. Read [`references/vuln-categories.md`](references/vuln-categories.md) for details on each category.

**Injection Flaws**

- SQL Injection: raw queries with string interpolation, ORM misuse, second-order SQLi
- XSS: unescaped output, dangerouslySetInnerHTML, innerHTML, template injection
- Command Injection: exec/spawn/system with user input
- LDAP, XPath, Header, Log injection

**Authentication & Access Control**

- Missing authentication on sensitive endpoints
- Broken object-level authorization (BOLA/IDOR)
- JWT weaknesses (alg:none, weak secrets, no expiry validation)
- Session fixation, missing CSRF protection
- Privilege escalation paths
- Mass assignment / parameter pollution

**Data Handling**

- Sensitive data in logs, error messages, or API responses
- Missing encryption at rest or in transit
- Insecure deserialization
- Path traversal / directory traversal
- XXE (XML External Entity) processing
- SSRF (Server-Side Request Forgery)

**Cryptography**

- Use of MD5, SHA1, DES for security purposes
- Hardcoded IVs or salts
- Weak random number generation (Math.random() for tokens)
- Missing TLS certificate validation

**Business Logic**

- Race conditions (TOCTOU)
- Integer overflow in financial calculations
- Missing rate limiting on sensitive endpoints
- Predictable resource identifiers

### Step 5 — Cross-File Data Flow Analysis

After the per-file scan, review the change as a whole:

- Trace user-controlled input from entry points (HTTP params, headers, body, file uploads) to sinks (DB queries, exec calls, HTML output, file writes).
- Find vulnerabilities that only appear across several files.
- Check trust boundaries between services or modules.

Where the checkout is readable, read the files outside the diff that a flow passes through. Otherwise follow the flow only as far as the diff shows it and name the gap in `Not checked:`.

### Step 6 — Self-Verification Pass

For each finding:

1. Re-read the relevant code.
2. Ask: is this exploitable, or is there sanitization I missed?
3. Check whether a framework or middleware already handles it upstream.
4. Downgrade or discard findings that are not genuine vulnerabilities.
5. Assign the final severity: CRITICAL, HIGH, MEDIUM, or LOW.

### Step 7 — Report

Output the findings in the layout of [`review-findings-format.md`](../../references/review-findings-format.md), most severe first. Security-specific guidance is in [`references/report-format.md`](references/report-format.md). For a blocking finding (CRITICAL, HIGH, MEDIUM), `Fix:` holds a concrete patch: the vulnerable line and the fixed line, in the original code style. Apply no patch.

## Severity Guide

Emoji: see [`review-findings-format.md`](../../references/review-findings-format.md).

| Severity | Meaning                                         | Example                          |
| -------- | ----------------------------------------------- | -------------------------------- |
| CRITICAL | Immediate exploitation risk, data breach likely | SQLi, RCE, auth bypass           |
| HIGH     | Serious vulnerability, exploit path exists      | XSS, IDOR, hardcoded secrets     |
| MEDIUM   | Exploitable with conditions or chaining         | CSRF, open redirect, weak crypto |
| LOW      | Best practice violation, low direct risk        | Verbose errors, missing headers  |

## Output Rules

- Order findings by severity, most severe first.
- Fold confidence into `Impact` when it is not high (what you could not trace). For a LOW finding, put it in the problem text.
- Give one repo-relative `path:line` and name the exact vulnerable code in `What` (for a LOW finding, in its problem text).
- Explain the risk in `Impact`: what an attacker can do.
- Print no `Evidence:` line, because that field is for agents that run commands.
- When the change is clean, use the format's no-findings shape and say in `Not checked:` what was out of reach.

## Reference Files

Load these as needed:

- [`references/vuln-categories.md`](references/vuln-categories.md): every vulnerability category with detection signals, safe patterns, and escalation checkers
  - Search patterns: `SQL injection`, `XSS`, `command injection`, `SSRF`, `BOLA`, `IDOR`, `JWT`, `CSRF`, `secrets`, `cryptography`, `race condition`, `path traversal`
- [`references/secret-patterns.md`](references/secret-patterns.md): regex patterns, entropy-based detection, and CI/CD secret risks
  - Search patterns: `API key`, `token`, `private key`, `connection string`, `entropy`, `.env`, `GitHub Actions`, `Docker`, `Terraform`
- [`references/language-patterns.md`](references/language-patterns.md): framework-specific patterns for JavaScript, TypeScript, and Ruby
  - Search patterns: `Express`, `React`, `Next.js`, `Rails`
- [`references/vulnerable-packages.md`](references/vulnerable-packages.md): curated CVE watchlist for npm and Rubygems
  - Search patterns: `lodash`, `axios`, `jsonwebtoken`, `nokogiri`, `CVE`
- [`references/report-format.md`](references/report-format.md): security guidance for the shared findings format: dependency and secrets findings, patch text, confidence
  - Search patterns: `report`, `format`, `template`, `finding`, `patch`, `summary`, `confidence`
