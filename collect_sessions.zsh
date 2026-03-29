#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition — Session Collector
# Version: 2.0
#
# How it works:
#   Maintains a state file (state/collector-state.tsv) that records every
#   source file path and its last-seen modification time. On each run:
#     - NEW files (not in the state file) are collected
#     - CHANGED files (mtime newer than recorded) are re-collected
#     - UNCHANGED files are skipped
#
#   This replaces the 25-hour lookback window. You can run this after a week
#   away, a month away, or on first run ever — it will always catch exactly
#   what's new or changed and nothing else.
#
# Sources:
#   1. Claude Code CLI / VS Code / App  → ~/.claude/projects/**/*.jsonl
#   2. Codex CLI / App / VS Code ext    → ~/.codex/sessions/**/*.jsonl
#
# NOTE: Claude.ai browser/desktop sessions are server-side only.
#   Use `./run.zsh flag` to manually capture those.
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
INBOX="${METACOG_ROOT}/sessions/inbox"
PROCESSED="${METACOG_ROOT}/sessions/processed"
STATE_DIR="${METACOG_ROOT}/state"
STATE_FILE="${STATE_DIR}/collector-state.tsv"
LOG_DIR="${METACOG_ROOT}/logs"
LOG_FILE="${LOG_DIR}/collector-$(date +%Y-%m-%d).log"

CLAUDE_PROJECTS="${HOME}/.claude/projects"
CLAUDE_HISTORY="${HOME}/.claude/history.jsonl"
CODEX_SESSIONS="${HOME}/.codex/sessions"

# Load config defaults from .config/config.ini if present
CONFIG_DIR="${METACOG_ROOT}/.config"
CONFIG_FILE="${CONFIG_DIR}/config.ini"
if [[ -f "${CONFIG_FILE}" ]]; then
  source "${CONFIG_FILE}"
fi

mkdir -p "${INBOX}" "${PROCESSED}" "${STATE_DIR}" "${LOG_DIR}"

# ─── Logging ──────────────────────────────────────────────────────────────────
log() {
  local level="$1"; shift
  local ts="$(date '+%Y-%m-%d %H:%M:%S')"
  echo "[${ts}] [${level}] $*" | tee -a "${LOG_FILE}"
}

log INFO "═══════════════════════════════════════════════════"
log INFO "Metacognition Collector v2.0 — state-based tracking"
log INFO "State file: ${STATE_FILE}"
log INFO "═══════════════════════════════════════════════════"

COLLECTED=0
UPDATED=0
SKIPPED=0
ERRORS=0

# ─── State file helpers ────────────────────────────────────────────────────────
# Format: <abs_source_path> TAB <mtime_epoch> TAB <dest_filename>
# One line per tracked source file.

# Returns the recorded mtime for a source path, or empty string if not tracked
state_get_mtime() {
  local src="$1"
  if [[ -f "${STATE_FILE}" ]]; then
    awk -F'\t' -v path="${src}" '$1 == path { print $2; exit }' "${STATE_FILE}"
  fi
}

# Returns the recorded dest filename for a source path
state_get_dest() {
  local src="$1"
  if [[ -f "${STATE_FILE}" ]]; then
    awk -F'\t' -v path="${src}" '$1 == path { print $3; exit }' "${STATE_FILE}"
  fi
}

# Upserts a record: sets mtime and dest for a source path
state_set() {
  local src="$1" mtime="$2" dest="$3"
  local tmp="${STATE_FILE}.tmp"

  # Remove existing entry for this path if present
  if [[ -f "${STATE_FILE}" ]]; then
    grep -v "^${src}	" "${STATE_FILE}" > "${tmp}" 2>/dev/null || true
  else
    touch "${tmp}"
  fi

  # Append new entry
  printf '%s\t%s\t%s\n' "${src}" "${mtime}" "${dest}" >> "${tmp}"
  mv "${tmp}" "${STATE_FILE}"
}

