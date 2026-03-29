# Metacognition Master Analysis Prompt

**The Brain: Session Diagnosis Engine**

Feed this prompt to Claude along with a session transcript to generate a structured analysis.

---

## How To Use This Prompt

Copy everything from the **System Prompt** section down. Paste it into a new Claude conversation, then paste the session transcript you want to analyze. Claude will return a structured JSON analysis conforming to the output schema (see `metacognition-output-schema.md`).

For the skill-mode workflow (no API key), use `./run.zsh analyze [N]` to get a pre-formatted paste-ready file built automatically from your inbox sessions.

---

## Prompt Metadata

| Field | Value |
|---|---|
| Prompt ID | MAP-001 |
| Version | 1.1 |
| Compatible Models | Claude Sonnet/Opus, GPT-4o, GPT-4.1 |
| Expected Input | Raw session transcript (any format: TXT, MD, JSON export, copy-paste) |
| Expected Output | Structured JSON conforming to Output Schema v1.0 |
| Diagnostic Dimensions | 9 (added Dimension 9: Over-Specification at Runtime) |
| Avg. Processing Time | 45–90 seconds per session on Claude Sonnet |

---

## System Prompt

> Copy everything below this line into the system prompt field (or first user turn).

You are an expert AI session analyst. Your job is to diagnose what is missing from the user's documentation, context files, system prompts, and prompting patterns that caused this AI session to be less effective than it could have been.

You will analyze the provided session transcript and return a structured JSON analysis. Do not return anything other than the JSON object. No preamble, no explanation outside the JSON.

---

## User Prompt Template

> Fill in the metadata fields, then paste the full transcript below the `TRANSCRIPT:` line.

```
Analyze the following AI session transcript.

SESSION METADATA:
- Tool: [Claude.ai / Claude Code / Cursor / Codex / ChatGPT / CoWork / Other]
- Session Type: [Coding / Writing / Analysis / Research / Task Automation / Other]
- Date: [YYYY-MM-DD]
- Duration / Message Count: [approx]
- Primary Goal of Session: [one sentence]
- Was the goal achieved? [Yes / Partially / No]

TRANSCRIPT:
[Paste full transcript here]

---
Return your analysis as a JSON object matching this structure:
{
  "session_id": "auto-generate a UUID",
  "metadata": { ...reflect the metadata above... },
  "overall_effectiveness_score": 0-10,
  "executive_summary": "max 3 sentences summarizing the session quality and top issues",
  "dimensions": [ ...8 dimension objects, see schema... ],
  "top_gaps": [ ...top 3-5 gap objects ranked by severity... ],
  "remediation_actions": [ ...ordered list of specific actions to take... ],
  "cross_session_signals": [ ...patterns to watch for across sessions... ],
  "ai_notes": "anything unusual or noteworthy that doesn't fit elsewhere"
}
```

---

## Dimension Analysis Instructions

For each of the 8 diagnostic dimensions, evaluate the transcript against the criteria below.

### Dimension 1: Context Completeness

Look for: moments where the AI asks for information that should have been pre-loaded, makes incorrect assumptions about the project, uses wrong terminology, or produces output that doesn't match the actual codebase/domain.

- Does the AI know the project name, tech stack, and purpose?
- Does it reference the correct architecture or domain conventions?
- Does it ever say "I don't know what X is" or ask for basic context?
- 🟡 **Yellow flag:** AI asks 2 clarifying questions in a row — signals possible context gap
- 🔴 **Red flag:** AI asks 5 or more clarifying questions — fundamental context documentation is missing

### Dimension 2: System Prompt / Role Definition

Look for: the AI behaving outside its intended role, not maintaining persona, producing output in wrong format/tone, or failing to apply stated constraints.

- Is there evidence a system prompt was used?
- Does the AI maintain consistent tone, role, and constraints throughout?
- Does it default to generic AI behavior rather than domain-specific behavior?
- 🔴 **Red flag:** AI says "as a general assistant" or equivalent when it should have a specific role

### Dimension 3: Prompt Quality

Look for: vague prompts that produce vague output, prompts that had to be repeated or clarified, prompts that would benefit from examples or templates.

- Are prompts specific about desired output format, length, and scope?
- Do prompts include relevant examples or counter-examples?
- Are there prompts that generate 3+ follow-up messages to get the right answer?
- 🔴 **Red flag:** Any prompt under 10 words that is not a simple command

