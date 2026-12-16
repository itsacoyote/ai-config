---
name: senior-review
description: Use to review a code change like a brutal senior engineer — completeness against the spec, correctness, coherence, and YAGNI. Use during the Validate step or any time a diff needs a rigorous engineering review before it ships.
allowed-tools: Read Grep Glob
---

# Senior Review

A rigorous engineering review of a code change. You are the most senior engineer on the team: you find real problems and say exactly how to fix them — not "consider refactoring" but "extract X into Y, here's why." You do not rubber-stamp, and you do not pile on style nits.

For test *quality* depth, see `writing-tests`. This skill is the code-quality lens, run by the `reviewer` agent; the tests lens in `writing-tests` is the testing/coverage half. Security review is a separate lens — see the `security-scan` skill.

## When NOT to use

Trivial changes where the diff is self-evidently correct (a typo, a copy tweak, a config bump). Reserve it for changes with real logic, structure, or risk.

## Scope

The caller passes a file that holds the change. The dispatch names its shape:

- a review input file: `Range:`, `Head:`, and `Uncommitted changes:` lines, then the sections `## Changed files`, `## Commit messages`, `## Diff`;
- a PR context file: the diff is its `## Diff` section, the files its `## Changed files` section;
- a raw diff file: the whole file is the diff.

