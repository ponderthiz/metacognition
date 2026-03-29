# Metacognition Output Schema

**AI-Consumable Analysis Artifact v1.0**

The structured format for all analysis outputs — machine-readable and deep-dive ready.

---

## Purpose

This schema defines the exact JSON structure that the analysis engine (see `metacognition-master-analysis-prompt.md`) must produce for every session analyzed. Strict schema compliance ensures that:

- Outputs can be aggregated across sessions automatically
- Weekly roll-ups can detect patterns programmatically
- Deep-dive sessions with Claude can reliably reference any field by name
- Remediation actions are consistently structured for execution tracking

---

## Top-Level Fields

| Field | Type | Description |
|---|---|---|
| `schema_version` | String | Always `"1.0"` for this version |
| `session_id` | UUID v4 | Auto-generated unique identifier for this analysis |
| `generated_at` | ISO-8601 | Timestamp when the analysis was generated |
| `metadata` | Object | Session context provided by the user (tool, type, date, goal) |
| `overall_effectiveness_score` | Integer 0–10 | Composite score across all 8 dimensions |
| `effectiveness_label` | Enum | Poor / Fair / Good / Strong / Excellent |
| `executive_summary` | String | Max 3 sentences — human-readable top-line finding |
| `dimensions` | Array[8] | One object per diagnostic dimension (see below) |
| `top_gaps` | Array[1–5] | Top gaps ranked by severity (max 5) |
| `remediation_actions` | Array | Ordered list of specific fix actions |
| `cross_session_signals` | Array | Patterns flagged for cross-session tracking |
| `ai_notes` | String | Free-form analyst notes |

---

## Dimension Object Schema

Each entry in the `dimensions` array must have all of these fields:

| Field | Type | Values / Notes |
|---|---|---|
| `id` | Integer | 1–8 (matches the 8 diagnostic dimensions) |
| `name` | String | Exact dimension name (e.g. `"Context Completeness"`) |
| `score` | Integer 0–10 | 0 = completely absent, 10 = exemplary |
| `status` | Enum | `Pass` (score ≥7), `Warn` (score 4–6), `Fail` (score ≤3) |
| `findings` | Array[String] | What was observed — both good and bad |
| `gaps` | Array[String] | Specific missing items (empty array if none) |
| `evidence` | Array[String] | Direct quotes from transcript showing the gap |

---

## Gap Severity Scale

| Score | Label | Criteria |
|---|---|---|
| 5 | Critical | Caused session failure or fundamentally wrong output |
| 4 | High | Caused significant rework or misleading output |
| 3 | Medium | Caused friction, corrections, or suboptimal output |
| 2 | Low | Minor inefficiency, easy to work around |
| 1 | Negligible | Preference or cosmetic improvement only |

---

## Effectiveness Score Reference

| Score Range | Label | What It Means |
|---|---|---|
| 9–10 | Excellent | Session was highly effective. Minor polish opportunities only. |
| 7–8 | Strong | Good session with a few friction points. 1–2 quick fixes needed. |
| 5–6 | Good | Decent session but meaningful gaps. Several docs to create. |
| 3–4 | Fair | Significant inefficiency. Core context or prompt work needed. |
| 0–2 | Poor | Session largely failed its goal. Fundamental setup issues. |

---

## Full JSON Schema

```json
{
  "schema_version": "1.0",
  "session_id": "uuid-v4",
  "generated_at": "ISO-8601 timestamp",
  "metadata": {
    "tool": "Claude.ai | Claude Code | Cursor | Codex | ChatGPT | CoWork | Other",
    "session_type": "Coding | Writing | Analysis | Research | Task Automation | Other",
    "date": "YYYY-MM-DD",
    "message_count": 0,
    "primary_goal": "string",
    "goal_achieved": "Yes | Partially | No"
  },
  "overall_effectiveness_score": 0,
  "effectiveness_label": "Poor | Fair | Good | Strong | Excellent",
  "executive_summary": "string (max 3 sentences)",
  "dimensions": [
    {
      "id": 1,
      "name": "Context Completeness",
      "score": 0,
      "status": "Pass | Warn | Fail",
      "findings": ["string"],
      "gaps": ["string"],
      "evidence": ["quote from transcript demonstrating the gap"]
    }
  ],
  "top_gaps": [
    {
      "rank": 1,
      "dimension": "string",
      "gap": "string",
      "severity": 5,
      "severity_label": "Critical",
      "evidence": "quote",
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
      "fix_template": "string (starter outline for the doc to create)"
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
```

---

## Executive Summary Format

The `executive_summary` field is the primary human-readable output. It must follow this structure:

- **Sentence 1:** Overall effectiveness verdict and score
- **Sentence 2:** The single most impactful gap identified
- **Sentence 3:** The highest-priority remediation action

**Example:**

> This Claude Code session scored 5/10 — the session was functional but significantly slowed by repeated context questions that a well-formed CLAUDE.md would have eliminated. The highest-priority fix is creating a CLAUDE.md with project architecture, tech stack, and coding conventions, which would save an estimated 8–12 minutes per coding session.

---

## Remediation Action Template

Every `remediation_action` must include a `fix_template` field — a starter outline that Claude (or you) can immediately expand into the actual document. This is what makes the output actionable rather than just diagnostic.

**Example remediation action:**

```
action_id: REM-001
priority: 1  (do immediately)
effort: Medium
dimension: Context Completeness
gap_description: No project context file was loaded into the session. The AI had no
  knowledge of the tech stack, architecture, or domain conventions.
impact: AI asked 4 clarifying questions that would have been unnecessary. ~12 minutes lost.
fix: Create /docs/project-context.md and load it at the start of every session.
fix_template: |
  # Project Context
  ## What This Project Does
  [1 paragraph summary]
  ## Tech Stack
  [list: language, framework, key libraries, versions]
  ## Architecture Overview
  [describe major modules/services and how they interact]
  ## Key Domain Terms
  [glossary of terms the AI needs to know]
  ## What We Don't Do
  [anti-patterns, things to avoid, constraints]
```

---

## Schema Evolution

As the framework matures, the schema will evolve. When making changes:

- Increment `schema_version` (e.g., `1.0` → `1.1` for backward-compatible changes, `2.0` for breaking changes)
- Update `metacognition-master-analysis-prompt.md` to produce the new schema
- Archive old analysis JSON files with their original schema version for historical comparison
- Document what changed and why in `schema/changelog.md`
