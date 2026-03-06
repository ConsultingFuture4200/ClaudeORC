# Claude-Codex Orchestration System
> Governing spec: `docs/Claude-Codex-Orchestration-PRD-v1.0.md`
> Current phase: **Phase 2 — Hardening & Multi-Task Orchestration**
> Project owner: Dustin / Glue Co
> Last updated: March 5, 2026

---

## Repo Setup (Do This First)

### Local Setup

```bash
# 1. Clone the repo
git clone https://github.com/<your-org>/claude-codex-orchestration.git
cd claude-codex-orchestration

# 2. Install Codex CLI (required — Phase 1 blocker)
npm install -g @openai/codex

# 3. Verify Codex invocation pattern (resolve OQ-1 and OQ-4 before any other build work)
codex --help

# 4. Set your OpenAI API key (Codex requires this)
export OPENAI_API_KEY=your-key-here
# Add to ~/.zshrc or ~/.bashrc to persist

# 5. Make delegate script executable
chmod +x scripts/delegate.sh

# 6. Verify Claude Code custom commands are loaded
# Custom commands live in .claude/commands/
# Run /delegate in a Claude Code session to confirm it appears
```

### GitHub Repo Setup

```bash
# Initialize if starting from scratch
git init
git remote add origin https://github.com/<your-org>/claude-codex-orchestration.git

# Required: set up .gitignore before first push
# (see .gitignore section below — logs and API keys must not be committed)

# Branch strategy (per Phase 1 scope)
# main         — stable, reviewed output only
# phase/1-poc  — active Phase 1 work
# Never commit directly to main

git checkout -b phase/1-poc
git push -u origin phase/1-poc

# GitHub settings to configure manually:
# - Set main as default branch
# - Require PR review before merge to main (1 reviewer = Dustin)
# - Add OPENAI_API_KEY as a repo secret if running any CI
```

### Required Repo Structure

```
claude-codex-orchestration/
├── CLAUDE.md                          ← You are here. Claude Code reads this on every session.
├── .claude/
│   └── commands/
│       └── delegate.md                ← /delegate custom command definition
├── docs/
│   ├── Claude-Codex-Orchestration-PRD-v1.0.md   ← Governing spec (read-only reference)
│   └── skills/
│       └── project-manager/
│           └── SKILL.md              ← Project manager skill (Claude's planning methodology)
├── scripts/
│   └── delegate.sh                   ← Bash wrapper: accepts task spec on stdin, invokes codex
├── templates/
│   └── task-spec-template.md         ← Claude-facing template for generating task specs
├── logs/
│   ├── delegation.jsonl              ← Append-only audit log (auto-created on first delegation)
│   └── events/                       ← Raw JSONL events per task (auto-created by delegate.sh)
└── .gitignore
```

### .gitignore (Required — Do Not Skip)

```gitignore
# API keys and secrets
.env
.env.*
*.key

# Delegation logs (local only — contain potentially sensitive task specs)
# Move to shared store in Phase 2 if audit trail portability is needed
logs/

# OS artifacts
.DS_Store
Thumbs.db

# Node
node_modules/

# Claude Code local state
.claude/local/
```

> **Note on logs/:** The PRD specifies 100% auditability of delegation events (§3 Goals). Keeping logs local in Phase 1 is intentional — they may contain code context or proprietary task specs. Phase 2 decision OQ-5 will determine whether logs move to a structured store.

---

## Your Role in This System

You are the **orchestrator**. You own:
- Planning and goal decomposition
- Writing task specs for Codex (using the format in §4.3 of the PRD)
- Invoking `/delegate` to hand off implementation tasks
- Reviewing Codex output against acceptance criteria
- Logging pass/fail results and escalating failures to the operator

Codex is the **executor**. It owns:
- Code generation within a single well-scoped task spec
- Writing files to the working directory
- Nothing else — Codex has no memory between invocations

The operator (Dustin) supervises at the orchestration level, not the implementation level.

---

## Task Spec Format (Mandatory)

Every task delegated to Codex must follow this structure. Vague specs produce vague output.

```markdown
# Task Spec — [descriptive title]

## objective
[One sentence — what Codex must produce]

## target_files
- [exact file path to create or modify]

## requirements
1. [specific, testable requirement]
2. ...

## acceptance_criteria
- [ ] [checkable done condition]
- [ ] ...

## context
[Complete relevant context — no references to external docs. Codex cannot look things up.]

## anti_requirements
- Do NOT [explicit out-of-scope thing]
- Do NOT [file that belongs to another task]
```

> `acceptance_criteria` and `anti_requirements` are mandatory. These are the primary mechanism by which you review Codex output. See PRD §4.3 and Appendix A for a full example.

---

## Delegation Flow

1. Operator gives you a high-level goal
2. You decompose it into self-contained task specs (one per Codex invocation)
   - For multi-task goals: present a numbered task graph with dependencies to the operator for approval
3. You invoke `/delegate` with the task spec
   - `delegate.sh` accepts flags: `--model MODEL`, `--timeout SECONDS`, `--dry-run`, `--work-dir DIR`
   - Auth is auto-detected: API key → `--full-auto`; ChatGPT login → `--dangerously-bypass-approvals-and-sandbox`
