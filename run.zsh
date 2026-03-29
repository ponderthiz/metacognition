#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition — Main Launcher
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
SCRIPT_DIR="${0:A:h}/scripts"

case "${1:-help}" in

  nightly|run)
    # Collect sessions + build analysis queue
    zsh "${SCRIPT_DIR}/run_nightly.zsh" "${@:2}"
    ;;

  collect)
    # Only collect new sessions into inbox
    zsh "${SCRIPT_DIR}/collect_sessions.zsh" "${@:2}"
    ;;

  flag)
    # Flag a specific session for extra attention
    zsh "${SCRIPT_DIR}/flag_session.zsh" "${@:2}"
    ;;

  analyze)
    # Prepare paste-ready Claude prompt for one or all inbox sessions
    # Usage: ./run.zsh analyze 1
    #        ./run.zsh analyze all
    #        ./run.zsh analyze --file /path/to/session.jsonl
    zsh "${SCRIPT_DIR}/analyze_session.zsh" "${@:2}"
    ;;

  batch)
    zsh "${SCRIPT_DIR}/batch_analyze.zsh" "${@:2}"
    ;;

  summarize)
    # Read all JSON analysis files from today and build an executive summary
    zsh "${SCRIPT_DIR}/summarize.zsh" "${@:2}"
    ;;

  help|--help|-h|*)
    echo ""
    echo "AI Session Metacognition — Command Reference"
    echo ""
    echo "  ./run.zsh nightly            Collect sessions + build analysis queue"
    echo "  ./run.zsh collect            Only harvest new session files into inbox"
    echo "  ./run.zsh flag               Interactively flag a session for review"
    echo "  ./run.zsh analyze 1             Prepare session #1 as a paste-ready Claude prompt"
    echo "  ./run.zsh analyze all           Prepare all inbox sessions (manual paste)"
    echo "  ./run.zsh analyze --file F      Prepare a specific file"
    echo "  ./run.zsh batch                 Auto-analyze all sessions via claude -p (no pasting)"
    echo "  ./run.zsh batch --dry-run       Show what would run, no API calls"
    echo "  ./run.zsh batch --serial        Run one batch at a time"
    echo "  ./run.zsh batch --batch-size 3  Override sessions per batch (default: 5)"
    echo "  ./run.zsh summarize             Build executive summary from today's JSON analyses"
    echo ""
    echo "Automated workflow (uses Claude Code CLI):"
    echo "  1.  ./run.zsh nightly    → collect sessions"
    echo "  2.  ./run.zsh batch      → analyze all automatically (5 at a time, parallel)"
    echo "  3.  ./run.zsh summarize  → build exec summary"
    echo ""
    echo "Manual workflow (paste into claude.ai):"
    echo "  1.  ./run.zsh nightly    → collect + queue"
    echo "  2.  ./run.zsh analyze 1  → get paste-ready prompt"
    echo "  3.  Paste into Claude, save JSON to analysis/daily/"
    echo "  4.  Repeat; then ./run.zsh summarize"
    echo ""
    ;;
esac
