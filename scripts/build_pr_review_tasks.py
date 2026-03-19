#!/usr/bin/env python3
from __future__ import annotations

import json
import re
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any


def load_json(path: Path) -> Any:
    with path.open('r', encoding='utf-8') as f:
        return json.load(f)


def normalize_text(text: str) -> str:
    text = re.sub(r'```.*?```', ' ', text, flags=re.DOTALL)
    text = re.sub(r'`[^`]+`', ' ', text)
    text = re.sub(r'\s+', ' ', text)
    return text.strip().lower()


def compact_text(text: str) -> str:
    text = text.strip()
    text = re.sub(r'\n{3,}', '\n\n', text)
    return text


def is_likely_non_actionable(text: str) -> bool:
    lowered = normalize_text(text)
    if not lowered:
        return True

    trivial_patterns = [
        r'^lgtm[.!]*$',
        r'^nit[.!: ]*$',
        r'^thanks[.!]*$',
        r'^looks good[.!]*$',
        r'^approved[.!]*$',
        r'^ack[.!]*$',
        r'^resolved[.!]*$',
        r'^done[.!]*$',
        r'^fixed[.!]*$',
    ]
    return any(re.match(p, lowered) for p in trivial_patterns)


def classify(body: str) -> str:
    t = normalize_text(body)
    if any(k in t for k in ['test', 'coverage', 'spec', 'regression']):
        return 'Missing/Weak test'
    if any(k in t for k in ['race', 'concurrent', 'reconnect', 'sse', 'cleanup', 'listener']):
        return 'Concurrency / lifecycle risk'
    if any(k in t for k in ['null', 'nil', 'undefined', 'guard', 'edge case', 'boundary']):
        return 'Edge case / guard'
    if any(k in t for k in ['db', 'transaction', 'consistency', 'atomic', 'rollback']):
        return 'Data consistency risk'
    if any(k in t for k in ['rename', 'clearer', 'readability', 'refactor', 'simplify']):
        return 'Maintainability'
    if any(k in t for k in ['bug', 'broken', 'wrong', 'incorrect', 'regression']):
        return 'Functional bug risk'
    return 'General review item'


def recommended_followup(body: str) -> str:
    t = normalize_text(body)
    if any(k in t for k in ['test', 'coverage', 'spec', 'regression']):
        return 'Add or strengthen regression tests around the pointed behavior.'
    if any(k in t for k in ['sse', 'reconnect', 'listener', 'cleanup']):
        return 'Verify reconnect/cleanup paths and ensure idempotent subscription lifecycle.'
    if any(k in t for k in ['db', 'transaction', 'consistency', 'atomic']):
        return 'Check write ordering, transactional boundaries, and rollback behavior.'
    if any(k in t for k in ['prompt', 'assembly', 'context', 'system prompt']):
        return 'Validate prompt composition order and missing/empty input cases.'
    if any(k in t for k in ['async', 'job', 'queue', 'side effect']):
        return 'Check retry safety and side effects after partial completion.'
    return 'Apply the minimal safe fix and add tests when behavior could regress.'


def quote_block(text: str, prefix: str = '> ') -> str:
    text = compact_text(text)
    return '\n'.join(prefix + line if line else prefix.rstrip() for line in text.splitlines())


