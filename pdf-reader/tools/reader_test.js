// Runs Resources/reader.js in Chromium against a long chapter. From pdf-reader/:
//   D=$(mktemp -d); FOLIO_CSS_DIR=$D swift test --filter CSSTests && node tools/reader_test.js $D
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path'), assert = require('assert');
const css = n => fs.readFileSync(path.join(process.argv[2], n + '.css'), 'utf8');
const js = fs.readFileSync(path.join(__dirname, '../Resources/reader.js'), 'utf8');

const words = 'the quick brown fox jumps over a lazy dog while seven wizards quietly boil green jam'.split(' ');
let n = 0;
const para = k => '<p>' + Array.from({ length: 60 }, () => words[(n++ * 7) % words.length]).join(' ') + ` marker${k}. <i>It was</i> <b>caf\u00e9 ${k}</b>.</p>`;
const html = `<html><head><title>t</title><style>p{color:red;margin:1em 0}</style></head><body>
<h1>Chapter</h1>${Array.from({ length: 40 }, (_, k) => para(k)).join('\n')}<h2 id="mid">Middle</h2>
<img src="data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='900' height='2000'><rect width='900' height='2000'/></svg>">
${Array.from({ length: 40 }, (_, k) => para(k + 40)).join('')}</body></html>`;

