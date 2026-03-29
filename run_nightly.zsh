#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition — Nightly Runner (Skill Mode)
# Version: 2.0 — No API key required
#
# What this does:
#   1. Collects new sessions from Claude Code and Codex into the inbox
#   2. Prepares each session as a ready-to-paste Claude analysis prompt
#   3. Writes a queue summary showing exactly what needs review
#   4. Tells you exactly what to do next
#
# Usage:
#   ./run.zsh nightly              → full run (collect + prepare queue)
#   ./run.zsh nightly --no-collect → skip collection, prep what's already in inbox
#
# When you have an API key later: replace with run_nightly_api.zsh
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
INBOX="${METACOG_ROOT}/sessions/inbox"
PROCESSED="${METACOG_ROOT}/sessions/processed"
QUEUE_DIR="${METACOG_ROOT}/analysis/queue"
REPORTS_DIR="${METACOG_ROOT}/reports/exec-summaries"
LOG_DIR="${METACOG_ROOT}/logs"

SCRIPT_DIR="${0:A:h}"
COLLECTOR="${SCRIPT_DIR}/collect_sessions.zsh"

TODAY="$(date '+%Y-%m-%d')"
LOG_FILE="${LOG_DIR}/nightly-${TODAY}.log"
QUEUE_FILE="${QUEUE_DIR}/queue-${TODAY}.md"

NO_COLLECT=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-collect) NO_COLLECT=true; shift ;;
    *) shift ;;
  esac
done

mkdir -p "${INBOX}" "${PROCESSED}" "${QUEUE_DIR}" "${REPORTS_DIR}" "${LOG_DIR}"

autoload -U colors && colors

_log() {
  local color="$1"; shift
  local msg="$*"
  local ts="$(date '+%H:%M:%S')"
  echo "${fg[${color}]}[${ts}]${reset_color} ${msg}" | tee -a "${LOG_FILE}"
}
log()     { _log cyan   "$*"; }
ok()      { _log green  "✓ $*"; }
warn()    { _log yellow "⚠ $*"; }
section() {
  echo "" | tee -a "${LOG_FILE}"
  echo "${fg_bold[white]}── $* ──────────────────────────────────────────${reset_color}" | tee -a "${LOG_FILE}"
  echo "" | tee -a "${LOG_FILE}"
}

# ─── Step 1: Collect ──────────────────────────────────────────────────────────
section "Step 1: Collecting sessions"

if ${NO_COLLECT}; then
  log "Skipping collection (--no-collect)"
elif [[ -x "${COLLECTOR}" ]]; then
  zsh "${COLLECTOR}" 2>&1 | while IFS= read -r line; do
    echo "  ${line}" | tee -a "${LOG_FILE}"
  done
else
  warn "Collector not found at ${COLLECTOR} — skipping"
fi

# ─── Step 2: Inventory inbox ──────────────────────────────────────────────────
section "Step 2: Inbox inventory"

INBOX_FILES=("${INBOX}"/*(N))
FILE_COUNT=${#INBOX_FILES[@]}

if [[ ${FILE_COUNT} -eq 0 ]]; then
  log "Inbox is empty — nothing to prepare."
  log "  Drop session files into: ${INBOX}"
  log "  Or flag a session with:  ./run.zsh flag"
  exit 0
fi

ok "${FILE_COUNT} session(s) ready for analysis"

# ─── Step 3: Build the queue file ─────────────────────────────────────────────
section "Step 3: Preparing analysis queue"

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

{
  echo "# Analysis Queue — ${TODAY}"
  echo "**Sessions to review: ${FILE_COUNT}**  "
  echo "Generated: $(date '+%Y-%m-%d %H:%M:%S')"
  echo ""
  echo "Paste each session prompt into a new Claude conversation."
  echo "Save the JSON response to the analysis file path shown below."
  echo ""
  echo "---"
  echo ""
} > "${QUEUE_FILE}"

IDX=0
for session_file in "${INBOX_FILES[@]}"; do
  [[ -f "${session_file}" ]] || continue
  (( IDX++ ))

  local fname="$(basename "${session_file}")"
  local tool=$(get_meta "${session_file}" "tool")
  local source_type=$(get_meta "${session_file}" "source_type")
  local flagged=$(get_meta "${session_file}" "flagged")
  local flag_note=$(get_meta "${session_file}" "flag_note")
  local mtime=$(stat -f '%Sm' -t '%Y-%m-%d %H:%M' "${session_file}" 2>/dev/null || echo "unknown")
  local size=$(wc -l < "${session_file}" | tr -d ' ')

  [[ -z "${tool}" ]] && tool="Unknown"
  local flag_marker=""
  [[ "${flagged}" == "True" ]] && flag_marker=" 🚩 FLAGGED"

  ok "Queued ${IDX}/${FILE_COUNT}: [${tool}]${flag_marker} (${size} lines)"

  {
    echo "## Session ${IDX} of ${FILE_COUNT} — ${tool}${flag_marker}"
    echo "| Field | Value |"
    echo "|---|---|"
    echo "| File | \`${fname}\` |"
    echo "| Modified | ${mtime} |"
    echo "| Source | ${source_type} |"
    echo "| Lines | ${size} |"
    [[ -n "${flag_note}" ]] && echo "| Flag note | ${flag_note} |"
    echo "| Save analysis to | \`analysis/daily/${TODAY}__session${IDX}__analysis.json\` |"
    echo "| Status | ⬜ Pending |"
    echo ""
    echo "To get the paste-ready prompt, run:"
    echo "\`\`\`zsh"
    echo "./run.zsh analyze ${IDX}"
    echo "\`\`\`"
    echo ""
    echo "---"
    echo ""
  } >> "${QUEUE_FILE}"

done

{
  echo "## When all sessions are analyzed"
  echo ""
  echo "Run this to build your executive summary from the JSON files:"
  echo "\`\`\`zsh"
  echo "./run.zsh summarize"
  echo "\`\`\`"
} >> "${QUEUE_FILE}"

ok "Queue written: ${QUEUE_FILE}"

# ─── Step 4: Summary ──────────────────────────────────────────────────────────
section "Ready"

echo "${fg_bold[white]}"
echo "  ${FILE_COUNT} session(s) queued for analysis."
echo ""
echo "  Analyze session 1:    ./run.zsh analyze 1"
echo "  Analyze all at once:  ./run.zsh analyze all"
echo "  Flag a session:       ./run.zsh flag"
echo "  View queue:           open '${QUEUE_FILE}'"
echo "${reset_color}"