def main() -> int:
    if len(sys.argv) != 2:
        print(f'Usage: {Path(sys.argv[0]).name} <.tmp/pr-N directory>', file=sys.stderr)
        return 1

    root = Path(sys.argv[1])
    pr = load_json(root / 'pr.json')
    reviews = load_json(root / 'reviews.json')
    review_comments = load_json(root / 'review_comments.json')
    issue_comments = load_json(root / 'issue_comments.json')

    pr_author = pr.get('author', {}).get('login', '')
    pr_number = pr.get('number')

    latest_review_state_by_user: dict[str, str] = {}
    latest_review_body_by_user: dict[str, str] = {}
    for review in reviews:
        user = review.get('user', {}).get('login') or 'unknown'
        latest_review_state_by_user[user] = review.get('state', 'COMMENTED')
        latest_review_body_by_user[user] = review.get('body') or ''

    review_threads: dict[int, dict[str, Any]] = {}
    replies_by_parent: dict[int, list[dict[str, Any]]] = defaultdict(list)
    for c in review_comments:
        if c.get('in_reply_to_id'):
            replies_by_parent[int(c['in_reply_to_id'])].append(c)
        else:
            review_threads[int(c['id'])] = c

    tasks: list[dict[str, Any]] = []
    seen = set()

    for comment_id, c in review_threads.items():
        author = c.get('user', {}).get('login') or 'unknown'
        if author == pr_author:
            continue

        body = c.get('body') or ''
        if is_likely_non_actionable(body):
            continue

        dedupe_key = (
            c.get('path') or '',
            c.get('line') or c.get('original_line') or 0,
            normalize_text(body),
        )
        if dedupe_key in seen:
            continue
        seen.add(dedupe_key)

        tasks.append(
            {
                'source': 'review-comment',
                'author': author,
                'path': c.get('path') or '',
                'line': c.get('line') or c.get('original_line') or '',
                'category': classify(body),
                'body': body,
                'replies': replies_by_parent.get(comment_id, []),
                'review_state': latest_review_state_by_user.get(author, 'COMMENTED'),
                'review_summary': latest_review_body_by_user.get(author, ''),
            }
        )

    for c in issue_comments:
        author = c.get('user', {}).get('login') or 'unknown'
        if author == pr_author:
            continue

        body = c.get('body') or ''
        if is_likely_non_actionable(body):
            continue

        dedupe_key = ('issue', normalize_text(body))
        if dedupe_key in seen:
            continue
        seen.add(dedupe_key)

        tasks.append(
            {
                'source': 'conversation-comment',
                'author': author,
                'path': '',
                'line': '',
                'category': classify(body),
                'body': body,
                'replies': [],
                'review_state': '',
                'review_summary': '',
            }
        )

    state_priority = {
        'CHANGES_REQUESTED': 0,
        'COMMENTED': 1,
        'APPROVED': 2,
        'DISMISSED': 3,
        '': 4,
    }
    tasks.sort(key=lambda t: (state_priority.get(t['review_state'], 9), t['path'], str(t['line']), t['author']))

    out_path = root / 'pr-review-tasks.md'
    with out_path.open('w', encoding='utf-8') as out:
        out.write(f"# PR #{pr_number} review tasks\n\n")
        out.write("## PR context\n")
        out.write(f"- Title: {pr.get('title', '')}\n")
        out.write(f"- URL: {pr.get('url', '')}\n")
        out.write(f"- Head branch: {pr.get('headRefName', '')}\n")
        out.write(f"- Base branch: {pr.get('baseRefName', '')}\n")
        out.write(f"- PR author: {pr_author}\n")
        out.write(f"- Draft: {pr.get('isDraft', False)}\n")
        out.write(f"- Current local branch at fetch: {(root / 'current_branch.txt').read_text(encoding='utf-8').strip()}\n")
        out.write("\n")

        out.write("## Changed files\n")
        files = pr.get('files') or []
        for file_obj in files:
            path = file_obj.get('path')
            if path:
                out.write(f"- {path}\n")
        out.write("\n")

        out.write("## Latest review states by reviewer\n")
        if latest_review_state_by_user:
            for reviewer, state in sorted(latest_review_state_by_user.items()):
                body = compact_text(latest_review_body_by_user.get(reviewer, ''))
                if body:
                    one_line = body.splitlines()[0]
                    out.write(f"- {reviewer}: {state} — {one_line}\n")
                else:
                    out.write(f"- {reviewer}: {state}\n")
        else:
            out.write("- No review objects found.\n")
        out.write("\n")

        out.write("## Actionable tasks\n")
        if not tasks:
            out.write("No actionable tasks were extracted. Check the raw files if this looks wrong.\n")
        else:
            for idx, task in enumerate(tasks, start=1):
                out.write(f"### Task {idx}\n")
                out.write(f"- Source: {task['source']}\n")
                out.write(f"- Reviewer: {task['author']}\n")
                if task['review_state']:
                    out.write(f"- Reviewer latest state: {task['review_state']}\n")
                out.write(f"- Category: {task['category']}\n")
                if task['path']:
                    out.write(f"- Target: {task['path']}")
                    if task['line']:
                        out.write(f":{task['line']}")
                    out.write("\n")
                out.write(f"- Suggested follow-up: {recommended_followup(task['body'])}\n")
                out.write("- Original comment:\n")
                out.write(quote_block(task['body']) + "\n")
                if task['replies']:
                    out.write("- Thread replies:\n")
                    for reply in task['replies']:
                        reply_author = reply.get('user', {}).get('login') or 'unknown'
                        reply_body = reply.get('body') or ''
                        out.write(quote_block(f"[{reply_author}]\n{reply_body}", prefix='  > ') + "\n")
                out.write("\n")

        out.write("## Raw reviewer summaries\n")
        if reviews:
            for idx, review in enumerate(reviews, start=1):
                author = review.get('user', {}).get('login') or 'unknown'
                state = review.get('state') or 'COMMENTED'
                body = compact_text(review.get('body') or '')
                out.write(f"### Review {idx}: {author} ({state})\n")
                if body:
                    out.write(quote_block(body) + "\n\n")
                else:
                    out.write("(no body)\n\n")
        else:
            out.write("No review objects found.\n")

    print(str(out_path))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
