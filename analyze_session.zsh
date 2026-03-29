#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition — Session Analyzer (Skill Mode)
# Version: 1.0 — No API key required
#
# Reads a session file from the inbox, extracts the transcript, wraps it in
# the master analysis prompt, and outputs a block you paste into Claude.
#
# Usage:
#   ./run.zsh analyze 1          → prepare session #1 from inbox
#   ./run.zsh analyze all        → prepare all sessions (one file each)
#   ./run.zsh analyze --file /path/to/file.jsonl
#
# Output goes to: analysis/queue/paste-ready-YYYY-MM-DD-session-N.md
# You paste the contents of that file into a new Claude conversation.
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
INBOX="${METACOG_ROOT}/sessions/inbox"
PROCESSED="${METACOG_ROOT}/sessions/processed"
QUEUE_DIR="${METACOG_ROOT}/analysis/queue"
PROMPTS_DIR="${METACOG_ROOT}/prompts"
LOG_DIR="${METACOG_ROOT}/logs"

TODAY="$(date '+%Y-%m-%d')"
LOG_FILE="${LOG_DIR}/analyze-${TODAY}.log"

autoload -U colors && colors
ok()   { echo "${fg[green]}✓${reset_color} $*" | tee -a "${LOG_FILE}"; }
log()  { echo "${fg[cyan]}▶${reset_color} $*"  | tee -a "${LOG_FILE}"; }
warn() { echo "${fg[yellow]}⚠${reset_color} $*" | tee -a "${LOG_FILE}"; }
err()  { echo "${fg[red]}✗${reset_color} $*"  | tee -a "${LOG_FILE}"; }

mkdir -p "${QUEUE_DIR}" "${LOG_DIR}"

# ─── Parse args ───────────────────────────────────────────────────────────────
TARGET="${1:-}"   # "1", "all", or "--file"
SPECIFIC_FILE=""

if [[ "${TARGET}" == "--file" ]]; then
  SPECIFIC_FILE="$2"
  TARGET="file"
fi

if [[ -z "${TARGET}" ]]; then
  echo "Usage: ./run.zsh analyze [N | all | --file /path/to/session.jsonl]"
  exit 1
fi

# ─── Load the system prompt ───────────────────────────────────────────────────
PROMPT_FILE="${PROMPTS_DIR}/master-analysis-prompt.md"
if [[ -f "${PROMPT_FILE}" ]]; then
  SYSTEM_PROMPT="$(cat "${PROMPT_FILE}")"
else
  # Condensed fallback — replace with the full Doc 2 prompt for best results
  SYSTEM_PROMPT="You are an expert AI session analyst. Analyze the provided session transcript and identify all documentation gaps, missing context, weak prompts, and missing role definitions that caused the session to be less effective. Evaluate across all 8 dimensions: (1) Context Completeness — yellow flag at 2 clarifying questions, red flag at 5+; (2) System Prompt / Role Definition; (3) Prompt Quality; (4) Coding Standards & Architecture; (5) Session Continuity; (6) Output Format Specification; (7) Knowledge Gaps; (8) Tool-Specific Best Practices. Return ONLY a valid JSON object with: session_id, metadata, overall_effectiveness_score (0-10), effectiveness_label (Poor/Fair/Good/Strong/Excellent), executive_summary (max 3 sentences), dimensions (array of 8), top_gaps (ranked by severity 1-5), remediation_actions (each with action_id, priority, effort, dimension, gap_description, impact, fix, fix_template), cross_session_signals, ai_notes."
  warn "master-analysis-prompt.md not found — using condensed fallback"
  warn "For best results: copy the full prompt from doc2_master_prompt.docx into ${PROMPT_FILE}"
fi

# ─── Extract readable transcript from a session file ─────────────────────────
extract_transcript() {
  local file="$1"
  local ext="${file##*.}"

  if [[ "${ext}" == "jsonl" ]]; then
    python3 << PYEOF
import sys, json

messages = []
with open("${file}", "r", errors="replace") as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
            if d.get("_meta"):
                continue
            role = d.get("role") or d.get("type", "")
            content = d.get("content") or d.get("message", {}).get("content", "")
            if isinstance(content, list):
                parts = [c.get("text","") for c in content
                         if isinstance(c, dict) and c.get("type") == "text"]
                content = " ".join(parts)
            content = str(content).strip()
            if role and content and len(content) > 5:
                # Truncate very long turns
                if len(content) > 3000:
                    content = content[:3000] + "... [truncated]"
                messages.append(f"[{role.upper()}]\n{content}")
        except Exception:
            if len(line) > 20 and not line.startswith("{"):
                messages.append(line[:2000])

# Cap total to keep within Claude's context
output = "\n\n---\n\n".join(messages[:60])
print(output if output else "[No readable content extracted]")
PYEOF
  else
    # Plain text / markdown
    grep -v '^<!--' "${file}" | grep -v '^# meta:' | head -300
  fi
}

# ─── Get meta field from JSONL header ────────────────────────────────────────
get_meta() {
  local file="$1" field="$2"
  head -1 "${file}" | python3 -c "
import sys, json
try:
    d = json.loads(sys.stdin.read())
    print(d.get('${field}', ''))
except:
    print('')
" 2>/dev/null
}

