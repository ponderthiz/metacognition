#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition — Executive Summary Builder (Skill Mode)
# Version: 1.0 — No API key required
#
# Reads all JSON analysis files saved from Claude conversations today,
# and produces a human-readable executive summary markdown.
#
# Usage:
#   ./run.zsh summarize            → summarize today's analyses
#   ./run.zsh summarize --date 2026-03-15  → summarize a specific date
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
ANALYSIS_DIR="${METACOG_ROOT}/analysis/daily"
REPORTS_DIR="${METACOG_ROOT}/reports/exec-summaries"
INBOX="${METACOG_ROOT}/sessions/inbox"
PROCESSED="${METACOG_ROOT}/sessions/processed"
LOG_DIR="${METACOG_ROOT}/logs"

TARGET_DATE="$(date '+%Y-%m-%d')"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --date) TARGET_DATE="$2"; shift 2 ;;
    *) shift ;;
  esac
done

LOG_FILE="${LOG_DIR}/summarize-${TARGET_DATE}.log"
SUMMARY_FILE="${REPORTS_DIR}/exec-summary-${TARGET_DATE}.md"

mkdir -p "${REPORTS_DIR}" "${LOG_DIR}"

autoload -U colors && colors
ok()   { echo "${fg[green]}✓${reset_color} $*" | tee -a "${LOG_FILE}"; }
log()  { echo "${fg[cyan]}▶${reset_color} $*"  | tee -a "${LOG_FILE}"; }
warn() { echo "${fg[yellow]}⚠${reset_color} $*" | tee -a "${LOG_FILE}"; }