# ─── Core: collect one file ────────────────────────────────────────────────────
# Args: src  source_type  tool_name  extra_label
collect_file() {
  local src="$1"
  local source_type="$2"
  local tool_name="$3"
  local extra_label="$4"

  [[ ! -f "${src}" ]] && return

  local current_mtime
  current_mtime=$(stat -f "%m" "${src}" 2>/dev/null) || return

  local recorded_mtime
  recorded_mtime=$(state_get_mtime "${src}")

  local recorded_dest
  recorded_dest=$(state_get_dest "${src}")

  # ── Decide whether to collect ────────────────────────────────────────────────
  local action=""

  if [[ -z "${recorded_mtime}" ]]; then
    action="new"
  elif [[ "${current_mtime}" -gt "${recorded_mtime}" ]]; then
    action="changed"
  else
    # Unchanged — but double-check the dest file still exists
    local dest_inbox="${INBOX}/${recorded_dest}"
    local dest_processed="${PROCESSED}/${recorded_dest}"
    if [[ -n "${recorded_dest}" ]] && \
       [[ -f "${dest_inbox}" || -f "${dest_processed}" ]]; then
      (( SKIPPED++ ))
      return
    else
      # Dest is missing — only re-collect if the source file is < 3 days old.
      # Older than that means it was likely deliberately cleared; leave it alone.
      local three_days_ago
      local missing_dest_days="${COLLECT_MISSING_DEST_MAX_DAYS:-3}"
      local cutoff_date
      cutoff_date=$(date -v-${missing_dest_days}d +%s 2>/dev/null ||                     date --date="${missing_dest_days} days ago" +%s)
      if [[ "${current_mtime}" -gt "${cutoff_date}" ]]; then
        action="missing-dest"
      else
        (( SKIPPED++ ))
        log INFO "  - SKIP    [${tool_name}] dest missing, source >${missing_dest_days} days old — leaving as-is"
        return
      fi
    fi
  fi

  # ── Build destination filename ────────────────────────────────────────────────
  local mtime_str
  mtime_str=$(date -r "${current_mtime}" '+%Y-%m-%d_%H%M%S')

  local safe_tool="${tool_name// /-}"
  local safe_extra="${extra_label// /-}"
  safe_extra="${safe_extra//\//-}"
  safe_extra="${safe_extra:0:60}"

  local orig_stem="$(basename "${src}" .jsonl)"
  local dest_name="${mtime_str}__${safe_tool}"
  [[ -n "${safe_extra}" ]] && dest_name="${dest_name}__${safe_extra}"
  dest_name="${dest_name}__${orig_stem}.jsonl"

  local dest="${INBOX}/${dest_name}"

  # If this is an update, remove the old copy from inbox (processed copy stays)
  if [[ "${action}" == "changed" && -n "${recorded_dest}" ]]; then
    rm -f "${INBOX}/${recorded_dest}"
  fi

  # ── Write decorated copy ──────────────────────────────────────────────────────
  {
    printf '{"_meta":true,"tool":"%s","source_type":"%s","project":"%s","source_path":"%s","collected_at":"%s","file_mtime":"%s","collection_reason":"%s"}\n' \
      "${tool_name}" \
      "${source_type}" \
      "${extra_label}" \
      "${src}" \
      "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
      "$(date -r "${current_mtime}" -u '+%Y-%m-%dT%H:%M:%SZ')" \
      "${action}"
    cat "${src}"
  } > "${dest}" 2>/dev/null

  if [[ $? -eq 0 ]]; then
    state_set "${src}" "${current_mtime}" "${dest_name}"

    case "${action}" in
      new)          (( COLLECTED++ )); log INFO "  + NEW     [${tool_name}] $(basename "${dest}")" ;;
      changed)      (( UPDATED++ ));   log INFO "  ~ CHANGED [${tool_name}] $(basename "${dest}")" ;;
      missing-dest) (( COLLECTED++ )); log INFO "  + RESTORE [${tool_name}] $(basename "${dest}")" ;;
    esac
  else
    (( ERRORS++ ))
    log ERROR "  ✗ Failed to copy ${src}"
    rm -f "${dest}"
  fi
}

# ─── Source 1: Claude Code (CLI / VS Code / App) ──────────────────────────────
log INFO ""
log INFO "── Source 1/2: Claude Code (CLI / VS Code / App) ──"

if [[ -d "${CLAUDE_PROJECTS}" ]]; then
  while IFS= read -r -d '' session_file; do
    local proj_encoded="$(basename "$(dirname "${session_file}")")"
    local proj_label="$(echo "${proj_encoded}" | rev | cut -d- -f1 | rev)"
    [[ -z "${proj_label}" ]] && proj_label="${proj_encoded}"
    collect_file "${session_file}" "claude-code" "Claude-Code" "${proj_label}"
  done < <(find "${CLAUDE_PROJECTS}" \
             -name "*.jsonl" \
             -not -name "sessions-index.jsonl" \
             -print0 2>/dev/null)
else
  log WARN "  Claude projects dir not found: ${CLAUDE_PROJECTS}"
fi

if [[ -f "${CLAUDE_HISTORY}" ]]; then
  collect_file "${CLAUDE_HISTORY}" "claude-code" "Claude-Code-History" "global-history"
fi

# ─── Source 2: Codex (CLI / App / VS Code extension) ─────────────────────────
log INFO ""
log INFO "── Source 2/2: Codex (CLI / App / VS Code) ──"

if [[ -d "${CODEX_SESSIONS}" ]]; then
  while IFS= read -r -d '' rollout_file; do
    local rel_path="${rollout_file#${CODEX_SESSIONS}/}"
    local date_part="$(echo "${rel_path}" | cut -d'/' -f1-3 | tr '/' '-')"
    collect_file "${rollout_file}" "codex" "Codex" "${date_part}"
  done < <(find "${CODEX_SESSIONS}" -name "*.jsonl" -print0 2>/dev/null)

  local codex_hist="${HOME}/.codex/history.jsonl"
  if [[ -f "${codex_hist}" ]]; then
    collect_file "${codex_hist}" "codex" "Codex-History" "global-history"
  fi
else
  log WARN "  Codex sessions dir not found: ${CODEX_SESSIONS}"
  log WARN "  (Normal if Codex CLI/App is not installed)"
fi

# ─── Summary ──────────────────────────────────────────────────────────────────
log INFO ""
log INFO "═══════════════════════════════════════════════════"
log INFO "Collection complete"
log INFO "  New files   : ${COLLECTED}"
log INFO "  Updated     : ${UPDATED}"
log INFO "  Skipped     : ${SKIPPED} (unchanged)"
log INFO "  Errors      : ${ERRORS}"
log INFO "  Inbox       : ${INBOX}"
log INFO "  State file  : ${STATE_FILE}"
log INFO "═══════════════════════════════════════════════════"

if [[ $(( COLLECTED + UPDATED )) -eq 0 && ${ERRORS} -eq 0 ]]; then
  log INFO "  Nothing new — all sessions already captured and unchanged."
fi

exit $(( ERRORS > 0 ? 1 : 0 ))
