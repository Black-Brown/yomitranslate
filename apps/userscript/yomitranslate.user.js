// ==UserScript==
// @name         YomiTranslate
// @namespace    https://yomitranslate.local
// @version      0.1.0-alpha.1
// @description  Lectura bilingüe de novelas japonesas (JP -> ES) con backend local YomiTranslate.
// @author       YomiTranslate
// @match        *://*/*
// @run-at       document-idle
// @grant        GM_xmlhttpRequest
// @grant        GM_addStyle
// @grant        GM_getValue
// @grant        GM_setValue
// @connect      localhost
// @connect      127.0.0.1
// @connect      *
// ==/UserScript==

(function () {
  "use strict";

  const VERSION = "0.1.0-alpha.1";
  const DEFAULTS = {
    apiBaseUrl: "http://127.0.0.1:3000/api/v1",
    apiAccessToken: "",
    targetLanguage: "es",
    autoTranslate: false,
    showTranslations: true,
    panelOpen: false,
  };

  const STORAGE_KEY = "yomi_settings_v1";
  const JAPANESE_RE = /[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/g;
  const SKIP_TAGS = new Set([
    "SCRIPT","STYLE","NOSCRIPT","TEXTAREA","INPUT","SELECT","OPTION","BUTTON","CODE","PRE","SVG","CANVAS","NAV","HEADER","FOOTER","ASIDE"
  ]);

  function loadSettings() {
    try {
      const raw = typeof GM_getValue === "function" ? GM_getValue(STORAGE_KEY, "") : localStorage.getItem(STORAGE_KEY);
      const parsed = raw ? JSON.parse(raw) : {};
      return { ...DEFAULTS, ...parsed };
    } catch {
      return { ...DEFAULTS };
    }
  }

  function saveSettings(settings) {
    const merged = { ...DEFAULTS, ...settings };
    try {
      const raw = JSON.stringify(merged);
      if (typeof GM_setValue === "function") GM_setValue(STORAGE_KEY, raw);
      else localStorage.setItem(STORAGE_KEY, raw);
    } catch (e) {
      console.warn("[YomiTranslate] No se pudo guardar configuración", e);
    }
    return merged;
  }

  function normalizeText(text) {
    return (text || "")
      .replace(/\r\n/g, "\n")
      .replace(/\u00a0/g, " ")
      .replace(/[ \t]+/g, " ")
      .replace(/\n{3,}/g, "\n\n")
      .trim();
  }

  function hasJapaneseText(text) {
    const matches = (text || "").match(JAPANESE_RE);
    return !!matches && matches.length >= 2;
  }

  function hashText(text) {
    let h = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      h ^= text.charCodeAt(i);
      h = Math.imul(h, 0x01000193);
    }
    return (h >>> 0).toString(16).padStart(8, "0");
  }

  function isVisibleElement(el) {
    if (!el || !el.getBoundingClientRect) return false;
    const rect = el.getBoundingClientRect();
    if (rect.width === 0 || rect.height === 0) return false;
    const style = window.getComputedStyle(el);
    if (!style) return false;
    if (style.display === "none" || style.visibility === "hidden" || Number(style.opacity) === 0) return false;
    return true;
  }

  function isSkippableElement(el) {
    if (!el || !el.tagName) return true;
    if (SKIP_TAGS.has(el.tagName)) return true;
    if (el.isContentEditable) return true;
    if (el.closest && el.closest("[data-yomi-ui], [data-yomi-translation]")) return true;
    const role = (el.getAttribute("role") || "").toLowerCase();
    if (["navigation", "banner", "contentinfo", "complementary", "search"].includes(role)) return true;
    const cls = (typeof el.className === "string" ? el.className : "").toLowerCase();
    const id = (el.id || "").toLowerCase();
    if (/(nav|menu|footer|header|sidebar|comment|share|social|breadcrumb|pagination|toolbar|advert|ads)/.test(cls) &&
        !/(content|main|article|novel|chapter|story|entry|body|read)/.test(id + " " + cls)) {
      return true;
    }
    return false;
  }

  function collectParagraphElements(container) {
    const root = container || document.body;
    const selector = "p, li, blockquote, h1, h2, h3, h4, h5, h6, dd, dt";
    const candidates = Array.from(root.querySelectorAll(selector));
    const out = [];
    const seen = new Set();
    for (const el of candidates) {
      if (seen.has(el)) continue;
      seen.add(el);
      if (isSkippableElement(el)) continue;
      if (el.closest && el.closest("nav, header, footer, aside, [role='navigation'], [role='banner'], [role='contentinfo']")) continue;
      if (!isVisibleElement(el)) continue;
      const text = normalizeText(el.textContent || "");
      if (text.length < 1) continue;
      if (!hasJapaneseText(text)) continue;
      if (el.tagName === "LI" && text.length < 8 && !/[。！？!?]/.test(text)) continue;
      out.push(el);
    }
    return out;
  }

  // ---------- Adapter ----------
  class GenericAdapter {
    id = "generic";
    name = "Generic Web Novel";
    matches() { return true; }

    getContainer(doc) {
      // Ordered from most specific (site-known novel body selectors) to generic.
      const selectors = [
        // Kakuyomu (verified)
        ".widget-episodeBody.js-episode-body",
        ".widget-episodeBody",
        ".js-episode-body",
        // Syosetu / common JP novel sites
        "#novel_honbun",
        ".p-novel__body",
        ".p-novel__text",
        ".novel_body",
        ".novel_view",
        "#novel_body",
        // Generic blog/novel containers
        "article .entry-content",
        "article .post-content",
        "article .chapter-content",
        "article .p-novel__body",
        ".chapter-content",
        ".entry-content",
        ".post-content",
        ".story-content",
        "#chapter-content",
        "article .content",
        "article",
        "main article",
        "main .content",
        "main .entry-content",
        "main",
      ];
      for (const sel of selectors) {
        const el = doc.querySelector(sel);
        if (el && this._scoreContainer(el) >= 1) return el;
      }
      // Fallback: pick the element with most Japanese paragraphs, but prefer smaller specific containers.
      return this._bestContainerByScore(doc);
    }

    _scoreContainer(el) {
      return collectParagraphElements(el).length;
    }

    _bestContainerByScore(doc) {
      const candidates = Array.from(doc.querySelectorAll(
        "article, main, #content, .content, .entry-content, .post-content, .chapter-content, .novel_body, .widget-episodeBody, body"
      ));
      let best = null;
      let bestScore = 0;
      for (const el of candidates) {
        const score = this._scoreContainer(el);
        // Prefer higher score; tie-breaker: prefer deeper/more specific (not body) container.
        if (score > bestScore || (score === bestScore && best && best.tagName === "BODY" && el.tagName !== "BODY")) {
          bestScore = score;
          best = el;
        }
      }
      return bestScore >= 1 ? best : doc.body;
    }

    getParagraphElements(doc) {
      const container = this.getContainer(doc);
      if (!container) return [];
      return collectParagraphElements(container);
    }

    getChapterTitle(doc) {
      const selectors = ["article h1","main h1",".chapter-title",".entry-title",".novel_subtitle",".p-novel__title","h1"];
      for (const sel of selectors) {
        const el = doc.querySelector(sel);
        const t = normalizeText(el?.textContent || "");
        if (t) return t;
      }
      const og = doc.querySelector("meta[property='og:title']")?.getAttribute("content");
      return normalizeText(og || "") || normalizeText(doc.title || "") || null;
    }

    getNovelTitle(doc) {
      const ogSite = doc.querySelector("meta[property='og:site_name']")?.getAttribute("content");
      if (normalizeText(ogSite || "")) return normalizeText(ogSite);
      const selectors = [".novel_title",".series-title",".p-novel__series-title",".book-title"];
      for (const sel of selectors) {
        const t = normalizeText(doc.querySelector(sel)?.textContent || "");
        if (t) return t;
      }
      return null;
    }

    getChapterNumber(doc) {
      const title = this.getChapterTitle(doc) || "";
      const m = title.match(/(?:第?\s*)(\d{1,5})(?:\s*[話章回節])/);
      if (m) return Number(m[1]);
      const m2 = location.href.match(/(?:chapter|chap|ep|episode|part)[-_\/]?(\d{1,5})/i);
      if (m2) return Number(m2[1]);
      return null;
    }
  }

  // Kakuyomu adapter (site-specific, verified against kakuyomu.jp structure)
  class KakuyomuAdapter extends GenericAdapter {
    id = "kakuyomu";
    name = "Kakuyomu";
    matches(url) { return /kakuyomu\.jp/.test(url); }
    getContainer(doc) {
      return doc.querySelector(".widget-episodeBody.js-episode-body")
        || doc.querySelector(".widget-episodeBody")
        || doc.querySelector(".js-episode-body")
        || super.getContainer(doc);
    }
    getChapterTitle(doc) {
      const t = normalizeText(doc.querySelector(".widget-episodeTitle")?.textContent || "");
      return t || super.getChapterTitle(doc);
    }
    getNovelTitle(doc) {
      const t = normalizeText(doc.querySelector("#workTitle a, .widget-workTitle a, a[href*=\"/works/\"]")?.textContent || "");
      return t || super.getNovelTitle(doc);
    }
  }

  function resolveAdapter() {
    // Register site-specific adapters here before generic.
    const adapters = [new KakuyomuAdapter(), new GenericAdapter()];
    const url = location.href;
    for (const a of adapters) {
      try { if (a.matches(url, document)) return a; } catch (e) { console.warn("[YomiTranslate] adapter match error", a.id, e); }
    }
    return new GenericAdapter();
  }
  // ---------- API Client ----------
  class ApiClient {
    constructor(settings) {
      this.settings = settings;
    }
    baseUrl() {
      let u = (this.settings.apiBaseUrl || DEFAULTS.apiBaseUrl).trim().replace(/\/$/, "");
      // Common paste mistakes: users paste /health or full endpoint URL.
      u = u.replace(/\/(health|providers\/status|translations)$/i, "");
      return u.replace(/\/$/, "");
    }
    async request(path, { method = "GET", body } = {}) {
      const url = `${this.baseUrl()}${path}`;
      const headers = { "Accept": "application/json" };
      const token = (this.settings.apiAccessToken || "").trim();
      if (token) headers["Authorization"] = `Bearer ${token}`;
      let data;
      if (body !== undefined) {
        headers["Content-Type"] = "application/json";
        data = JSON.stringify(body);
      }
      if (typeof GM_xmlhttpRequest === "function") {
        return this._gmRequest({ url, method, headers, data });
      }
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 120000);
      try {
        const res = await fetch(url, { method, headers, body: data, signal: controller.signal });
        const text = await res.text();
        const parsed = text ? safeJson(text) : null;
        if (!res.ok) throw apiError(res.status, parsed, text);
        return parsed;
      } catch (e) {
        if (e && e.name === "AbortError") throw new Error(`Timeout al llamar ${path}`);
        throw e;
      } finally {
        clearTimeout(timeout);
      }
    }
    _gmRequest({ url, method, headers, data }) {
      return new Promise((resolve, reject) => {
        GM_xmlhttpRequest({
          method, url, headers, data, timeout: 120000,
          onload: (r) => {
            const text = r.responseText || "";
            const parsed = text ? safeJson(text) : null;
            if (r.status >= 200 && r.status < 300) resolve(parsed);
            else reject(apiError(r.status, parsed, text));
          },
          onerror: (e) => reject(new Error(`Error de red: ${e && e.error ? e.error : "no se pudo conectar"} (${url})`)),
          ontimeout: () => reject(new Error(`Timeout al llamar ${url}`)),
        });
      });
    }
    health() { return this.request("/health"); }
    providerStatus() { return this.request("/providers/status"); }
    createNovel(payload) { return this.request("/novels", { method: "POST", body: payload }); }
    createChapter(novelId, payload) { return this.request(`/novels/${novelId}/chapters`, { method: "POST", body: payload }); }
    getChapterTranslations(chapterId, params = {}) {
      const q = new URLSearchParams();
      if (params.target_language) q.set("target_language", params.target_language);
      if (params.prompt_version) q.set("prompt_version", params.prompt_version);
      const suffix = q.toString() ? `?${q.toString()}` : "";
      return this.request(`/chapters/${chapterId}/translations${suffix}`);
    }
    translateBatch(payload) { return this.request("/translations", { method: "POST", body: payload }); }
  }

  function safeJson(text) { try { return JSON.parse(text); } catch { return null; } }
  function apiError(status, data, raw) {
    const msg = (data && data.error && (data.error.message || data.error.code)) || raw || `HTTP ${status}`;
    const err = new Error(`API ${status}: ${msg}`);
    err.status = status; err.data = data; return err;
  }
  // ---------- UI ----------
  function ensureStyles() {
    const css = `
      #yomi-root { all: initial; }
      #yomi-root * { box-sizing: border-box; font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; }
      .yomi-fab {
        position: fixed; right: 18px; bottom: 18px; z-index: 2147483647;
        width: 48px; height: 48px; border-radius: 14px; border: 1px solid rgba(120,120,120,.35);
        background: #111827; color: #f9fafb; font-size: 18px; font-weight: 700; cursor: pointer;
        box-shadow: 0 8px 24px rgba(0,0,0,.25);
      }
      .yomi-fab:hover { transform: translateY(-1px); }
      .yomi-panel {
        position: fixed; right: 18px; bottom: 76px; z-index: 2147483647;
        width: min(340px, calc(100vw - 24px)); color: #111827; background: #f9fafb;
        border: 1px solid rgba(0,0,0,.12); border-radius: 14px; box-shadow: 0 16px 40px rgba(0,0,0,.22);
        overflow: hidden;
      }
      .yomi-hidden { display: none !important; }
      .yomi-header { display:flex; justify-content:space-between; align-items:flex-start; padding:12px 12px 8px; border-bottom:1px solid rgba(0,0,0,.08); }
      .yomi-title { font-size:15px; font-weight:700; color:#111827; }
      .yomi-subtitle { font-size:11px; color:#6b7280; margin-top:2px; }
      .yomi-icon-btn { border:none; background:transparent; color:#6b7280; font-size:20px; cursor:pointer; line-height:1; padding:2px 6px; }
      .yomi-section { padding:10px 12px; border-bottom:1px solid rgba(0,0,0,.06); }
      .yomi-section:last-child { border-bottom:none; }
      .yomi-row { display:flex; align-items:center; gap:8px; margin:4px 0; }
      .yomi-row-between { justify-content:space-between; }
      .yomi-label { font-size:12px; color:#374151; }
      .yomi-muted { font-size:12px; color:#6b7280; text-align:right; }
      .yomi-badge { font-size:11px; padding:3px 8px; border-radius:999px; background:#e5e7eb; color:#374151; }
      .yomi-badge[data-kind="ok"] { background:#dcfce7; color:#166534; }
      .yomi-badge[data-kind="busy"] { background:#dbeafe; color:#1d4ed8; }
      .yomi-badge[data-kind="error"] { background:#fee2e2; color:#991b1b; }
      .yomi-badge[data-kind="warn"] { background:#fef3c7; color:#92400e; }
      .yomi-actions { display:flex; gap:8px; }
      .yomi-actions-2 { margin-top:8px; }
      .yomi-btn {
        flex:1; border:1px solid rgba(0,0,0,.15); background:#fff; color:#111827;
        border-radius:10px; padding:9px 10px; font-size:12px; cursor:pointer;
      }
      .yomi-btn:hover { background:#f3f4f6; }
      .yomi-btn:disabled { opacity:.6; cursor:default; }
      .yomi-btn-primary { background:#1f2937; color:#f9fafb; border-color:#1f2937; }
      .yomi-btn-primary:hover { background:#111827; }
      .yomi-details summary { cursor:pointer; font-size:12px; color:#374151; font-weight:600; }
      .yomi-field { display:flex; flex-direction:column; gap:4px; margin-top:8px; font-size:11px; color:#4b5563; }
      .yomi-field input[type="text"] {
        width:100%; padding:8px 9px; border-radius:8px; border:1px solid rgba(0,0,0,.18); background:#fff; color:#111827; font-size:12px;
      }
      .yomi-check { flex-direction:row; align-items:flex-start; gap:8px; }
      .yomi-check input { margin-top:2px; }
      .yomi-message { font-size:12px; color:#4b5563; line-height:1.45; white-space:pre-wrap; }
      .yomi-footer { background:#fcfcfd; }
      .yomi-translation {
        display:block; margin: 0.35em 0 0.8em; padding: 0.45em 0.7em;
        border-left: 3px solid #7c8aa0; background: rgba(125, 138, 160, 0.08);
        color: #1f2937; font-size: 0.95em; line-height: 1.7; border-radius: 0 6px 6px 0;
      }
      .yomi-translation[data-yomi-state="loading"] { opacity: .75; font-style: italic; }
      .yomi-translation[data-yomi-state="error"] { border-left-color: #dc2626; background: rgba(220,38,38,0.06); color:#7f1d1d; }
      .yomi-hidden-translation { display:none !important; }
      @media (prefers-color-scheme: dark) {
        .yomi-panel { background:#111827; color:#e5e7eb; border-color:rgba(255,255,255,.12); }
        .yomi-header { border-bottom-color:rgba(255,255,255,.08); }
        .yomi-title { color:#f9fafb; }
        .yomi-subtitle, .yomi-muted, .yomi-message, .yomi-label, .yomi-details summary, .yomi-field { color:#d1d5db; }
        .yomi-section { border-bottom-color:rgba(255,255,255,.08); }
        .yomi-btn { background:#1f2937; color:#f9fafb; border-color:rgba(255,255,255,.16); }
        .yomi-btn:hover { background:#374151; }
        .yomi-btn-primary { background:#e5e7eb; color:#111827; border-color:#e5e7eb; }
        .yomi-btn-primary:hover { background:#fff; }
        .yomi-field input[type="text"] { background:#0f172a; color:#f9fafb; border-color:rgba(255,255,255,.18); }
        .yomi-footer { background:#0f172a; }
        .yomi-translation { color:#e5e7eb; background: rgba(148,163,184,0.10); border-left-color:#94a3b8; }
        .yomi-translation[data-yomi-state="error"] { color:#fecaca; background: rgba(220,38,38,0.12); border-left-color:#f87171; }
      }
    `;
    if (typeof GM_addStyle === "function") {
      GM_addStyle(css);
    } else {
      const style = document.createElement("style");
      style.textContent = css;
      document.head.appendChild(style);
    }
  }

  function createUI(state, handlers) {
    ensureStyles();
    const root = document.createElement("div");
    root.id = "yomi-root";
    root.setAttribute("data-yomi-ui", "1");
    root.innerHTML = `
      <button id="yomi-fab" class="yomi-fab" title="YomiTranslate" aria-label="Abrir YomiTranslate">訳</button>
      <div id="yomi-panel" class="yomi-panel ${state.panelOpen ? "" : "yomi-hidden"}" role="dialog" aria-label="YomiTranslate">
        <div class="yomi-header">
          <div class="yomi-title-wrap">
            <div class="yomi-title">YomiTranslate</div>
            <div class="yomi-subtitle">Lectura bilingüe JP → ES</div>
          </div>
          <button id="yomi-close" class="yomi-icon-btn" aria-label="Cerrar">×</button>
        </div>
        <div class="yomi-section">
          <div class="yomi-row yomi-row-between"><span class="yomi-label">Estado</span><span id="yomi-status" class="yomi-badge">Listo</span></div>
          <div class="yomi-row yomi-row-between"><span class="yomi-label">Proveedor</span><span id="yomi-provider" class="yomi-muted">-</span></div>
          <div class="yomi-row yomi-row-between"><span class="yomi-label">Párrafos detectados</span><span id="yomi-count" class="yomi-muted">0</span></div>
        </div>
        <div class="yomi-section yomi-actions">
          <button id="yomi-translate" class="yomi-btn yomi-btn-primary">Traducir capítulo</button>
          <button id="yomi-toggle" class="yomi-btn">Ocultar traducciones</button>
        </div>
        <details class="yomi-section yomi-details">
          <summary>Configuración</summary>
          <label class="yomi-field"><span>URL API</span><input id="yomi-api-url" type="text" placeholder="http://127.0.0.1:3000/api/v1" /></label>
          <label class="yomi-field"><span>API token (opcional)</span><input id="yomi-api-token" type="password" placeholder="Pega tu API_ACCESS_TOKEN" autocomplete="off" /></label>
          <label class="yomi-field"><span>Idioma destino</span><input id="yomi-target-lang" type="text" placeholder="es" maxlength="16" /></label>
          <label class="yomi-field yomi-check"><input id="yomi-auto" type="checkbox" /><span>Traducir automáticamente al detectar contenido</span></label>
          <div class="yomi-actions yomi-actions-2">
            <button id="yomi-save" class="yomi-btn">Guardar</button>
            <button id="yomi-refresh-status" class="yomi-btn">Probar conexión</button>
          </div>
        </details>
        <div class="yomi-section yomi-footer"><div id="yomi-message" class="yomi-message">Listo.</div></div>
      </div>
    `;
    document.documentElement.appendChild(root);

    const $ = (id) => root.querySelector(id);
    $("#yomi-fab").addEventListener("click", () => { $("#yomi-panel").classList.toggle("yomi-hidden"); state.panelOpen = !$("#yomi-panel").classList.contains("yomi-hidden"); saveSettings(state.settings); });
    $("#yomi-close").addEventListener("click", () => { $("#yomi-panel").classList.add("yomi-hidden"); state.panelOpen = false; saveSettings(state.settings); });
    $("#yomi-translate").addEventListener("click", () => handlers.onTranslate());
    $("#yomi-toggle").addEventListener("click", () => handlers.onToggle());
    $("#yomi-save").addEventListener("click", () => handlers.onSave({
      apiBaseUrl: $("#yomi-api-url").value.trim() || DEFAULTS.apiBaseUrl,
      apiAccessToken: ($("#yomi-api-token").value || "").trim(),
      targetLanguage: $("#yomi-target-lang").value.trim() || "es",
      autoTranslate: $("#yomi-auto").checked,
    }));
    $("#yomi-refresh-status").addEventListener("click", () => handlers.onRefreshStatus({
      apiBaseUrl: $("#yomi-api-url").value.trim() || DEFAULTS.apiBaseUrl,
      apiAccessToken: ($("#yomi-api-token").value || "").trim(),
      targetLanguage: $("#yomi-target-lang").value.trim() || "es",
      autoTranslate: $("#yomi-auto").checked,
    }));

    function sync() {
      $("#yomi-status").textContent = state.statusLabel;
      $("#yomi-status").dataset.kind = state.statusKind;
      $("#yomi-provider").textContent = state.providerLabel;
      $("#yomi-count").textContent = String(state.detectedCount);
      $("#yomi-message").textContent = state.message;
      $("#yomi-translate").disabled = !!state.busy;
      $("#yomi-translate").textContent = state.busy ? "Traduciendo..." : "Traducir capítulo";
      $("#yomi-toggle").textContent = state.settings.showTranslations ? "Ocultar traducciones" : "Mostrar traducciones";
      $("#yomi-api-url").value = state.settings.apiBaseUrl;
      $("#yomi-api-token").value = state.settings.apiAccessToken || "";
      $("#yomi-target-lang").value = state.settings.targetLanguage;
      $("#yomi-auto").checked = !!state.settings.autoTranslate;
    }

    return { root, sync };
  }
  // ---------- Core logic ----------
  function createTranslationNode() {
    const el = document.createElement("div");
    el.className = "yomi-translation";
    el.setAttribute("data-yomi-translation", "1");
    el.dataset.yomiState = "loading";
    el.textContent = "Traduciendo...";
    return el;
  }

  function setTranslationNode(node, text, state) {
    node.textContent = text;
    node.dataset.yomiState = state || "done";
  }

  function applyVisibility(show) {
    document.querySelectorAll("[data-yomi-translation='1']").forEach((el) => {
      el.classList.toggle("yomi-hidden-translation", !show);
    });
  }

  async function main() {
    if (window.__yomiTranslateLoaded) return;
    window.__yomiTranslateLoaded = true;

    const settings = loadSettings();
    const adapter = resolveAdapter();
    const api = new ApiClient(settings);

    const state = {
      settings,
      busy: false,
      statusLabel: "Listo",
      statusKind: "idle",
      providerLabel: "sin comprobar",
      detectedCount: 0,
      message: "Abre un capítulo en japonés y pulsa “Traducir capítulo”.",
      panelOpen: !!settings.panelOpen,
      novelId: null,
      chapterId: null,
      chapterHash: null,
      lastTranslatedHash: null,
      paragraphMap: new Map(), // hash -> { el, node, text, ordinal }
    };

    function setStatus(label, kind, message) {
      state.statusLabel = label;
      state.statusKind = kind;
      if (message !== undefined) state.message = message;
      ui.sync();
    }

    function scan() {
      const elements = adapter.getParagraphElements(document);
      let ordinal = 0;
      for (const el of elements) {
        const text = normalizeText(el.textContent || "");
        if (!text) continue;
        const key = `${ordinal}:${hashText(text)}`;
        if (!state.paragraphMap.has(key)) {
          let node = el.nextElementSibling;
          if (!(node && node.getAttribute && node.getAttribute("data-yomi-translation") === "1")) {
            node = createTranslationNode();
            node.classList.add("yomi-hidden-translation");
            el.insertAdjacentElement("afterend", node);
          }
          state.paragraphMap.set(key, { el, node, text, ordinal, hash: hashText(text) });
        } else {
          const item = state.paragraphMap.get(key);
          // Keep DOM node reference fresh if page mutated
          if (!item.node.isConnected) {
            let node = el.nextElementSibling;
            if (!(node && node.getAttribute && node.getAttribute("data-yomi-translation") === "1")) {
              node = createTranslationNode();
              el.insertAdjacentElement("afterend", node);
            }
            item.node = node;
            item.el = el;
          }
        }
        ordinal++;
      }
      state.detectedCount = elements.length;
      applyVisibility(state.settings.showTranslations);
      ui.sync();
      return elements;
    }

    async function ensureNovelAndChapter() {
      const elements = scan();
      if (elements.length === 0) {
        throw new Error("No se detectaron párrafos en japonés en esta página.");
      }

      const paragraphs = [];
      let ordinal = 0;
      for (const el of elements) {
        const text = normalizeText(el.textContent || "");
        if (!text) continue;
        paragraphs.push({ ordinal, source_text: text });
        ordinal++;
      }

      const chapterFingerprint = paragraphs.map((p) => `${p.ordinal}\n${p.source_text}`).join("\n---\n");
      const chapterHash = hashText(chapterFingerprint + "|" + paragraphs.length);
      if (state.chapterId && state.chapterHash === chapterHash) {
        return { chapterId: state.chapterId, paragraphs, chapterHash, changed: false };
      }

      const novelTitle = adapter.getNovelTitle(document) || normalizeText(document.title || "") || "Novela sin título";
      const sourceUrl = location.origin + location.pathname;
      const novel = await api.createNovel({
        title: novelTitle,
        source_url: sourceUrl,
        source_language: "ja",
        target_language: state.settings.targetLanguage || "es",
      });

      const chapterPayload = {
        chapter_number: adapter.getChapterNumber(document),
        title: adapter.getChapterTitle(document),
        source_url: location.href,
        paragraphs,
      };
      const chapterRes = await api.createChapter(novel.id, chapterPayload);
      const chapter = chapterRes.chapter || chapterRes; // compatibility
      state.novelId = novel.id;
      state.chapterId = chapter.id;
      state.chapterHash = chapterHash;
      return { chapterId: chapter.id, paragraphs, chapterHash, changed: !!chapterRes.content_changed };
    }

    async function translateChapter() {
      if (state.busy) return;
      state.busy = true;
      setStatus("Traduciendo", "busy", "Preparando capítulo...");
      try {
        const { chapterId, chapterHash } = await ensureNovelAndChapter();

        // Mark untranslated nodes as loading.
        for (const item of state.paragraphMap.values()) {
          if (!item.node.dataset.yomiHasText) {
            setTranslationNode(item.node, "Traduciendo...", "loading");
          }
        }
        applyVisibility(true);
        state.settings.showTranslations = true;
        saveSettings(state.settings);

        // Fetch chapter translation state to get paragraph IDs and skip cached ones.
        const current = await api.getChapterTranslations(chapterId, { target_language: state.settings.targetLanguage || "es" });
        const allItems = (current && current.items) ? current.items : [];
        const byOrdinal = new Map();
        for (const it of allItems) byOrdinal.set(it.ordinal, it);

        // Fill already-cached translations immediately.
        for (const item of state.paragraphMap.values()) {
          const tr = byOrdinal.get(item.ordinal);
          if (tr && tr.translated_text) {
            setTranslationNode(item.node, tr.translated_text, "done");
            item.node.dataset.yomiHasText = "1";
          }
        }

        const pending = allItems.filter((it) => !it.translated_text);
        const totalPending = pending.length;
        let translatedNow = 0;
        let reused = allItems.length - totalPending;

        if (totalPending === 0) {
          state.lastTranslatedHash = chapterHash;
          setStatus("Completado", "ok", `Listo. 0 traducidos ahora, ${reused} reutilizados de caché.`);
          await refreshStatus(false);
          return;
        }

        // Client-side batching to avoid huge requests/timeouts.
        const BATCH_SIZE = 8;
        for (let i = 0; i < pending.length; i += BATCH_SIZE) {
          const batch = pending.slice(i, i + BATCH_SIZE);
          const batchIds = batch.map((p) => p.paragraph_id);
          setStatus("Traduciendo", "busy", `Traduciendo ${Math.min(i + batch.length, totalPending)}/${totalPending} párrafos pendientes...`);

          const result = await api.translateBatch({
            chapter_id: chapterId,
            paragraph_ids: batchIds,
            target_language: state.settings.targetLanguage || "es",
            force: false,
          });

          const resItems = (result && result.items) ? result.items : [];
          const resByOrdinal = new Map();
          for (const it of resItems) resByOrdinal.set(it.ordinal, it);

          for (const item of state.paragraphMap.values()) {
            const tr = resByOrdinal.get(item.ordinal);
            if (tr && tr.translated_text) {
              setTranslationNode(item.node, tr.translated_text, "done");
              item.node.dataset.yomiHasText = "1";
            }
          }

          translatedNow += (result.translated_now || 0);
          reused += (result.reused_from_cache || 0);
        }

        // Final check: mark any still-loading as error.
        for (const item of state.paragraphMap.values()) {
          if (item.node.dataset.yomiState === "loading" && !item.node.dataset.yomiHasText) {
            setTranslationNode(item.node, "Sin traducción disponible.", "error");
          }
        }

        state.lastTranslatedHash = chapterHash;
        const msg = `Listo. ${translatedNow} traducidos ahora, ${reused} reutilizados de caché.`;
        setStatus("Completado", "ok", msg);
        await refreshStatus(false);
      } catch (err) {
        console.error("[YomiTranslate]", err);
        const message = (err && err.message) ? err.message : String(err);
        for (const item of state.paragraphMap.values()) {
          if (item.node.dataset.yomiState === "loading") {
            setTranslationNode(item.node, `Error al traducir: ${message}`, "error");
          }
        }
        setStatus("Error", "error", message);
      } finally {
        state.busy = false;
        ui.sync();
      }
    }
    async function refreshStatus(updateMessage = true) {
      try {
        const p = await api.providerStatus();
        state.providerLabel = `${p.provider} / ${p.model}${p.available ? "" : " (no disponible)"}`;
        if (updateMessage) {
          setStatus(p.available ? "Conectado" : "Aviso", p.available ? "ok" : "warn", p.message || "Estado del proveedor actualizado.");
        } else {
          ui.sync();
        }
      } catch (e) {
        state.providerLabel = "sin conexión";
        if (updateMessage) setStatus("Sin conexión", "error", `No se pudo conectar al backend: ${e.message}`);
        else ui.sync();
      }
    }

    const ui = createUI(state, {
      onTranslate: translateChapter,
      onToggle: () => {
        state.settings.showTranslations = !state.settings.showTranslations;
        applySettings();
        applyVisibility(state.settings.showTranslations);
        setStatus(state.statusLabel, state.statusKind, state.settings.showTranslations ? "Traducciones visibles." : "Traducciones ocultas.");
      },
      onSave: (newSettings) => {
        state.settings = { ...state.settings, ...newSettings };
        api.settings = state.settings;
        applySettings();
        setStatus("Guardado", "ok", "Configuración guardada.");
        refreshStatus(false);
      },
      onRefreshStatus: async (newSettings) => {
        if (newSettings) {
          // Use the values currently typed in the panel (without requiring Save first).
          state.settings = { ...state.settings, ...newSettings };
          api.settings = state.settings;
          saveSettings(state.settings);
          ui.sync();
        }
        await refreshStatus(true);
      },
    });

    function applySettings() {
      saveSettings(state.settings);
      api.settings = state.settings;
      ui.sync();
    }

    // Initial scan
    scan();
    refreshStatus(false);
    setStatus("Listo", "idle", state.detectedCount > 0
      ? `Se detectaron ${state.detectedCount} párrafos en japonés. Pulsa “Traducir capítulo”.`
      : "No se detectaron párrafos en japonés todavía. Si el contenido carga después, espera un momento.");

    // Observe dynamic content
    let scanTimer = null;
    const observer = new MutationObserver(() => {
      if (scanTimer) clearTimeout(scanTimer);
      scanTimer = setTimeout(() => {
        const before = state.detectedCount;
        scan();
        if (state.settings.autoTranslate && !state.busy && state.detectedCount > 0 && state.chapterHash !== state.lastTranslatedHash) {
          // Auto-translate only when we see new content and haven't translated this hash.
          translateChapter().catch(() => {});
        } else if (before !== state.detectedCount) {
          ui.sync();
        }
      }, 500);
    });
    observer.observe(document.body, { childList: true, subtree: true });

    // Rescan on URL changes (SPA-ish sites)
    let lastUrl = location.href;
    setInterval(() => {
      if (location.href !== lastUrl) {
        lastUrl = location.href;
        state.chapterId = null;
        state.chapterHash = null;
        state.paragraphMap.clear();
        document.querySelectorAll("[data-yomi-translation='1']").forEach((n) => n.remove());
        scan();
        setStatus("Listo", "idle", "Cambio de página detectado. Vuelve a traducir si lo deseas.");
      }
    }, 1500);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", main);
  } else {
    main();
  }
})();
