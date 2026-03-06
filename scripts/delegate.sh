#!/usr/bin/env bash
# delegate.sh — Invokes Codex CLI as a subprocess executor.
# Reads a task spec from stdin, delegates to codex exec, captures output,
# and logs the invocation to logs/delegation.jsonl.
#
# Usage: echo "$TASK_SPEC" | bash scripts/delegate.sh [OPTIONS]
#   --work-dir DIR       Working directory for Codex (default: project root)
#   --dry-run            Validate spec sections, print command, exit without invoking Codex
#   --model MODEL        Pass through as -m MODEL to codex exec
#   --timeout SECONDS    Kill Codex after SECONDS (default: 300). Exit 124 = timeout.
# Exit code: mirrors Codex's exit code (0 = success, non-zero = failure)

set -euo pipefail

# ── Configuration ──────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
LOG_DIR="$PROJECT_ROOT/logs"
EVENTS_DIR="$LOG_DIR/events"
LOG_FILE="$LOG_DIR/delegation.jsonl"
WORK_DIR="$PROJECT_ROOT"
DRY_RUN=false
MODEL=""
TIMEOUT_S=300

# ── Parse arguments ────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --work-dir)
      WORK_DIR="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --model)
      MODEL="$2"
      shift 2
      ;;
    --timeout)
      TIMEOUT_S="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

# ── Auth mode detection ────────────────────────────────────────────────
AUTH_MODE="unknown"
CODEX_AUTH_FLAGS=()

if [[ -n "${OPENAI_API_KEY:-}" ]]; then
  AUTH_MODE="api-key"
  CODEX_AUTH_FLAGS=("--full-auto")
else
  AUTH_MODE="chatgpt-login"
  CODEX_AUTH_FLAGS=("--dangerously-bypass-approvals-and-sandbox")
  echo "WARNING: No OPENAI_API_KEY set. Falling back to ChatGPT login auth with --dangerously-bypass-approvals-and-sandbox." >&2
  echo "Set OPENAI_API_KEY for --full-auto mode (recommended)." >&2
fi

# ── Pre-flight checks ─────────────────────────────────────────────────
if ! command -v codex &>/dev/null; then
  echo "ERROR: codex CLI not found on PATH. Install with: npm install -g @openai/codex" >&2
  exit 1
fi

# Only check login status when using ChatGPT login auth
if [[ "$AUTH_MODE" == "chatgpt-login" ]]; then
  if ! codex login status &>/dev/null; then
    echo "ERROR: Not logged in to Codex. Run 'codex login' first, or set OPENAI_API_KEY." >&2
    exit 1
  fi
fi

# ── Read task spec from stdin ──────────────────────────────────────────
if [[ -t 0 ]]; then
  echo "ERROR: No task spec provided on stdin. Pipe a task spec into this script." >&2
  echo "Usage: echo \"\$TASK_SPEC\" | bash scripts/delegate.sh" >&2
  exit 1
fi

TASK_SPEC="$(cat)"

if [[ -z "$TASK_SPEC" ]]; then
  echo "ERROR: Task spec is empty." >&2
  exit 1
fi

