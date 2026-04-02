/**
 * Playwright HTTP API Server
 * Claude Code (Bash/curl) → このサーバー → Playwright
 *
 * トークン削減の仕組み:
 *   - Playwright MCP: スクリーンショット+DOM全体 → 5,000〜10,000 tokens/操作
 *   - このサーバー: 必要なデータのみ返す → 50〜200 tokens/操作
 */

const express = require("express");
const { chromium } = require("playwright");

const PORT = process.env.PORT || 3456;
const app = express();
app.use(express.json());

// ──────────────────────────────────────────
// ブラウザ・セッション管理
// ──────────────────────────────────────────

let browser = null;
// sessions: Map<sessionId, { page, context }>
const sessions = new Map();

async function getBrowser() {
  if (!browser || !browser.isConnected()) {
    browser = await chromium.launch({
      headless: process.env.HEADLESS !== "false",
      args: ["--no-sandbox", "--disable-setuid-sandbox"],
    });
  }
  return browser;
}

async function getPage(sessionId = "default") {
  if (!sessions.has(sessionId)) {
    const b = await getBrowser();
    const context = await b.newContext({
      viewport: { width: 1280, height: 800 },
      userAgent:
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
    });
    const page = await context.newPage();
    sessions.set(sessionId, { page, context });
  }
  return sessions.get(sessionId).page;
}

// ──────────────────────────────────────────
// ユーティリティ
// ──────────────────────────────────────────

function ok(data) {
  return { ok: true, ...data };
}

function fail(message, status = 400) {
  return { ok: false, error: message, status };
}

// エラーハンドリングラッパー
function wrap(fn) {
  return async (req, res) => {
    try {
      const result = await fn(req, res);
      if (result && result.status) {
        const { status, ...body } = result;
        return res.status(status).json(body);
      }
      res.json(result);
    } catch (e) {
      res.status(500).json({ ok: false, error: e.message });
    }
  };
}

// ──────────────────────────────────────────
// エンドポイント
// ──────────────────────────────────────────

// GET /status — サーバー・セッション確認
app.get("/status", (req, res) => {
  res.json({
    ok: true,
    sessions: [...sessions.keys()],
    browserConnected: browser?.isConnected() ?? false,
  });
});

// POST /navigate — URLに移動
app.post(
  "/navigate",
  wrap(async (req) => {
    const { url, session = "default", wait = "domcontentloaded", timeout = 30000 } = req.body;
    if (!url) return fail("url is required");
    const page = await getPage(session);
    await page.goto(url, { waitUntil: wait, timeout });
    const title = await page.title();
    return ok({ url: page.url(), title });
  })
);

// POST /click — 要素をクリック
app.post(
  "/click",
  wrap(async (req) => {
    const { selector, session = "default", timeout = 10000, text } = req.body;
    const page = await getPage(session);
    if (text) {
      await page.getByText(text, { exact: false }).first().click({ timeout });
    } else {
      if (!selector) return fail("selector or text is required");
      await page.click(selector, { timeout });
    }
    return ok({ clicked: selector || text });
  })
);

// POST /type — テキスト入力
app.post(
  "/type",
  wrap(async (req) => {
    const { selector, value, session = "default", clear = true, timeout = 10000 } = req.body;
    if (!selector || value === undefined) return fail("selector and value are required");
    const page = await getPage(session);
    if (clear) await page.fill(selector, "", { timeout });
    await page.fill(selector, String(value), { timeout });
    return ok({ typed: value });
  })
);

// POST /press — キー押下（Enter, Tab, Escape など）
app.post(
  "/press",
  wrap(async (req) => {
    const { key, selector, session = "default" } = req.body;
    if (!key) return fail("key is required");
    const page = await getPage(session);
    if (selector) {
      await page.press(selector, key);
    } else {
      await page.keyboard.press(key);
    }
    return ok({ pressed: key });
  })
);

// POST /select — <select> で選択
app.post(
  "/select",
  wrap(async (req) => {
    const { selector, value, label, session = "default" } = req.body;
    if (!selector) return fail("selector is required");
    const page = await getPage(session);
    const option = label ? { label } : { value };
    await page.selectOption(selector, option);
    return ok({ selected: value || label });
  })
);