(async () => {
  const browser = await chromium.launch();
  let checks = 0;
  const ok = (c, m) => { assert(c, m); checks++; };
  for (const mode of ['paged', 'scroll']) {
    const page = await browser.newPage({ viewport: { width: 402, height: 740 } });
    await page.setContent(html);
    await page.evaluate(js);
    const go = (target, style = mode, extra = {}) => page.evaluate(a => window.Folio.open(a), { css: css(style), paged: mode === 'paged', next: 'Next: B', target, ...extra });
    const place = () => page.evaluate(() => window.__log.filter(m => m.type === 'place').pop());
    const visible = k => page.evaluate(k => {
      const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); let t;
      while ((t = w.nextNode())) { const i = t.data.indexOf('marker' + k + '.'); if (i < 0) continue;
        const r = document.createRange(); r.setStart(t, i); r.setEnd(t, i + 6); const b = r.getBoundingClientRect();
        return b.left >= 0 && b.right <= innerWidth + 1 && b.top >= -1 && b.bottom <= innerHeight + 1; }
      return false; }, k);

    await go({});
    let p = await place();
    ok(p.fraction === 0 && p.offset >= 0 && p.offset < 12, mode + ' starts at the top ' + JSON.stringify(p));

    // Every screen, forward to the end: each step moves, and the last one is the real end.
    let steps = 0, last = -1;
    while (await page.evaluate(() => window.Folio.turn(1))) {
      p = await place(); ok(p.offset === -1 || p.offset > last, `${mode} step ${steps} moves on: ${last} -> ${p.offset}`);
      if (p.offset >= 0) last = p.offset; steps++; assert(steps < 300);
      if (mode === 'paged') ok(await page.evaluate(() => scrollX % innerWidth === 0), 'lands exactly on a page');
    }
    ok(await visible(79), mode + ' last screen shows the last text');
    ok((await place()).fraction === 1, 'end is 100%');
    if (mode === 'paged') ok(p.pages === steps + 1, 'page count ' + p.pages + ' vs ' + steps);

    // Text never leaks past the side margins.
    // Exact place: reopening is stable, and survives a font change, rotation and mode change.
    for (const f of [0.13, 0.42, 0.77]) {
      await go({ fraction: f }); const a = await place();
      await go({ offset: a.offset, fraction: a.fraction }); const b = await place();
      await go({ offset: b.offset, fraction: b.fraction }); const c = await place();
      ok(Math.abs(a.offset - b.offset) < 60 && b.offset === c.offset, `${mode} reopen drift ${a.offset} ${b.offset} ${c.offset}`);
    }
    const target = await page.evaluate(() => document.body.innerText.length && (() => { const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); let t, o = 0; while ((t = w.nextNode())) { const i = t.data.indexOf('marker55.'); if (i >= 0) return o + i; o += t.data.length; } })());
    await go({ offset: target }); ok(await visible(55), mode + ' offset target');
    await page.evaluate(([c, m]) => window.Folio.setStyle(c, m), [css(mode === 'paged' ? 'big' : 'paged'), true]); ok(await visible(55), mode + ' kept after a style change');
    await page.evaluate(([c, m]) => window.Folio.setStyle(c, m), [css(mode), mode === 'paged']); ok(await visible(55), mode + ' kept after changing back');
    for (const v of [{ width: 874, height: 360 }, { width: 402, height: 740 }]) {
      await page.setViewportSize(v); await page.waitForTimeout(400); ok(await visible(55), mode + ' kept after rotation');
    }

    // The web view resets the scroll while settling: the place holds. The reader scrolls: it follows.
    await go({ offset: target }); await page.evaluate(() => window.scrollTo(0, 0)); await page.waitForTimeout(600);
    ok(await visible(55) && (await place()).offset === target, mode + ' kept after a stray scroll');
    await page.evaluate(() => { window.dispatchEvent(new Event('touchstart')); window.scrollTo(0, 0); }); await page.waitForTimeout(400);
    ok((await place()).offset < 12, mode + ' follows the reader');

    // The same reset just before a page turn: it still goes one page back, not to the chapter before.
    await go({ end: true });
    const end = await page.evaluate(() => [scrollX, scrollY]);
    ok(await page.evaluate(() => { window.scrollTo(0, 0); return window.Folio.turn(-1); }), mode + ' can turn back after a reset');
    const back = await page.evaluate(() => [scrollX, scrollY]);
    ok(mode === 'paged' ? end[0] - back[0] === 402 : end[1] - back[1] === 700, mode + ' one page back ' + end + ' ' + back);

    await go({ id: 'mid' });
    ok(await page.evaluate(() => { const b = document.getElementById('mid').getBoundingClientRect(); return b.left >= 0 && b.left < innerWidth && b.top >= 0 && b.top < innerHeight; }), mode + ' link target');
    await go({ end: true }); ok(await visible(79), mode + ' open at the end');

    // Select, highlight, reload: the same words are marked; offsets do not change when marks are added.
    await go({ offset: target });
    const sel = await page.evaluate(() => { const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); let t;
      while ((t = w.nextNode())) { const i = t.data.indexOf('marker55.'); if (i >= 0) { const r = document.createRange(); r.setStart(t, i); const next = t.parentNode.nextElementSibling; r.setEnd(next.firstChild, 9); getSelection().addRange(r); return window.Folio.selection(); } } });
    ok(sel.start === target && /^marker55\. It was caf\u00e9 55\./.test(sel.text), 'selection ' + JSON.stringify(sel));
    const hl = [{ id: 'A', start: sel.start, end: sel.end, color: 'yellow' }];
    await go({ offset: target }, mode, { highlights: hl });
    const marked = () => page.evaluate(() => [...document.querySelectorAll('mark.folio-hl')].map(m => m.textContent).join('').replace(/\s+/g, ' '));
    const first = await marked(); ok(first.startsWith('marker55. It was caf'), 'marked: ' + first);
    await page.evaluate(h => window.Folio.setHighlights(h), hl); ok(await marked() === first, 'redraw is stable');
    await page.evaluate(() => getSelection().removeAllRanges());
    await page.evaluate(() => document.querySelector('mark.folio-hl').click());
    ok(await page.evaluate(() => window.__log.pop().type === 'highlight'), 'tap on a highlight');
    await page.evaluate(() => window.Folio.setHighlights([])); ok(await marked() === '', 'cleared');

    // Search finds the right one of many.
    await page.evaluate(() => window.Folio.go({ match: 'caf\u00e9 5', matchFraction: 0.05 }));
    ok(await visible(5), mode + ' search near the start');
    await page.evaluate(() => window.Folio.go({ match: 'caf\u00e9', matchFraction: 0.995 }));
    ok(await visible(79), mode + ' search near the end');
    if (process.argv[3]) { await go({ offset: target }, mode, { highlights: hl }); await page.screenshot({ path: `${process.argv[3]}/${mode}.png` }); }
    await page.close();
  }
  // A phone lays a page out 980 wide until told otherwise. The place must survive that.
  for (const mode of ['paged', 'scroll']) {
    const context = await browser.newContext({ viewport: { width: 402, height: 740 }, isMobile: true, hasTouch: true });
    const page = await context.newPage();
    await page.setContent(html); await page.evaluate(js);
    await page.evaluate(a => window.Folio.open(a), { css: css(mode), paged: mode === 'paged', target: { offset: 9000 } });
    await page.waitForTimeout(700);
    ok(await page.evaluate(() => innerWidth === 402 && window.Folio.shows(9000) && window.__log.filter(m => m.type === 'place').pop().offset === 9000), mode + ' phone viewport');
    await context.close();
  }
  // The page is resized while a chapter opens: the end, a link and a search result stay the target.
  for (const mode of ['paged', 'scroll']) {
    for (const [name, target, there] of [
      ['end', { end: true }, () => window.Folio.turn(1) === false],
      ['link', { id: 'mid' }, () => { const b = document.getElementById('mid').getBoundingClientRect(); return b.left >= 0 && b.left < innerWidth && b.top >= 0 && b.top < innerHeight; }],
      ['search', { match: 'marker55.', matchFraction: 0.7 }, () => window.Folio.shows(document.body.textContent.indexOf('marker55.'))]]) {
      const page = await browser.newPage({ viewport: { width: 980, height: 1700 } });
      await page.setContent(html.replace('<body>\n', '<body>')); await page.evaluate(js);
      await page.evaluate(a => window.Folio.open(a), { css: css(mode), paged: mode === 'paged', target });
      await page.setViewportSize({ width: 402, height: 740 }); await page.waitForTimeout(500);
      ok(await page.evaluate(there), `${mode} ${name} kept when resized while opening`);
      await page.close();
    }
  }
  // Told the size to expect, nothing is reported before the page has it, and a turn right after is one page.
  {
    const page = await browser.newPage({ viewport: { width: 980, height: 1700 } });
    await page.setContent(html); await page.evaluate(js);
    const log = () => page.evaluate(() => (window.__log || []).filter(m => m.type === 'place' || m.type === 'opened'));
    await page.evaluate(a => window.Folio.open(a), { css: css('paged'), paged: true, target: {}, load: 7, width: 402, height: 740 });
    ok(await page.evaluate(() => window.Folio.turn(-1)), 'a turn while opening does not leave the chapter');
    await page.evaluate(() => window.Folio.go({ end: true }));
    await page.waitForTimeout(300);
    ok((await log()).length === 0, 'silent at the wrong size');
    await page.setViewportSize({ width: 402, height: 740 }); await page.waitForTimeout(500);
    const l = await log(), first = l[1];
    ok(l[0].type === 'opened' && l[0].load === 7, 'opened comes first');
    ok(first.pages > 10 && first.page === first.pages - 1 && l.every(m => m.type === 'opened' || m.pages === first.pages), 'the first report is final: ' + JSON.stringify(l));
    ok(await page.evaluate(() => window.Folio.turn(-1)) && (await log()).pop().page === first.page - 1, 'turns back one page');
    await page.close();
    // A size that never comes doesn't leave the chapter blank.
    const odd = await browser.newPage({ viewport: { width: 402, height: 740 } });
    await odd.setContent(html); await odd.evaluate(js);
    await odd.evaluate(a => window.Folio.open(a), { css: css('paged'), paged: true, target: {}, width: 500, height: 740 });
    await odd.waitForTimeout(2300);
    ok(await odd.evaluate(() => window.__log.some(m => m.type === 'opened') && window.__log.some(m => m.type === 'place')), 'opens anyway after two seconds');
    await odd.close();
  }
  // iOS can claim the window is 980 wide for a moment while the layout stays the same. Pages must not care.
  for (const mode of ['paged', 'scroll']) {
    const page = await browser.newPage({ viewport: { width: 440, height: 956 } });
    await page.setContent(html); await page.evaluate(js);
    await page.evaluate(a => window.Folio.open(a), { css: css(mode), paged: mode === 'paged', target: {}, width: 440, height: 956 });
    const lie = on => page.evaluate(on => {
      Object.defineProperty(window, 'innerWidth', { configurable: true, get: () => on ? 980 : 440 });
      Object.defineProperty(window, 'innerHeight', { configurable: true, get: () => on ? 2129 : 956 });
      window.dispatchEvent(new Event('resize'));
    }, on);
    const at = () => page.evaluate(() => { const s = JSON.parse(Folio.state()); return { x: s.x, y: s.y, page: s.page, pages: s.pages }; });
    for (const dir of [1, -1]) {
      for (let i = 0; i < 8; i++) {
        const before = await at();
        await lie(i % 2 === 0);
        if (i % 3 === 0) await page.waitForTimeout(150);
        ok(await page.evaluate(d => window.Folio.turn(d), dir), 'turns');
        const after = await at();
        if (mode === 'paged') ok(after.page === before.page + dir && after.pages === before.pages && after.x === after.page * 440, `odd width, turn ${i}: ${JSON.stringify([before, after])}`);
        else ok(Math.abs(after.y - before.y - dir * 916) <= 1, `odd height, turn ${i}: ${JSON.stringify([before, after])}`);
        await page.waitForTimeout(i % 4 === 0 ? 120 : 0);
        ok(JSON.stringify(await at()) === JSON.stringify(after), 'and stays');
      }
    }
    await page.close();
  }
  // A chapter with one short line, and an empty one.
  for (const body of ['<p>Short.</p>', '']) {
    const page = await browser.newPage({ viewport: { width: 402, height: 740 } });
    await page.setContent('<html><body>' + body + '</body></html>'); await page.evaluate(js);
    await page.evaluate(a => window.Folio.open(a), { css: css('paged'), paged: true, target: {} });
    const p = await page.evaluate(() => window.__log.pop());
    ok(p.pages === 1 && p.fraction === 1, 'tiny chapter ' + JSON.stringify(p));
    ok(!(await page.evaluate(() => window.Folio.turn(1))) && !(await page.evaluate(() => window.Folio.turn(-1))), 'tiny chapter has no more pages');
  }
  await browser.close();
  console.log(`reader.js OK (${checks} checks)`);
})().catch(e => { console.error(e.message); process.exit(1); });
