import { collectParagraphElements, normalizeText } from "./detector.js";

/**
 * Adapter interface (documented):
 * - id: string
 * - name: string
 * - matches(url, doc): boolean
 * - getContainer(doc): Element | null
 * - getParagraphElements(doc): Element[]
 * - getChapterTitle(doc): string | null
 * - getNovelTitle(doc): string | null
 * - getChapterNumber(doc): number | null
 */

function textOrNull(el) {
  if (!el) return null;
  const t = normalizeText(el.textContent || "");
  return t || null;
}

function metaContent(doc, selector) {
  const el = doc.querySelector(selector);
  if (!el) return null;
  const v = el.getAttribute("content");
  return v ? normalizeText(v) : null;
}

function firstMatch(doc, selectors) {
  for (const sel of selectors) {
    const el = doc.querySelector(sel);
    if (el) return el;
  }
  return null;
}

export class GenericAdapter {
  id = "generic";
  name = "Generic Web Novel";

  matches() {
    return true;
  }

  getContainer(doc) {
    const selectors = [
      "article .entry-content",
      "article .post-content",
      "article .novel_body",
      "article .chapter-content",
      "article .p-novel__body",
      "article",
      "main article",
      "main .content",
      "main .chapter-content",
      "main .entry-content",
      "#chapter-content",
      "#novel_body",
      "#novel_honbun",
      ".novel_body",
      ".chapter-content",
      ".entry-content",
      ".post-content",
      ".story-content",
      "main",
      "#content",
      ".content",
    ];
    for (const sel of selectors) {
      const el = doc.querySelector(sel);
      if (el && this._scoreContainer(el) > 0) return el;
    }
    // Fallback: pick the element with most Japanese paragraphs.
    return this._bestContainerByScore(doc);
  }

  _scoreContainer(el) {
    const items = collectParagraphElements(el, { minLength: 1 });
    return items.length;
  }

  _bestContainerByScore(doc) {
    const candidates = Array.from(doc.querySelectorAll("article, main, #content, .content, .entry-content, .post-content, body"));
    let best = null;
    let bestScore = 0;
    for (const el of candidates) {
      const score = this._scoreContainer(el);
      if (score > bestScore) {
        bestScore = score;
        best = el;
      }
    }
    return bestScore >= 2 ? best : doc.body;
  }

  getParagraphElements(doc) {
    const container = this.getContainer(doc);
    if (!container) return [];
    return collectParagraphElements(container, { minLength: 1 });
  }

  getChapterTitle(doc) {
    const el = firstMatch(doc, [
      "article h1",
      "main h1",
      ".chapter-title",
      ".entry-title",
      ".novel_subtitle",
      "h1",
    ]);
    return textOrNull(el) || metaContent(doc, "meta[property='og:title']") || doc.title || null;
  }

  getNovelTitle(doc) {
    return (
      metaContent(doc, "meta[property='og:site_name']") ||
      textOrNull(firstMatch(doc, [".novel_title", ".series-title", ".p-novel__title a", ".book-title"])) ||
      null
    );
  }

  getChapterNumber(doc) {
    const title = this.getChapterTitle(doc) || "";
    const m = title.match(/(?:第?\s*)(\d{1,5})(?:\s*[話章回節])/);
    if (m) return Number(m[1]);
    const url = location.href;
    const m2 = url.match(/(?:chapter|chap|ep|episode|part)[-_\/]?(\d{1,5})/i);
    if (m2) return Number(m2[1]);
    return null;
  }
}

/**
 * Placeholder/example adapter template for future site-specific support.
 * Not enabled by matching; kept to show the expected shape.
 */
export class ExampleSiteAdapter extends GenericAdapter {
  id = "example-site";
  name = "Example Site (template)";

  matches(url) {
    return /example\.com/.test(url);
  }

  getContainer(doc) {
    return doc.querySelector(".novel-content") || super.getContainer(doc);
  }
}

export class AdapterRegistry {
  constructor() {
    this.adapters = [new GenericAdapter()];
  }

  register(adapter) {
    // Add before generic so specific adapters win.
    this.adapters.unshift(adapter);
  }

  resolve(url = location.href, doc = document) {
    for (const adapter of this.adapters) {
      try {
        if (adapter.matches(url, doc)) return adapter;
      } catch (e) {
        console.warn("[YomiTranslate] Adapter match error", adapter.id, e);
      }
    }
    return new GenericAdapter();
  }
}
