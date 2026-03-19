# PR comment -> Codex kit

GitHub PR の指摘事項をブラウザで手作業コピーせず、ローカルで収集・整形して Codex CLI に渡すための最小構成です。

## 前提

- Bash
- `gh` (GitHub CLI)
- Python 3
- Codex CLI
- 対象リポジトリで `gh auth login` 済み

## 置き場所

このキットは **対象リポジトリの外** に置いて使えます。共通ツール用ディレクトリに 1 回だけ配置してください。

例:

```bash
mkdir -p ~/tools
cp -r pr-comment-codex-kit ~/tools/
```

以後は、対象リポジトリのパスを `--repo-path` で渡して使います。

## 構成

- `scripts/fetch_pr_feedback.sh`
  - PR メタ情報、review comments、conversation comments、reviews、diff を保存
- `scripts/build_pr_review_tasks.py`
  - 生コメントを Codex 用の `pr-review-tasks.md` に整形
- `scripts/fix_pr_comments.sh`
  - 上の 2 ステップを実行し、その結果を Codex CLI に渡す
- `prompts/fix_pr_comments.prompt.md`
  - Codex に渡すプロンプト雛形
- `Makefile`
  - 実行補助

## 出力先

デフォルトでは、生成物はリポジトリの外に保存されます。

```text
~/.cache/pr-comment-codex-kit/<repo-name>/pr-<番号>/
```

このため、通常は `.gitignore` の追加は不要です。

別の場所に出したい場合は `--work-dir` を使ってください。

## 最短の使い方

### 1. 現在のディレクトリが対象リポジトリなら

```bash
~/tools/pr-comment-codex-kit/scripts/fix_pr_comments.sh 123
```

### 2. 別ディレクトリから対象リポジトリを指定

```bash
~/tools/pr-comment-codex-kit/scripts/fix_pr_comments.sh 123 \
  --repo-path /path/to/your-repo
```

### 3. PR ブランチへ checkout してから実行

```bash
~/tools/pr-comment-codex-kit/scripts/fix_pr_comments.sh 123 \
  --repo-path /path/to/your-repo \
  --checkout
```

### 4. まずは整形結果だけ確認

```bash
~/tools/pr-comment-codex-kit/scripts/fix_pr_comments.sh 123 \
  --repo-path /path/to/your-repo \
  --prepare-only

cat ~/.cache/pr-comment-codex-kit/your-repo/pr-123/pr-review-tasks.md
```

### 5. Make 経由

```bash
cd ~/tools/pr-comment-codex-kit
make pr-feedback PR=123 REPO=/path/to/your-repo
make pr-tasks PR=123 REPO=/path/to/your-repo
make pr-fix PR=123 REPO=/path/to/your-repo
```

## 出力物

`~/.cache/pr-comment-codex-kit/<repo-name>/pr-123/` の例:

- `pr.json`
- `reviews.json`
- `review_comments.json`
- `issue_comments.json`
- `pr.diff`
- `pr-review-tasks.md`
- `codex-request.md`

## 運用のポイント

### 1. まずは `--prepare-only` を使う

最初は `pr-review-tasks.md` の抽出品質を確認してください。レビュー文化によっては、
会話コメントのノイズが多いことがあります。

### 2. よく出る指摘は `AGENTS.md` に移す

繰り返し出る指摘は毎回 PR コメントから渡すより、`AGENTS.md` に恒久ルールとして書いた方が効率的です。

例:

- 会話状態遷移を変えたら状態遷移テストを追加する
- unread/new reply 判定変更時は境界ケースを追加する
- SSE 再接続変更時は listener 重複と cleanup を確認する
- DB 更新の複数操作は整合性テストを追加する
- prompt assembly 変更時は順序・欠落ケースを確認する
- 非同期ジョブ変更時は retry safety と副作用を確認する

### 3. `CODEX_MODE` を切り替えられるようにしてある

環境によっては、非対話の `codex exec` より対話モードの `codex "<prompt>"` を使いたい場合があります。

```bash
CODEX_MODE=prompt ~/tools/pr-comment-codex-kit/scripts/fix_pr_comments.sh 123 \
  --repo-path /path/to/your-repo
```

## 注意

- GitHub の review comments と issue comments は別 API です。片方だけ取得すると取りこぼします。
- resolved 状態の厳密判定はこの雛形では行っていません。
- その代わり、「PR author のコメント除外」「定型的な非 actionable コメント除外」でノイズを減らしています。
- レビュー運用に応じて `build_pr_review_tasks.py` の抽出ルールは調整してください。
