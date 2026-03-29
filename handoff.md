# Metacognition Project — Session Handoff

Use this doc when starting a new Claude Code session on this project. `@` it along with any specific script you want to work on.

---

## What we built (this conversation)

A complete pipeline for analyzing AI sessions to find documentation gaps. Built entirely in zsh for macOS, targeting `/Users/paulponder/Documents/metacognition/`.

### The pipeline end to end

```
collect_sessions.zsh
  └── reads ~/.claude/projects/**/*.jsonl  (Claude Code CLI/VS Code/App)
  └── reads ~/.codex/sessions/**/*.jsonl   (Codex CLI/App/VS Code)
  └── decorates files with metadata header
  └── writes to sessions/inbox/
  └── tracks state in state/collector-state.tsv (mtime-based, no lookback window)

batch_analyze.zsh  ← the main workhorse
  └── reads sessions/inbox/
  └── builds batches (default: 3 sessions per batch)
  └── calls OpenAI gpt-5.3-codex via REST API (or claude -p for Claude)
  └── writes result JSON to .tmp/YYYY-MM-DD/result-batch-N.json
  └── writes final analysis files to analysis/daily/
  └── archives inbox → sessions/processed/ on success
  └── cleans up .tmp/ on success, preserves on failure for resume

summarize.zsh
  └── reads analysis/daily/YYYY-MM-DD__*__analysis.json
  └── builds exec summary markdown → reports/exec-summaries/
```

### Resume design

The manifest at `.tmp/YYYY-MM-DD/manifest.tsv` maps batch numbers to session filenames. On `--resume`:
- Failed/missing batches are identified via `result_is_clean()` (requires real session_id, no error markers, no dry-run UUIDs)
- Sessions from failed batches are pooled
- Pool is re-batched at the current `--batch-size` (or `--solo` for 1 at a time)
- New batches get numbers starting after the original `orig_max`
- Good results from the original run are merged in at write time
- `--date YYYY-MM-DD` targets a specific run folder under `.tmp/`

---

## What's in .config/config.ini

All tuneable defaults. The file is sourced at the top of `batch_analyze.zsh` and `collect_sessions.zsh`. Key settings:

```ini
OPENAI_API_KEY=sk-proj-...        # real key here
DEFAULT_PROVIDER=openai
OPENAI_MODEL=gpt-5.3-codex
CLAUDE_MODEL=                     # blank = claude -p default
DEFAULT_BATCH_SIZE=3
DEFAULT_MAX_PARALLEL=4
OPENAI_MAX_TOKENS=8192
OPENAI_TEMPERATURE=0.2
TRANSCRIPT_MAX_CHARS=2500
TRANSCRIPT_MAX_MESSAGES=50
COLLECT_MISSING_DEST_MAX_DAYS=3
```

Note: `ANTHROPIC_API_KEY` is not used. The `claude` provider uses `claude -p` authenticated via Enterprise SSO — no key needed.

---

## The analysis prompt (9 dimensions)

Lives at `prompts/master-analysis-prompt.md`. Evaluates:

1. **Context Completeness** — yellow flag at 2 clarifying questions, red at 5+
2. **System Prompt / Role Definition**
3. **Prompt Quality**
4. **Coding Standards & Architecture** (coding sessions only)
5. **Session Continuity**
6. **Output Format Specification**
7. **Knowledge Gaps**
8. **Tool-Specific Best Practices**
9. **Over-Specification at Runtime** ← NEW: catches user compensating for missing docs (e.g. "look in /path/to/folder")

Returns a JSON array (one object per session in the batch) conforming to `schema/output-schema-v1.0.json`.

---

## Current known issues / what's next

### Just fixed (may need testing)
- `extract_transcript()` was passing zsh variables literally into Python inside a single-quoted heredoc — fixed by passing as `sys.argv` arguments
- OpenAI payload was being built with `printf '%s'` which interpreted `%` chars in prompt content as format specifiers — fixed by building payload entirely in Python with `json.dump`
- The OpenAI call was collapsed onto one line from a prior edit — reformatted
- Batch runs were completing in 1-2 seconds (no real API calls happening) — above two fixes should resolve this
- `result_is_clean()` was accepting dry-run placeholder UUIDs as valid — tightened

### Still needs testing
- **Full end-to-end run with OpenAI actually calling the API** — the last run showed 0 results written, batches completing in 1-2 seconds. The OpenAI call rewrite should fix this but hasn't been confirmed yet.
- **Resume with a successful partial run** — the resume logic is solid in theory but hasn't been tested with a real partial success scenario yet

### Planned / not built yet
- Cron scheduling (ready to add — just needs `launchd` plist or crontab entry)
- Weekly roll-up summarize across multiple days
- Direct Anthropic API mode (currently only `claude -p` is supported for Claude)
- `analyze_session.zsh` paste-ready prompt needs updating to mention ChatGPT as an option

---

## How to start a Claude Code session on this project

```zsh
cd /Users/paulponder/Documents/metacognition
claude  # Claude Code reads CLAUDE.md automatically
```

Then `@` specific scripts as needed:
```
@scripts/batch_analyze.zsh    # when working on the batch engine
@scripts/collect_sessions.zsh # when working on collection
@.config/config.ini           # to check current settings
@docs/metacognition-output-schema.md  # when working on the analysis schema
```

---

## Conversation history summary

This was a long session in claude.ai. We built the entire system from scratch:
1. Designed the architecture (3-layer: intake → analysis → output)
2. Built all 6 scripts in zsh
3. Produced 3 reference docs (architecture, master prompt, output schema)
4. Iteratively debugged the batch pipeline through ~15 rounds of fixes
5. Added OpenAI as the primary provider with `claude -p` as an alternative
6. Added resume/error-recovery with manifest-based batch tracking
7. Centralized all config into `.config/config.ini`

The scripts have been through a lot of iteration. If something looks odd, check git blame or this handoff doc for context before changing it.
