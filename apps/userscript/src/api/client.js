/**
 * Backend API client for the userscript.
 * Uses GM_xmlhttpRequest when available to avoid CORS issues in Tampermonkey.
 */

export class ApiClient {
  constructor(options = {}) {
    this.baseUrl = (options.baseUrl || "http://127.0.0.1:3000/api/v1").replace(/\/$/, "");
    this.timeoutMs = options.timeoutMs || 120000;
  }

  setBaseUrl(url) {
    this.baseUrl = String(url || "").replace(/\/$/, "");
  }

  async request(path, { method = "GET", body, headers = {} } = {}) {
    const url = `${this.baseUrl}${path}`;
    const finalHeaders = {
      Accept: "application/json",
      ...headers,
    };
    let payload = undefined;
    if (body !== undefined) {
      finalHeaders["Content-Type"] = "application/json";
      payload = JSON.stringify(body);
    }

    // Prefer GM_xmlhttpRequest for cross-origin reliability in userscripts.
    if (typeof GM_xmlhttpRequest === "function") {
      return this._gmRequest({ url, method, headers: finalHeaders, data: payload });
    }

    const controller = new AbortController();
    const t = setTimeout(() => controller.abort(), this.timeoutMs);
    try {
      const res = await fetch(url, {
        method,
        headers: finalHeaders,
        body: payload,
        signal: controller.signal,
      });
      const text = await res.text();
      const data = text ? safeJsonParse(text) : null;
      if (!res.ok) {
        throw buildApiError(res.status, data, text);
      }
      return data;
    } catch (err) {
      if (err && err.name === "AbortError") {
        throw new Error(`Request timeout after ${this.timeoutMs}ms: ${method} ${path}`);
      }
      throw err;
    } finally {
      clearTimeout(t);
    }
  }

  _gmRequest({ url, method, headers, data }) {
    return new Promise((resolve, reject) => {
      GM_xmlhttpRequest({
        method,
        url,
        headers,
        data,
        timeout: this.timeoutMs,
        onload: (response) => {
          const text = response.responseText || "";
          const parsed = text ? safeJsonParse(text) : null;
          if (response.status >= 200 && response.status < 300) {
            resolve(parsed);
          } else {
            reject(buildApiError(response.status, parsed, text));
          }
        },
        onerror: (err) => {
          reject(new Error(`Network error calling ${url}: ${err && err.error ? err.error : "unknown error"}`));
        },
        ontimeout: () => {
          reject(new Error(`Request timeout after ${this.timeoutMs}ms: ${method} ${url}`));
        },
      });
    });
  }

  health() {
    return this.request("/health");
  }

  providerStatus() {
    return this.request("/providers/status");
  }

  listNovels() {
    return this.request("/novels");
  }

  createNovel(payload) {
    return this.request("/novels", { method: "POST", body: payload });
  }

  listChapters(novelId) {
    return this.request(`/novels/${novelId}/chapters`);
  }

  createChapter(novelId, payload) {
    return this.request(`/novels/${novelId}/chapters`, { method: "POST", body: payload });
  }

  getChapterTranslations(chapterId, params = {}) {
    const q = new URLSearchParams();
    if (params.target_language) q.set("target_language", params.target_language);
    if (params.prompt_version) q.set("prompt_version", params.prompt_version);
    const suffix = q.toString() ? `?${q.toString()}` : "";
    return this.request(`/chapters/${chapterId}/translations${suffix}`);
  }

  translateBatch(payload) {
    return this.request("/translations", { method: "POST", body: payload });
  }

  listGlossary(novelId) {
    return this.request(`/novels/${novelId}/glossary`);
  }

  upsertGlossaryEntry(novelId, payload) {
    return this.request(`/novels/${novelId}/glossary`, { method: "POST", body: payload });
  }
}

function safeJsonParse(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

function buildApiError(status, data, rawText) {
  const msg =
    (data && data.error && (data.error.message || data.error.code)) ||
    (typeof data === "string" ? data : null) ||
    rawText ||
    `HTTP ${status}`;
  const err = new Error(`API ${status}: ${msg}`);
  err.status = status;
  err.data = data;
  return err;
}
