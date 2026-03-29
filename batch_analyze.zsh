#!/usr/bin/env zsh
# =============================================================================
# AI Session Metacognition -- Batch Analyzer
# Version: 4.0
#
# Sends inbox sessions to an AI provider in batches for automatic analysis.
# Supports OpenAI (gpt-5.3) and Claude Code (claude -p) as interchangeable
# backends, selectable per-run with --model.
#
# Resume design:
#   The manifest (manifest.tsv) records batch_num -> session filenames.
#   On --resume:
#     1. Read manifest to identify which batches have errors / missing results
#     2. Collect all session files from those failed batches into a pool
#     3. Re-batch the pool at the current --batch-size (or --solo)
#     4. Assign new batch numbers starting after the last good batch
#     5. Run only the new batches; good results are left untouched
#     6. On success, archive inbox and clean up
#
# This means --solo and --batch-size are meaningful on --resume:
#   ./run.zsh batch --resume --solo           re-run failed sessions 1 at a time
#   ./run.zsh batch --resume --batch-size 2   re-run failed sessions in pairs
#
# Error preservation:
#   Nothing in .tmp/YYYY-MM-DD/ is deleted on failure.
#   Only a fully successful run triggers cleanup.
#
# Usage:
#   ./run.zsh batch                        analyze inbox (default: 3/batch, 4 parallel)
#   ./run.zsh batch --serial               one batch at a time
#   ./run.zsh batch --resume               resume today's failed run
#   ./run.zsh batch --resume --date DATE   resume a specific prior run (YYYY-MM-DD)
#   ./run.zsh batch --resume --solo        re-run failed sessions one at a time
#   ./run.zsh batch --dry-run              show plan without calling Claude
#   ./run.zsh batch --batch-size N         sessions per batch (default: 3)
#   ./run.zsh batch --solo                 shorthand for --batch-size 1
#   ./run.zsh batch --model openai          use OpenAI API (default)
#   ./run.zsh batch --model claude          use Claude Code (claude -p)
#
# Run folders: .tmp/YYYY-MM-DD/
# Config:      .config/config.ini
# =============================================================================

METACOG_ROOT="/Users/paulponder/Documents/metacognition"
INBOX="${METACOG_ROOT}/sessions/inbox"
PROCESSED="${METACOG_ROOT}/sessions/processed"
ANALYSIS_DIR="${METACOG_ROOT}/analysis/daily"
LOG_DIR="${METACOG_ROOT}/logs"
PROMPTS_DIR="${METACOG_ROOT}/prompts"
TMP_BASE="${METACOG_ROOT}/.tmp"
STATE_DIR="${METACOG_ROOT}/state"

TODAY="$(date '+%Y-%m-%d')"

DRY_RUN=false
SERIAL=false
RESUME=false
RESUME_DATE=""
MODEL=""   # set via --model flag or DEFAULT_PROVIDER in .config/config.ini

CONFIG_DIR="${METACOG_ROOT}/.config"
CONFIG_FILE="${CONFIG_DIR}/config.ini"

# Load secrets/config before resolving defaults
# (flag parsing below can still override anything from the file)
if [[ -f "${CONFIG_FILE}" ]]; then
  source "${CONFIG_FILE}"
fi

# Apply config-backed defaults — flags parsed next will override these
BATCH_SIZE="${DEFAULT_BATCH_SIZE:-3}"
MAX_PARALLEL="${DEFAULT_MAX_PARALLEL:-4}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)      DRY_RUN=true;          shift ;;
    --serial)       SERIAL=true;           shift ;;
    --resume)       RESUME=true;           shift ;;
    --date)         RESUME_DATE="$2";      shift 2 ;;
    --solo)         BATCH_SIZE=1;          shift ;;
    --batch-size)   BATCH_SIZE="$2";       shift 2 ;;
    --parallel)     MAX_PARALLEL="$2";     shift 2 ;;
    --model)        MODEL="$2";            shift 2 ;;
    *) shift ;;
  esac
done

# Resolve model: --model flag > DEFAULT_PROVIDER in config.ini > openai
[[ -z "${MODEL}" ]] && MODEL="${DEFAULT_PROVIDER:-openai}"
MODEL="${MODEL:l}"  # lowercase
if [[ "${MODEL}" != "openai" && "${MODEL}" != "claude" ]]; then
  echo "ERROR: Unknown model '${MODEL}'. Use 'openai' or 'claude'."
  exit 1
fi