# ── Spec validation ────────────────────────────────────────────────────
validate_spec() {
  local spec="$1"
  local errors=()

  if ! echo "$spec" | grep -q '## objective'; then
    errors+=("Missing required section: ## objective")
  fi
  if ! echo "$spec" | grep -q '## target_files'; then
    errors+=("Missing required section: ## target_files")
  fi
  if ! echo "$spec" | grep -q '## requirements'; then
    errors+=("Missing required section: ## requirements")
  fi
  if ! echo "$spec" | grep -q '## acceptance_criteria'; then
    errors+=("Missing required section: ## acceptance_criteria")
  fi
  if ! echo "$spec" | grep -q '## anti_requirements'; then
    errors+=("Missing required section: ## anti_requirements")
  fi

  if [[ ${#errors[@]} -gt 0 ]]; then
    echo "SPEC VALIDATION FAILED:" >&2
    for err in "${errors[@]}"; do
      echo "  - $err" >&2
    done
    return 1
  fi
  return 0
}

if ! validate_spec "$TASK_SPEC"; then
  exit 1
fi

# ── Generate task ID ──────────────────────────────────────────────────
TASK_ID="task_$(date +%Y%m%d_%H%M%S)_$$"

# ── Dry-run mode ─────────────────────────────────────────────────────
if [[ "$DRY_RUN" == true ]]; then
  echo "DRY RUN — spec validation passed"
  echo ""
  echo "Task ID:    $TASK_ID"
  echo "Auth mode:  $AUTH_MODE"
  echo "Model:      ${MODEL:-default}"
  echo "Timeout:    ${TIMEOUT_S}s"
  echo "Work dir:   $WORK_DIR"
  echo ""
  echo "Would run:"
  CMD="timeout ${TIMEOUT_S} codex exec ${CODEX_AUTH_FLAGS[*]} --json --ephemeral -C $WORK_DIR"
  if [[ -n "$MODEL" ]]; then
    CMD="$CMD -m $MODEL"
  fi
  CMD="$CMD -o <output_file> -"
  echo "  echo \"\$TASK_SPEC\" | $CMD"
  exit 0
fi

# ── Prepare temp files ─────────────────────────────────────────────────
OUTPUT_FILE="$(mktemp)"
STDERR_FILE="$(mktemp)"
JSON_EVENTS_FILE="$(mktemp)"

cleanup() {
  rm -f "$OUTPUT_FILE" "$STDERR_FILE" "$JSON_EVENTS_FILE"
}
trap cleanup EXIT

# ── Ensure log directories exist ─────────────────────────────────────
mkdir -p "$LOG_DIR" "$EVENTS_DIR"

# ── Record start time ─────────────────────────────────────────────────
START_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
START_EPOCH="$(date +%s)"

# ── Build Codex command ──────────────────────────────────────────────
CODEX_CMD=(codex exec "${CODEX_AUTH_FLAGS[@]}" --json --ephemeral -C "$WORK_DIR")
if [[ -n "$MODEL" ]]; then
  CODEX_CMD+=(-m "$MODEL")
fi
CODEX_CMD+=(-o "$OUTPUT_FILE" -)

# ── Invoke Codex ───────────────────────────────────────────────────────
echo "[$TASK_ID] Delegating to Codex..."
echo "[$TASK_ID] Auth mode: $AUTH_MODE"
echo "[$TASK_ID] Working directory: $WORK_DIR"
echo "[$TASK_ID] Timeout: ${TIMEOUT_S}s"
if [[ -n "$MODEL" ]]; then
  echo "[$TASK_ID] Model: $MODEL"
fi

CODEX_EXIT=0
echo "$TASK_SPEC" | timeout "$TIMEOUT_S" "${CODEX_CMD[@]}" \
  >"$JSON_EVENTS_FILE" \
  2>"$STDERR_FILE" || CODEX_EXIT=$?

END_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
END_EPOCH="$(date +%s)"
DURATION_S=$(( END_EPOCH - START_EPOCH ))

# ── Classify error ───────────────────────────────────────────────────
ERROR_CLASS="success"
if [[ $CODEX_EXIT -ne 0 ]]; then
  case $CODEX_EXIT in
    124) ERROR_CLASS="timeout" ;;
    *)
      STDERR_CONTENT=""
      if [[ -s "$STDERR_FILE" ]]; then
        STDERR_CONTENT="$(cat "$STDERR_FILE")"
      fi
      if echo "$STDERR_CONTENT" | grep -qi 'auth\|unauthorized\|api.key\|login\|401'; then
        ERROR_CLASS="auth_error"
      elif echo "$STDERR_CONTENT" | grep -qi 'sandbox\|permission\|denied'; then
        ERROR_CLASS="sandbox_error"
      elif echo "$STDERR_CONTENT" | grep -qi 'crash\|segfault\|panic\|fatal'; then
        ERROR_CLASS="codex_crash"
      else
        ERROR_CLASS="unknown"
      fi
      ;;
  esac
fi

# ── Parse JSON events ────────────────────────────────────────────────
FINAL_MESSAGE=""
FILES_MODIFIED="[]"
COMMANDS_RUN="[]"
TOKEN_USAGE="{}"

if [[ -s "$JSON_EVENTS_FILE" ]]; then
  # Save raw events for forensics
  cp "$JSON_EVENTS_FILE" "$EVENTS_DIR/${TASK_ID}.jsonl"

  # Extract final agent message
  FINAL_MESSAGE="$(grep '"type":"item.completed"' "$JSON_EVENTS_FILE" \
    | grep '"type":"agent_message"' \
    | tail -1 \
    | sed -n 's/.*"text":"\([^"]*\)".*/\1/p' || true)"

  # Extract commands run (command_execution items)
  COMMANDS_RUN="$(grep '"type":"item.completed"' "$JSON_EVENTS_FILE" \
    | grep '"type":"command_execution"' \
    | sed -n 's/.*"command":"\([^"]*\)".*/\1/p' \
    | awk 'BEGIN{printf "["} NR>1{printf ","} {gsub(/"/,"\\\""); printf "\"%s\"", $0} END{printf "]"}' || echo "[]")"

  # Extract files modified from command executions (file-writing commands)
  FILES_MODIFIED="$(grep '"type":"item.completed"' "$JSON_EVENTS_FILE" \
    | grep '"type":"command_execution"' \
    | sed -n 's/.*"command":"\([^"]*\)".*/\1/p' \
    | grep -oE '(cat|tee|cp|mv|mkdir|touch|echo|printf|write|>|>>)\s+[^ ]+' \
    | awk '{print $NF}' \
    | sort -u \
    | awk 'BEGIN{printf "["} NR>1{printf ","} {gsub(/"/,"\\\""); printf "\"%s\"", $0} END{printf "]"}' || echo "[]")"

  # Extract token usage from turn.completed event
  TOKEN_USAGE="$(grep '"type":"turn.completed"' "$JSON_EVENTS_FILE" \
    | tail -1 \
    | sed -n 's/.*"usage":\({[^}]*}\).*/\1/p' || echo "{}")"
  if [[ -z "$TOKEN_USAGE" ]]; then
    TOKEN_USAGE="{}"
  fi
fi

# ── Read captured output ───────────────────────────────────────────────
CODEX_OUTPUT=""
if [[ -f "$OUTPUT_FILE" ]]; then
  CODEX_OUTPUT="$(cat "$OUTPUT_FILE")"
fi

CODEX_STDERR=""
if [[ -s "$STDERR_FILE" ]]; then
  CODEX_STDERR="$(cat "$STDERR_FILE")"
fi

# ── Print structured result ────────────────────────────────────────────
echo ""
echo "═══════════════════════════════════════════════════════════════"
echo "  DELEGATION RESULT"
echo "═══════════════════════════════════════════════════════════════"
echo "  Task ID:      $TASK_ID"
echo "  Exit Code:    $CODEX_EXIT"
echo "  Error Class:  $ERROR_CLASS"
echo "  Auth Mode:    $AUTH_MODE"
echo "  Duration:     ${DURATION_S}s"
if [[ -n "$MODEL" ]]; then
  echo "  Model:        $MODEL"
fi
echo "───────────────────────────────────────────────────────────────"
echo "  CODEX OUTPUT:"
echo "───────────────────────────────────────────────────────────────"
if [[ -n "$CODEX_OUTPUT" ]]; then
  echo "$CODEX_OUTPUT"
else
  echo "  (no output captured)"
fi
if [[ -n "$FINAL_MESSAGE" ]]; then
  echo "───────────────────────────────────────────────────────────────"
  echo "  FINAL MESSAGE (from JSON):"
  echo "───────────────────────────────────────────────────────────────"
  echo "$FINAL_MESSAGE"
fi
if [[ -n "$CODEX_STDERR" ]]; then
  echo "───────────────────────────────────────────────────────────────"
  echo "  STDERR:"
  echo "───────────────────────────────────────────────────────────────"
  echo "$CODEX_STDERR"
fi
echo "═══════════════════════════════════════════════════════════════"

# ── Log to delegation.jsonl ────────────────────────────────────────────
# Escape strings for JSON (handle newlines, quotes, backslashes)
json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/}"
  s="${s//$'\t'/\\t}"
  echo "$s"
}

# Compute spec hash for identity/dedup
SPEC_HASH="$(echo -n "$TASK_SPEC" | sha256sum | awk '{print $1}')"

LOG_ENTRY=$(cat <<JSONEOF
{"event":"delegation","task_id":"$TASK_ID","start_time":"$START_TIME","end_time":"$END_TIME","duration_s":$DURATION_S,"exit_code":$CODEX_EXIT,"error_class":"$ERROR_CLASS","auth_mode":"$AUTH_MODE","model":"${MODEL:-default}","timeout_s":$TIMEOUT_S,"work_dir":"$(json_escape "$WORK_DIR")","spec_hash":"$SPEC_HASH","task_spec":"$(json_escape "$TASK_SPEC")","output":"$(json_escape "$CODEX_OUTPUT")","stderr":"$(json_escape "$CODEX_STDERR")","final_message":"$(json_escape "$FINAL_MESSAGE")","files_modified":$FILES_MODIFIED,"commands_run":$COMMANDS_RUN,"token_usage":$TOKEN_USAGE}
JSONEOF
)

echo "$LOG_ENTRY" >> "$LOG_FILE"
echo "[$TASK_ID] Logged to $LOG_FILE"

if [[ -s "$EVENTS_DIR/${TASK_ID}.jsonl" ]]; then
  echo "[$TASK_ID] Raw events saved to $EVENTS_DIR/${TASK_ID}.jsonl"
fi

exit $CODEX_EXIT
