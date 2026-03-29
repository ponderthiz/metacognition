#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition — Flag Session for Analysis
# Version: 1.0
# Shell: zsh (macOS default)
#
# Use this when you want a specific session analyzed with extra attention.
# Works for:
#   • Claude.ai (Desktop App or browser) — paste transcript manually
#   • Claude Code / Codex — auto-locate the most recent session
#   • Any session — paste any text/transcript you want analyzed
#
# Usage:
#   ./flag_session.zsh                    → interactive mode (asks what to do)
#   ./flag_session.zsh --claude-code      → flags most recent Claude Code session
#   ./flag_session.zsh --codex            → flags most recent Codex session
#   ./flag_session.zsh --paste            → opens editor to paste a transcript
#   ./flag_session.zsh --file /path/to/f  → flags a specific file
#   ./flag_session.zsh --note "why"       → adds a reason/note to the flag
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
INBOX="${METACOG_ROOT}/sessions/inbox"
FLAGGED="${METACOG_ROOT}/sessions/flagged"
LOG_DIR="${METACOG_ROOT}/logs"
LOG_FILE="${LOG_DIR}/flag-$(date +%Y-%m-%d).log"

CLAUDE_PROJECTS="${HOME}/.claude/projects"
CODEX_SESSIONS="${HOME}/.codex/sessions"

mkdir -p "${INBOX}" "${FLAGGED}" "${LOG_DIR}"

# ─── Colors (zsh) ─────────────────────────────────────────────────────────────
autoload -U colors && colors

log()   { echo "$fg[cyan]▶$reset_color $*" | tee -a "${LOG_FILE}"; }
ok()    { echo "$fg[green]✓$reset_color $*" | tee -a "${LOG_FILE}"; }
warn()  { echo "$fg[yellow]⚠$reset_color $*" | tee -a "${LOG_FILE}"; }
error() { echo "$fg[red]✗$reset_color $*" | tee -a "${LOG_FILE}"; }
header(){ echo "\n$fg_bold[white]$*$reset_color\n$(printf '─%.0s' {1..50})"; }

# ─── Arg parsing ──────────────────────────────────────────────────────────────
MODE="interactive"
NOTE=""
SPECIFIC_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --claude-code)   MODE="claude-code"; shift ;;
    --codex)         MODE="codex";       shift ;;
    --paste)         MODE="paste";       shift ;;
    --file)          MODE="file"; SPECIFIC_FILE="$2"; shift 2 ;;
    --note)          NOTE="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: flag_session.zsh [--claude-code | --codex | --paste | --file PATH] [--note 'reason']"
      exit 0
      ;;
    *) shift ;;
  esac
done

# ─── Helper: write decorated flagged file ─────────────────────────────────────
write_flagged() {
  local src_path="$1"
  local tool="$2"
  local source_type="$3"
  local note="$4"
  local content="$5"   # if non-empty, use this instead of reading src_path

  local ts="$(date '+%Y-%m-%d_%H%M%S')"
  local safe_tool="${tool// /-}"
  local dest_name="${ts}__${safe_tool}__FLAGGED.jsonl"
  local inbox_dest="${INBOX}/${dest_name}"
  local flag_dest="${FLAGGED}/${dest_name}"

  local src_display="${src_path:-manual-paste}"

  {
    printf '{"_meta":true,"tool":"%s","source_type":"%s","flagged":true,"flag_note":"%s","source_path":"%s","collected_at":"%s"}\n' \
      "${tool}" \
      "${source_type}" \
      "${note//\"/\\\"}" \
      "${src_display}" \
      "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

    if [[ -n "${content}" ]]; then
      echo "${content}"
    elif [[ -f "${src_path}" ]]; then
      cat "${src_path}"
    fi
  } | tee "${inbox_dest}" > "${flag_dest}"

  ok "Session flagged and added to inbox:"
  log "  Inbox  : ${inbox_dest}"
  log "  Flagged: ${flag_dest}"
  [[ -n "${note}" ]] && log "  Note   : ${note}"
}

