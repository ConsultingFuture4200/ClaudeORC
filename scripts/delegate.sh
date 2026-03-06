#!/usr/bin/env bash
# delegate.sh — Invokes Codex CLI as a subprocess executor.
# Reads a task spec from stdin, delegates to codex exec, captures output,
# and logs the invocation to logs/delegation.jsonl.
#
# Usage: echo "$TASK_SPEC" | bash scripts/delegate.sh [--work-dir DIR]
# Exit code: mirrors Codex's exit code (0 = success, non-zero = failure)

set -euo pipefail

# ── Configuration ──────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
LOG_DIR="$PROJECT_ROOT/logs"
LOG_FILE="$LOG_DIR/delegation.jsonl"
WORK_DIR="$PROJECT_ROOT"

# ── Parse arguments ────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --work-dir)
      WORK_DIR="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

# ── Pre-flight checks ─────────────────────────────────────────────────
if ! command -v codex &>/dev/null; then
  echo "ERROR: codex CLI not found on PATH. Install with: npm install -g @openai/codex" >&2
  exit 1
fi

if ! codex login status &>/dev/null; then
  echo "ERROR: Not logged in to Codex. Run 'codex login' first." >&2
  exit 1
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

# ── Generate task ID ──────────────────────────────────────────────────
TASK_ID="task_$(date +%Y%m%d_%H%M%S)_$$"

# ── Prepare temp files ─────────────────────────────────────────────────
OUTPUT_FILE="$(mktemp)"
STDERR_FILE="$(mktemp)"

cleanup() {
  rm -f "$OUTPUT_FILE" "$STDERR_FILE"
}
trap cleanup EXIT

# ── Ensure log directory exists ────────────────────────────────────────
mkdir -p "$LOG_DIR"

# ── Record start time ─────────────────────────────────────────────────
START_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
START_EPOCH="$(date +%s)"

# ── Invoke Codex ───────────────────────────────────────────────────────
echo "[$TASK_ID] Delegating to Codex..."
echo "[$TASK_ID] Working directory: $WORK_DIR"

CODEX_EXIT=0
echo "$TASK_SPEC" | codex exec \
  --full-auto \
  --ephemeral \
  -C "$WORK_DIR" \
  -o "$OUTPUT_FILE" \
  - \
  2>"$STDERR_FILE" || CODEX_EXIT=$?

END_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
END_EPOCH="$(date +%s)"
DURATION_S=$(( END_EPOCH - START_EPOCH ))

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
echo "  Task ID:    $TASK_ID"
echo "  Exit Code:  $CODEX_EXIT"
echo "  Duration:   ${DURATION_S}s"
echo "───────────────────────────────────────────────────────────────"
echo "  CODEX OUTPUT:"
echo "───────────────────────────────────────────────────────────────"
if [[ -n "$CODEX_OUTPUT" ]]; then
  echo "$CODEX_OUTPUT"
else
  echo "  (no output captured)"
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

LOG_ENTRY=$(cat <<JSONEOF
{"event":"delegation","task_id":"$TASK_ID","start_time":"$START_TIME","end_time":"$END_TIME","duration_s":$DURATION_S,"exit_code":$CODEX_EXIT,"work_dir":"$(json_escape "$WORK_DIR")","task_spec_preview":"$(json_escape "${TASK_SPEC:0:200}")","output_preview":"$(json_escape "${CODEX_OUTPUT:0:500}")","stderr_preview":"$(json_escape "${CODEX_STDERR:0:500}")"}
JSONEOF
)

echo "$LOG_ENTRY" >> "$LOG_FILE"
echo "[$TASK_ID] Logged to $LOG_FILE"

exit $CODEX_EXIT
