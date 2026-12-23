// Repairs EPUBs that were converted from a printed page, where every printed line is a paragraph of its own
// and page headers and split words are left in the text. Runs before reader.js on every chapter.
// Text is only regrouped or hidden, never changed or moved, so places and highlights stay exact, and the book
// file isn't touched. Chapters that don't look broken are left alone.
window.FolioTidy = (function () {
  var ENDS = /[.!?:\u2026][)\]"'\u201D\u2019]*$/, HYPHEN = /[a-z\u00DF-\u00FF][-\u00AD\u2010]$/, LOWER = /^["'(\u201C\u2018]*[a-z\u00DF-\u00FF]/;
  var STAMP = /\d{1,2}\/\d{1,2}\/\d{2,4}\s+\d{1,2}:\d{2}(:\d{2})?\s*([AP]M)?\s*(Page\b.*)?$/i;
  var COUNTED = /(#|\b(chapter|part|technique|step|rule|lesson|section|figure|table|day|week|no\.?|number|book|act|scene|exercise|tip))\s*\d+\s*$/i;

  function clean(s) { return s.replace(/\s+/g, ' ').trim(); }

  function hide(node) {
    var s = document.createElement('span');
    s.className = 'folio-gone';
    node.parentNode.insertBefore(s, node);
    s.appendChild(node);
  }

  function textNodes(el) {
    var w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, null), out = [], n;
    while ((n = w.nextNode())) if (n.data.trim()) out.push(n);
    return out;
  }

  // Whether all of a paragraph's text is bold, as titles are.
  function isBold(p) {
    var nodes = textNodes(p);
    return nodes.length > 0 && nodes.every(function (n) { return parseInt(getComputedStyle(n.parentNode).fontWeight, 10) >= 600; });
  }

  function openQuote(s) { return (s.match(/\u201C/g) || []).length > (s.match(/\u201D/g) || []).length; }

  // Paragraphs in order, as {el, text}. Pictures, lists and tables break the run.
  function lines() {
    return Array.prototype.filter.call(document.querySelectorAll('p'), function (p) {
      return !p.closest('li, td, th, pre, .folio-next') && !p.querySelector('img, svg, table, p');
    }).map(function (p) { return { el: p, text: clean(p.textContent) }; }).filter(function (l) { return l.text; });
  }

  function typicalLength(all) {
    var sizes = all.map(function (l) { return l.text.length; }).sort(function (a, b) { return a - b; });
    return sizes[Math.floor(sizes.length * 0.75)] || 0;
  }

  // In a sound book, paragraphs almost never stop in the middle of a sentence.
  function looksBroken(all, typical) {
    if (all.length < 8 || typical < 25 || typical > 110) return false;
    var cut = 0;
    for (var i = 0; i + 1 < all.length; i++) if (!ENDS.test(all[i].text) && LOWER.test(all[i + 1].text)) cut++;
    return cut / all.length > 0.25;
  }

  // Page numbers, and the titles and print stamps at the top and bottom of pages.
  function findHeaders(all) {
    var seen = {};
    function key(s) { return s.replace(/^\d{1,4}\s+|\s+\d{1,4}$/g, '').toLowerCase(); }
    all.forEach(function (l) {
      l.number = /^\d{1,4}$/.test(l.text);
      l.numbered = !l.number && l.text.length < 80 && /^\d{1,4}\s+\D|\D\s+\d{1,4}$/.test(l.text) && !COUNTED.test(l.text);
      if (l.numbered) seen[key(l.text)] = (seen[key(l.text)] || 0) + 1;
    });
    var numbers = all.filter(function (l) { return l.number; }).length;
    all.forEach(function (l, i) {
      l.header = STAMP.test(l.text) || (l.numbered && seen[key(l.text)] >= 3) || (l.number && numbers >= 3);
    });
    // A lone page number beside another header goes too.
    all.forEach(function (l, i) {
      if (l.number && ((all[i - 1] && all[i - 1].header) || (all[i + 1] && all[i + 1].header))) l.header = true;
    });
  }

  // Whether only blank space, empty tags and hidden headers lie between two paragraphs.
  function adjacent(a, b) {
    if (a.parentNode !== b.parentNode) return false;
    for (var n = a.nextSibling; n && n !== b; n = n.nextSibling) {
      if (n.nodeType === 3 && n.data.trim()) return false;
      if (n.nodeType === 1 && !n.classList.contains('folio-gone') &&
          (n.textContent.trim() || /^(hr|img|svg|table|ul|ol|h[1-6])$/i.test(n.nodeName) || n.querySelector('img, svg, table, hr'))) return false;
    }
    return true;
  }

  function joins(a, b, typical, soFar) {
    if (a.bold !== b.bold) return false;
    if (HYPHEN.test(a.text) && LOWER.test(b.text)) return true;
    var full = a.text.length / typical;
    if (ENDS.test(a.text)) return !a.bold && full >= 0.95 && b.text.length > 3;
    if (LOWER.test(b.text) || /,$/.test(a.text)) return true;
    return full >= 0.8 || openQuote(soFar);
  }

  // Joins "extraordi-" and "naire", but keeps the hyphen of a word written that way elsewhere, like "well-known".
  function mendHyphen(a, b, all) {
    var left = /([A-Za-z\u00C0-\u00FF]+)[-\u00AD\u2010]$/.exec(a.text), right = /^[A-Za-z\u00C0-\u00FF]+/.exec(b.text);
    if (!left || !right) return;
    if (all.toLowerCase().indexOf((left[1] + '-' + right[0]).toLowerCase()) >= 0) return;
    var n = textNodes(a.el).pop(), at = n.data.replace(/\s+$/, '').length - 1;
    var tail = n.splitText(at);
    if (tail.data.length > 1) hide(tail.splitText(1));
    hide(tail);
  }

  // Closes gaps inside words ("Swiv eling") when the whole word is used elsewhere and a piece never is.
  function mendWords(all) {
    var counts = {}, word = /[A-Za-z\u00C0-\u00FF]+/g;
    all.forEach(function (l) {
      (l.text.match(word) || []).forEach(function (w) { w = w.toLowerCase(); counts['$' + w] = (counts['$' + w] || 0) + 1; });
    });
    var pair = /([A-Za-z\u00C0-\u00FF]{2,}) ([a-z\u00DF-\u00FF]{2,})(?![A-Za-z\u00C0-\u00FF])/g;
    all.forEach(function (l) {
      if (l.header) return;
      textNodes(l.el).forEach(function (n) {
        var gaps = [], m;
        pair.lastIndex = 0;
        while ((m = pair.exec(n.data))) {
          var a = m[1].toLowerCase(), b = m[2].toLowerCase();
          if (a.length + b.length >= 6 && counts['$' + a + b] && (counts['$' + a] === 1 || counts['$' + b] === 1)) gaps.push(m.index + m[1].length);
          pair.lastIndex = m.index + m[1].length + 1;
        }
        // From the end, so earlier positions stay right.
        gaps.reverse().forEach(function (at) { var gap = n.splitText(at); gap.splitText(1); hide(gap); });
      });
    });
  }

  function group(run) {
    var first = run[0].el, last = run[run.length - 1].el, box = document.createElement('div');
    box.className = 'folio-p';
    first.parentNode.insertBefore(box, first);
    for (var n = first, next; n; n = next) {
      next = n.nextSibling;
      box.appendChild(n);
      if (n === last) break;
    }
    run.forEach(function (l, i) {
      l.el.classList.add('folio-line');
      if (!i) return;
      var cut = HYPHEN.test(run[i - 1].text), space = false;
      for (var n = run[i - 1].el.nextSibling; n && n !== l.el; n = next) {
        next = n.nextSibling;
        if (n.nodeType !== 3) continue;
        if (cut) hide(n); else space = true;
      }
      if (cut || space) return;
      // Lines written with nothing between them still need a space. reader.js doesn't count this one.
      var gap = document.createElement('span');
      gap.className = 'folio-gap';
      gap.textContent = ' ';
      box.insertBefore(gap, l.el);
    });
  }

  // Returns whether anything was repaired.
  return function () {
    var all = lines(), typical = typicalLength(all);
    if (!looksBroken(all, typical)) return false;
    findHeaders(all);
    var whole = all.map(function (l) { return l.text; }).join('\n');
    all.forEach(function (l) { if (l.header) l.el.classList.add('folio-gone'); else l.bold = isBold(l.el); });
    var kept = all.filter(function (l) { return !l.header; }), run = [], runs = [], soFar = '';
    kept.forEach(function (l, i) {
      var before = kept[i - 1];
      if (before && adjacent(before.el, l.el) && joins(before, l, typical, soFar)) {
        run.push(l);
        soFar += ' ' + l.text;
      } else {
        run = [l];
        runs.push(run);
        soFar = l.text;
      }
    });
    mendWords(all);
    runs.forEach(function (r) {
      for (var i = 1; i < r.length; i++) if (HYPHEN.test(r[i - 1].text)) mendHyphen(r[i - 1], r[i], whole);
      group(r);
    });
    return true;
  };
})();
