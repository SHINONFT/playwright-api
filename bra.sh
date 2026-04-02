#!/usr/bin/env bash
# bra — Browser Automation CLI
# 使い方: bra <command> [args...]
# Claude Code から Bash ツールで呼び出す

set -euo pipefail

API="http://localhost:3456"
SESSION="${BRA_SESSION:-default}"

# ── ヘルパー ──────────────────────────────

post() {
  local endpoint="$1"
  local body="$2"
  curl -s -X POST "$API/$endpoint" \
    -H "Content-Type: application/json" \
    -d "$body"
  echo  # 改行
}

get() {
  curl -s "$API/$1"
  echo
}

die() { echo "ERROR: $*" >&2; exit 1; }

# JSON出力を1行に整形（jqがある場合）
compact() {
  if command -v jq &>/dev/null; then
    jq -c '.'
  else
    cat
  fi
}

# ── コマンド ──────────────────────────────

cmd="$1"
shift || true

case "$cmd" in

  # サーバー状態確認
  status)
    get "status" | compact
    ;;

  # URLに移動
  # bra go <url> [wait=domcontentloaded] [session]
  go|navigate)
    url="${1:-}"; shift || true
    wait="${1:-domcontentloaded}"; shift || true
    [[ -z "$url" ]] && die "go <url>"
    post "navigate" "{\"url\":\"$url\",\"wait\":\"$wait\",\"session\":\"$SESSION\"}" | compact
    ;;

  # 要素クリック
  # bra click <selector>
  # bra click --text "ログイン"
  click)
    if [[ "${1:-}" == "--text" ]]; then
      text="${2:-}"; shift 2
      post "click" "{\"text\":$(echo -n "$text" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'),\"session\":\"$SESSION\"}" | compact
    else
      sel="${1:-}"; shift || true
      [[ -z "$sel" ]] && die "click <selector>"
      post "click" "{\"selector\":$(echo -n "$sel" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'),\"session\":\"$SESSION\"}" | compact
    fi
    ;;

  # テキスト入力
  # bra type <selector> <value>
  type|fill)
    sel="${1:-}"; val="${2:-}"; shift 2 || true
    [[ -z "$sel" ]] && die "type <selector> <value>"
    body=$(python3 -c "
import json, sys
print(json.dumps({'selector': sys.argv[1], 'value': sys.argv[2], 'session': '$SESSION'}))
" "$sel" "$val")
    post "type" "$body" | compact
    ;;

  # キー押下
  # bra press Enter
  # bra press Tab --selector "#input"
  press)
    key="${1:-}"; shift || true
    [[ -z "$key" ]] && die "press <key>"
    sel_arg=""
    if [[ "${1:-}" == "--selector" ]]; then
      sel_arg="\"selector\":\"${2:-}\","
    fi
    post "press" "{${sel_arg}\"key\":\"$key\",\"session\":\"$SESSION\"}" | compact
    ;;

  # セレクト
  # bra select <selector> --value <val>
  # bra select <selector> --label <label>
  select)
    sel="${1:-}"; shift || true
    [[ -z "$sel" ]] && die "select <selector> --value|--label <v>"
    if [[ "${1:-}" == "--label" ]]; then
      post "select" "{\"selector\":$(python3 -c "import json,sys;print(json.dumps('$sel'))"),\"label\":\"${2:-}\",\"session\":\"$SESSION\"}" | compact
    else
      post "select" "{\"selector\":$(python3 -c "import json,sys;print(json.dumps('$sel'))"),\"value\":\"${2:-}\",\"session\":\"$SESSION\"}" | compact
    fi
    ;;

  # テキスト・属性抽出
  # bra extract <selector>
  # bra extract <selector> --attr href --multiple
  extract|get)
    sel="${1:-}"; shift || true
    [[ -z "$sel" ]] && die "extract <selector> [--attr <attr>] [--multiple] [--limit N]"
    attr="null"; multiple="false"; limit=50
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --attr)    attr="\"${2:-}\""; shift 2 ;;
        --multiple) multiple="true"; shift ;;
        --limit)   limit="${2:-50}"; shift 2 ;;
        *) shift ;;
      esac
    done
    body=$(python3 -c "
import json
print(json.dumps({'selector': '$sel', 'attr': $attr, 'multiple': $multiple, 'limit': $limit, 'session': '$SESSION'}))
")
    post "extract" "$body" | compact
    ;;

  # JavaScript実行
  # bra eval "document.title"
  # bra eval "document.querySelectorAll('a').length"
  eval)
    script="${1:-}"; shift || true
    [[ -z "$script" ]] && die "eval <js_expression>"
    body=$(python3 -c "import json; print(json.dumps({'script': '$script', 'session': '$SESSION'}))")
    post "eval" "$body" | compact
    ;;

  # 待機
  # bra wait --selector "#result"
  # bra wait --ms 2000
  # bra wait --selector ".btn" --state hidden
  wait)
    selector=""; ms=""; state="visible"; timeout=10000
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --selector|-s) selector="${2:-}"; shift 2 ;;
        --ms)          ms="${2:-}"; shift 2 ;;
        --state)       state="${2:-}"; shift 2 ;;
        --timeout)     timeout="${2:-10000}"; shift 2 ;;
        *) shift ;;
      esac
    done
    if [[ -n "$ms" ]]; then
      post "wait" "{\"ms\":$ms,\"session\":\"$SESSION\"}" | compact
    else
      [[ -z "$selector" ]] && die "wait --selector <sel> | --ms <n>"
      post "wait" "{\"selector\":$(python3 -c "import json;print(json.dumps('$selector'))"),\"state\":\"$state\",\"timeout\":$timeout,\"session\":\"$SESSION\"}" | compact
    fi
    ;;

  # スクリーンショット
  # bra screenshot                     → base64（小さいのでトークン節約のためファイル保存推奨）
  # bra screenshot --path /tmp/ss.png  → ファイル保存
  # bra screenshot --selector "#main"  → 要素のみ
  screenshot|ss)
    path_arg="null"; selector_arg="null"; fullPage="false"
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --path)     path_arg="\"${2:-}\""; shift 2 ;;
        --selector) selector_arg="\"${2:-}\""; shift 2 ;;
        --full)     fullPage="true"; shift ;;
        *) shift ;;
      esac
    done
    post "screenshot" "{\"path\":$path_arg,\"selector\":$selector_arg,\"fullPage\":$fullPage,\"session\":\"$SESSION\"}" | compact
    ;;

  # スクロール
  # bra scroll --y 500
  # bra scroll --selector "#footer"
  scroll)
    x=0; y=0; selector=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --x)        x="${2:-0}"; shift 2 ;;
        --y)        y="${2:-0}"; shift 2 ;;
        --selector) selector="${2:-}"; shift 2 ;;
        *) shift ;;
      esac
    done
    if [[ -n "$selector" ]]; then
      post "scroll" "{\"selector\":$(python3 -c "import json;print(json.dumps('$selector'))"),\"session\":\"$SESSION\"}" | compact
    else
      post "scroll" "{\"x\":$x,\"y\":$y,\"session\":\"$SESSION\"}" | compact
    fi
    ;;

  # 現在のURL取得
  url)
    get "url?session=$SESSION" | compact
    ;;

  # ホバー
  hover)
    sel="${1:-}"; shift || true
    [[ -z "$sel" ]] && die "hover <selector>"
    post "hover" "{\"selector\":$(python3 -c "import json;print(json.dumps('$sel'))"),\"session\":\"$SESSION\"}" | compact
    ;;

  # ダイアログ自動処理
  # bra dialog accept
  # bra dialog dismiss
  dialog)
    action="${1:-accept}"
    accept="true"
    [[ "$action" == "dismiss" ]] && accept="false"
    post "dialog" "{\"accept\":$accept,\"session\":\"$SESSION\"}" | compact
    ;;

  # セッション管理
  # bra session new [id]
  # bra session close [id]
  session)
    subcmd="${1:-}"; shift || true
    case "$subcmd" in
      new)
        id="${1:-s_$$}"
        post "session" "{\"id\":\"$id\"}" | compact
        ;;
      close)
        id="${1:-$SESSION}"
        curl -s -X DELETE "$API/session/$id" | compact
        echo
        ;;
      *)
        get "status" | compact
        ;;
    esac
    ;;

  # ヘルプ
  help|--help|-h|"")
    cat <<'HELP'
