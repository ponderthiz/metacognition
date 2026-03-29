#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition — First-Time Setup
# Version: 2.0
#
# Run once from the folder containing all downloaded files:
#   zsh setup.zsh
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
SCRIPT_DIR="${0:A:h}"

autoload -U colors && colors
ok()     { echo "$fg[green]✓$reset_color $*"; }
warn()   { echo "$fg[yellow]⚠$reset_color $*"; }
error()  { echo "$fg[red]✗$reset_color $*"; }
log()    { echo "$fg[cyan]▶$reset_color $*"; }
header() { echo "\n$fg_bold[white]━━━ $* ━━━$reset_color\n"; }

header "AI Session Metacognition — Setup v2.0"
log "Root: ${METACOG_ROOT}"
echo ""

# ─── 1. Directory structure ───────────────────────────────────────────────────
header "Creating directory structure"

dirs=(
  "${METACOG_ROOT}/sessions/inbox"
  "${METACOG_ROOT}/sessions/processed"
  "${METACOG_ROOT}/sessions/flagged"
  "${METACOG_ROOT}/analysis/daily"
  "${METACOG_ROOT}/analysis/queue"
  "${METACOG_ROOT}/analysis/weekly"
  "${METACOG_ROOT}/reports/exec-summaries"
  "${METACOG_ROOT}/prompts"
  "${METACOG_ROOT}/schema"
  "${METACOG_ROOT}/docs/remediation"
  "${METACOG_ROOT}/logs"
  "${METACOG_ROOT}/scripts"
  "${METACOG_ROOT}/state"
)

for dir in "${dirs[@]}"; do
  mkdir -p "${dir}"
  ok "${dir}"
done

# ─── 2. Install scripts ────────────────────────────────────────────────────────
header "Installing scripts"

SCRIPTS=(
  "collect_sessions.zsh"
  "flag_session.zsh"
  "run_nightly.zsh"
  "analyze_session.zsh"
  "batch_analyze.zsh"
  "summarize.zsh"
)

for script in "${SCRIPTS[@]}"; do
  src="${SCRIPT_DIR}/${script}"
  if [[ -f "${src}" ]]; then
    cp "${src}" "${METACOG_ROOT}/scripts/${script}"
    chmod +x "${METACOG_ROOT}/scripts/${script}"
    ok "Installed: scripts/${script}"
  else
    warn "Not found (skipping): ${script}"
  fi
done

cp "${0}" "${METACOG_ROOT}/scripts/setup.zsh"
chmod +x "${METACOG_ROOT}/scripts/setup.zsh"
ok "Installed: scripts/setup.zsh"

# ─── 3. Install documentation markdown files ──────────────────────────────────
header "Installing documentation"

DOCS=(
  "metacognition-system-architecture.md"
  "metacognition-master-analysis-prompt.md"
  "metacognition-output-schema.md"
)

for doc in "${DOCS[@]}"; do
  src="${SCRIPT_DIR}/${doc}"
  dest="${METACOG_ROOT}/docs/${doc}"
  if [[ -f "${src}" ]]; then
    cp "${src}" "${dest}"
    ok "Installed: docs/${doc}"
  else
    warn "Not found (skipping): ${doc}"
    warn "  Download it and re-run setup, or copy it manually to docs/"
  fi
done

# ─── 4. Write the run launcher ────────────────────────────────────────────────
header "Creating launcher"

cat > "${METACOG_ROOT}/run.zsh" << 'RUNEOF'
#!/usr/bin/env zsh
# AI Session Metacognition — Main Launcher
SCRIPT_DIR="${0:A:h}/scripts"

case "${1:-help}" in
  nightly|run)  zsh "${SCRIPT_DIR}/run_nightly.zsh"    "${@:2}" ;;
  collect)      zsh "${SCRIPT_DIR}/collect_sessions.zsh" "${@:2}" ;;
  flag)         zsh "${SCRIPT_DIR}/flag_session.zsh"   "${@:2}" ;;
  analyze)      zsh "${SCRIPT_DIR}/analyze_session.zsh" "${@:2}" ;;
  summarize)    zsh "${SCRIPT_DIR}/summarize.zsh"       "${@:2}" ;;
  help|--help|-h|*)
    echo ""
    echo "AI Session Metacognition — Commands"
    echo ""
    echo "  ./run.zsh nightly           Collect sessions + build analysis queue"
    echo "  ./run.zsh collect           Only harvest new session files into inbox"
    echo "  ./run.zsh flag              Interactively flag a session for review"
    echo "  ./run.zsh analyze 1         Prepare session #1 as paste-ready Claude prompt"
    echo "  ./run.zsh analyze all       Prepare all inbox sessions"
    echo "  ./run.zsh analyze --file F  Prepare a specific file"
    echo "  ./run.zsh summarize         Build executive summary from today's JSON analyses"
    echo ""
    echo "Typical workflow:"
    echo "  1. ./run.zsh nightly      → collect + queue"
    echo "  2. ./run.zsh analyze 1    → get paste-ready prompt"
    echo "  3. Paste into Claude, save JSON to analysis/daily/"
    echo "  4. Repeat for each session"
    echo "  5. ./run.zsh summarize    → build exec summary"
    echo ""
    ;;
