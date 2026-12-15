// Recall EPUB reader script. Injected into every chapter page by the app's WKWebView.
// Talks to Swift through window.webkit.messageHandlers.recall (posts {type, ...}).
(function () {
  if (window.Recall) return;

  function post(msg) {
    try { window.webkit.messageHandlers.recall.postMessage(msg); } catch (e) { (window.__recallLog = window.__recallLog || []).push(msg); }
  }

  function ensureViewport() {
    var head = document.head || document.getElementsByTagName('head')[0];
    if (!head) return;
    var m = document.querySelector('meta[name="viewport"]');
    if (!m) { m = document.createElement('meta'); m.setAttribute('name', 'viewport'); head.appendChild(m); }
    m.setAttribute('content', 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no');
  }

  // Every visible text node in order, with its start offset in the joined text.
  function textIndex() {
    var nodes = [], starts = [], parts = [], pos = 0;
    var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
      acceptNode: function (n) {
        var p = n.parentNode;
        while (p && p !== document.body) {
          var t = (p.nodeName || '').toLowerCase();
          if (t === 'script' || t === 'style' || (p.classList && p.classList.contains('recall-next'))) return NodeFilter.FILTER_REJECT;
          p = p.parentNode;
        }
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var n;
    while ((n = walker.nextNode())) { nodes.push(n); starts.push(pos); parts.push(n.data); pos += n.data.length; }
    return { nodes: nodes, starts: starts, text: parts.join('') };
  }

  // Offset in the joined text of a DOM position (container, offset).
  function offsetOf(idx, container, offset) {
    if (container.nodeType === 3) {
      var i = idx.nodes.indexOf(container);
      return i < 0 ? -1 : idx.starts[i] + offset;
    }
    // Element position: the first text node at or after that child.
    var target = container.childNodes[offset] || null;
    for (var k = 0; k < idx.nodes.length; k++) {
      var node = idx.nodes[k];
      if (target) {
        if (target === node || (target.compareDocumentPosition(node) & (Node.DOCUMENT_POSITION_FOLLOWING | Node.DOCUMENT_POSITION_CONTAINED_BY))) return idx.starts[k];
      } else if (!(container.contains(node)) && (container.compareDocumentPosition(node) & Node.DOCUMENT_POSITION_FOLLOWING)) {
        return idx.starts[k];
      }
    }
    return idx.text.length;
  }

  function nthIndex(hay, needle, n, ci) {
    if (!needle) return -1;
    var h = ci ? hay.toLowerCase() : hay, q = ci ? needle.toLowerCase() : needle;
    var at = -1, from = 0;
    for (var i = 0; i <= n; i++) {
      at = h.indexOf(q, from);
      if (at < 0) return -1;
      from = at + q.length;
    }
    return at;
  }

  function countBefore(hay, needle, end) {
    var c = 0, from = 0, at;
    while ((at = hay.indexOf(needle, from)) >= 0 && at < end) { c++; from = at + needle.length; }
    return c;
  }

  // Wraps [start, end) of the joined text in <mark> elements; returns them.
  function wrap(start, end, cls, attrs) {
    var idx = textIndex(), marks = [];
    for (var k = 0; k < idx.nodes.length; k++) {
      var ns = idx.starts[k], node = idx.nodes[k], len = node.data.length;
      if (ns + len <= start || ns >= end) continue;
      var a = Math.max(start, ns) - ns, b = Math.min(end, ns + len) - ns;
      if (b <= a) continue;
      var mid = node;
      if (a > 0) mid = mid.splitText(a);
      if (b - a < mid.data.length) mid.splitText(b - a);
      var mark = document.createElement('mark');
      mark.className = cls;
      for (var key in attrs) mark.setAttribute(key, attrs[key]);
      mid.parentNode.insertBefore(mark, mid);
      mark.appendChild(mid);
      marks.push(mark);
    }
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
  }

  function maxScroll() {
    var el = document.scrollingElement || document.documentElement;
    return Math.max(0, el.scrollHeight - window.innerHeight);
  }

  var lastSent = -1, timer = null;
  function sendProgress() {
    var f = maxScroll() > 0 ? Math.min(1, Math.max(0, window.scrollY / maxScroll())) : 1;
    if (Math.abs(f - lastSent) < 0.002) return;
    lastSent = f;
    post({ type: 'progress', value: f });
  }

  window.Recall = {
    setStyle: function (css) {
      ensureViewport();
      var s = document.getElementById('recall-style');
      if (!s) {
        s = document.createElement('style');
        s.id = 'recall-style';
        (document.head || document.documentElement).appendChild(s);
      }
      s.textContent = css;
    },

    progress: function () { return maxScroll() > 0 ? window.scrollY / maxScroll() : 1; },

    scrollToFraction: function (f) { window.scrollTo(0, Math.round(maxScroll() * f)); sendProgress(); },

    scrollToId: function (id) {
      var el = document.getElementById(id) || document.getElementsByName(id)[0];
      if (el) { el.scrollIntoView(); window.scrollBy(0, -16); }
      sendProgress();
    },

    // The selected text and which match of it this is, or null.
    selection: function () {
      var sel = window.getSelection();
      if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return null;
      var r = sel.getRangeAt(0), idx = textIndex();
      var s = offsetOf(idx, r.startContainer, r.startOffset), e = offsetOf(idx, r.endContainer, r.endOffset);
      if (s < 0 || e <= s) return null;
      var text = idx.text.slice(s, e);
      if (!text.trim()) return null;
      return { text: text, occurrence: countBefore(idx.text, text, s) };
    },

    clearSelection: function () { var s = window.getSelection(); if (s) s.removeAllRanges(); },

    // list: [{id, text, occurrence, color}]. Replaces all highlights on the page.
    setHighlights: function (list) {
      unwrap('mark.recall-hl');
      var found = 0;
      for (var i = 0; i < list.length; i++) {
        var h = list[i], idx = textIndex();
        var at = nthIndex(idx.text, h.text, h.occurrence, false);
        if (at < 0) at = nthIndex(idx.text, h.text, 0, false);
        if (at < 0) continue;
        wrap(at, at + h.text.length, 'recall-hl recall-' + h.color, { 'data-id': h.id });
        found++;
      }
      return found;
    },

    // Scrolls to the nth case-insensitive match of text and flashes it. Returns true if found.
    find: function (text, occurrence) {
      unwrap('mark.recall-find');
      var idx = textIndex();
      var at = nthIndex(idx.text, text, occurrence, true);
      if (at < 0) at = nthIndex(idx.text, text, 0, true);
      if (at < 0) return false;
      var marks = wrap(at, at + text.length, 'recall-find', {});
      if (marks.length) {
        marks[0].scrollIntoView({ block: 'center' });
        setTimeout(function () { unwrap('mark.recall-find'); }, 2500);
      }
      sendProgress();
      return true;
    },

    // Adds a "next chapter" button at the end of the page (label empty = last chapter).
    setNext: function (label) {
      var old = document.querySelector('.recall-next');
      if (old) old.parentNode.removeChild(old);
      if (!label) return;
      var div = document.createElement('div');
      div.className = 'recall-next';
      var b = document.createElement('button');
      b.textContent = label;
      b.addEventListener('click', function (ev) { ev.preventDefault(); post({ type: 'next' }); });
      div.appendChild(b);
      document.body.appendChild(div);
    }
  };

  window.addEventListener('scroll', function () {
    if (timer) return;
    timer = setTimeout(function () { timer = null; sendProgress(); }, 250);
  }, { passive: true });

  document.addEventListener('click', function (ev) {
    var t = ev.target;
    while (t && t !== document.body) {
      if (t.classList && t.classList.contains('recall-hl')) { post({ type: 'highlightTap', id: t.getAttribute('data-id') }); return; }
      t = t.parentNode;
    }
  });

  document.addEventListener('selectionchange', function () {
    var s = window.getSelection();
    post({ type: 'selection', active: !!(s && !s.isCollapsed) });
  });

  ensureViewport();
  post({ type: 'ready' });
})();
