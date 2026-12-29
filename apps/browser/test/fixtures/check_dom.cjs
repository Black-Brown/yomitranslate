// Prueba sin red del mismo script que se empaqueta en Flutter.
const { readFileSync } = require('node:fs');
const { once } = require('node:events');
const { runInNewContext } = require('node:vm');
const assert = require('node:assert/strict');
const { JSDOM } = require(require.resolve('jsdom', { paths: [process.argv[2] || process.cwd()] }));

async function test() {
  const script = readFileSync('lib/features/adapters/kakuyomu/episode.js', 'utf8');
  const run = runInNewContext(script, { URL });
  const dom = new JSDOM(readFileSync('test/fixtures/kakuyomu.html', 'utf8'));
  const doc = dom.window.document;
  const loc = new URL('https://kakuyomu.jp/works/12/episodes/34?ref=test');
  assert.equal(run(doc, loc, false), null);
  await once(doc, 'DOMContentLoaded');
  const body = doc.querySelector('.js-episode-body');
  const before = doc.body.innerHTML;
  const data = JSON.parse(run(doc, loc, true));
  assert.equal(before, doc.body.innerHTML);
  assert.deepEqual([data.novelTitle, data.title, data.authorName], ['作品', '第一話', '作者']);
  assert.deepEqual(data.paragraphs.map(x => x.trim()).filter(Boolean),
    ['「雨だ！」', '夜\n空。', '同じ', '同じ']);
  assert.equal(run(doc, loc, false), loc.origin + loc.pathname);
  assert.equal(run(doc, new URL('https://kakuyomu.jp/works/12/episodes/35'), true), null);
  assert.equal(run(doc, new URL('https://example.org/works/12/episodes/34'), true), null);
  body.querySelector('p').textContent = '変更';
  assert.equal(JSON.parse(run(doc, loc, true)).paragraphs[0], '変更');
  body.innerHTML = '<p><br></p>';
  assert.equal(run(doc, loc, false), null);
  body.remove();
  assert.equal(run(doc, loc, true), null);
  dom.window.close();
  console.log('10 comprobaciones DOM correctas');
}
test().catch(error => { console.error(error); process.exitCode = 1; });
