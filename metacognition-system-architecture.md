# Metacognition System Architecture

**System Architecture & Pipeline Design**
Version 1.0 | Documentation Gap Analysis Framework

---

## 1. System Overview

This framework continuously analyzes AI work sessions to identify gaps in your documentation, prompting patterns, context files, and role definitions that are causing sessions to be less effective than they could be. It runs automatically overnight and on weekends, producing an executive summary for you and a machine-readable deep-dive artifact for follow-on AI analysis.

---

## 2. The Core Problem Being Solved

AI sessions fail or underperform for predictable, diagnosable reasons. These fall into four categories:

| Failure Mode | Root Cause Example |
|---|---|
| Repeated clarifying questions | Missing context file — no project summary provided |
| Wrong code style / architecture | No coding standards doc in the context |
| AI ignores role constraints | System prompt missing or too generic |
| Hallucinated facts / wrong domain | No domain knowledge primer attached |
| Session loses thread mid-way | No session state handoff protocol |
| Different AI tools contradict each other | No shared source-of-truth documentation |

---

## 3. Pipeline Architecture

### 3.1 Three-Layer Design

The system is organized into three layers: Intake, Analysis, and Output.

#### Layer 1 — Intake (Session Capture)

Sessions are ingested as raw transcript files. The system is designed to be flexible — any of the following intake methods work:

- Manual export / copy-paste into a watched folder (immediate)
- File drop (TXT, MD, JSON, PDF) into `sessions/inbox/`
- API or webhook from a tool when available (future)
- Clipboard paste via a lightweight capture script (manual trigger)

#### Layer 2 — Analysis Engine

The AI analysis engine (see `metacognition-master-analysis-prompt.md`) processes each transcript against a standardized rubric covering 8 diagnostic dimensions. It produces:

- A structured JSON analysis artifact (machine-readable)
- A severity-ranked list of documentation gaps
- Specific remediation recommendations with rationale
- Cross-session pattern detection when multiple sessions are analyzed together

#### Layer 3 — Output Generation

Two outputs are produced per analysis run:

- **Executive Summary** (Markdown): 1-page, human-readable, top findings only
- **Deep-Dive Artifact** (JSON): Full structured analysis, AI-consumable, includes rationale pointers

---

## 4. Session Type Coverage

### 4.1 Supported Environments

| Environment | Session Type & Analysis Notes |
|---|---|
| Claude.ai (this interface) | General sessions — checks context loading, persona clarity, prompt structure |
| Claude Code | Coding sessions — checks CLAUDE.md, project rules, architecture context |
| Cursor | Coding sessions — checks .cursorrules, codebase indexing, context window use |
| Codex (OpenAI) | Coding sessions — checks task spec clarity, repo context, agent scaffolding |
| ChatGPT | General sessions — checks system prompt, memory use, GPT instructions |
| CoWork | Task automation — checks workflow spec, permissions doc, handoff protocols |
| Other / Custom | Flexible rubric applies to any transcript format |

---

## 5. The 8 Diagnostic Dimensions

Every session — regardless of tool or type — is evaluated against these eight dimensions:

| # | Dimension | What It Catches |
|---|---|---|
| 1 | Context Completeness | Is the AI missing project/domain background it needed? |
| 2 | System Prompt / Role Definition | Is the AI's role, persona, and constraints clearly defined? |
| 3 | Prompt Quality | Are prompts specific, structured, and unambiguous? |
| 4 | Coding Standards & Architecture | Are code style, patterns, and tech stack documented? |
| 5 | Session Continuity | Does the AI lose context or state across the session? |
| 6 | Output Format Spec | Is the desired output format, length, tone defined? |
| 7 | Knowledge Gaps | Is the AI lacking domain-specific knowledge it should have? |
| 8 | Tool-Specific Best Practices | Is the session using the tool's features optimally? |

---

## 6. File & Folder Structure

### 6.1 Recommended Directory Layout

```
/Users/paulponder/Documents/metacognition/
├── run.zsh                        ← main launcher
├── scripts/
│   ├── run_nightly.zsh            ← collect + build analysis queue
│   ├── collect_sessions.zsh       ← session harvester
│   ├── flag_session.zsh           ← manual session capture
│   ├── analyze_session.zsh        ← format paste-ready Claude prompts
│   └── summarize.zsh              ← build exec summary from JSON files
├── prompts/
│   └── master-analysis-prompt.md  ← the analysis prompt (see doc 2)
├── schema/
│   └── output-schema-v1.0.json    ← output schema definition (see doc 3)
├── sessions/
│   ├── inbox/                     ← drop raw transcripts here
│   ├── processed/                 ← analyzed sessions (archived)
│   └── flagged/                   ← sessions needing manual review
├── analysis/
│   ├── queue/                     ← paste-ready prompt files
│   └── daily/                     ← per-session deep-dive JSON artifacts
├── reports/
│   └── exec-summaries/            ← human-readable markdown reports
├── docs/
│   └── remediation/               ← your improved docs, generated over time
└── logs/
```

---

## 7. Run Schedule

### 7.1 Run Triggers

| Run Type | When | Scope | Output |
|---|---|---|---|
| Nightly | 2:00 AM daily | All sessions since last run | Analysis queue + exec summary |
| Weekend Roll-Up | Saturday 6:00 AM | Full prior week | Weekly pattern report |
| On-Demand | Manual trigger | Single session or date range | Targeted analysis + remediation steps |

> **Current mode:** Skill mode (no API key). Run manually and paste sessions into Claude.  
> See `run.zsh` for the full command reference.

---

## 8. Manual Deep-Dive Protocol

When the executive summary flags something you want to investigate:

1. Open the corresponding deep-dive JSON from `analysis/daily/`
2. Paste it into a new Claude conversation with: *"I want to deep-dive on finding #[N] from this analysis. Walk me through the specific gaps, their impact, and generate the remediation doc I need."*
3. Review the generated remediation document
4. Add the new doc to your documentation library and re-run the session through analysis to verify improvement

---

## 9. Cross-Session Pattern Detection

When running the weekly roll-up, the analysis engine looks across all sessions to identify:

- Recurring gaps appearing in 3+ sessions (systemic documentation problem)
- Tool-specific patterns (e.g., Cursor sessions consistently missing architecture context)
- Improvement trends (gaps that appeared last week but not this week)
- Regression alerts (gaps that were fixed but have re-appeared)

---

## 10. Governance & Iteration

The framework itself should be reviewed monthly. Ask: are the 8 diagnostic dimensions still the right ones? Are new tools being used that need coverage? Has the documentation library grown enough to warrant updating the rubric?

| | |
|---|---|
| **Owner** | You (manual review of exec summaries, approval of remediations) |
| **AI Role** | Analysis engine, remediation writer, pattern detector |
| **Review Cadence** | Monthly framework review, weekly output review |
| **Version Control** | Keep `master-analysis-prompt.md` in version control |