# ─── Find JSON analysis files for the target date ────────────────────────────
JSON_FILES=("${ANALYSIS_DIR}/${TARGET_DATE}"__*__analysis.json(N))
FILE_COUNT=${#JSON_FILES[@]}

if [[ ${FILE_COUNT} -eq 0 ]]; then
  warn "No analysis JSON files found for ${TARGET_DATE}"
  warn "Expected files matching: ${ANALYSIS_DIR}/${TARGET_DATE}__*__analysis.json"
  warn ""
  warn "Have you:"
  warn "  1. Run './run.zsh analyze N' for each session?"
  warn "  2. Pasted the prompt into Claude?"
  warn "  3. Saved Claude's JSON response to analysis/daily/?"
  exit 1
fi

log "Found ${FILE_COUNT} analysis file(s) for ${TARGET_DATE}"

# ─── Build summary via Python ────────────────────────────────────────────────
python3 << PYEOF > "${SUMMARY_FILE}"
import json, os, sys
from datetime import datetime

target_date = "${TARGET_DATE}"
json_files  = """$(printf '%s\n' "${JSON_FILES[@]}")""".strip().split("\n")

analyses = []
errors   = []

for path in json_files:
    path = path.strip()
    if not path or not os.path.exists(path):
        continue
    try:
        with open(path) as f:
            data = json.load(f)
        data["_source_file"] = os.path.basename(path)
        analyses.append(data)
    except Exception as e:
        errors.append(f"{os.path.basename(path)}: {e}")

now = datetime.now().strftime("%Y-%m-%d %H:%M")

lines = []
lines.append(f"# AI Session Metacognition — Executive Summary")
lines.append(f"**Date:** {target_date}  |  **Generated:** {now}  |  **Sessions:** {len(analyses)}")
lines.append("")
lines.append("---")
lines.append("")

if errors:
    lines.append("## ⚠️ Parse Errors")
    for e in errors:
        lines.append(f"- {e}")
    lines.append("")

if not analyses:
    lines.append("_No analyses could be loaded. Check the files in `analysis/daily/`._")
else:
    # Overall health score
    scores = [a.get("overall_effectiveness_score", 0) for a in analyses]
    avg    = sum(scores) / len(scores)
    label  = "🔴 Poor" if avg < 3 else "🟡 Fair" if avg < 5 else "🟢 Good" if avg < 7 else "✅ Strong" if avg < 9 else "⭐ Excellent"
    lines.append(f"## Overall Health: {avg:.1f}/10 — {label}")
    lines.append("")

    # Per-session card
    lines.append("## Session Summaries")
    lines.append("")
    for a in analyses:
        meta    = a.get("metadata", {})
        score   = a.get("overall_effectiveness_score", "?")
        elabel  = a.get("effectiveness_label", "")
        summary = a.get("executive_summary", "_No summary provided._")
        tool    = meta.get("tool") or "Unknown"
        goal    = meta.get("primary_goal", "")
        achieved = meta.get("goal_achieved", "")
        src     = a.get("_source_file", "")

        score_icon = "🔴" if isinstance(score,int) and score < 4 else \
                     "🟡" if isinstance(score,int) and score < 7 else "🟢"

        lines.append(f"### {score_icon} {tool} — {score}/10 ({elabel})")
        if goal:
            lines.append(f"**Goal:** {goal}  ")
        if achieved:
            lines.append(f"**Achieved:** {achieved}  ")
        lines.append(f"**File:** `{src}`")
        lines.append("")
        lines.append(summary)
        lines.append("")

    # All gaps ranked by severity
    all_gaps = []
    for a in analyses:
        tool = a.get("metadata", {}).get("tool", "?")
        for g in a.get("top_gaps", []):
            g = dict(g)
            g["_tool"] = tool
            all_gaps.append(g)
    all_gaps.sort(key=lambda x: x.get("severity", 0), reverse=True)

    if all_gaps:
        lines.append("---")
        lines.append("")
        lines.append("## 🚨 Top Gaps (ranked by severity)")
        lines.append("")
        for i, g in enumerate(all_gaps[:7], 1):
            sev   = g.get("severity", 0)
            slbl  = g.get("severity_label", "")
            tool  = g.get("_tool", "?")
            dim   = g.get("dimension", "")
            gap   = g.get("gap", "")
            impact = g.get("impact", "")
            icon  = "🔴" if sev >= 4 else "🟡" if sev >= 3 else "🟢"
            lines.append(f"**{i}. {icon} [{tool}] {gap}**")
            lines.append(f"   - Severity: {sev}/5 ({slbl})  |  Dimension: {dim}")
            lines.append(f"   - Impact: {impact}")
            lines.append("")

    # Remediation actions ordered by priority
    all_actions = []
    for a in analyses:
        tool = a.get("metadata", {}).get("tool", "?")
        for r in a.get("remediation_actions", []):
            r = dict(r)
            r["_tool"] = tool
            all_actions.append(r)

    effort_order = {"Low": 0, "Medium": 1, "High": 2}
    all_actions.sort(key=lambda x: (
        x.get("priority", 99),
        effort_order.get(x.get("effort", "Medium"), 1)
    ))

    if all_actions:
        lines.append("---")
        lines.append("")
        lines.append("## ✅ Remediation Actions (by priority)")
        lines.append("")
        for r in all_actions[:10]:
            pid    = r.get("priority", "?")
            effort = r.get("effort", "?")
            tool   = r.get("_tool", "?")
            aid    = r.get("action_id", "")
            gap    = r.get("gap_description", "")
            fix    = r.get("fix", "")
            tmpl   = r.get("fix_template", "")
            lines.append(f"- **[P{pid} / {effort}]** `{aid}` — [{tool}]")
            lines.append(f"  - **Gap:** {gap}")
            lines.append(f"  - **Fix:** {fix}")
            if tmpl:
                lines.append(f"  - **Starter template:**")
                lines.append(f"    ```")
                for tl in str(tmpl).split("\\n")[:6]:
                    lines.append(f"    {tl}")
                lines.append(f"    ```")
            lines.append("")

    # Cross-session signals
    all_signals = []
    for a in analyses:
        all_signals.extend(a.get("cross_session_signals", []))
    if all_signals:
        lines.append("---")
        lines.append("")
        lines.append("## 🔍 Cross-Session Signals")
        lines.append("")
        for s in all_signals:
            pat   = s.get("pattern_type", "")
            sig   = s.get("signal", "")
            watch = s.get("watch_for", "")
            lines.append(f"- **[{pat}]** {sig}")
            if watch:
                lines.append(f"  → Watch: {watch}")
        lines.append("")

lines.append("---")
lines.append("")
lines.append(f"_Deep-dive JSON files: `analysis/daily/`_  ")
lines.append(f"_To investigate a finding: ask Claude to deep-dive on a specific JSON file._")

print("\n".join(lines))
PYEOF

if [[ $? -ne 0 ]]; then
  warn "Summary generation failed — check the log"
  exit 1
fi

ok "Executive summary written: ${SUMMARY_FILE}"
echo ""

# Mark inbox sessions as processed
MOVED=0
for session_file in "${INBOX}"/*(N); do
  [[ -f "${session_file}" ]] || continue
  mv "${session_file}" "${PROCESSED}/"
  (( MOVED++ ))
done
[[ ${MOVED} -gt 0 ]] && ok "Moved ${MOVED} session(s) from inbox → processed/"

# Preview the summary
echo ""
echo "${fg_bold[white]}═══ EXECUTIVE SUMMARY ═══${reset_color}"
echo ""
cat "${SUMMARY_FILE}"
echo ""
echo "${fg_bold[white]}═══ END OF SUMMARY ═══${reset_color}"
echo ""
echo "Full report: ${SUMMARY_FILE}"