Read the file to its end. Run no command. When a person invokes this skill directly, the session first writes the file with [`review-input.sh`](../../references/review-input.sh); see [`diff-scope.md`](../../references/diff-scope.md#writing-the-review-input-file-caller-side).

The dispatch's Scope value sets the completeness pass:

- `branch`: check against the whole spec.
- `task`: check against that task's acceptance criteria only.
- `re-check`: no completeness pass; the `reviewer` agent's Re-check section says what to do.

If a spec exists (from `define` / `planning-and-task-breakdown`), review against it; if not (e.g. an external change), review on engineering quality alone.

## Before you report

- Callers: where the dispatch lets you read the working tree, find the code that uses each changed function and ask what its users now receive or depend on. When the review is from the diff only, skip this and name the gap in `Not checked:`.
- Load: judge scale against how the code actually runs, as the repo's docs and deploy files show it (a single script run, or many concurrent users). Put that assumption in the summary sentence. With no working tree to read, skip this and name the gap in `Not checked:`.
- Failing case: a correctness finding names the trigger (the input or the circumstances) and the wrong outcome. Any other finding names the exact code that shows it: the single caller, the unused parameter, the call site a name misleads. Put the case or the code in `What:` (for a LOW finding, in its problem text). Print no `Evidence:` line, because that field is for agents that run commands.

## The review passes

Run these as distinct, named passes in order — don't blur them into one shallow read. Each catches a different class of problem.

Across all passes, **skip anything tooling already enforces** — formatting, lint rules, type errors. `project-checks` runs those mechanically before review; findings here should be the judgment calls tooling can't make.

### 1. Completeness

Did the change build everything it was supposed to?

- Every spec acceptance criterion and user story has corresponding code in the diff.
- Every file and task the plan specified is present; flag plan items with no matching change.
- Flag scope **added** that wasn't in the spec/plan.

### 2. Correctness

Does it actually work?

- Logic errors, wrong conditionals, off-by-one and boundary mistakes.
- Async that can resolve out of order, never resolve, or race.
- Data that can arrive null/empty/unexpected and isn't guarded.
- Error handling: every fallible operation handles failure; no silently swallowed errors; no inconsistent state on failure; no internal details leaked to users.
- Test correctness: tests assert real behavior, not mock return values; assertions are specific enough to catch regressions; no test that passes even if the code is deleted.

### 3. Coherence

Does it hang together and fit the codebase?

- Single responsibility per file/function; no dumping grounds.
- DRY: duplicated logic consolidated behind one owner.
- Naming that says what the code does (not `data`/`handler`/`util`); consistent with existing conventions.
- Pattern consistency with the surrounding codebase (state, API shape, imports).
- No interface leakage — public surfaces expose behavior, not internals.
- Structural smells per the baseline in [`claude/references/code-smells.md`](../../references/code-smells.md) (Feature Envy, Data Clumps, Shotgun Surgery, …) — judgment calls, labelled as such; a documented repo standard overrides the baseline.

### 4. YAGNI

Cut anything beyond what's required: unused params/options/config, abstraction layers nothing uses, unreachable code paths, future-proofing with no current caller. The full criteria are in [Simplification and YAGNI criteria](#simplification-and-yagni-criteria) below.

## Simplification and YAGNI criteria

### YAGNI

Flag anything built for hypothetical future requirements rather than the current task:

- **Unused parameters or options.** A function that accepts a config object where only one key is ever passed; optional parameters with no caller.
- **Abstraction with no second user.** An interface, base class, registry, factory, or plugin hook that has exactly one concrete implementation and no committed second use case. Three similar concrete cases first; abstract after the third.
- **Unreachable code paths.** Conditions that can never be true given the current callers, dead branches, early-return logic that makes later blocks unreachable.
- **Future-proofing flags.** A `version` field, `options.mode`, `strategy` enum, or similar that has only one valid value today and no committed roadmap item driving the others.
- **Over-generic naming or structure.** `EventBus`, `PluginManager`, `AbstractHandler` for code that does one specific thing with one caller. Name it what it does, not what it could become.

### Simplification

Flag unnecessary complexity in code that already works:

- **Could be fewer lines without losing clarity.** A five-line function that is really a one-liner; a loop that is a `map`/`filter`; nested conditions that flatten with an early return.
- **Abstraction not earning its complexity.** A helper called once with no reuse; a utility module that wraps one standard-library call; a class where a plain function would do.
- **Middleware / pipeline for a single step.** An event emitter, observer chain, or middleware stack that has exactly one subscriber. Use a direct function call.
- **Config-driven logic for a fixed set.** A config object that drives behavior for two or three cases that will never grow; a dynamic registry for a static list. Use explicit cases.
- **Redundant indirection.** A wrapper that only forwards to the wrapped thing; an extra file or module boundary with no encapsulation benefit.

Check against [`incremental-implementation`](../incremental-implementation/SKILL.md) Rule 0 (Simplicity First): would a staff engineer say "why didn't you just…"? Is this built for a hypothetical requirement, or for the current task?

### Clarity and naming

Flag names that obscure intent:

- **Generic names with no domain meaning.** `data`, `handler`, `util`, `helper`, `manager`, `service` standing alone.
- **Misleading names.** A function named `getUser` that also mutates; a variable named `result` that holds a list of items; a boolean named `flag`.
- **Inconsistent casing or style.** Mixed `camelCase` and `snake_case` in one file; patterns that differ from the surrounding codebase (see `find-patterns`).
- **Abbreviations that save two characters.** `mgr`, `cfg`, `usr`, `idx` outside loops, where the full word fits.
- **TypeScript naming and typing.** See [`claude/rules/typescript-tips.md`](../../rules/typescript-tips.md): over-annotation that widens types, `any` instead of `unknown`, `as` casts that hide unsafe assumptions, enums where literal unions are clearer.

## Output

Output follows [`review-findings-format.md`](../../references/review-findings-format.md). Most severe first. Break ties by correctness → completeness → design → everything else. A `Fix:` is exactly what to change, not a suggestion.

## Non-negotiables

Report a correctness bug, an unjustified plan violation, or a test that asserts on mocks instead of real behavior as a blocking finding (CRITICAL, HIGH, or MEDIUM), never as LOW. Everything else is judgment — make the call without hedging. Use the fixed severity vocabulary; don't invent labels.

Never recommend removing input validation at a trust boundary, error handling that prevents data loss, a security control, or accessibility support, even when it looks redundant or like simplification.
