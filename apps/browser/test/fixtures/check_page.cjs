// Integración en la página: ejecuta el script empaquetado sobre el fixture.
const { readFileSync } = require('node:fs');
const { once } = require('node:events');
const { runInNewContext } = require('node:vm');
const assert = require('node:assert/strict');
const { JSDOM } = require(require.resolve('jsdom', { paths: [process.argv[2] || process.cwd()] }));

async function test() {
  const run = runInNewContext(readFileSync('lib/features/adapters/kakuyomu/episode.js', 'utf8'), { URL });
  const html = readFileSync('test/fixtures/kakuyomu.html', 'utf8')
      .replace(/<aside><p>[\s\S]*?<\/form>\s*<p class="comment">コメント<\/p>/, '');
  const dom = new JSDOM(html);
  const doc = dom.window.document;
  await once(doc, 'DOMContentLoaded');
  const loc = new URL('https://kakuyomu.jp/works/12/episodes/34');
  const body = doc.querySelector('.js-episode-body');
  const original = body.innerHTML;
  const outside = () => { const c = doc.body.cloneNode(true); c.querySelector('.js-episode-body').remove(); return c.innerHTML; };
  const rest = outside();
  const texts = JSON.parse(run(doc, loc, true)).paragraphs.map(x => x.trim()).filter(Boolean);
  assert.equal(texts.length, 4);
  const row = (n, k = 'translated', t = 'ES ' + n) => ({ n, s: texts[n - 1], k, t });
  const send = (rows, more = {}) => JSON.parse(run(doc, loc, false, { total: 4, mode: 'bilingual', reset: false, rows, ...more }));
  const blocks = () => [...body.querySelectorAll('[data-yomitranslate]')];
  const shown = el => dom.window.getComputedStyle(el).display !== 'none';
  const p = n => doc.getElementById({ 1: 'p1', 2: 'p3', 3: 'p4', 4: 'p5' }[n]);

  // Sin estado previo no escribe nada: pide el envío completo.
  assert.equal(send([row(1)]).status, 'reset');
  assert.equal(body.innerHTML, original);
  // Repetidos: cada traducción queda bajo su ordinal.
  assert.deepEqual(send([row(3, 'translated', 'uno'), row(4, 'translated', 'dos')], { reset: true }), { status: 'ok', failed: [] });
  assert.equal(p(3).nextElementSibling.textContent, 'uno');
  assert.equal(p(4).nextElementSibling.textContent, 'dos');
  // Idempotencia y actualización del mismo nodo.
  const node = p(3).nextElementSibling;
  send([row(3, 'translated', 'uno')]); send([row(3, 'translated', '<b>nuevo</b>')]);
  assert.equal(p(3).nextElementSibling, node);
  assert.equal(node.textContent, '<b>nuevo</b>');
  assert.equal(node.children.length, 0);
  assert.equal(blocks().length, 2);
  // Progreso: sólo aparecen los párrafos indicados.
  send([row(1, 'translating', 'Traduciendo…')]);
  assert.equal(p(1).nextElementSibling.textContent, 'Traduciendo…');
  assert.equal(blocks().length, 3);
  // Solo español: oculta traducidos y conserva el original sin traducción.
  send([], { mode: 'translation' });
  assert.deepEqual([1, 2, 3, 4].map(n => shown(p(n))), [true, true, false, false]);
  assert.ok(shown(node));
  // La extracción ignora los bloques propios en cualquier modo.
  assert.deepEqual(JSON.parse(run(doc, loc, true)).paragraphs.map(x => x.trim()).filter(Boolean), texts);
  send([], { mode: 'off' });
  assert.ok(shown(p(3)) && !shown(node));
  send([], { mode: 'bilingual' });
  assert.ok(shown(p(3)) && shown(node));
  assert.equal(blocks().length, 3);
  // Bilingüe con barra y fondo; solo español sin adornos, también al alternar.
  const css = () => { const c = dom.window.getComputedStyle(node); return [c.backgroundColor, c.paddingLeft]; };
  const marked = css();
  for (let i = 0; i < 5; i++) {
    send([], { mode: 'translation' });
    assert.notEqual(css()[0], marked[0]);
    assert.equal(css()[1], '0px');
    send([], { mode: 'bilingual' });
    assert.deepEqual(css(), marked);
  }
  assert.notEqual(css()[1], '0px');
  assert.equal(blocks().length, 3);
  assert.equal(p(3).nextElementSibling, node);
  // Texto distinto o fuera de rango: no se inserta.
  assert.deepEqual(send([{ n: 2, s: 'otro', k: 'translated', t: 'x' }, { n: 9, s: 'x', k: 'translated', t: 'x' }]).failed, [2, 9]);
  assert.equal(blocks().length, 3);
  // El sitio sustituye un nodo por otro igual: se vuelve a localizar.
  const copy = p(4).cloneNode(true); p(4).nextElementSibling.remove(); p(4).replaceWith(copy);
  assert.deepEqual(send([row(4)]).failed, []);
  assert.equal(copy.nextElementSibling.textContent, 'ES 4');
  // El original modificado pierde su traducción antigua.
  p(3).textContent = '変更';
  assert.deepEqual(send([row(3)]).failed, [3]);
  assert.ok(!p(3).nextElementSibling.hasAttribute('data-yomitranslate'));
  p(3).textContent = '同じ';
  // Pendiente elimina bloque y marca; el original queda idéntico.
  send([1, 2, 3, 4].map(n => row(n, 'pending', '')));
  body.removeAttribute('data-yomitranslate-mode');
  assert.equal(body.innerHTML, original);
  assert.equal(outside(), rest);
  // Recuento distinto y capítulo ajeno.
  body.append(Object.assign(doc.createElement('p'), { textContent: '追加' }));
  delete body.__yomitranslate;
  assert.equal(send([row(1)], { reset: true }).status, 'changed');
  assert.equal(blocks().length, 0);
  assert.equal(run(doc, new URL('https://kakuyomu.jp/works/12/episodes/35'), false, { total: 4, rows: [] }), null);
  assert.equal(run(doc, new URL('https://example.org/works/12/episodes/34'), false, { total: 4, rows: [] }), null);
  // Capítulo largo: 5000 párrafos en envíos de 200.
  body.innerHTML = Array.from({ length: 5000 }, (_, i) => `<p>本文${i % 50}</p>`).join('');
  const start = performance.now();
  for (let i = 0; i < 5000; i += 200) {
    const rows = Array.from({ length: 200 }, (_, j) => ({ n: i + j + 1, s: '本文' + (i + j) % 50, k: 'translated', t: 'T' + (i + j) }));
    assert.deepEqual(JSON.parse(run(doc, loc, false, { total: 5000, mode: 'bilingual', reset: i === 0, rows })), { status: 'ok', failed: [] });
  }
  const ps = body.querySelectorAll('p');
  assert.ok([...ps].every((el, i) => el.nextElementSibling.textContent === 'T' + i));
  assert.equal(blocks().length, 5000);
  console.log(`Integración en página correcta (5000 párrafos: ${Math.round(performance.now() - start)} ms en jsdom)`);
  dom.window.close();
}
test().catch(error => { console.error(error); process.exitCode = 1; });
