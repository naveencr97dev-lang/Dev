// Folio's EPUB page script, added to every chapter. Talks to the app through messageHandlers.folio.
// Places are character offsets in the chapter's original text, so they don't move when the font or
// screen size changes.
(function () {
  if (window.Folio) return;

  var paged = false, ready = false, place = { offset: -1, fraction: 0 }, lastSent = '', timer = null, index = null;
  // Where we last put the page, and the screen size it was laid out for. The web view can reset the scroll
  // while it is still settling, and that must not be taken for the reader moving.
  var anchor = null, size = '';
  // While a chapter waits for the screen to reach its real size: where to go once it has.
  var waiting = null;

  function post(msg) {
    try { window.webkit.messageHandlers.folio.postMessage(msg); } catch (e) { (window.__log = window.__log || []).push(msg); }
  }

  function ensureViewport() {
    var m = document.querySelector('meta[name="viewport"]');
    if (!m) {
      m = document.createElement('meta');
      m.setAttribute('name', 'viewport');
      (document.head || document.documentElement).appendChild(m);
    }
    m.setAttribute('content', 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no');
  }

  // Before the first layout, so the page starts out at the width of the phone.
  ensureViewport();

  // MARK: Text offsets

  function skipped(node) {
    for (var p = node.parentNode; p && p !== document.body; p = p.parentNode) {
      var t = (p.nodeName || '').toLowerCase();
      if (t === 'script' || t === 'style' || (p.classList && (p.classList.contains('folio-next') || p.classList.contains('folio-gap')))) return true;
    }
    return false;
  }

  // Every text node in order, with its start offset in the joined text.
  function text() {
    if (index) return index;
    var nodes = [], starts = [], parts = [], pos = 0, n;
    var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
    while ((n = walker.nextNode())) {
      if (skipped(n)) continue;
      nodes.push(n); starts.push(pos); parts.push(n.data); pos += n.data.length;
    }
    index = { nodes: nodes, starts: starts, text: parts.join('') };
    return index;
  }

  function nodeAt(offset) {
    var idx = text(), lo = 0, hi = idx.nodes.length - 1;
    if (hi < 0) return null;
    while (lo < hi) {
      var mid = (lo + hi + 1) >> 1;
      if (idx.starts[mid] <= offset) lo = mid; else hi = mid - 1;
    }
    return { node: idx.nodes[lo], at: Math.min(Math.max(0, offset - idx.starts[lo]), idx.nodes[lo].data.length) };
  }

  function offsetOf(container, offset) {
    var idx = text();
    if (container.nodeType === 3) {
      var i = idx.nodes.indexOf(container);
      return i < 0 ? -1 : idx.starts[i] + offset;
    }
    // A position between elements: count the text before it.
    var r = document.createRange();
    r.setStart(container, offset);
    for (var k = 0; k < idx.nodes.length; k++) {
      if (r.comparePoint(idx.nodes[k], 0) >= 0) return idx.starts[k];
    }
    return idx.text.length;
  }

  // MARK: Highlights

  function wrap(start, end, cls, attrs) {
    var idx = text(), marks = [];
    for (var k = 0; k < idx.nodes.length; k++) {
      var ns = idx.starts[k], node = idx.nodes[k], len = node.data.length;
      if (ns + len <= start) continue;
      if (ns >= end) break;
      // White space between blocks has no box of its own; wrapping it can break tables and lists.
      if (!node.data.trim() && !/^(p|span|a|em|i|b|strong|h[1-6]|li|td|q|cite|mark)$/i.test(node.parentNode.nodeName)) continue;
      var a = Math.max(start, ns) - ns, b = Math.min(end, ns + len) - ns, mid = node;
      if (b <= a) continue;
      if (a > 0) mid = mid.splitText(a);
      if (b - a < mid.data.length) mid.splitText(b - a);
      var mark = document.createElement('mark');
      mark.className = cls;
      for (var key in attrs) mark.setAttribute(key, attrs[key]);
      mid.parentNode.insertBefore(mark, mid);
      mark.appendChild(mid);
      marks.push(mark);
    }
    index = null;
    return marks;
  }

  function unwrap(selector) {
    var marks = document.querySelectorAll(selector);
    for (var i = 0; i < marks.length; i++) {
      var m = marks[i], p = m.parentNode;
      while (m.firstChild) p.insertBefore(m.firstChild, m);
      p.removeChild(m);
      p.normalize();
    }
    if (marks.length) index = null;
  }

  // MARK: Layout and place

  function scroller() { return document.scrollingElement || document.documentElement; }
  // The size the text is laid out for. Not window.innerWidth: iOS can report 980 there for a moment, at any
  // time, while the layout stays the same, and a page turn worked out from that lands pages away.
  function viewWidth() { return scroller().clientWidth; }
  function viewHeight() { return scroller().clientHeight; }
  // The body is exactly one screen wide, and so is each column.
  function pageWidth() { return (paged && document.body.getBoundingClientRect().width) || viewWidth(); }
  function pageCount() { return paged ? Math.max(1, Math.round(scroller().scrollWidth / pageWidth())) : 1; }
  function page() { return paged ? Math.min(pageCount() - 1, Math.max(0, Math.round(window.scrollX / pageWidth()))) : 0; }
  function maxScroll() { return Math.max(0, scroller().scrollHeight - viewHeight()); }

  // Screens still to come in this chapter.
  function screensLeft() {
    if (paged) return pageCount() - 1 - page();
    return Math.max(0, Math.ceil((maxScroll() - window.scrollY - 8) / Math.max(1, viewHeight())));
  }

  function screenSize() { return viewWidth() + 'x' + viewHeight(); }

  // target: what was asked for, so a new layout can go there again rather than to where the old one ended up.
  function hold(offset, target) {
    anchor = { target: target || null, x: window.scrollX, y: window.scrollY, offset: offset, until: Date.now() + 3000, tries: 0 };
    // A reset doesn't always send a scroll event, so look again a few times.
    [100, 400, 1000, 2000].forEach(function (ms) { setTimeout(report, ms); });
  }

  // Puts the page back if something other than the reader moved it. Returns whether it did.
  function putBack() {
    if (!anchor || Date.now() >= anchor.until || anchor.tries > 30) return false;
    if (Math.abs(window.scrollX - anchor.x) + Math.abs(window.scrollY - anchor.y) <= 2) return false;
    anchor.tries++;
    anchor.until = Math.max(anchor.until, Date.now() + 1000);
    window.scrollTo(anchor.x, anchor.y);
    return true;
  }

  // Pads the last page to a full screen, so it can be scrolled to exactly.
  function layout() {
    size = screenSize();
    var end = document.getElementById('folio-end');
    if (end) end.parentNode.removeChild(end);
    if (!paged) return;
    var n = Math.max(1, Math.ceil((scroller().scrollWidth - 2) / pageWidth()));
    end = document.createElement('div');
    end.id = 'folio-end';
    end.style.left = (n * pageWidth() - 1) + 'px';
    document.body.appendChild(end);
  }

  function fraction() {
    if (paged) return pageCount() > 1 ? page() / (pageCount() - 1) : 1;
    return maxScroll() > 0 ? Math.min(1, Math.max(0, window.scrollY / maxScroll())) : 1;
  }

  // Offset of the first text on screen, or -1 if there is none (a picture page).
  function firstVisible() {
    var w = viewWidth(), h = viewHeight();
    for (var y = 6; y < h; y += 10) {
      for (var i = 0; i < 3; i++) {
        var x = [50, w / 2, w - 60][i];
        var r = document.caretRangeFromPoint(x, y);
        if (!r || r.startContainer.nodeType !== 3) continue;
        var box = lineStart(r.startContainer, r.startOffset);
        if (box) return box;
      }
    }
    return -1;
  }

  // The caret can land on text that is off screen when the point is empty; check, then move to the line's start.
  function lineStart(node, at) {
    var o = offsetOf(node, at);
    if (o < 0) return null;
    var here = rectAt(o);
    if (!here || here.bottom < 2 || here.top > viewHeight() || here.right < 0 || here.left > viewWidth()) return null;
    var best = o, limit = Math.max(0, o - 300);
    for (var k = o - 1; k >= limit; k--) {
      var q = rectAt(k);
      if (!q) continue;
      if (q.bottom <= here.top + 2 || q.left < 0 || q.top > here.bottom) break;
      best = k;
    }
    // 0 is a real place, so report it as such.
    return best === 0 ? 0.0001 : best;
  }

  function rectAt(offset) {
    var p = nodeAt(offset);
    if (!p) return null;
    var r = document.createRange();
    var at = Math.min(p.at, Math.max(0, p.node.data.length - 1));
    r.setStart(p.node, at);
    r.setEnd(p.node, Math.min(p.node.data.length, at + 1));
    var list = r.getClientRects();
    var box = list.length ? list[list.length - 1] : null;
    return box && (box.width || box.height) ? box : null;
  }

  function goPage(n) {
    window.scrollTo(Math.min(pageCount() - 1, Math.max(0, n)) * pageWidth(), 0);
  }

  function goBox(box, margin) {
    if (paged) goPage(Math.floor((box.left + window.scrollX + 1) / pageWidth()));
    else window.scrollTo(0, Math.max(0, box.top + window.scrollY - margin));
  }

  function goFraction(f) {
    if (paged) goPage(Math.round((pageCount() - 1) * f));
    else window.scrollTo(0, Math.round(maxScroll() * f));
  }

  function goOffset(offset) {
    // Skip text with no box, such as the line breaks between paragraphs.
    for (var k = 0; k < 400; k++) {
      var box = rectAt(offset + k);
      if (box) { goBox(box, 6); return true; }
    }
    return false;
  }

  function goPlace(p) {
    if (!(p.offset >= 0 && goOffset(p.offset))) goFraction(p.fraction || 0);
  }

  function report() {
    if (!ready) return;
    if (size !== screenSize()) { relayout(); return; }
    if (putBack()) return;
    if (anchor && Math.abs(window.scrollX - anchor.x) + Math.abs(window.scrollY - anchor.y) > 2) anchor = null;
    // Until the reader moves, keep the exact place asked for, so reopening never drifts.
    var o = anchor && anchor.offset >= 0 ? anchor.offset : firstVisible();
    place = { offset: o < 0 ? -1 : Math.floor(o), fraction: fraction() };
    var msg = { type: 'place', offset: place.offset, fraction: place.fraction, page: page(), pages: pageCount(), left: screensLeft() };
    var key = JSON.stringify(msg);
    if (key === lastSent) return;
    lastSent = key;
    post(msg);
  }

  // Goes to {offset, fraction} | {id} | {end: true}.
  function aim(t) {
    if (t.id) {
      var el = document.getElementById(t.id) || document.getElementsByName(t.id)[0];
      if (el) goBox(el.getClientRects()[0] || el.getBoundingClientRect(), 6); else goFraction(0);
    } else if (t.end) goFraction(1);
    else goPlace(t);
  }

  function relayout() {
    var keep = place, target = anchor && anchor.target;
    ready = false;
    layout();
    aim(target || keep);
    hold(target ? -1 : keep.offset, target);
    ready = true;
    if (target) { lastSent = ''; report(); return; }
    place = keep;
    lastSent = '';
    var msg = { type: 'place', offset: keep.offset, fraction: fraction(), page: page(), pages: pageCount(), left: screensLeft() };
    post(msg);
  }

  function setCSS(css) {
    var s = document.getElementById('folio-style');
    if (!s) {
      s = document.createElement('style');
      s.id = 'folio-style';
      (document.head || document.documentElement).appendChild(s);
    }
    s.textContent = css;
  }

  // Running text can be justified. Text the book centres or sets to the right keeps its place.
  function markText() {
    var all = document.body.querySelectorAll('p, li, dd, blockquote, div');
    for (var i = 0; i < all.length; i++) {
      var el = all[i], own = el.nodeName !== 'DIV' && el.nodeName !== 'div';
      for (var n = el.firstChild; n && !own; n = n.nextSibling) own = n.nodeType === 3 && !!n.data.trim();
      if (own && !/center|right|end/.test(getComputedStyle(el).textAlign)) el.classList.add('folio-text');
    }
  }

  function normalized(s) { return s.replace(/\s+/g, ' ').trim(); }

  window.Folio = {
    // First call on every chapter. target: {offset, fraction} | {id} | {end: true} | {match, matchFraction}
    // width, height: the size the page is about to have. A new page can start out at another size, with
    // other page numbers, so nothing is shown or reported before it fits. Posts 'opened' when it is ready.
    open: function (o) {
      ready = false;
      paged = o.paged;
      ensureViewport();
      markText();
      setCSS(o.css);
      if (o.tidy && window.FolioTidy && window.FolioTidy()) index = null;
      this.setNext(o.next || '');
      this.setHighlights(o.highlights || []);
      waiting = { target: o.target || {} };
      var self = this, began = Date.now();
      (function check() {
        var fits = !o.width || (Math.abs(viewWidth() - o.width) <= 1 && Math.abs(viewHeight() - o.height) <= 1);
        if (!fits && Date.now() - began < 2000) { setTimeout(check, 16); return; }
        var target = waiting.target;
        waiting = null;
        layout();
        post({ type: 'opened', load: o.load });
        self.go(target);
      })();
      return true;
    },

    go: function (t) {
      if (waiting) { waiting.target = t; return true; }
      ready = false;
      if (t.match) {
        // A search result keeps its own spot in the text from here on.
        var found = this.find(t.match, t.matchFraction || 0);
        hold(found < 0 ? -1 : found, null);
        if (found >= 0) place = { offset: found, fraction: fraction() };
      } else {
        if (!t.id && !t.end) t = { offset: t.offset === undefined || t.offset === null ? -1 : t.offset, fraction: t.fraction || 0 };
        aim(t);
        hold(t.offset >= 0 ? t.offset : -1, t.id || t.end ? t : null);
      }
      ready = true;
      lastSent = '';
      report();
      return true;
    },

    setStyle: function (css, isPaged) {
      ready = false;
      paged = isPaged;
      setCSS(css);
      if (waiting) return true;
      relayout();
      return true;
    },

    // Turns one screen. Returns false at the start or end of the chapter.
    turn: function (dir) {
      if (waiting) return true;
      if (size !== screenSize()) relayout();
      putBack();
      if (paged) {
        var n = page() + dir;
        if (n < 0 || n >= pageCount()) return false;
        goPage(n);
      } else {
        if (dir > 0 && window.scrollY >= maxScroll() - 2) return false;
        if (dir < 0 && window.scrollY <= 2) return false;
        window.scrollBy(0, dir * (viewHeight() - 40));
      }
      hold(-1);
      report();
      return true;
    },

    // For tests: what the page thinks is going on.
    state: function () {
      return JSON.stringify({ x: window.scrollX, y: window.scrollY, size: size, now: screenSize(), paged: paged, page: page(), pages: pageCount(),
        width: scroller().scrollWidth, place: place, anchor: anchor, left: anchor ? anchor.until - Date.now() : 0 });
    },

    // Whether the text at an offset is on screen.
    shows: function (offset) {
      var b = rectAt(offset);
      return !!b && b.right > 0 && b.left < viewWidth() && b.bottom > 0 && b.top < viewHeight();
    },

    selection: function () {
      var sel = window.getSelection();
      if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return null;
      var r = sel.getRangeAt(0);
      var s = offsetOf(r.startContainer, r.startOffset), e = offsetOf(r.endContainer, r.endOffset);
      if (s < 0 || e <= s) return null;
      var raw = text().text.slice(s, e);
      s += raw.length - raw.replace(/^\s+/, '').length;
      e -= raw.length - raw.replace(/\s+$/, '').length;
      if (e <= s) return null;
      // sel.toString() keeps the breaks between paragraphs.
      return { start: s, end: e, text: normalized(sel.toString()) };
    },

    clearSelection: function () { var s = window.getSelection(); if (s) s.removeAllRanges(); return true; },

    // list: [{id, start, end, color, note}]. Replaces every highlight on the page.
    setHighlights: function (list) {
      unwrap('mark.folio-hl');
      for (var i = 0; i < list.length; i++) {
        wrap(list[i].start, list[i].end, 'folio-hl folio-' + list[i].color, { 'data-id': list[i].id });
      }
      return document.querySelectorAll('mark.folio-hl').length;
    },

    // Goes to the match nearest to a fraction of the chapter's text and marks it for a moment. Returns its offset, or -1.
    find: function (match, near) {
      unwrap('mark.folio-find');
      var t = text().text;
      var words = match.trim().split(/\s+/).map(function (w) { return w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); });
      if (!words[0]) return -1;
      var re = new RegExp(words.join('\\s*'), 'g'), m, best = null, gap = 2;
      while ((m = re.exec(t))) {
        var d = Math.abs(m.index / Math.max(1, t.length) - near);
        if (d < gap) { gap = d; best = m; }
        if (re.lastIndex === m.index) re.lastIndex++;
      }
      if (!best) { goFraction(near); return -1; }
      wrap(best.index, best.index + best[0].length, 'folio-find', {});
      var box = rectAt(best.index);
      if (box) goBox(box, viewHeight() / 3);
      setTimeout(function () { unwrap('mark.folio-find'); }, 2500);
      return best.index;
    },

    setNext: function (label) {
      var old = document.querySelector('.folio-next');
      if (old) old.parentNode.removeChild(old);
      if (!label) return;
      var div = document.createElement('div'), b = document.createElement('button');
      div.className = 'folio-next';
      b.textContent = label;
      div.appendChild(b);
      document.body.appendChild(div);
      index = null;
    }
  };

  window.addEventListener('scroll', function () {
    clearTimeout(timer);
    timer = setTimeout(report, anchor && Date.now() < anchor.until ? 50 : 200);
  }, { passive: true });

  // From here on, movement is the reader's own.
  ['touchstart', 'wheel', 'keydown'].forEach(function (name) {
    window.addEventListener(name, function () { if (anchor) anchor.until = 0; }, { passive: true, capture: true });
  });

  var resizeTimer = null;
  window.addEventListener('resize', function () {
    if (!ready) return;
    clearTimeout(timer);
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function () { if (size !== screenSize()) relayout(); else report(); }, 60);
  });

  // Pictures and fonts that finish loading late can move the text.
  document.addEventListener('load', function (ev) {
    if (ready && /^(img|image)$/i.test(ev.target.nodeName || '')) { clearTimeout(resizeTimer); resizeTimer = setTimeout(relayout, 60); }
  }, true);
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { if (ready) relayout(); });

  document.addEventListener('click', function (ev) {
    for (var t = ev.target; t && t !== document.body && t.nodeType === 1; t = t.parentNode) {
      if (t.nodeName.toLowerCase() === 'a' && t.getAttribute('href')) return;
      if (t.classList.contains('folio-next')) { post({ type: 'next' }); return; }
      if (t.classList.contains('folio-hl')) { post({ type: 'highlight', id: t.getAttribute('data-id') }); return; }
    }
    var s = window.getSelection();
    if (s && !s.isCollapsed) return;
    post({ type: 'tap', x: ev.clientX / viewWidth() });
  });

  document.addEventListener('selectionchange', function () {
    var s = window.getSelection();
    post({ type: 'selection', active: !!(s && !s.isCollapsed) });
  });
})();
