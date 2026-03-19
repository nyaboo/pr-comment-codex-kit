PR ?=
REPO ?= .
WORK_DIR ?= $(HOME)/.cache/pr-comment-codex-kit

.PHONY: pr-feedback pr-tasks pr-fix

pr-feedback:
	@test -n "$(PR)" || (echo "Usage: make pr-feedback PR=123 REPO=/path/to/repo" && exit 1)
	./scripts/fetch_pr_feedback.sh $(PR) --repo-path $(REPO) --work-dir $(WORK_DIR)

pr-tasks:
	@test -n "$(PR)" || (echo "Usage: make pr-tasks PR=123 REPO=/path/to/repo" && exit 1)
	./scripts/fix_pr_comments.sh $(PR) --repo-path $(REPO) --work-dir $(WORK_DIR) --prepare-only

pr-fix:
	@test -n "$(PR)" || (echo "Usage: make pr-fix PR=123 REPO=/path/to/repo" && exit 1)
	./scripts/fix_pr_comments.sh $(PR) --repo-path $(REPO) --work-dir $(WORK_DIR)