# ─── Resolve run folder ───────────────────────────────────────────────────────
if ${RESUME}; then
  local run_date="${RESUME_DATE:-${TODAY}}"
  TMP_DIR="${TMP_BASE}/${run_date}"

  if [[ ! -d "${TMP_DIR}" ]]; then
    # Distinguish between a successful run (folder cleaned up) and a bad date
    echo ""
    echo "No resumable run folder found for: ${run_date}"
    echo ""

    # Check if there are ANY run folders available
    local available_dirs=("${TMP_BASE}"/*(N/))

    if [[ ${#available_dirs[@]} -eq 0 ]]; then
      echo "No run folders exist under ${TMP_BASE}/"
      echo ""
      echo "Possible reasons:"
      echo "  • No batch runs have been attempted yet"
      echo "  • All prior runs completed successfully and were cleaned up"
      echo ""
      echo "To start a fresh run:"
      echo "  ./run.zsh batch --serial"
    else
      echo "Runs available for resume:"
      echo ""
      for d in "${available_dirs[@]}"; do
        local dname="${d:t}"
        local total=$(ls "${d}"/result-batch-*.json 2>/dev/null | wc -l | tr -d ' ')
        local failed=0
        for rf in "${d}"/result-batch-*.json(N); do
          python3 -c "
import json, sys
try:
    d = json.load(open('${rf}'))
    sys.exit(0 if isinstance(d,list) and d and not all(x.get('error') for x in d) else 1)
except:
    sys.exit(1)
" 2>/dev/null || (( failed++ ))
        done
        local good=$(( total - failed ))
        local manifest="${d}/manifest.tsv"
        local orig_batches=0
        [[ -f "${manifest}" ]] && orig_batches=$(awk -F'\t' '{print $1}' "${manifest}" | sort -n | tail -1)
        echo "  ${dname}  —  ${good}/${orig_batches} batch(es) clean, ${failed} failed"
        echo "    Resume: ./run.zsh batch --resume --date ${dname} --serial"
      done
      echo ""
      if [[ -n "${RESUME_DATE}" ]]; then
        echo "The date you specified (${RESUME_DATE}) has no run folder."
        echo "It either never ran or completed successfully and was cleaned up."
      else
        echo "Today (${run_date}) has no run folder."
        echo "It either hasn't run yet today, or today's run completed successfully."
      fi
    fi
    echo ""
    exit 1
  fi

  TODAY="${run_date}"
else
  TMP_DIR="${TMP_BASE}/${TODAY}"
fi

LOG_FILE="${LOG_DIR}/batch-${TODAY}.log"
MANIFEST="${TMP_DIR}/manifest.tsv"

mkdir -p "${ANALYSIS_DIR}" "${LOG_DIR}" "${TMP_DIR}" "${STATE_DIR}"

autoload -U colors && colors

_log() {
  local color="$1"; shift
  local ts="$(date '+%H:%M:%S')"
  echo "${fg[${color}]}[${ts}] $*${reset_color}" | tee -a "${LOG_FILE}"
}
log()     { _log cyan   "$*"; }
ok()      { _log green  "✓ $*"; }
warn()    { _log yellow "⚠ $*"; }
err()     { _log red    "✗ $*"; }
section() {
  echo "" | tee -a "${LOG_FILE}"
  echo "${fg_bold[white]}── $* ──────────────────────────────────────${reset_color}" | tee -a "${LOG_FILE}"
  echo "" | tee -a "${LOG_FILE}"
}

# ─── Helper: is a result file clean (no error markers)? ──────────────────────
result_is_clean() {
  local f="$1"
  [[ -f "${f}" ]] || return 1
  python3 -c "
import json, sys
try:
    d = json.load(open('${f}'))
    # Must be a non-empty list
    if not isinstance(d, list) or not d:
        sys.exit(1)
    # Must have at least one entry with a real session_id (not a dry-run or error marker)
    clean = [x for x in d if not x.get('error') and x.get('session_id') and 'dry-run' not in str(x.get('session_id',''))]
    sys.exit(0 if clean else 1)
except:
    sys.exit(1)
" 2>/dev/null
}

# ─── Preflight ────────────────────────────────────────────────────────────────
section "Preflight check"

log "Model            : ${MODEL}"
log "Batch size        : ${BATCH_SIZE}"
log "Max parallel      : ${MAX_PARALLEL}"
if [[ "${MODEL}" == "openai" ]]; then
  log "OpenAI model      : ${OPENAI_MODEL:-gpt-5.3-codex}"
  log "Max tokens        : ${OPENAI_MAX_TOKENS:-8192}"
  log "Temperature       : ${OPENAI_TEMPERATURE:-0.2}"
elif [[ "${MODEL}" == "claude" ]]; then
  log "Claude model      : ${CLAUDE_MODEL:-(default)}"
fi
log "Max chars/msg     : ${TRANSCRIPT_MAX_CHARS:-2500}"
log "Max messages      : ${TRANSCRIPT_MAX_MESSAGES:-50}"

if ${DRY_RUN}; then
  warn "DRY RUN -- no API calls, inbox will not be touched"
else
  if [[ "${MODEL}" == "claude" ]]; then
    # Claude Code: verify claude -p is installed and authenticated
    if ! command -v claude &>/dev/null; then
      err "Claude Code CLI not found -- make sure 'claude' is on your PATH"
      exit 1
    fi
    log "Testing claude -p authentication..."
    local test_out
    test_out=$(echo "Reply with the single word: ready" | claude -p --output-format text 2>&1)
    if [[ $? -ne 0 ]] || [[ -z "${test_out}" ]]; then
      err "claude -p test failed. Run 'claude' interactively to check auth."
      exit 1
    fi
    ok "Claude Code CLI authenticated"

  elif [[ "${MODEL}" == "openai" ]]; then
    # OpenAI: verify API key is set
    if [[ -z "${OPENAI_API_KEY}" ]]; then
      err "OPENAI_API_KEY is not set."
      err "Add it to ${CONFIG_FILE} or export it in ~/.zshrc"
      exit 1
    fi
    # Quick test call
    log "Testing OpenAI API key..."
    local http_code
    http_code=$(curl -s -o /dev/null -w "%{http_code}"       -H "Authorization: Bearer ${OPENAI_API_KEY}"       -H "Content-Type: application/json"       -d '{"model":"gpt-4o-mini","messages":[{"role":"user","content":"hi"}],"max_tokens":1}'       "https://api.openai.com/v1/chat/completions")
    if [[ "${http_code}" != "200" ]]; then
      err "OpenAI API test failed (HTTP ${http_code}). Check your API key."
      exit 1
    fi
    ok "OpenAI API key valid"
  fi
fi

PROMPT_FILE="${PROMPTS_DIR}/master-analysis-prompt.md"
if [[ ! -f "${PROMPT_FILE}" ]]; then
  err "Master prompt not found: ${PROMPT_FILE}"
  err "Run setup.zsh first."
  exit 1
fi
SYSTEM_PROMPT="$(cat "${PROMPT_FILE}")"
ok "System prompt loaded ($(wc -c < "${PROMPT_FILE}" | tr -d ' ') bytes)"

# ─── Inbox inventory ──────────────────────────────────────────────────────────
section "Inbox inventory"

INBOX_FILES=("${INBOX}"/*(N))
TOTAL=${#INBOX_FILES[@]}

if [[ ${TOTAL} -eq 0 ]]; then
  warn "Inbox is empty -- run './run.zsh nightly' first"
  exit 0
fi
ok "${TOTAL} session(s) in inbox"

# ─── Helpers ──────────────────────────────────────────────────────────────────

get_meta() {
  local file="$1" field="$2"
  head -1 "${file}" | python3 -c "
import sys, json
try:
    d = json.loads(sys.stdin.read())
    print(d.get('${field}', ''))
except:
    print('')
" 2>/dev/null
}

extract_transcript() {
  local file="$1"
  local ext="${file##*.}"
  local max_chars="${TRANSCRIPT_MAX_CHARS:-2500}"
  local max_msgs="${TRANSCRIPT_MAX_MESSAGES:-50}"
  if [[ "${ext}" == "jsonl" ]]; then
    python3 - "${file}" "${max_chars}" "${max_msgs}" << 'PYEOF'
import sys, json

filepath  = sys.argv[1]
max_chars = int(sys.argv[2])
max_msgs  = int(sys.argv[3])

messages = []
with open(filepath, "r", errors="replace") as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
            if d.get("_meta"):
                continue
            role = d.get("role") or d.get("type", "")
            content = d.get("content") or d.get("message", {}).get("content", "")
            if isinstance(content, list):
                parts = [c.get("text", "") for c in content
                         if isinstance(c, dict) and c.get("type") == "text"]
                content = " ".join(parts)
            content = str(content).strip()
            if role and content and len(content) > 5:
                if len(content) > max_chars:
                    content = content[:max_chars] + "... [truncated]"
                messages.append(f"[{role.upper()}]\n{content}")
        except Exception:
            pass
print("\n\n---\n\n".join(messages[:max_msgs]))
PYEOF
  else
    grep -v '^<!--' "${file}" | grep -v '^# meta:' | head -250
  fi
}

# ─── Build batch plan ─────────────────────────────────────────────────────────
# BATCHES is an array of pipe-delimited session file path strings.
# BATCH_NUMS is a parallel array of the batch numbers to use for result files.
# On fresh runs these are sequential. On resume, good batches are excluded and
# failed sessions are re-pooled and re-numbered from MAX_ORIG_BATCH+1.

typeset -a BATCHES       # session file paths for each batch to run
typeset -a BATCH_NUMS    # corresponding result file numbers
typeset -a GOOD_BATCHES  # batch numbers from prior run that are already clean

if ${RESUME}; then
  section "Resume: analysing prior run"

  if [[ ! -f "${MANIFEST}" ]]; then
    err "Manifest not found: ${MANIFEST}"
    err "Cannot resume without the original manifest. Start a fresh run."
    exit 1
  fi

  # Find the highest batch number in the original run
  local orig_max
  orig_max=$(awk -F'\t' '!/^#/{print $1}' "${MANIFEST}" | sort -n | tail -1)
  log "Original run: ${orig_max} batch(es)"

  # Identify good vs failed batches from the original run
  typeset -a failed_fnames  # session filenames that need re-processing
  local good_count=0
  local failed_batch_count=0

  for (( b=1; b<=orig_max; b++ )); do
    local rf="${TMP_DIR}/result-batch-${b}.json"
    if result_is_clean "${rf}"; then
      GOOD_BATCHES+=("${b}")
      (( good_count++ ))
    else
      # Collect session filenames from this batch out of the manifest
      local -a fnames
      fnames=($(awk -F'\t' -v bn="${b}" '!/^#/ && $1==bn {print $2}' "${MANIFEST}"))
      failed_fnames+=("${fnames[@]}")
      (( failed_batch_count++ ))
      [[ -f "${rf}" ]] && warn "Batch ${b}: error result -- sessions pooled for rerun"
      [[ ! -f "${rf}" ]] && warn "Batch ${b}: no result -- sessions pooled for rerun"
    fi
  done

  ok "${good_count} clean batch(es) will be kept"
  log "${failed_batch_count} failed batch(es) → ${#failed_fnames[@]} session(s) to re-run"

  if [[ ${#failed_fnames[@]} -eq 0 ]]; then
    ok "All batches already succeeded -- nothing to resume"
    exit 0
  fi

  # Resolve filenames back to full paths (check inbox and processed)
  typeset -a failed_paths
  for fname in "${failed_fnames[@]}"; do
    if [[ -f "${INBOX}/${fname}" ]]; then
      failed_paths+=("${INBOX}/${fname}")
    elif [[ -f "${PROCESSED}/${fname}" ]]; then
      failed_paths+=("${PROCESSED}/${fname}")
    else
      warn "Cannot locate session file for resume: ${fname}"
    fi
  done

  log "Located ${#failed_paths[@]}/${#failed_fnames[@]} session file(s)"

  # Re-batch the failed sessions at the current BATCH_SIZE
  log "Re-batching ${#failed_paths[@]} session(s) at batch-size=${BATCH_SIZE}"
  typeset -a cur_batch
  local next_batch_num=$(( orig_max + 1 ))

  for session_file in "${failed_paths[@]}"; do
    cur_batch+=("${session_file}")
    if [[ ${#cur_batch[@]} -eq ${BATCH_SIZE} ]]; then
      BATCHES+=("${(j:||:)cur_batch}")
      BATCH_NUMS+=("${next_batch_num}")
      (( next_batch_num++ ))
      cur_batch=()
    fi
  done
  # Flush any remainder
  if [[ ${#cur_batch[@]} -gt 0 ]]; then
    BATCHES+=("${(j:||:)cur_batch}")
    BATCH_NUMS+=("${next_batch_num}")
    (( next_batch_num++ ))
    cur_batch=()
  fi

  local num_new=${#BATCHES[@]}
  local first_new=$(( orig_max + 1 ))
  local last_new=$(( next_batch_num - 1 ))
  log "Created ${num_new} new batch(es) (numbered ${first_new}-${last_new})"

  # Append new batches to manifest
  local midx=0
  for batch_str in "${BATCHES[@]}"; do
    local bnum="${BATCH_NUMS[$(( midx + 1 ))]}"
    local -a bfiles
    bfiles=("${(@s:||:)batch_str}")
    for f in "${bfiles[@]}"; do
      printf '%d\t%s\n' "${bnum}" "$(basename "${f}")" >> "${MANIFEST}"
    done
    (( midx++ ))
  done
  ok "Manifest updated with ${num_new} new batch(es)"

else
  # ── Fresh run ──────────────────────────────────────────────────────────────
  section "Building batches"

  # Clear any stale result/prompt files from a prior run today (not failed-raw)
  rm -f "${TMP_DIR}"/result-batch-*.json(N)
  rm -f "${TMP_DIR}"/prompt-batch-*.txt(N)

  typeset -a cur_batch
  local batch_num=0

  for session_file in "${INBOX_FILES[@]}"; do
    cur_batch+=("${session_file}")
    if [[ ${#cur_batch[@]} -eq ${BATCH_SIZE} ]] || \
       [[ "${session_file}" == "${INBOX_FILES[-1]}" ]]; then
      (( batch_num++ ))
      BATCHES+=("${(j:||:)cur_batch}")
      BATCH_NUMS+=("${batch_num}")
      cur_batch=()
    fi
  done

  # Write fresh manifest (first line is a header recording run metadata)
  printf '# model=%s date=%s batch_size=%d
' "${MODEL}" "${TODAY}" "${BATCH_SIZE}" > "${MANIFEST}"
  local midx=0
  for batch_str in "${BATCHES[@]}"; do
    local bnum="${BATCH_NUMS[$(( midx + 1 ))]}"
    local -a bfiles
    bfiles=("${(@s:||:)batch_str}")
    for f in "${bfiles[@]}"; do
      printf '%d\t%s\n' "${bnum}" "$(basename "${f}")" >> "${MANIFEST}"
    done
    (( midx++ ))
  done

  log "Split ${TOTAL} sessions into ${#BATCHES[@]} batch(es) of up to ${BATCH_SIZE}"
  ok "Manifest written: ${MANIFEST}"
fi

NUM_BATCHES=${#BATCHES[@]}
${DRY_RUN} && warn "DRY RUN -- no API calls will be made"

# ─── Process one batch ────────────────────────────────────────────────────────
process_batch() {
  local batch_num="$1"
  local batch_files_str="$2"
  local batch_log="${TMP_DIR}/batch-${batch_num}.log"
  local prompt_file="${TMP_DIR}/prompt-batch-${batch_num}.txt"
  local raw_file="${TMP_DIR}/raw-batch-${batch_num}.txt"
  local result_file="${TMP_DIR}/result-batch-${batch_num}.json"

  local -a batch_files
  batch_files=("${(@s:||:)batch_files_str}")
  local count=${#batch_files[@]}

  echo "[batch ${batch_num}] Starting -- ${count} session(s)" >> "${batch_log}"

  if ${DRY_RUN}; then
    echo "[batch ${batch_num}] DRY RUN -- would analyze ${count} session(s)" >> "${batch_log}"
    return 0
  fi

  # Build prompt file with printf (avoids zsh interpolation of content)
  {
    printf '%s\n\n---\n\n' "${SYSTEM_PROMPT}"
    printf 'Analyze the following %d AI session transcript(s). ' "${count}"
    printf 'Return a JSON ARRAY containing one analysis object per session. '
    printf 'Each object must conform to the schema above. '
    printf 'Start with [ and end with ]. No other text.\n\n'

    local session_idx=0
    for session_file in "${batch_files[@]}"; do
      (( session_idx++ ))
      local fname tool flagged flag_note
      fname="$(basename "${session_file}")"
      tool="$(get_meta "${session_file}" "tool")"
      flagged="$(get_meta "${session_file}" "flagged")"
      flag_note="$(get_meta "${session_file}" "flag_note")"
      [[ -z "${tool}" ]] && tool="Unknown"

      printf '=== SESSION %d of %d ===\n' "${session_idx}" "${count}"
      printf 'File: %s\n' "${fname}"
      printf 'Tool: %s\n' "${tool}"
      [[ "${flagged}" == "True" ]] && printf 'FLAGGED: %s\n' "${flag_note}"
      printf '\nTRANSCRIPT:\n'
      extract_transcript "${session_file}"
      printf '\n\n'
    done
  } > "${prompt_file}"

  echo "[batch ${batch_num}] Prompt: $(wc -c < "${prompt_file}" | tr -d ' ') bytes" >> "${batch_log}"

  # ── Call the AI provider ──────────────────────────────────────────────────────
  echo "[batch ${batch_num}] Sending to ${MODEL}..." >> "${batch_log}"

  if [[ "${MODEL}" == "claude" ]]; then
    # Claude Code: stdin redirect, stdout to raw file
    local claude_model_flag=""
    [[ -n "${CLAUDE_MODEL}" ]] && claude_model_flag="--model ${CLAUDE_MODEL}"
    claude -p \
      --output-format text \
      --max-turns 1 \
      --allowedTools "" \
      ${claude_model_flag} \
      < "${prompt_file}" \
      > "${raw_file}" \
      2>>"${batch_log}"
    local exit_code=$?

  elif [[ "${MODEL}" == "openai" ]]; then
    # OpenAI: build JSON payload file via Python (handles all escaping safely),
    # POST to /v1/chat/completions, extract content field to raw_file
    local payload_file="${TMP_DIR}/payload-batch-${batch_num}.json"
    local response_file="${TMP_DIR}/response-batch-${batch_num}.json"
    local openai_model="${OPENAI_MODEL:-gpt-5.3-codex}"
    local openai_max_tokens="${OPENAI_MAX_TOKENS:-8192}"
    local openai_temperature="${OPENAI_TEMPERATURE:-0.2}"

    # Build payload using Python so prompt content is safely JSON-encoded
    python3 - "${prompt_file}" "${payload_file}"               "${openai_model}" "${openai_max_tokens}" "${openai_temperature}" << 'PYEOF'
import sys, json

prompt_file    = sys.argv[1]
payload_file   = sys.argv[2]
model          = sys.argv[3]
max_tokens     = int(sys.argv[4])
temperature    = float(sys.argv[5])

with open(prompt_file, "r", errors="replace") as f:
    user_text = f.read()

payload = {
    "model": model,
    "messages": [
        {"role": "system",
         "content": "You are an expert AI session analyst. Return only valid JSON as instructed."},
        {"role": "user", "content": user_text}
    ],
    "max_tokens": max_tokens,
    "temperature": temperature
}

with open(payload_file, "w") as f:
    json.dump(payload, f)
PYEOF

    if [[ $? -ne 0 ]] || [[ ! -s "${payload_file}" ]]; then
      echo "[batch ${batch_num}] ERROR: failed to build payload" >> "${batch_log}"
      return 1
    fi

    echo "[batch ${batch_num}] Payload: $(wc -c < "${payload_file}" | tr -d ' ') bytes" >> "${batch_log}"

    # POST to OpenAI, save full response for debugging
    curl -s \
      -H "Authorization: Bearer ${OPENAI_API_KEY}" \
      -H "Content-Type: application/json" \
      -d "@${payload_file}" \
      "https://api.openai.com/v1/chat/completions" \
      > "${response_file}" \
      2>>"${batch_log}"
    local curl_exit=$?

    if [[ ${curl_exit} -ne 0 ]] || [[ ! -s "${response_file}" ]]; then
      echo "[batch ${batch_num}] ERROR: curl failed (exit ${curl_exit})" >> "${batch_log}"
      rm -f "${payload_file}"
      return 1
    fi

    # Extract content field from the OpenAI response
    python3 - "${response_file}" "${raw_file}" "${batch_log}" << 'PYEOF'
import sys, json

response_file = sys.argv[1]
raw_file      = sys.argv[2]
log_file      = sys.argv[3]

def log(msg):
    with open(log_file, "a") as f:
        f.write(msg + "
")

with open(response_file, "r", errors="replace") as f:
    try:
        d = json.load(f)
    except Exception as e:
        log(f"ERROR: could not parse OpenAI response JSON: {e}")
        sys.exit(1)

# Check for API-level errors
if "error" in d:
    log(f"ERROR: OpenAI API error: {d['error'].get('message', d['error'])}")
    sys.exit(1)

try:
    text = d["choices"][0]["message"]["content"]
except (KeyError, IndexError) as e:
    log(f"ERROR: unexpected response structure: {e}")
    log(f"Response preview: {str(d)[:500]}")
    sys.exit(1)

with open(raw_file, "w") as f:
    f.write(text)

log(f"Extracted {len(text)} chars from OpenAI response")
PYEOF

    local exit_code=$?
    rm -f "${payload_file}" "${response_file}"
  fi

  if [[ ${exit_code} -ne 0 ]] || [[ ! -s "${raw_file}" ]]; then
    echo "[batch ${batch_num}] ERROR: ${MODEL} call failed (exit ${exit_code})" >> "${batch_log}"
    return 1
  fi

  echo "[batch ${batch_num}] Response: $(wc -c < "${raw_file}" | tr -d ' ') bytes" >> "${batch_log}"

  # Parse: read raw bytes, scrub illegal control chars, extract JSON array
  python3 - "${raw_file}" "${result_file}" << 'PYEOF'
import sys, json

raw_path    = sys.argv[1]
result_path = sys.argv[2]

with open(raw_path, 'rb') as f:
    raw_bytes = f.read()

# Scrub bytes illegal inside JSON strings (keep tab/newline/cr)
KEEP = {0x09, 0x0a, 0x0d}
cleaned = bytearray(
    0x20 if (b < 0x20 and b not in KEEP) else b
    for b in raw_bytes
)
text = cleaned.decode('utf-8', errors='replace')

def try_parse(s):
    try:
        return json.loads(s)
    except Exception:
        try:
            return json.loads(s, strict=False)
        except Exception:
            return None

result = None

s = text.find('[')
e = text.rfind(']') + 1
if s != -1 and e > s:
    result = try_parse(text[s:e])
    if result is not None and not isinstance(result, list):
        result = [result]

if result is None:
    s2 = text.find('{')
    e2 = text.rfind('}') + 1
    if s2 != -1 and e2 > s2:
        r = try_parse(text[s2:e2])
        if r is not None:
            result = [r]

if result is None:
    sys.stderr.write("parse_failed: could not extract JSON\n")
    with open(result_path, 'w') as out:
        json.dump([{"error": "parse_failed", "raw_preview": text[:500]}], out, indent=2)
    sys.exit(1)

with open(result_path, 'w') as out:
    json.dump(result, out, indent=2)

print(f"Parsed {len(result)} result(s)")
PYEOF

  local parse_exit=$?
  if [[ ${parse_exit} -ne 0 ]]; then
    mv "${raw_file}" "${TMP_DIR}/failed-raw-batch-${batch_num}.txt"
    echo "[batch ${batch_num}] Parse failed -- raw saved to failed-raw-batch-${batch_num}.txt" >> "${batch_log}"
    return 1
  fi

  rm -f "${raw_file}" "${prompt_file}"
  local n
  n=$(python3 -c "import json; print(len(json.load(open('${result_file}'))))" 2>/dev/null || echo "?")
  echo "[batch ${batch_num}] Done -- ${n} result(s)" >> "${batch_log}"
}

# ─── Dispatch ─────────────────────────────────────────────────────────────────
local mode_label
${SERIAL} && mode_label="serial" || mode_label="up to ${MAX_PARALLEL} parallel"
section "Running ${NUM_BATCHES} batch(es) -- ${mode_label}"

PIDS=()
local dispatch_idx=0

for batch_str in "${BATCHES[@]}"; do
  (( dispatch_idx++ ))
  local batch_num="${BATCH_NUMS[${dispatch_idx}]}"

  log "Launching batch ${dispatch_idx}/${NUM_BATCHES} (result #${batch_num})..."

  if ${SERIAL} || ${DRY_RUN}; then
    process_batch "${batch_num}" "${batch_str}"
    ok "Batch ${dispatch_idx}/${NUM_BATCHES} complete"
  else
    process_batch "${batch_num}" "${batch_str}" &
    PIDS+=($!)

    while [[ ${#PIDS[@]} -ge ${MAX_PARALLEL} ]]; do
      local new_pids=()
      for pid in "${PIDS[@]}"; do
        if kill -0 "${pid}" 2>/dev/null; then
          new_pids+=("${pid}")
        else
          wait "${pid}" 2>/dev/null
        fi
      done
      PIDS=("${new_pids[@]}")
      [[ ${#PIDS[@]} -ge ${MAX_PARALLEL} ]] && sleep 2
    done
  fi
done

if ! ${SERIAL} && ! ${DRY_RUN}; then
  log "Waiting for remaining batches..."
  for pid in "${PIDS[@]}"; do
    wait "${pid}" 2>/dev/null
  done
fi

ok "All batches complete"

# ─── Write analysis files ─────────────────────────────────────────────────────
section "Writing analysis files"

if ${DRY_RUN}; then
  warn "DRY RUN -- no files written, inbox untouched"
  exit 0
fi

# Collect all result files: good batches from prior run + new batches from this run
typeset -a all_result_files

# Good batches from prior run (resume only)
for b in "${GOOD_BATCHES[@]}"; do
  local rf="${TMP_DIR}/result-batch-${b}.json"
  result_is_clean "${rf}" && all_result_files+=("${rf}")
done

# New batches from this run
for bnum in "${BATCH_NUMS[@]}"; do
  local rf="${TMP_DIR}/result-batch-${bnum}.json"
  [[ -f "${rf}" ]] && all_result_files+=("${rf}")
done

TOTAL_WRITTEN=0
TOTAL_ERRORS=0

for result_file in "${all_result_files[@]}"; do
  local bnum="${result_file:t:r:r}"  # extract batch num from filename
  bnum="${bnum#result-batch-}"

  python3 - "${result_file}" "${ANALYSIS_DIR}" "${TODAY}" "${bnum}" << 'PYEOF'
import json, sys, os

result_file  = sys.argv[1]
analysis_dir = sys.argv[2]
today        = sys.argv[3]
batch_num    = sys.argv[4]

with open(result_file) as f:
    try:
        results = json.load(f)
    except Exception as e:
        print(f"ERROR reading batch {batch_num}: {e}", file=sys.stderr)
        sys.exit(1)

if not isinstance(results, list):
    results = [results]

if all(r.get('error') for r in results):
    print(f"ERROR batch {batch_num}: only error markers", file=sys.stderr)
    sys.exit(1)

written = 0
for i, analysis in enumerate(results, 1):
    if analysis.get('error'):
        print(f"  skipping error marker {i}/{len(results)}")
        continue
    session_id = analysis.get("session_id", f"batch{batch_num}-session{i}")
    safe_id = str(session_id).replace("/", "-").replace(" ", "-")[:40]
    outpath = os.path.join(analysis_dir, f"{today}__{safe_id}__analysis.json")
    with open(outpath, "w") as out:
        json.dump(analysis, out, indent=2)
    print(f"  wrote: {os.path.basename(outpath)}")
    written += 1

print(f"batch {batch_num}: {written} file(s) written")
PYEOF

  if [[ $? -eq 0 ]]; then
    (( TOTAL_WRITTEN++ ))
  else
    (( TOTAL_ERRORS++ ))
  fi
done

# ─── Archive inbox ────────────────────────────────────────────────────────────
section "Archiving inbox"

if [[ ${TOTAL_ERRORS} -gt 0 ]]; then
  warn "${TOTAL_ERRORS} batch(es) failed -- inbox NOT archived"
  warn "Rerun with: ./run.zsh batch --resume$([ -n "${RESUME_DATE}" ] && echo " --date ${TODAY}")"
else
  MOVED=0
  for session_file in "${INBOX_FILES[@]}"; do
    [[ -f "${session_file}" ]] || continue
    mv "${session_file}" "${PROCESSED}/"
    (( MOVED++ ))
  done
  ok "Moved ${MOVED} session(s) → processed/"
fi

# ─── Cleanup (only on full success) ──────────────────────────────────────────
if [[ ${TOTAL_ERRORS} -eq 0 ]]; then
  rm -rf "${TMP_DIR}"
  ok "Run folder cleaned up"
else
  warn "Run folder preserved: ${TMP_DIR}"
  local failed_raws=("${TMP_DIR}"/failed-raw-batch-*.txt(N))
  [[ ${#failed_raws[@]} -gt 0 ]] && \
    warn "Failed raw responses: ${(j:, :)${failed_raws[@]##*/}}"
