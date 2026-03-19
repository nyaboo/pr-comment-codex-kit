#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<USAGE
Usage:
  $(basename "$0") <pr-number> [--repo-path <path>] [--work-dir <path>] [--checkout] [--prepare-only]

Options:
  --repo-path <path>  Target repository path. Default: current directory.
  --work-dir <path>   Output base directory. Default: ~/.cache/pr-comment-codex-kit
  --checkout          Check out the PR branch locally with 'gh pr checkout'.
  --prepare-only      Only fetch/build task files. Do not invoke Codex.

Environment variables:
  CODEX_BIN       Codex executable name (default: codex)
  CODEX_MODE      exec | prompt (default: exec)
                  - exec   => codex exec "<prompt>"
                  - prompt => codex "<prompt>"

Examples:
  $(basename "$0") 123 --repo-path /path/to/repo
  $(basename "$0") 123 --repo-path /path/to/repo --checkout
  CODEX_MODE=prompt $(basename "$0") 123 --repo-path /path/to/repo
USAGE
}

if [[ $# -lt 1 ]]; then
  usage
  exit 1
fi

PR_NUMBER=""
REPO_PATH="${PWD}"
WORK_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/pr-comment-codex-kit"
DO_CHECKOUT=0
PREPARE_ONLY=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo-path)
      REPO_PATH="${2:?--repo-path requires a value}"
      shift 2
      ;;
    --work-dir)
      WORK_DIR="${2:?--work-dir requires a value}"
      shift 2
      ;;
    --checkout)
      DO_CHECKOUT=1
      shift
      ;;
    --prepare-only)
      PREPARE_ONLY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      if [[ -z "$PR_NUMBER" ]]; then
        PR_NUMBER="$1"
        shift
      else
        echo "Unexpected argument: $1" >&2
        exit 1
      fi
      ;;
  esac
done

REPO_PATH="$(cd "$REPO_PATH" && pwd)"
if ! git -C "$REPO_PATH" rev-parse --show-toplevel >/dev/null 2>&1; then
  echo "Not a git repository: $REPO_PATH" >&2
  exit 1
fi
REPO_ROOT="$(git -C "$REPO_PATH" rev-parse --show-toplevel)"
REPO_SLUG="$(basename "$REPO_ROOT")"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROMPT_TEMPLATE="${SCRIPT_DIR%/scripts}/prompts/fix_pr_comments.prompt.md"
OUT_DIR="${WORK_DIR}/${REPO_SLUG}/pr-${PR_NUMBER}"
TASKS_FILE="${OUT_DIR}/pr-review-tasks.md"
REQUEST_FILE="${OUT_DIR}/codex-request.md"
CODEX_BIN="${CODEX_BIN:-codex}"
CODEX_MODE="${CODEX_MODE:-exec}"

if ! command -v "$CODEX_BIN" >/dev/null 2>&1; then
  echo "Codex executable not found: $CODEX_BIN" >&2
  exit 1
fi

FETCH_ARGS=("$PR_NUMBER" "--repo-path" "$REPO_ROOT" "--work-dir" "$WORK_DIR")
if [[ "$DO_CHECKOUT" -eq 1 ]]; then
  FETCH_ARGS+=("--checkout")
fi
"${SCRIPT_DIR}/fetch_pr_feedback.sh" "${FETCH_ARGS[@]}"
python3 "${SCRIPT_DIR}/build_pr_review_tasks.py" "$OUT_DIR" >/dev/null

sed \
  -e "s|__PR_NUMBER__|${PR_NUMBER}|g" \
  -e "s|__REPO_ROOT__|${REPO_ROOT}|g" \
  -e "s|__TASKS_FILE__|${TASKS_FILE}|g" \
  -e "s|__RAW_DIR__|${OUT_DIR}|g" \
  "$PROMPT_TEMPLATE" > "$REQUEST_FILE"

printf '\nPrepared files:\n- %s\n- %s\n\n' "$TASKS_FILE" "$REQUEST_FILE"

if [[ "$PREPARE_ONLY" -eq 1 ]]; then
  echo "Preparation finished. No Codex command was executed."
  exit 0
fi

PROMPT_CONTENT="$(cat "$REQUEST_FILE")"

case "$CODEX_MODE" in
  exec)
    (cd "$REPO_ROOT" && "$CODEX_BIN" exec "$PROMPT_CONTENT")
    ;;
  prompt)
    (cd "$REPO_ROOT" && "$CODEX_BIN" "$PROMPT_CONTENT")
    ;;
  *)
    echo "Unsupported CODEX_MODE: $CODEX_MODE" >&2
    exit 1
    ;;
esac