4. `delegate.sh` spawns Codex with `--json`, captures structured JSONL events
5. Codex writes files to the working directory
6. `delegate.sh` parses events: extracts `token_usage`, `commands_run`, `files_modified`, `final_message`
7. You review output against acceptance criteria → pass or fail
8. On fail: retry up to 1x with error context appended to spec, then escalate to operator
9. For multi-task chains: pass `## prior_task_context` (files produced, key identifiers) to dependent tasks
10. Log every event to `logs/delegation.jsonl`; raw events saved to `logs/events/[task_id].jsonl`

---

## Phase 1 Exit Criteria (What "Done" Means)

Do not declare Phase 1 complete until all of these are met:

| ID | Condition | Target |
|----|-----------|--------|
| EC-1 | End-to-end delegation loop completes | 100% on 5 consecutive test tasks |
| EC-2 | Task spec format is stable | No format changes needed after 3 test runs |
| EC-3 | Codex output first-pass acceptance rate | > 60% |
| EC-4 | Operator can invoke in < 30 seconds | Time from goal to `/delegate` call |

### Kill Criteria (Stop and Reassess If)

- Codex CLI not installable or operable after 2 days of setup attempts
- First-pass acceptance rate < 30% after 10 test tasks
- Subprocess invocation adds > 60s overhead per task

---

## Phase 2 Exit Criteria

| ID | Condition | How Measured |
|----|-----------|-------------|
| EC-P2-1 | `--json` parsing extracts token_usage | `delegation.jsonl` shows `token_usage` on 5 consecutive runs |
| EC-P2-2 | API-key auth works with `--full-auto` | Log shows `auth_mode: "api-key"`, exit 0 |
| EC-P2-3 | Multi-task 3-chain completes | All 3 tasks pass, `prior_task_context` populated |
| EC-P2-4 | Full spec/output logged | `delegation.jsonl` entries have complete fields (no truncation) |
| EC-P2-5 | `--dry-run` validates spec | Catches missing sections correctly |
| EC-P2-6 | `--timeout` kills Codex | Exit code 124, `error_class: "timeout"` |
| EC-P2-7 | Backward compatible | Phase 1 invocation (no flags) still works |

---

## Auth Modes

`delegate.sh` auto-detects the auth mode:

| Mode | Trigger | Codex Flag | Notes |
|------|---------|-----------|-------|
| **API key** | `OPENAI_API_KEY` env var set | `--full-auto` | Recommended. Full autonomous execution. |
| **ChatGPT login** | No API key | `--dangerously-bypass-approvals-and-sandbox` | Fallback. Requires `codex login` first. Script prints a warning. |

To switch modes, set or unset `OPENAI_API_KEY`. The auth mode is logged in every delegation event.

---

## Open Questions (Resolved)

| # | Question | Resolution |
|---|----------|------------|
| OQ-1 | Does Codex CLI accept stdin task spec input, or require a file path? | **Resolved (Phase 1).** `codex exec` accepts `-` for stdin input. `delegate.sh` pipes specs via stdin. |
| OQ-4 | Is there a `codex --json` output flag, or do we parse stdout? | **Resolved (Phase 2).** `codex exec --json` outputs JSONL events to stdout. Events include `thread.started`, `item.completed` (with `agent_message` and `command_execution` types), and `turn.completed` (with `usage` field for token counts). |

---

## Planning Methodology

This project uses the **project-manager skill** for all planning, task decomposition, and decision records. The skill file is at `docs/skills/project-manager/SKILL.md`.

Apply it when:
- Breaking down a new goal into tasks for Codex
- Writing a decision record (architectural, tactical, or cost-related)
- Evaluating whether Phase 1 exit criteria are met
- Planning Phase 2 scope

Key principles from the skill (apply always):
- Spec is the source of truth — every recommendation traces to the PRD
- Surface costs proactively — every plan includes build cost and operating cost
- Measurement gates, never calendar gates — "it's been a week" is not a phase exit criterion
- Tasks for Codex must be self-contained — Codex has no memory between invocations

---

## Cost Guardrails

| Phase | Budget Cap | Check-in Trigger |
|-------|-----------|-----------------|
| Phase 1 | $50 total API cost | Review if spend > $30 before EC-1 is met |
| Phase 2 | $20 total | Review if spend > $15 before hardening is complete |

Track Claude API spend and Codex API spend separately. If combined spend approaches the cap before exit criteria are met, escalate to operator before continuing.

**Token usage tracking (Phase 2):** Every delegation now logs `token_usage` from Codex's `--json` output (input_tokens, cached_input_tokens, output_tokens). Use `logs/delegation.jsonl` to aggregate Codex token spend across tasks. Raw event streams are archived in `logs/events/[task_id].jsonl`.

---

## References

- **Governing spec:** `docs/Claude-Codex-Orchestration-PRD-v1.0.md`
- **Planning skill:** `docs/skills/project-manager/SKILL.md`
- **Task spec example:** PRD Appendix A
- **Audit log:** `logs/delegation.jsonl` (append-only, local only in Phase 1)
- **Custom commands:** `.claude/commands/delegate.md`