# ─── Mode: Claude Code — most recent session ──────────────────────────────────
flag_claude_code_recent() {
  header "Flagging most recent Claude Code session"

  if [[ ! -d "${CLAUDE_PROJECTS}" ]]; then
    error "Claude projects dir not found: ${CLAUDE_PROJECTS}"
    return 1
  fi

  # Find the most recently modified session file
  local newest
  newest=$(find "${CLAUDE_PROJECTS}" -name "*.jsonl" -not -name "sessions-index.jsonl" \
           -print0 2>/dev/null | xargs -0 ls -t 2>/dev/null | head -1)

  if [[ -z "${newest}" ]]; then
    error "No Claude Code sessions found."
    return 1
  fi

  log "Found most recent session:"
  log "  ${newest}"
  log "  Modified: $(stat -f '%Sm' -t '%Y-%m-%d %H:%M:%S' "${newest}")"

  # Show a preview
  echo "\n$fg[white]Session preview (first 3 user messages):$reset_color"
  grep '"role":"user"' "${newest}" 2>/dev/null | head -3 | \
    python3 -c "import sys,json; [print('  · ' + json.loads(l).get('content','')[:120] + '...') for l in sys.stdin]" 2>/dev/null || \
    head -5 "${newest}" | cut -c1-120

  echo ""
  read -q "?Flag this session? [y/N] " && echo
  if [[ $? -eq 0 ]]; then
    local proj_label="$(basename "$(dirname "${newest}")")"
    write_flagged "${newest}" "Claude-Code" "claude-code" "${NOTE}" ""
  else
    warn "Aborted."
  fi
}

# ─── Mode: Codex — most recent session ────────────────────────────────────────
flag_codex_recent() {
  header "Flagging most recent Codex session"

  if [[ ! -d "${CODEX_SESSIONS}" ]]; then
    error "Codex sessions dir not found: ${CODEX_SESSIONS}"
    return 1
  fi

  local newest
  newest=$(find "${CODEX_SESSIONS}" -name "*.jsonl" -print0 2>/dev/null | \
           xargs -0 ls -t 2>/dev/null | head -1)

  if [[ -z "${newest}" ]]; then
    error "No Codex sessions found."
    return 1
  fi

  log "Found most recent Codex session:"
  log "  ${newest}"
  log "  Modified: $(stat -f '%Sm' -t '%Y-%m-%d %H:%M:%S' "${newest}")"

  # Preview
  echo "\n$fg[white]Session preview:$reset_color"
  head -5 "${newest}" | python3 -c "
import sys, json
for line in sys.stdin:
    try:
        d = json.loads(line.strip())
        role = d.get('role') or d.get('type','')
        content = str(d.get('content','') or d.get('message',{}).get('content',''))[:120]
        if content: print(f'  [{role}] {content}...')
    except: pass
" 2>/dev/null || head -5 "${newest}" | cut -c1-120

  echo ""
  read -q "?Flag this session? [y/N] " && echo
  if [[ $? -eq 0 ]]; then
    write_flagged "${newest}" "Codex" "codex" "${NOTE}" ""
  else
    warn "Aborted."
  fi
}

