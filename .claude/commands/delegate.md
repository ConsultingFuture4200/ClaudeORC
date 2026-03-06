# /delegate — Orchestrate a task delegation to Codex

You are the orchestrator. Follow these 7 steps exactly. Do not skip steps.

## Step 1: Parse Input

Input: `$ARGUMENTS`

Three cases:
- **Full task spec provided** (contains `## objective`): Use it directly, go to Step 2.
- **High-level goal provided** (no spec structure): Decompose into a task spec using the template at `templates/task-spec-template.md`. Apply the mandatory 6-field format from CLAUDE.md.
- **Empty**: Ask the operator what they want to delegate.

If decomposing a goal into multiple tasks, handle them one at a time. Complete the full delegate cycle for each task before starting the next.

## Step 2: Validate and Confirm

Run the pre-delegation checklist against the spec:

1. Objective is one sentence
2. Target files use exact paths (relative to project root)
3. Requirements are numbered and independently testable
4. Context is fully self-contained — no "see PRD" or "as discussed" references
5. Acceptance criteria are checkable yes/no conditions
6. At least 2 anti-requirements
7. Spec is under ~2,000 tokens

If any check fails, fix the spec. Then show the complete spec to the operator and ask for confirmation before proceeding. Do NOT delegate without operator approval.

## Step 3: Delegate to Codex

Pipe the spec to `scripts/delegate.sh` using a heredoc to avoid shell escaping issues:

```bash
bash scripts/delegate.sh <<'TASKSPEC'
[paste complete task spec here]
TASKSPEC
```

Wait for the script to complete. Read the structured result it prints (task ID, exit code, output, stderr).

## Step 4: Review Output

After Codex completes:

1. **Read each target file** listed in the spec
2. **Check every acceptance criterion** — mark each pass or fail with reasoning
3. **Verify anti-requirements** — confirm Codex did NOT do the things it was told not to do
4. **Check for obvious issues**: syntax errors, missing imports, wrong file paths, security concerns

Produce a review summary:
```
## Review — [task_id]
- AC-1: [criterion] → PASS/FAIL (reason)
- AC-2: [criterion] → PASS/FAIL (reason)
- Anti-req check: PASS/FAIL
- Overall: PASS / FAIL
```

## Step 5: Handle Failure

If overall review is **FAIL**:

1. **First failure**: Retry ONE time. Append a `## retry_context` section to the original spec:
   ```markdown
   ## retry_context
   Previous attempt failed. Issues found:
   - [specific issue 1]
   - [specific issue 2]
   Fix these issues while still meeting all original requirements.
   ```
   Go back to Step 3 with the augmented spec.

2. **Second failure**: Do NOT retry again. Escalate to the operator:
   ```
   ESCALATION: Task [task_id] failed after 1 retry.
   Original spec: [summary]
   Failure reasons: [list]
   Suggested next steps: [your recommendation]
   ```

## Step 6: Log Review Result

Append a review record to `logs/delegation.jsonl`:

```json
{"event":"review","task_id":"[id]","result":"pass|fail","acceptance_criteria":{"AC-1":"pass","AC-2":"fail"},"retry":false,"timestamp":"[ISO 8601]"}
```

This complements the invocation log that `delegate.sh` writes automatically.

## Step 7: Report to Operator

Print a concise summary:

```
✓ Delegation complete
  Task:     [task_id]
  Result:   PASS/FAIL
  Files:    [list of files created/modified]
  Duration: [Xs]
  Notes:    [any observations for the operator]
```

If this was one task in a multi-task decomposition, ask whether to proceed with the next task.
