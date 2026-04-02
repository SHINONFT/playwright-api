# playwright-api

Playwright MCP のトークン消費問題を解決する HTTP API + CLI 方式。

## トークン比較

| 方式 | 1操作あたり | 10操作タスク |
|---|---|---|
| Playwright MCP | 5,000〜10,000 tokens | 50,000〜100,000 tokens |
| **このサーバー** | **50〜200 tokens** | **500〜2,000 tokens** |
| **削減率** | **95〜98%** | **95〜98%** |

## アーキテクチャ

```
Claude Code (Bash ツール)
    ↓ bra.sh スクリプト (curl 1行)
HTTP API Server (localhost:3456)
    ↓ Playwright
ブラウザ (Chromium)
```

## セットアップ

```bash
cd C:\Users\mktin\playwright-api
npm install
npm run install:browser   # Chromium をインストール
```

## 起動

```bat
# ヘッドレス（デフォルト）
start.bat

# ブラウザ表示あり
start-headed.bat
```

## Claude Code での使い方

Claude Code は `bra.sh` を Bash ツールで呼び出す。

```bash
# URLに移動
bash /c/Users/mktin/playwright-api/bra.sh go "https://example.com"

# クリック
bash /c/Users/mktin/playwright-api/bra.sh click "#login-btn"

# 入力
bash /c/Users/mktin/playwright-api/bra.sh type "#email" "user@example.com"

# Enter キー
bash /c/Users/mktin/playwright-api/bra.sh press Enter

# 要素が出現するまで待つ
bash /c/Users/mktin/playwright-api/bra.sh wait --selector ".dashboard"

# テキスト抽出
bash /c/Users/mktin/playwright-api/bra.sh extract "h1"

# スクリーンショット（ファイル保存 = base64送信なし）
bash /c/Users/mktin/playwright-api/bra.sh screenshot --path /tmp/ss.png
```

### エイリアス設定（推奨）

`~/.bashrc` または `~/.bash_profile` に追加：

```bash
alias bra="bash /c/Users/mktin/playwright-api/bra.sh"
```

設定後：
```bash
bra go "https://example.com"
bra click "#btn"
```

## API エンドポイント

| Method | Path | 説明 |
|---|---|---|
| GET | /status | サーバー状態・セッション一覧 |
| POST | /navigate | URLに移動 |
| POST | /click | 要素クリック |
| POST | /type | テキスト入力 |
| POST | /press | キー押下 |
| POST | /select | セレクト選択 |
| POST | /extract | テキスト・属性抽出 |
| POST | /eval | JavaScript実行 |
| POST | /wait | 要素/時間待機 |
| POST | /screenshot | スクリーンショット |
| POST | /scroll | スクロール |
| POST | /hover | ホバー |
| POST | /dialog | ダイアログ処理 |
| GET | /url | 現在のURL |
| POST | /session | 新しいセッション作成 |
| DELETE | /session/:id | セッション終了 |

## セッション管理

複数タブ・複数サイトを同時操作できる：

```bash
BRA_SESSION=hokan bra go "https://app.hokan.io/"
BRA_SESSION=portal bra go "https://ms.ms-ad-g.com/"
```