# ─── Mode: Paste — for Claude.ai / browser sessions ──────────────────────────
flag_paste() {
  header "Flag a Claude.ai / manual session"
  echo "${fg[white]}Claude.ai Desktop and browser sessions are stored server-side"
  echo "and cannot be accessed as local files. To capture one:${reset_color}"
  echo ""
  echo "  1. In Claude.ai: click the three-dot menu on any conversation"
  echo "     → 'Export' or manually select all text (⌘A) and copy"
  echo "  2. Run this script with --paste and it will open an editor"
  echo "  3. Paste the transcript, save, and close"
  echo ""
  echo "Opening editor (EDITOR=${EDITOR:-nano})..."
  echo ""

  # Collect metadata
  read "tool_name?Tool name [claude.ai]: "
  tool_name="${tool_name:-claude.ai}"

  read "goal?Session goal (one sentence): "
  read "achieved?Goal achieved? [yes/no/partial]: "
  read "note_input?Why flagging this session? "

  local combined_note="${NOTE:-}${note_input}"
  local ts="$(date '+%Y-%m-%d_%H%M%S')"
  local tmpfile="/tmp/metacog_paste_${ts}.md"

  # Write a template to the tmp file
  cat > "${tmpfile}" << TEMPLATE
# Session Transcript
# Tool: ${tool_name}
# Date: $(date '+%Y-%m-%d')
# Goal: ${goal}
# Achieved: ${achieved}
# Note: ${combined_note}
#
# ─── Paste your transcript below this line ───────────────────────────────────

TEMPLATE

  ${EDITOR:-nano} "${tmpfile}"

  local content_lines=$(grep -v '^#' "${tmpfile}" | grep -c '.')
  if [[ ${content_lines} -lt 2 ]]; then
    warn "Nothing pasted — aborting."
    rm -f "${tmpfile}"
    return 1
  fi

  local content=$(cat "${tmpfile}")
  local safe_tool="${tool_name// /-}"
  local dest_name="${ts}__${safe_tool}__FLAGGED.md"
  local inbox_dest="${INBOX}/${dest_name}"
  local flag_dest="${FLAGGED}/${dest_name}"

  {
    printf '<!-- meta: tool="%s" source_type="manual-paste" flagged=true note="%s" collected_at="%s" -->\n' \
      "${tool_name}" "${combined_note//\"/\\\"}" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo ""
    cat "${tmpfile}"
  } | tee "${inbox_dest}" > "${flag_dest}"

  rm -f "${tmpfile}"
  ok "Session captured:"
  log "  Inbox  : ${inbox_dest}"
  log "  Flagged: ${flag_dest}"
}

# ─── Mode: Specific file ──────────────────────────────────────────────────────
flag_specific_file() {
  header "Flagging specific file"
  if [[ ! -f "${SPECIFIC_FILE}" ]]; then
    error "File not found: ${SPECIFIC_FILE}"
    return 1
  fi
  log "File: ${SPECIFIC_FILE}"
  write_flagged "${SPECIFIC_FILE}" "manual" "file-import" "${NOTE}" ""
}

# ─── Mode: Interactive ────────────────────────────────────────────────────────
interactive_mode() {
  header "AI Session Metacognition — Flag a Session"
  echo "What would you like to flag?\n"
  echo "  1) Most recent Claude Code session (CLI / VS Code / App)"
  echo "  2) Most recent Codex session (CLI / App / VS Code)"
  echo "  3) Paste a Claude.ai or browser session manually"
  echo "  4) Flag a specific file by path"
  echo "  q) Quit"
  echo ""
  read "choice?Choice [1-4 or q]: "

  case "${choice}" in
    1) MODE="claude-code" ;;
    2) MODE="codex" ;;
    3) MODE="paste" ;;
    4)
      read "SPECIFIC_FILE?File path: "
      MODE="file"
      ;;
    q|Q) exit 0 ;;
    *)   warn "Invalid choice."; exit 1 ;;
  esac

  if [[ -z "${NOTE}" ]]; then
    read "NOTE?Why are you flagging this session? (optional, press Enter to skip): "
  fi
}

# ─── Dispatch ─────────────────────────────────────────────────────────────────
[[ "${MODE}" == "interactive" ]] && interactive_mode

case "${MODE}" in
  claude-code) flag_claude_code_recent ;;
  codex)       flag_codex_recent ;;
  paste)       flag_paste ;;
  file)        flag_specific_file ;;
  *)           error "Unknown mode: ${MODE}"; exit 1 ;;
esac