bra — Browser Automation CLI (Playwright HTTP API)

Commands:
  go <url> [wait]          URLに移動 (wait: load|domcontentloaded|networkidle)
  click <selector>         要素クリック
  click --text "テキスト"  テキストでクリック
  type <selector> <value>  テキスト入力
  press <key>              キー押下 (Enter, Tab, Escape, etc.)
  select <sel> --value <v> セレクト選択
  extract <selector>       テキスト抽出
  extract <sel> --attr href --multiple   属性・複数取得
  eval "<js>"              JavaScript実行
  wait --selector <sel>    要素を待つ
  wait --ms 2000           時間待機
  screenshot --path /tmp/ss.png
  scroll --y 500
  url                      現在のURL取得
  hover <selector>         ホバー
  dialog accept|dismiss    ダイアログ処理
  session new [id]         新しいセッション
  session close [id]       セッション終了
  status                   サーバー状態

Environment:
  BRA_SESSION=<id>   セッションID (default: "default")

Examples:
  bra go "https://example.com"
  bra click "#login-btn"
  bra type "#email" "user@example.com"
  bra press Enter
  bra wait --selector ".dashboard"
  bra extract "h1"
HELP
    ;;

  *)
    die "Unknown command: $cmd. Run 'bra help'"
    ;;
esac