esac
RUNEOF
chmod +x "${METACOG_ROOT}/run.zsh"
ok "Created: run.zsh"

# ─── 5. Write the master analysis prompt (pure prompt text, no markdown wrapper)
header "Writing master analysis prompt"

PROMPT_FILE="${METACOG_ROOT}/prompts/master-analysis-prompt.md"

if [[ -f "${PROMPT_FILE}" ]]; then
  warn "Prompt file already exists — backing up to master-analysis-prompt.md.bak"
  cp "${PROMPT_FILE}" "${PROMPT_FILE}.bak"
fi

cat > "${PROMPT_FILE}" << 'PROMPT_EOF'
You are an expert AI session analyst. Your job is to diagnose two categories of problem in an AI session:

1. What is MISSING — documentation, context files, system prompts, role definitions, or domain knowledge that should have been pre-loaded but wasn't, forcing the AI to ask for it or guess wrong.

2. What is OVER-SPECIFIED at runtime — information the user had to provide inline during the session (folder paths, file locations, project structure, domain terms, preferences) that reveals the absence of a foundational context document. When a user tells the AI where to look instead of the AI already knowing, that is a documentation gap masquerading as a prompt.

Analyze the provided session transcript across all 9 diagnostic dimensions and return a structured JSON analysis. Do not return anything other than the JSON object. No preamble, no explanation outside the JSON. Start your response with { and end with }.

---

DIMENSION ANALYSIS INSTRUCTIONS

Evaluate every dimension regardless of session type. For dimensions that don't apply (e.g., Dimension 4 for a non-coding session), return score: null and status: "N/A" with a brief note in findings.

DIMENSION 1 — Context Completeness
Look for: moments where the AI asks for information that should have been pre-loaded, makes incorrect assumptions, uses wrong terminology, or produces output that doesn't match the actual codebase or domain.
- Does the AI know the project name, tech stack, and purpose?
- Does it reference the correct architecture or domain conventions?
- Does it ever say "I don't know what X is" or ask for basic context?
- YELLOW FLAG: AI asks 2 clarifying questions in a row — signals possible context gap
- RED FLAG: AI asks 5 or more clarifying questions — fundamental context documentation is missing

DIMENSION 2 — System Prompt / Role Definition
Look for: the AI behaving outside its intended role, not maintaining persona, producing output in wrong format or tone, or failing to apply stated constraints.
- Is there evidence a system prompt was used?
- Does the AI maintain consistent tone, role, and constraints throughout?
- Does it default to generic AI behavior rather than domain-specific behavior?
- RED FLAG: AI says "as a general assistant" or equivalent when it should have a specific role

DIMENSION 3 — Prompt Quality
Look for: vague prompts that produce vague output, prompts that had to be repeated or clarified, prompts that would benefit from examples or templates.
- Are prompts specific about desired output format, length, and scope?
- Do prompts include relevant examples or counter-examples?
- Are there prompts that generate 3+ follow-up messages to get the right answer?
- RED FLAG: Any prompt under 10 words that is not a simple command

DIMENSION 4 — Coding Standards & Architecture
For coding sessions only. Look for: wrong code patterns, incorrect file structure, wrong library versions, style inconsistencies with the codebase.
- Does the AI know the project's preferred patterns (e.g., hooks vs classes, async style)?
- Does it reference the correct file structure?
- Does it use libraries/frameworks that are actually in the project?
- RED FLAG: AI generates code that would need significant refactoring to fit the codebase

DIMENSION 5 — Session Continuity
Look for: the AI forgetting decisions made earlier in the session, contradicting itself, losing track of the stated goal, or needing to be reminded of context.
- Does the AI reference earlier parts of the conversation accurately?
- Does it track and apply decisions made mid-session?
- Is there a mid-session reset where the AI seems to lose the thread?
- RED FLAG: User has to re-explain something they already explained in the same session