// POST /extract — テキスト・属性・件数を抽出（DOM全体は返さない）
app.post(
  "/extract",
  wrap(async (req) => {
    const {
      selector,
      session = "default",
      attr,           // 属性名（省略時はinnerText）
      multiple = false, // 複数要素を返すか
      limit = 50,
    } = req.body;
    if (!selector) return fail("selector is required");
    const page = await getPage(session);

    if (multiple) {
      const items = await page.$$eval(
        selector,
        (els, { attr, limit }) =>
          els.slice(0, limit).map((el) =>
            attr ? el.getAttribute(attr) : el.innerText?.trim()
          ),
        { attr, limit }
      );
      return ok({ items, count: items.length });
    } else {
      const el = await page.$(selector);
      if (!el) return fail(`Element not found: ${selector}`, 404);
      const value = attr
        ? await el.getAttribute(attr)
        : await el.innerText();
      return ok({ value: value?.trim() });
    }
  })
);

// POST /eval — JavaScript を実行（最小限の結果のみ返す）
app.post(
  "/eval",
  wrap(async (req) => {
    const { script, session = "default" } = req.body;
    if (!script) return fail("script is required");
    const page = await getPage(session);
    const result = await page.evaluate(script);
    return ok({ result });
  })
);

// POST /wait — 要素出現 / ネットワーク / 時間 を待つ
app.post(
  "/wait",
  wrap(async (req) => {
    const {
      selector,
      session = "default",
      timeout = 10000,
      ms,          // 固定ミリ秒待機
      state = "visible", // visible | hidden | attached | detached
    } = req.body;
    const page = await getPage(session);
    if (ms) {
      await page.waitForTimeout(ms);
      return ok({ waited: `${ms}ms` });
    }
    if (!selector) return fail("selector or ms is required");
    await page.waitForSelector(selector, { state, timeout });
    return ok({ visible: selector });
  })
);

// POST /screenshot — スクリーンショット（base64 または ファイル保存）
app.post(
  "/screenshot",
  wrap(async (req) => {
    const {
      session = "default",
      path,          // ファイル保存パス（省略時はbase64）
      selector,      // 要素のみキャプチャ
      fullPage = false,
    } = req.body;
    const page = await getPage(session);
    const opts = { fullPage };
    if (path) opts.path = path;

    let buffer;
    if (selector) {
      const el = await page.$(selector);
      if (!el) return fail(`Element not found: ${selector}`, 404);
      buffer = await el.screenshot(path ? { path } : {});
    } else {
      buffer = await page.screenshot(opts);
    }

    if (path) return ok({ saved: path });
    return ok({ base64: buffer.toString("base64"), size: buffer.length });
  })
);

// POST /scroll — スクロール
app.post(
  "/scroll",
  wrap(async (req) => {
    const { session = "default", x = 0, y = 0, selector } = req.body;
    const page = await getPage(session);
    if (selector) {
      await page.$eval(selector, (el) => el.scrollIntoView());
    } else {
      await page.evaluate(({ x, y }) => window.scrollBy(x, y), { x, y });
    }
    return ok({ scrolled: { x, y } });
  })
);

// POST /hover — ホバー
app.post(
  "/hover",
  wrap(async (req) => {
    const { selector, session = "default" } = req.body;
    if (!selector) return fail("selector is required");
    const page = await getPage(session);
    await page.hover(selector);
    return ok({ hovered: selector });
  })
);

// POST /dialog — アラート / 確認ダイアログを自動処理
app.post(
  "/dialog",
  wrap(async (req) => {
    const { accept = true, promptText, session = "default" } = req.body;
    const page = await getPage(session);
    page.once("dialog", async (dialog) => {
      if (accept) {
        await dialog.accept(promptText);
      } else {
        await dialog.dismiss();
      }
    });
    return ok({ registered: accept ? "accept" : "dismiss" });
  })
);

// GET /url — 現在のURL
app.get(
  "/url",
  wrap(async (req) => {
    const session = req.query.session || "default";
    const page = await getPage(session);
    return ok({ url: page.url(), title: await page.title() });
  })
);

// DELETE /session/:id — セッション終了
app.delete(
  "/session/:id",
  wrap(async (req) => {
    const id = req.params.id;
    if (sessions.has(id)) {
      const { context } = sessions.get(id);
      await context.close();
      sessions.delete(id);
    }
    return ok({ closed: id });
  })
);

// POST /session — 新しいセッションを作成
app.post(
  "/session",
  wrap(async (req) => {
    const { id = `s_${Date.now()}` } = req.body;
    await getPage(id); // 作成するだけ
    return ok({ session: id });
  })
);

// ──────────────────────────────────────────
// 起動
// ──────────────────────────────────────────

async function main() {
  // サーバー起動時にブラウザを事前起動
  await getBrowser();
  app.listen(PORT, () => {
    console.log(`Playwright API server listening on http://localhost:${PORT}`);
    console.log(`  HEADLESS=${process.env.HEADLESS !== "false" ? "true" : "false"}`);
  });
}

main().catch((e) => {
  console.error("Fatal:", e);
  process.exit(1);
});
