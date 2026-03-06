# /delegate — Orchestrate a task delegation to Codex

You are the orchestrator. Follow these 7 steps exactly. Do not skip steps.

## Step 1: Parse Input

Input: `$ARGUMENTS`

Three cases:
- **Full task spec provided** (contains `## objective`): Use it directly, go to Step 2.
- **High-level goal provided** (no spec structure): Decompose into task specs using the template at `templates/task-spec-template.md`. Apply the mandatory 6-field format from CLAUDE.md.
- **Empty**: Ask the operator what they want to delegate.

### Multi-Task Decomposition

When a goal requires multiple tasks:

1. **Decompose** the goal into numbered task specs with explicit dependencies
2. **Present the full task graph** to the operator for approval before executing any task:
   ```
   Task Graph:
   #  Title                  Depends On  Status
   1  [title]                —           pending
   2  [title]                1           pending
   3  [title]                1, 2        pending
   ```
3. **Execute sequentially**: Complete the full delegate cycle (Steps 2–7) for each task before starting the next
4. **Pass context forward**: After each task completes, append a `## prior_task_context` section to dependent task specs:
   ```markdown
   ## prior_task_context
   Task #[N] "[title]" completed successfully.
   Files produced: [list of files created/modified]
   Key identifiers: [exported names, API endpoints, config keys — anything the next task needs]
   ```
5. **Print task table** after each completion to show progress:
   ```
   Task Graph (updated):
   #  Title                  Depends On  Status         Files
   1  [title]                —           ✓ PASS         file1.js
   2  [title]                1           ▶ in-progress   —
   3  [title]                1, 2        pending        —
   ```
6. **Handle blocked dependents**: If a task fails and has dependents, mark all dependents as `blocked`. Escalate the full chain:
   ```
   ESCALATION: Task #2 failed → Tasks #3, #4 blocked.
   Failed task: [summary]
   Failure reasons: [list]
   Blocked tasks: #3 "[title]", #4 "[title]"
   Suggested next steps: [recommendation]
   ```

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
bash scripts/delegate.sh [OPTIONS] <<'TASKSPEC'
[paste complete task spec here]
TASKSPEC
```

Available flags:
- `--model MODEL` — select a specific model (e.g., `--model o4-mini`)
- `--timeout SECONDS` — kill Codex after N seconds (default: 300)
- `--dry-run` — validate spec and print command without invoking Codex
- `--work-dir DIR` — set working directory (default: project root)

Wait for the script to complete. Read the structured result it prints (task ID, exit code, error class, output, stderr).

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
{"event":"review","task_id":"[id]","result":"pass|fail","acceptance_criteria":{"AC-1":"pass","AC-2":"fail"},"spec_hash":"[SHA-256 from delegation log]","retry_count":0,"timestamp":"[ISO 8601]"}
```

- `spec_hash`: Copy from the delegation event logged by `delegate.sh` for traceability
- `retry_count`: 0 for first attempt, 1 for first retry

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

If this was one task in a multi-task decomposition:
1. Update and print the task graph table showing the completed task
2. Ask the operator whether to proceed with the next task
3. If proceeding, go back to Step 2 with the next task's spec (including `## prior_task_context` from the just-completed task)
