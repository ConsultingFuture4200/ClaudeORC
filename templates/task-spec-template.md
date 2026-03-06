# Task Spec — [descriptive title]

## objective
[One sentence — what Codex must produce. Must be concrete and verifiable.]

## target_files
- [exact file path to create or modify, relative to project root]

## requirements
1. [specific, testable requirement]
2. [another requirement — number each one]

## acceptance_criteria
- [ ] [checkable done condition — the primary mechanism for reviewing Codex output]
- [ ] [another criterion — include at least 2]

## context
[All context Codex needs to complete this task. Codex has NO memory between invocations
and CANNOT look up external docs. Include: relevant code snippets, API signatures,
data formats, naming conventions, and any constraints from the broader system.]

## anti_requirements
- Do NOT [explicit out-of-scope thing — prevents Codex from overstepping]
- Do NOT [file or concern that belongs to another task]

## prior_task_context
[OPTIONAL — only include when this task depends on a previously completed task.
The orchestrator auto-populates this field during multi-task delegations.]

Task #[N] "[title]" completed successfully.
Files produced: [list of files created/modified by the prior task]
Key identifiers: [exported names, function signatures, config keys, API endpoints —
anything this task needs to reference from the prior task's output]

---

# Pre-Delegation Validation Checklist

Before piping this spec to `delegate.sh`, verify ALL of the following:

- [ ] **Objective is one sentence** — not a paragraph, not a list
- [ ] **Target files use exact paths** — relative to project root, no wildcards
- [ ] **Requirements are numbered** — each one is independently testable
- [ ] **Context is self-contained** — no "see PRD" or "as discussed" references; Codex cannot look things up
- [ ] **Acceptance criteria are checkable** — each is a yes/no condition you can verify by reading the output
- [ ] **At least 2 anti-requirements** — explicit boundaries prevent scope creep
- [ ] **Spec is under 2,000 tokens** — longer specs dilute Codex's focus; split into multiple tasks if needed

---

# Examples

## Objective — Good vs. Bad

**Good:** "Create a bash script at `scripts/healthcheck.sh` that checks if a given URL returns HTTP 200 and exits with code 0 on success, 1 on failure."

**Bad:** "Write a health check script." (No target file, no success/failure definition, no behavioral spec.)

## Context — Good vs. Bad

**Good:**
```
The project uses bash scripts in scripts/. Existing convention: set -euo pipefail at top,
functions prefixed with underscore for internal use. The healthcheck will be called by
delegate.sh after Codex completes, with the URL passed as $1.
```

**Bad:** "Follow the patterns in the codebase." (Codex can't browse the codebase for patterns.)

## Anti-Requirements — Good vs. Bad

**Good:**
- Do NOT modify `scripts/delegate.sh` — that file is owned by a separate task
- Do NOT add npm dependencies — this must be a pure bash solution

**Bad:**
- Do NOT do anything bad (Vague, untestable, useless.)
