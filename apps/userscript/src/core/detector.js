/**
 * Paragraph detection utilities.
 * Detects likely Japanese content paragraphs while avoiding nav/footers/UI.
 */

const JAPANESE_RE = /[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/;
const MIN_JP_CHARS = 2;

export function hasJapaneseText(text) {
  if (!text) return false;
  const matches = text.match(/[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/g);
  return !!matches && matches.length >= MIN_JP_CHARS;
}

export function normalizeText(text) {
  return (text || "")
    .replace(/\r\n/g, "\n")
    .replace(/\u00a0/g, " ")
    .replace(/[ \t]+/g, " ")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

const SKIP_TAGS = new Set([
  "SCRIPT",
  "STYLE",
  "NOSCRIPT",
  "TEXTAREA",
  "INPUT",
  "SELECT",
  "OPTION",
  "BUTTON",
  "CODE",
  "PRE",
  "SVG",
  "CANVAS",
  "NAV",
  "HEADER",
  "FOOTER",
  "ASIDE",
]);

function isSkippableElement(el) {
  if (!el || !el.tagName) return true;
  if (SKIP_TAGS.has(el.tagName)) return true;
  if (el.isContentEditable) return true;
  if (el.closest && el.closest("[data-yomi-translated], [data-yomi-ui]")) return true;
  // Skip common non-content roles/classes heuristically
  const role = (el.getAttribute("role") || "").toLowerCase();
  if (["navigation", "banner", "contentinfo", "complementary", "search"].includes(role)) return true;
  const cls = (el.className && typeof el.className === "string" ? el.className : "").toLowerCase();
  if (/(nav|menu|footer|header|sidebar|comment|share|social|breadcrumb|pagination|toolbar)/.test(cls)) {
    // Only skip if it doesn't look like main content
    const id = (el.id || "").toLowerCase();
    if (!/(content|main|article|novel|chapter|story|entry|body)/.test(id)) return true;
  }
  return false;
}

export function isVisibleElement(el) {
  if (!el || !el.getBoundingClientRect) return false;
  const rect = el.getBoundingClientRect();
  if (rect.width === 0 || rect.height === 0) return false;
  const style = window.getComputedStyle(el);
  if (!style) return false;
  if (style.display === "none" || style.visibility === "hidden" || Number(style.opacity) === 0) return false;
  return true;
}

/**
 * Collect paragraph-like elements from a container.
 * Returns elements in DOM order.
 */
export function collectParagraphElements(container, options = {}) {
  const minLength = options.minLength ?? 1;
  const selector = options.selector || "p, li, blockquote, h1, h2, h3, h4, h5, h6, dd, dt";
  const root = container || document.body;
  const candidates = Array.from(root.querySelectorAll(selector));
  const seen = new Set();
  const out = [];

  for (const el of candidates) {
    if (seen.has(el)) continue;
    seen.add(el);
    if (isSkippableElement(el)) continue;
    if (el.closest && el.closest("nav, header, footer, aside, [role='navigation'], [role='banner'], [role='contentinfo']")) continue;
    if (!isVisibleElement(el)) continue;
    const text = normalizeText(el.textContent || "");
    if (text.length < minLength) continue;
    if (!hasJapaneseText(text)) continue;
    // Avoid very short menu-like items
    if (el.tagName === "LI" && text.length < 8 && !/[。！？!?]/.test(text)) continue;
    out.push(el);
  }
  return out;
}

export function hashText(text) {
  // Simple FNV-1a 32-bit hash for client-side dedupe (not security-critical).
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return (h >>> 0).toString(16).padStart(8, "0");
}
