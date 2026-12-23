// Checks Resources/tidy.js in Chromium. From pdf-reader/: node tools/tidy_test.js <css folder> [screenshot folder]
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path'), assert = require('assert');
const read = f => fs.readFileSync(path.join(__dirname, '../Resources', f), 'utf8');
const css = fs.readFileSync(path.join(process.argv[2], 'paged.css'), 'utf8');

// Laid out like a real conversion: one paragraph per printed line.
const L = `The lamp was lit before the storm came in, and the old
keeper sat watching the water. He had seen worse nights, but
not many, and never with a visitor in the house. She was a well-known
writer of sea stories, and she asked questions.
<b>Rule #1</b>
The Turn ing Light
When you keep a light, imagine a great turning
wheel above you. When you're awake, the
wheel is yours. When the other keeper is watching,
it belongs to him or her. If you turn it brightly
enough, the ships will be guided past the rocks without you
ever having said a word about yourself. The longer you
keep it turning over the water, the more interesting he
03 (011-20C) part one 1/02/99 7:45 PM Page 12
or she finds you.
03 (011-20C) part one 1/02/99 7:45 PM Page 13
\u2606 <i>2</i> How to Never Need
to Wonder, \u201CWhat Do
I Light Next?\u201D
Moments arise, of course, when even keepers extraordi-
naire run out of oil. Some lamps leave slim pick-
ings even for masters of the trade, and a well-
known trick is to borrow. I met the famous captain
Jonah Reed that way.
The turning light never failed again.`.split('\n');
const page1 = sep => `<html><head><style>p{margin:0;text-indent:2em}</style></head><body>${L.map(l => `<p>${l}</p>`).join(sep)}</body></html>`;