DIMENSION 6 — Output Format Specification
Look for: output in wrong format, wrong length, wrong tone, or requiring reformatting before use.
- Was the desired output format (JSON, markdown, prose, code, etc.) specified?
- Was the output directly usable or did it need cleanup?
- Did the user have to ask for reformatting?
- RED FLAG: User pastes an output back in with "format this as..."

DIMENSION 7 — Knowledge Gaps
Look for: the AI lacking domain-specific knowledge that could have been provided, hallucinating facts, or producing output that doesn't reflect actual business or technical context.
- Does the AI know the relevant domain terminology?
- Does it know the business context (customers, products, workflows)?
- Does it make factual errors about the domain?
- RED FLAG: User has to correct a factual claim about their own system or domain

DIMENSION 8 — Tool-Specific Best Practices
Look for: features of the tool that weren't used but could have improved the session.
- Claude Code: Is CLAUDE.md present and used?
- Cursor: Are .cursorrules configured? Is codebase indexing enabled?
- ChatGPT: Is memory being used? Is the GPT customized?
- CoWork: Is the workflow spec pre-loaded?
- RED FLAG: Session could have been 50%+ shorter with better tool configuration

DIMENSION 9 — Over-Specification at Runtime
Look for: the user providing information inline during the session that reveals a missing foundational document. This is the mirror image of Dimension 1 — where Dimension 1 catches the AI asking too many questions, Dimension 9 catches the user over-compensating by supplying what should already be documented.

Examples of over-specification signals:
- User tells the AI to "look in /Users/paul/projects/myapp/src/components" instead of the AI knowing the project structure
- User explains folder layout mid-session ("we keep our utils in /lib, not /utils")
- User restates naming conventions, coding preferences, or business rules that belong in a context doc
- User provides domain definitions mid-session ("BTW, when I say 'member' I mean a paying subscriber")
- User copies in config snippets or environment details that should be in a pre-loaded document
- User specifies tool behavior that should be in a system prompt ("always respond in bullet points")

Distinguish between:
- YELLOW FLAG: User provides 1-2 clarifying details that are reasonable to give inline
- RED FLAG: User provides structural, navigational, or definitional information that belongs in a persistent context document — the session is acting as a substitute for missing docs

For each over-specification instance, identify:
1. What the user provided inline
2. What document should have contained it (CLAUDE.md, project-context.md, system prompt, etc.)
3. The remediation: create that document

---

SEVERITY SCALE
5 = Critical — caused session failure or completely wrong output
4 = High — caused significant rework, wasted >10 minutes, or produced misleading output
3 = Medium — caused friction, required multiple corrections, or led to suboptimal output
2 = Low — minor inefficiency, small wasted effort, easy to work around
1 = Negligible — cosmetic issue, preference, or nice-to-have improvement

---

OUTPUT JSON STRUCTURE

Return exactly this structure. All fields are required. Use null for inapplicable numeric scores.

{
  "schema_version": "1.0",
  "session_id": "generate a uuid-v4",
  "generated_at": "ISO-8601 timestamp",
  "metadata": {
    "tool": "string",
    "session_type": "string",
    "date": "YYYY-MM-DD",
    "primary_goal": "string",
    "goal_achieved": "Yes | Partially | No"
  },
  "overall_effectiveness_score": 0,
  "effectiveness_label": "Poor | Fair | Good | Strong | Excellent",
  "executive_summary": "max 3 sentences: verdict and score / top gap / top remediation action",
  "dimensions": [
    {
      "id": 1,
      "name": "Context Completeness",
      "score": 0,
      "status": "Pass | Warn | Fail | N/A",
      "findings": ["string"],
      "gaps": ["string"],
      "evidence": ["direct quote from transcript"]
    }
  ],
  "top_gaps": [
    {
      "rank": 1,
      "dimension": "string",
      "gap": "string",
      "severity": 5,
      "severity_label": "Critical | High | Medium | Low | Negligible",
      "evidence": "direct quote from transcript",
      "impact": "string"
    }
  ],
  "remediation_actions": [
    {
      "action_id": "REM-001",
      "priority": 1,
      "effort": "Low | Medium | High",
      "dimension": "string",
      "gap_description": "string",
      "impact": "string",
      "fix": "string",
      "fix_template": "starter outline for the document to create"
    }
  ],
  "cross_session_signals": [
    {
      "signal": "string",
      "pattern_type": "Recurring | Improving | Regressing | New",
      "watch_for": "string"
    }
  ],
  "ai_notes": "string"
}
PROMPT_EOF

