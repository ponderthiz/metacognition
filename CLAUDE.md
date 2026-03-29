# AI Session Metacognition — Claude Code Context

This project analyzes AI work sessions to identify documentation gaps, weak prompts, and missing context that are making sessions less effective. It runs overnight, produces an executive summary for the human, and deep-dive JSON artifacts for follow-on AI analysis.

## What this project does

1. **Collects** session transcripts from Claude Code CLI, Codex CLI/App, and VS Code extensions into `sessions/inbox/`
2. **Analyzes** them in batches using an AI provider (OpenAI gpt-5.3-codex or Claude via `claude -p`)
3. **Produces** per-session JSON analysis files in `analysis/daily/`
4. **Summarizes** findings into a human-readable markdown exec summary in `reports/exec-summaries/`

## Directory layout

```
/Users/paulponder/Documents/metacognition/
├── CLAUDE.md                    ← this file
├── run.zsh                      ← main launcher (./run.zsh <command>)
├── .gitignore
├── .config/
│   ├── config.ini               ← real config + API keys (gitignored)
│   └── config.sample.ini        ← documented template (committed)
├── scripts/
│   ├── batch_analyze.zsh        ← AI batch analysis engine (main workhorse)
│   ├── collect_sessions.zsh     ← harvests session files from Claude/Codex
│   ├── flag_session.zsh         ← manually flag a session for extra attention
│   ├── analyze_session.zsh      ← format paste-ready prompts (manual mode)
│   ├── run_nightly.zsh          ← collect + queue sessions
│   └── summarize.zsh            ← build exec summary from JSON analysis files
├── prompts/
│   └── master-analysis-prompt.md ← the system prompt fed to the AI
├── docs/
│   ├── metacognition-system-architecture.md
│   ├── metacognition-master-analysis-prompt.md
│   └── metacognition-output-schema.md
├── schema/
│   └── output-schema-v1.0.json
├── sessions/
│   ├── inbox/                   ← sessions pending analysis
│   ├── processed/               ← analyzed sessions (archived)
│   └── flagged/                 ← manually flagged sessions
├── analysis/
│   ├── daily/                   ← per-session JSON analysis files
│   └── queue/                   ← paste-ready prompt files (manual mode)
├── reports/
│   └── exec-summaries/          ← human-readable markdown reports
├── state/
│   └── collector-state.tsv      ← tracks which session files have been collected
├── .tmp/
│   └── YYYY-MM-DD/              ← temp files per run (cleaned up on success)
└── logs/
```

## Key commands

```zsh
./run.zsh nightly                    # collect new sessions into inbox
./run.zsh batch --serial             # analyze all inbox sessions via AI
./run.zsh batch --model openai       # explicit provider
./run.zsh batch --model claude       # use Claude Code instead
./run.zsh batch --resume --date DATE # resume a failed run
./run.zsh batch --resume --solo      # retry failed sessions one at a time
./run.zsh summarize                  # build exec summary from analysis files
./run.zsh flag                       # manually flag a session
```

## Config (.config/config.ini)

All tuneable defaults live here — API keys, model names, batch size, token limits, transcript extraction limits. See `.config/config.sample.ini` for full documentation. Key settings:

- `DEFAULT_PROVIDER` — `openai` or `claude`
- `OPENAI_MODEL` — currently `gpt-5.3-codex`
- `DEFAULT_BATCH_SIZE` — sessions per AI call (default: 3)
- `DEFAULT_MAX_PARALLEL` — concurrent batches (default: 4)
- `OPENAI_MAX_TOKENS` — max response tokens (default: 8192)

## Session sources (auto-collected)

| Source | Path |
|---|---|
| Claude Code CLI / VS Code / App | `~/.claude/projects/**/*.jsonl` |
| Codex CLI / App / VS Code | `~/.codex/sessions/**/*.jsonl` |
| Claude.ai browser/desktop | Manual via `./run.zsh flag --paste` |

## Analysis dimensions (9 total)

The master prompt evaluates each session across 9 dimensions:
1. Context Completeness
2. System Prompt / Role Definition
3. Prompt Quality
4. Coding Standards & Architecture
5. Session Continuity
6. Output Format Specification
7. Knowledge Gaps
8. Tool-Specific Best Practices
9. **Over-Specification at Runtime** ← detects when user compensates inline for missing docs

## Output schema

Each analysis file is a JSON object conforming to `schema/output-schema-v1.0.json`. Key fields: `session_id`, `overall_effectiveness_score` (0-10), `effectiveness_label`, `executive_summary`, `dimensions[]`, `top_gaps[]`, `remediation_actions[]`, `cross_session_signals[]`.

## Current status / known issues

- **OpenAI integration is the active provider** — gpt-5.3-codex via REST API
- **Anthropic API key not used** — `claude` model uses `claude -p` (Enterprise SSO auth), not a direct API key
- **Batch size 3** is the current default after truncation issues with larger batches
- **Resume logic** — on failure, `.tmp/YYYY-MM-DD/` is preserved; rerun with `--resume --date YYYY-MM-DD`; use `--solo` to retry one session at a time if truncation was the cause
- **State tracking** — `state/collector-state.tsv` records every collected file's mtime; only new/changed files are re-collected on subsequent runs
- **Manual mode** — `analyze_session.zsh` + `summarize.zsh` work without any API key for paste-into-claude.ai workflows

## Files NOT to modify directly

- `state/collector-state.tsv` — managed by collect_sessions.zsh
- `.tmp/` contents — managed by batch_analyze.zsh
- `sessions/processed/` — managed by batch_analyze.zsh archive step