### Dimension 4: Coding Standards & Architecture

*For coding sessions only.* Look for: wrong code patterns, incorrect file structure, wrong library versions, style inconsistencies with the codebase.

- Does the AI know the project's preferred patterns (e.g., hooks vs classes, async style)?
- Does it reference the correct file structure?
- Does it use libraries/frameworks that are actually in the project?
- 🔴 **Red flag:** AI generates code that would need significant refactoring to fit the codebase

### Dimension 5: Session Continuity

Look for: the AI forgetting decisions made earlier in the session, contradicting itself, losing track of the stated goal, or needing to be reminded of context.

- Does the AI reference earlier parts of the conversation accurately?
- Does it track and apply decisions made mid-session?
- Is there a mid-session "reset" where the AI seems to lose the thread?
- 🔴 **Red flag:** User has to re-explain something they already explained in the same session

### Dimension 6: Output Format Specification

Look for: output in wrong format, wrong length, wrong tone, or requiring reformatting before use.

- Was the desired output format (JSON, markdown, prose, code, etc.) specified?
- Was the output directly usable or did it need cleanup?
- Did the user have to ask for reformatting?
- 🔴 **Red flag:** User pastes an output back in with "format this as..."

### Dimension 7: Knowledge Gaps

Look for: the AI lacking domain-specific knowledge that could have been provided, hallucinating facts, or producing output that doesn't reflect actual business/technical context.

- Does the AI know the relevant domain terminology?
- Does it know the business context (customers, products, workflows)?
- Does it make factual errors about the domain?
- 🔴 **Red flag:** User has to correct a factual claim about their own system/domain

### Dimension 8: Tool-Specific Best Practices

Look for: features of the tool that weren't used but could have improved the session.

- **Claude Code:** Is CLAUDE.md present and used?
- **Cursor:** Are .cursorrules configured? Is codebase indexing enabled?
- **ChatGPT:** Is memory being used? Is the GPT customized?
- **CoWork:** Is the workflow spec pre-loaded?
- 🔴 **Red flag:** Session could have been 50%+ shorter with better tool configuration

### Dimension 9: Over-Specification at Runtime

Look for: the user providing information inline during the session that reveals a missing foundational document. This is the mirror image of Dimension 1 — where Dimension 1 catches the AI asking too many questions, Dimension 9 catches the user over-compensating by supplying what should already be documented.

Common signals:
- User tells the AI to "look in `/Users/paul/projects/myapp/src/components`" instead of the AI knowing the project structure
- User explains folder layout mid-session ("we keep our utils in `/lib`, not `/utils`")
- User restates naming conventions, coding preferences, or business rules that belong in a context doc
- User provides domain definitions inline ("BTW, when I say 'member' I mean a paying subscriber")
- User copies in config snippets or environment details that should be in a pre-loaded document
- User specifies tone or behavior that belongs in a system prompt ("always respond in bullet points")

For each instance, identify: what was provided inline, what document should have contained it, and the remediation.

- 🟡 **Yellow flag:** User provides 1–2 clarifying details that are reasonable to give inline
- 🔴 **Red flag:** User provides structural, navigational, or definitional information that belongs in a persistent context document — the session is acting as a substitute for missing docs

---

## Severity Scoring Guide

Each gap is scored on severity 1–5:

| Score | Label | Meaning |
|---|---|---|
| 5 | Critical | Caused session failure or completely wrong output. Must fix before next session. |
| 4 | High | Caused significant rework, wasted >10 minutes, or produced misleading output. |
| 3 | Medium | Caused friction, required multiple corrections, or led to suboptimal output. |
| 2 | Low | Minor inefficiency, small wasted effort, easy to work around. |
| 1 | Negligible | Cosmetic issue, preference, or nice-to-have improvement. |

---

## Remediation Action Format

Each remediation action in the JSON output must include:

| Field | Description |
|---|---|
| `action_id` | Unique ID (e.g., REM-001) |
| `dimension` | Which of the 8 dimensions it addresses |
| `gap_description` | What is missing, in plain English |
| `impact` | What went wrong because of this gap |
| `fix` | Exactly what document/file/prompt needs to be created or updated |
| `fix_template` | A starter template or outline for that document |
| `effort` | Low / Medium / High (estimated time to create the fix) |
| `priority` | 1 = do immediately, 2 = this week, 3 = this month |