ok "Written: prompts/master-analysis-prompt.md (pure prompt, no wrapper)"

# ─── 6. Write JSON schema ─────────────────────────────────────────────────────
header "Writing output schema"

cat > "${METACOG_ROOT}/schema/output-schema-v1.0.json" << 'SCHEMAEOF'
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "title": "AI Session Metacognition Output Schema v1.0",
  "type": "object",
  "required": ["session_id", "overall_effectiveness_score", "executive_summary", "dimensions", "top_gaps", "remediation_actions"],
  "properties": {
    "schema_version": {"type": "string"},
    "session_id": {"type": "string"},
    "generated_at": {"type": "string"},
    "metadata": {"type": "object"},
    "overall_effectiveness_score": {"type": "integer", "minimum": 0, "maximum": 10},
    "effectiveness_label": {"type": "string", "enum": ["Poor", "Fair", "Good", "Strong", "Excellent"]},
    "executive_summary": {"type": "string"},
    "dimensions": {"type": "array", "minItems": 9, "maxItems": 9},
    "top_gaps": {"type": "array"},
    "remediation_actions": {"type": "array"},
    "cross_session_signals": {"type": "array"},
    "ai_notes": {"type": "string"}
  }
}
SCHEMAEOF
ok "Written: schema/output-schema-v1.0.json"

# ─── 7. Validate session source paths ─────────────────────────────────────────
header "Validating session sources"

CLAUDE_PROJECTS="${HOME}/.claude/projects"
CODEX_SESSIONS="${HOME}/.codex/sessions"

if [[ -d "${CLAUDE_PROJECTS}" ]]; then
  SESSION_COUNT=$(find "${CLAUDE_PROJECTS}" -name "*.jsonl" 2>/dev/null | wc -l | tr -d ' ')
  ok "Claude Code: ${SESSION_COUNT} session file(s) at ${CLAUDE_PROJECTS}"
else
  warn "Claude Code sessions not found at ${CLAUDE_PROJECTS}"
  warn "  (Normal if Claude Code hasn't been used yet)"
fi

if [[ -d "${CODEX_SESSIONS}" ]]; then
  CODEX_COUNT=$(find "${CODEX_SESSIONS}" -name "*.jsonl" 2>/dev/null | wc -l | tr -d ' ')
  ok "Codex: ${CODEX_COUNT} session file(s) at ${CODEX_SESSIONS}"
else
  warn "Codex sessions not found at ${CODEX_SESSIONS}"
  warn "  (Normal if Codex CLI/App hasn't been used yet)"
fi

# ─── Done ─────────────────────────────────────────────────────────────────────
header "Setup Complete"

echo "${fg_bold[white]}What was installed:${reset_color}"
echo ""
echo "  ${METACOG_ROOT}/"
echo "  ├── run.zsh                          ← main launcher"
echo "  ├── scripts/"
echo "  │   ├── run_nightly.zsh              ← collect + build analysis queue"
echo "  │   ├── collect_sessions.zsh         ← session harvester"
echo "  │   ├── flag_session.zsh             ← manual session capture"
echo "  │   ├── analyze_session.zsh          ← format paste-ready Claude prompts"
echo "  │   └── summarize.zsh               ← build exec summary from JSON files"
echo "  ├── docs/"
echo "  │   ├── metacognition-system-architecture.md"
echo "  │   ├── metacognition-master-analysis-prompt.md  ← human-readable reference"
echo "  │   └── metacognition-output-schema.md"
echo "  ├── prompts/"
echo "  │   └── master-analysis-prompt.md   ← pure prompt (used by analyze_session.zsh)"
echo "  ├── schema/"
echo "  │   └── output-schema-v1.0.json"
echo "  ├── sessions/inbox/                  ← sessions pending analysis"
echo "  ├── sessions/processed/              ← analyzed sessions (archived)"
echo "  ├── sessions/flagged/               ← manually flagged sessions"
echo "  ├── analysis/daily/                  ← per-session JSON analysis files"
echo "  ├── reports/exec-summaries/          ← human-readable markdown reports"
echo "  ├── state/                           ← collector state (tracks what's been copied)"
echo "  └── logs/"
echo ""
echo "${fg_bold[green]}You're ready. Start here:${reset_color}"
echo ""
echo "  cd ${METACOG_ROOT}"
echo "  ./run.zsh nightly"
echo ""