fi

# ─── Summary ─────────────────────────────────────────────────────────────────
section "Done"
log "Model              : ${MODEL}"
log "Sessions in run    : ${TOTAL}"
log "Batches run        : ${NUM_BATCHES}"
log "Results written    : ${TOTAL_WRITTEN}"
log "Errors             : ${TOTAL_ERRORS}"
log "Analysis files     : ${ANALYSIS_DIR}"
log "Log                : ${LOG_FILE}"
echo ""

if [[ ${TOTAL_ERRORS} -gt 0 ]]; then
  echo "${fg_bold[yellow]}To retry failed sessions:${reset_color}"
  echo "  # Same batch size:"
  echo "  ./run.zsh batch --resume --date ${TODAY} --serial"
  echo ""
  echo "  # One session at a time (use if truncation was the cause):"
  echo "  ./run.zsh batch --resume --date ${TODAY} --solo --serial"
  echo ""
  echo "  # Custom batch size:"
  echo "  ./run.zsh batch --resume --date ${TODAY} --batch-size 2 --serial"
  echo ""
  echo "To inspect a failed response:"
  echo "  cat ${TMP_DIR}/failed-raw-batch-N.txt | head -30"
  echo ""
  exit 1
else
  echo "${fg_bold[green]}All done!${reset_color}"
  echo "  ./run.zsh summarize"
  echo ""
  exit 0
fi