(async () => {
  const browser = await chromium.launch();
  let checks = 0;
  const ok = (c, m) => { assert(c, m); checks++; };
  const load = async (html, tidy, extra = {}) => {
    const page = await browser.newPage({ viewport: { width: 402, height: 740 }, deviceScaleFactor: 2 });
    await page.setContent(html); await page.evaluate(read('tidy.js')); await page.evaluate(read('reader.js'));
    await page.evaluate(a => window.Folio.open(a), { css, paged: true, tidy, target: {}, ...extra });
    return page;
  };
  // Visible text, one line per block, read the way copying does.
  const seen = page => page.evaluate(() => [...document.querySelectorAll('.folio-p, p')]
    .filter(e => !e.closest('.folio-gone') && (e.classList.contains('folio-p') || !e.closest('.folio-p')))
    .map(e => { getSelection().selectAllChildren(e); return getSelection().toString().replace(/\s+/g, ' ').trim(); }).filter(Boolean));

  for (const sep of ['\n', '']) {
    const page = await load(page1(sep), true), got = await seen(page), name = sep ? 'spaced: ' : 'unspaced: ';
    const want = [
      'The lamp was lit before the storm came in, and the old keeper sat watching the water. He had seen worse nights, but not many, and never with a visitor in the house. She was a well-known writer of sea stories, and she asked questions.',
      'Rule #1', 'The Turning Light',
      "When you keep a light, imagine a great turning wheel above you. When you're awake, the wheel is yours. When the other keeper is watching, it belongs to him or her. If you turn it brightly enough, the ships will be guided past the rocks without you ever having said a word about yourself. The longer you keep it turning over the water, the more interesting he or she finds you.",
      '\u2606 2 How to Never Need to Wonder, \u201CWhat Do I Light Next?\u201D',
      'Moments arise, of course, when even keepers extraordinaire run out of oil. Some lamps leave slim pickings even for masters of the trade, and a well-known trick is to borrow. I met the famous captain Jonah Reed that way.',
      'The turning light never failed again.'];
    if (JSON.stringify(got) !== JSON.stringify(want)) console.log(got);
    want.forEach((w, i) => ok(got[i] === w, `${name}${i}: ${got[i]}`));
    ok(got.length === want.length, name + 'nothing extra');

    // Places and highlights made before the repair point to the same words after it, and the other way round.
    const raw = await load(page1(sep), false);
    ok((await seen(raw)).length === L.length, name + 'off leaves the page alone');
    const pick = p => p.evaluate(() => { const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); let a, b, t;
      while ((t = w.nextNode())) { if (t.data.includes('the more interesting')) a = t; if (t.data.includes('or she finds')) b = t; }
      const r = document.createRange(); r.setStart(a, a.data.indexOf('interesting')); r.setEnd(b, b.data.indexOf('finds') + 5);
      getSelection().removeAllRanges(); getSelection().addRange(r); return window.Folio.selection(); });
    const x = await pick(raw), y = await pick(page);
    ok(x.start === y.start && x.end === y.end, name + `same offsets ${x.start}-${x.end} ${y.start}-${y.end}`);
    ok(y.text === 'interesting he or she finds', name + 'quote has no header: ' + y.text);
    const marked = await load(page1(sep), true, { highlights: [{ id: 'A', start: x.start, end: x.end, color: 'yellow' }], target: { offset: x.start } });
    ok(await marked.evaluate(o => window.Folio.shows(o), x.start), name + 'place kept');
    ok(await marked.evaluate(() => [...document.querySelectorAll('mark.folio-hl')].map(m => m.innerText).join('').replace(/\s+/g, ' ').includes('interesting he')), name + 'highlight kept');
    if (process.argv[3] && sep) { await raw.screenshot({ path: process.argv[3] + '/tidy-before.png' }); await marked.screenshot({ path: process.argv[3] + '/tidy-after.png' }); }
    await Promise.all([page.close(), raw.close(), marked.close()]);
  }

  // Sound books must not change at all.
  const prose = Array.from({ length: 30 }, (_, i) => `<p>Paragraph ${i} is a sound one that ends as it should, with a full stop. It says ${'something more '.repeat(i % 7)}and stops.</p>`);
  const talk = Array.from({ length: 30 }, (_, i) => `<p>\u201C${['Yes', 'No, I think not', 'Who goes there', 'It was late when we came'][i % 4]}${'.?!'[i % 3]}\u201D</p>`);
  const verse = Array.from({ length: 24 }, (_, i) => `<p>${['The sea was calm', 'And all the ships', 'Lay still at night', 'Beneath the moon'][i % 4]}</p>`);
  const list = Array.from({ length: 20 }, (_, i) => `<p><b>Rule #${i + 1}</b></p><p>Always do thing number ${i} before the others, whatever happens.</p>`);
  for (const [name, ps] of Object.entries({ prose, talk, verse, list })) {
    const page = await load(`<html><body>${ps.join('\n')}</body></html>`, true);
    ok(await page.evaluate(() => !document.querySelector('.folio-p, .folio-gone')), name + ' is left alone');
    await page.close();
  }

  // Page numbers and running titles go; numbered headings stay.
  const body = [];
  for (let i = 0; i < 6; i++) {
    for (let k = 0; k < 5; k++) body.push('the wind went round to the north and blew without', 'any rest until the glass began to rise again, and');
    body.push(i % 2 ? `${40 + i} The Long Watch` : `The Long Watch ${40 + i}`, `Technique #${i + 1}`, `${40 + i}`);
  }
  const page = await load(`<html><body>${body.map(b => `<p>${b}</p>`).join('\n')}</body></html>`, true), text = (await seen(page)).join('|');
  ok(!/Long Watch|\b4\d\b/.test(text), 'running titles and page numbers are gone: ' + text.slice(0, 200));
  ok([1, 2, 3, 4, 5, 6].every(i => text.includes('Technique #' + i)), 'numbered headings stay');

  // A whole book in one chapter stays quick.
  const big = Array.from({ length: 12000 }, (_, i) => `<p>${L[i % L.length]}</p>`).join('\n');
  const slow = await browser.newPage({ viewport: { width: 402, height: 740 } });
  await slow.setContent(`<html><body>${big}</body></html>`); await slow.evaluate(read('tidy.js'));
  const ms = await slow.evaluate(() => { const t = performance.now(); window.FolioTidy(); return Math.round(performance.now() - t); });
  ok(ms < 3000, `12,000 lines took ${ms} ms`);
  await browser.close();
  console.log(`tidy.js OK (${checks} checks, 12,000 lines in ${ms} ms)`);
})().catch(e => { console.error('FAILED', e.message); process.exit(1); });