# ─── Build a paste-ready prompt file for one session ─────────────────────────
build_prompt_file() {
  local session_file="$1"
  local session_num="$2"

  local fname="$(basename "${session_file}")"
  local tool=$(get_meta "${session_file}" "tool")
  local source_type=$(get_meta "${session_file}" "source_type")
  local flagged=$(get_meta "${session_file}" "flagged")
  local flag_note=$(get_meta "${session_file}" "flag_note")
  local project=$(get_meta "${session_file}" "project")

  [[ -z "${tool}" ]] && tool="Unknown"
  local flag_marker=""
  [[ "${flagged}" == "True" ]] && flag_marker=" [FLAGGED]"

  local out_file="${QUEUE_DIR}/paste-ready-${TODAY}-session${session_num}.md"
  local analysis_dest="${METACOG_ROOT}/analysis/daily/${TODAY}__session${session_num}__analysis.json"

  log "Extracting transcript from: ${fname}"
  local transcript
  transcript=$(extract_transcript "${session_file}")
  local char_count=${#transcript}

  if [[ ${char_count} -lt 30 ]]; then
    warn "Session appears empty — skipping: ${fname}"
    return 1
  fi

  log "Transcript: ${char_count} chars extracted"

  # Build the paste-ready file
  {
    echo "<!-- ================================================================"
    echo "     PASTE-READY ANALYSIS PROMPT"
    echo "     Session ${session_num}: [${tool}]${flag_marker}"
    echo "     Source file: ${fname}"
    echo "     Save Claude's JSON response to:"
    echo "     ${analysis_dest}"
    echo "     ================================================================ -->"
    echo ""
    echo "# Instructions for Claude"
    echo ""
    echo "Paste everything from the SYSTEM PROMPT section down into a new Claude"
    echo "conversation. Claude will return a JSON analysis — save it to:"
    echo "\`${analysis_dest}\`"
    echo ""
    echo "---"
    echo ""
    echo "## SYSTEM PROMPT"
    echo ""
    echo "${SYSTEM_PROMPT}"
    echo ""
    echo "---"
    echo ""
    echo "## USER MESSAGE"
    echo ""
    echo "Analyze the following AI session transcript."
    echo ""
    echo "SESSION METADATA:"
    echo "- Tool: ${tool}"
    echo "- Source type: ${source_type}"
    [[ -n "${project}" ]] && echo "- Project: ${project}"
    echo "- File: ${fname}"
    echo "- Flagged for attention: ${flagged:-false}"
    [[ -n "${flag_note}" ]] && echo "- Flag reason: ${flag_note}"
    echo "- Analysis requested: $(date '+%Y-%m-%d')"
    echo ""
    echo "TRANSCRIPT:"
    echo ""
    echo "${transcript}"
    echo ""
    echo "---"
    echo ""
    echo "Return ONLY the JSON analysis object. No preamble, no explanation outside"
    echo "the JSON. Start your response with { and end with }."
  } > "${out_file}"

  ok "Prompt ready: $(basename "${out_file}")"
  echo ""
  echo "  ${fg_bold[white]}Next steps for session ${session_num}:${reset_color}"
  echo "  1. Open this file:    open '${out_file}'"
  echo "     Or print it:       cat '${out_file}'"
  echo ""
  echo "  2. Open a new Claude conversation at claude.ai"
  echo ""
  echo "  3. Paste everything from '## SYSTEM PROMPT' down into Claude"
  echo ""
  echo "  4. Copy Claude's JSON response and save it to:"
  echo "     ${analysis_dest}"
  echo ""
  echo "  5. Mark session done in the queue file and run:"
  echo "     ./run.zsh summarize"
  echo ""

  # Optionally open the file in the default editor
  if command -v open &>/dev/null; then
    read -q "?Open the prompt file now? [y/N] " && echo
    [[ $? -eq 0 ]] && open "${out_file}"
  fi

  echo "${out_file}"
}

# ─── Dispatch ─────────────────────────────────────────────────────────────────
INBOX_FILES=("${INBOX}"/*(N))
FILE_COUNT=${#INBOX_FILES[@]}

if [[ ${FILE_COUNT} -eq 0 ]] && [[ "${TARGET}" != "file" ]]; then
  warn "Inbox is empty. Run './run.zsh nightly' first, or './run.zsh flag' to add a session."
  exit 0
fi

case "${TARGET}" in
  all)
    log "Preparing all ${FILE_COUNT} sessions..."
    IDX=0
    for session_file in "${INBOX_FILES[@]}"; do
      [[ -f "${session_file}" ]] || continue
      (( IDX++ ))
      echo ""
      echo "${fg_bold[white]}═══ Session ${IDX} of ${FILE_COUNT} ═══${reset_color}"
      build_prompt_file "${session_file}" "${IDX}"
    done
    echo ""
    ok "All ${FILE_COUNT} sessions prepared. Prompt files are in: ${QUEUE_DIR}"
    ;;

  file)
    if [[ ! -f "${SPECIFIC_FILE}" ]]; then
      err "File not found: ${SPECIFIC_FILE}"
      exit 1
    fi
    build_prompt_file "${SPECIFIC_FILE}" "manual"
    ;;

  *)
    # Numeric — pick session N from inbox
    local n="${TARGET}"
    if ! [[ "${n}" =~ ^[0-9]+$ ]]; then
      err "Expected a session number, 'all', or '--file PATH'. Got: ${n}"
      exit 1
    fi
    if [[ ${n} -lt 1 || ${n} -gt ${FILE_COUNT} ]]; then
      err "Session ${n} doesn't exist. Inbox has ${FILE_COUNT} session(s)."
      exit 1
    fi
    local session_file="${INBOX_FILES[$n]}"
    build_prompt_file "${session_file}" "${n}"
    ;;
esac
