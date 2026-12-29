((doc, loc, extract, page) => {
  try {
    const path = loc.pathname.replace(/\/$/, '');
    if (loc.origin !== 'https://kakuyomu.jp' ||
        !/^\/works\/[0-9]+\/episodes\/[0-9]+$/.test(path)) return null;
    const url = loc.origin + path;
    const work = path.split('/episodes/')[0];
    const bodies = doc.querySelectorAll('.widget-episodeBody.js-episode-body, .widget-episodeBody, .js-episode-body');
    const body = bodies[0];
    const crumbs = '#worksEpisodesEpisodeHeader-breadcrumbs';
    const identity = doc.querySelector('link[rel="canonical"]') ||
        doc.querySelector(crumbs + ' link[itemprop="url"]');
    const novel = doc.querySelector(crumbs + ' h1 a, #workTitle a, .widget-workTitle a');
    const matches = (el, expected) => {
      const u = new URL(el.getAttribute('href'), url);
      return u.origin === loc.origin && u.pathname.replace(/\/$/, '') === expected;
    };
    if (doc.readyState === 'loading' || bodies.length !== 1 ||
        !identity || !matches(identity, path) || (novel && !matches(novel, work)) ||
        !body.querySelector(':scope > p') || body.closest('[hidden],[aria-hidden=true]')) return null;
    // Read text nodes once, keeping ruby bases but not pronunciation guides.
    const skip = 'script,style,noscript,template,rt,rp,rtc,nav,aside,footer,header,button,form,input,select,textarea,iframe,svg,canvas,[hidden],[aria-hidden=true],[contenteditable],[role=navigation],[role=button],[role=banner],[role=complementary],[role=comment],.ad,.advertisement,.comment';
    function text(node) {
      if (node.nodeType === 3) return node.data;
      if (node.nodeType !== 1 || node.matches(skip) ||
          node.style.display === 'none' || node.style.visibility === 'hidden') return '';
      if (node.tagName === 'BR') return '\n';
      let value = '';
      for (const child of node.childNodes) value += text(child);
      return value;
    }
    // Bloques propios: hermanos de los párrafos, nunca parte del original.
    const own = 'data-yomitranslate';
    if (page) return place(page);
    if (!extract) {
      for (const p of body.children) {
        if (p.tagName === 'P' && text(p).trim()) return url;
      }
      return null;
    }
    const paragraphs = [];
    let size = 0;
    for (const p of body.children) {
      if (p.hasAttribute(own)) continue;
      if (p.tagName !== 'P') {
        if (text(p).trim()) return 'structure';
        continue;
      }
      const value = text(p);
      size += value.length;
      if (size > 4000000 || paragraphs.length >= 50000) return 'large';
      paragraphs.push(value);
    }
    const label = el => el ? text(el).trim() || null : null;
    return JSON.stringify({
      url, paragraphs,
      title: label(doc.querySelector('.widget-episodeTitle') || doc.querySelector(crumbs + ' h2')),
      novelTitle: label(novel),
      authorName: label(doc.querySelector('.widget-catchphrase-author-activityName[itemprop="author"]'))
    });
    // Escribe sólo los párrafos recibidos. El estado cuelga del propio cuerpo:
    // si el sitio lo sustituye o navega, desaparece con él y se pide todo.
    function place(data) {
      const normal = p => text(p).replace(/\r\n?/g, '\n').replace(/[ \t]+/g, ' ').trim();
      const scan = () => {
        const list = [...body.children].filter(p => p.tagName === 'P' && normal(p));
        return list.length === data.total ? list : null;
      };
      const reply = (status, failed = []) => JSON.stringify({ status, failed });
      let state = body.__yomitranslate;
      if (!state || state.url !== url) {
        if (!data.reset) return reply('reset');
        for (const el of body.querySelectorAll('[' + own + ']')) el.remove();
        for (const el of body.querySelectorAll('[' + own + '-source]')) el.removeAttribute(own + '-source');
        const list = scan();
        if (!list) return reply('changed');
        state = { url, list };
        Object.defineProperty(body, '__yomitranslate', { value: state, configurable: true });
      }
      style();
      const after = p => {
        const next = p.nextElementSibling;
        return next && next.hasAttribute(own) ? next : null;
      };
      const failed = [];
      let scanned = false;
      for (const row of data.rows) {
        const valid = () => {
          const p = state.list[row.n - 1];
          return p && p.parentNode === body && normal(p) === row.s;
        };
        if (!valid() && !scanned) {
          scanned = true;
          state.list = scan() || state.list;
        }
        const p = state.list[row.n - 1];
        let block = p && after(p);
        if (!valid() || row.k === 'pending') {
          if (block) block.remove();
          if (p) p.removeAttribute(own + '-source');
          if (row.k !== 'pending') failed.push(row.n);
          continue;
        }
        if (!block) {
          block = doc.createElement('div');
          block.lang = 'es';
          p.after(block);
        }
        block.setAttribute(own, row.n);
        block.setAttribute(own + '-state', row.k);
        if (block.textContent !== row.t) block.textContent = row.t;
        // Sólo se puede ocultar un original que ya tiene traducción.
        if (row.k === 'translated') p.setAttribute(own + '-source', '');
        else p.removeAttribute(own + '-source');
      }
      const mode = own + '-mode';
      if (body.getAttribute(mode) !== data.mode) {
        // Mantener a la vista el párrafo que se estaba leyendo.
        const shown = p => p.getClientRects().length ? p : after(p);
        const box = el => el ? el.getBoundingClientRect() : { top: 0, bottom: 0 };
        const anchor = state.list.find(p => box(shown(p)).bottom > 0 ||
            (after(p) && box(after(p)).bottom > 0));
        const top = anchor && box(shown(anchor)).top;
        body.setAttribute(mode, data.mode);
        const view = doc.defaultView;
        if (anchor && view && view.scrollY > 0) view.scrollBy(0, box(shown(anchor)).top - top);
      }
      return reply('ok', failed);
    }
    function style() {
      if (doc.__yomitranslateStyle) return;
      const css = `
        [${own}] { display: block; margin-block: .35em 1.1em; padding: .1em .7em; border-inline-start: 3px solid #8b7cf6;
          background: rgba(139, 124, 246, .09); color: inherit; font-size: .95em; line-height: 1.65;
          text-indent: 0; white-space: pre-line; overflow-wrap: anywhere; overflow-anchor: none; }
        [${own}]:not([${own}-state="translated"]) { font-size: .8em; font-style: italic; opacity: .7; }
        [${own}][${own}-state="failed"] { border-inline-start-color: #dc2626; }
        [${own}-mode="translation"] > [${own}] { border: 0; background: none; padding: 0; }
        [${own}-mode="translation"] > [${own}-state="failed"] { color: #ef4444; }
        [${own}-mode="translation"] > [${own}-source] { display: none !important; }
        [${own}-mode="off"] > [${own}] { display: none !important; }`;
      const Sheet = doc.defaultView && doc.defaultView.CSSStyleSheet;
      if (Sheet && 'adoptedStyleSheets' in doc && Sheet.prototype.replaceSync) {
        // No depende de la política style-src del sitio.
        const sheet = new Sheet();
        sheet.replaceSync(css);
        doc.adoptedStyleSheets = [...doc.adoptedStyleSheets, sheet];
      } else {
        const el = doc.createElement('style');
        el.textContent = css;
        doc.head.append(el);
      }
      Object.defineProperty(doc, '__yomitranslateStyle', { value: true });
    }
  } catch (_) {
    return 'error';
  }
})
