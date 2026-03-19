You are working inside a local Git repository checkout.

Goal:
Address the actionable review feedback for PR #__PR_NUMBER__.

Repository root:
- __REPO_ROOT__

Primary inputs:
- __TASKS_FILE__
- __RAW_DIR__/pr.json
- __RAW_DIR__/reviews.json
- __RAW_DIR__/review_comments.json
- __RAW_DIR__/issue_comments.json
- __RAW_DIR__/pr.diff

Instructions:
1. Read __TASKS_FILE__ first and treat it as the task list.
2. Use the raw JSON files only when you need extra context.
3. Apply only actionable review feedback. Ignore noise, acknowledgements, and resolved chatter.
4. Prefer minimal safe changes over wide refactors.
5. Preserve the intended product behavior unless the review explicitly calls for a behavior change.
6. Add or update regression tests for every behavior fix that could plausibly regress.
7. After edits, run the smallest relevant test set first, then broaden only as needed.
8. At the end, report:
   - what you changed
   - which review tasks you believe are now addressed
   - what tests you ran and their results
   - any review items you intentionally did not change and why

Project-specific guardrails:
- Pay extra attention to conversation state transitions, unread/new-reply detection, SSE reconnect, DB consistency, prompt assembly, and async job side effects.
- Avoid introducing fallback paths or extra branching unless it clearly reduces risk.

Do the work directly in the repository.
