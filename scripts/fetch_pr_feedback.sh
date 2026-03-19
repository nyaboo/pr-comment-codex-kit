#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<USAGE
Usage:
  $(basename "$0") <pr-number> [--repo-path <path>] [--work-dir <path>] [--checkout]

Options:
  --repo-path <path>  Target repository path. Default: current directory.
  --work-dir <path>   Output base directory. Default: ~/.cache/pr-comment-codex-kit
  --checkout          Check out the PR branch locally with 'gh pr checkout'.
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

if ! command -v gh >/dev/null 2>&1; then
  echo "gh is required" >&2
  exit 1
fi

REPO_PATH="$(cd "$REPO_PATH" && pwd)"
if ! git -C "$REPO_PATH" rev-parse --show-toplevel >/dev/null 2>&1; then
  echo "Not a git repository: $REPO_PATH" >&2
  exit 1
fi
REPO_ROOT="$(git -C "$REPO_PATH" rev-parse --show-toplevel)"
REPO_SLUG="$(basename "$REPO_ROOT")"
OUT_DIR="${WORK_DIR}/${REPO_SLUG}/pr-${PR_NUMBER}"
mkdir -p "$OUT_DIR"

pushd "$REPO_ROOT" >/dev/null
REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner)"

if [[ "$DO_CHECKOUT" -eq 1 ]]; then
  gh pr checkout "$PR_NUMBER"
fi

echo "Fetching PR #${PR_NUMBER} from ${REPO}"

gh pr view "$PR_NUMBER" \
  --json number,title,body,author,headRefName,baseRefName,files,url,isDraft,state \
  > "$OUT_DIR/pr.json"

gh api "repos/${REPO}/pulls/${PR_NUMBER}/reviews" --paginate > "$OUT_DIR/reviews.json"
gh api "repos/${REPO}/pulls/${PR_NUMBER}/comments" --paginate > "$OUT_DIR/review_comments.json"
gh api "repos/${REPO}/issues/${PR_NUMBER}/comments" --paginate > "$OUT_DIR/issue_comments.json"

git rev-parse --abbrev-ref HEAD > "$OUT_DIR/current_branch.txt"
git rev-parse HEAD > "$OUT_DIR/current_commit.txt"
git status --short > "$OUT_DIR/git-status.txt" || true
gh pr diff "$PR_NUMBER" > "$OUT_DIR/pr.diff"
popd >/dev/null

cat > "$OUT_DIR/README.txt" <<TXT
Fetched artifacts for PR #${PR_NUMBER}

Repository root:
- ${REPO_ROOT}

Files:
- pr.json               PR metadata
- reviews.json          Review summaries / states
- review_comments.json  Diff line review comments
- issue_comments.json   Conversation comments on the PR
- pr.diff               Current PR diff
- current_branch.txt    Local branch name at fetch time
- current_commit.txt    Local HEAD SHA at fetch time
- git-status.txt        Local git status snapshot
TXT

echo "Saved to ${OUT_DIR}"
