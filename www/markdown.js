var esc = function(s) { return s.replace(/[&<>"]/g, function(c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
function inl(s) {
  return s.split(/(`[^`\n]+`)/).map(function(p, k) {
    if (k % 2) return '<code>' + esc(p.slice(1, -1)) + '</code>';
    p = esc(p).replace(/`/g, '');
    p = p.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');
    p = p.replace(/\*\*([^*]+)\*\*|__([^_]+)__/g, function(m, a, b) { return '<strong>' + (a || b) + '</strong>'; });
    p = p.replace(/(^|[^*\w])\*([^*\s][^*]*)\*(?!\*)/g, '$1<em>$2</em>');
    p = p.replace(/~~([^~]+)~~/g, '<del>$1</del>');
    return p;
  }).join('');
}

function md(src) {
  if (typeof normalizeReply === 'function') src = normalizeReply(src);
  var L = src.replace(/\r/g, '').split('\n');
  var UL = /^\s*[-*+•]\s+/; var OL = /^\s*\d{1,3}[.)]\s+/; var TB = /^\s*\|.*\|\s*$/; var BQ = /^\s*>\s?/;
  var out = '', i = 0, para = [];
  var flush = function() { if (para.length) out += '<p>' + para.map(inl).join('<br>') + '</p>'; para = []; };
  while (i < L.length) {
    var l = L[i]; var m;
    if ((m = l.match(/^\s*```\s*([\w+#-]*)/))) {
      flush(); var code = []; i++;
      while (i < L.length && !/^\s*```/.test(L[i])) { code.push(L[i]); i++; }
      i++; out += '<div class="code"><div class="code-head"><span>' + esc(m[1] || 'código') + '</span><button data-copy>Copiar</button></div><pre><code>' + esc(code.join('\n')) + '</code></pre></div>'; continue;
    }
    if ((m = l.match(/^\s{0,3}(#{1,6})\s+(.*)$/))) {
      flush(); var h = m[1].length < 3 ? 3 : 4; out += '<h' + h + '>' + inl(m[2]) + '</h' + h + '>'; i++; continue;
    }
    if (/^\s*([-*_])\s*\1\s*\1[\s\-*_]*$/.test(l)) { flush(); out += '<hr>'; i++; continue; }
    if (BQ.test(l)) {
      flush(); var q = [];
      while (i < L.length && BQ.test(L[i])) { q.push(L[i].replace(BQ, '')); i++; }
      out += '<blockquote>' + q.map(inl).join('<br>') + '</blockquote>'; continue;
    }
    if (UL.test(l) || OL.test(l)) {
      flush(); var ord = OL.test(l); var re = ord ? OL : UL; var items = [];
      while (i < L.length && re.test(L[i])) { items.push(L[i].replace(re, '')); i++; }
      out += (ord ? '<ol>' : '<ul>') + items.map(function(x) { return '<li>' + inl(x) + '</li>'; }).join('') + (ord ? '</ol>' : '</ul>'); continue;
    }
    if (TB.test(l)) {
      flush(); var rows = [];
      while (i < L.length && TB.test(L[i])) { rows.push(L[i]); i++; }
      var cells = function(r) { return r.trim().replace(/^\||\|$/g, '').split('|').map(function(c) { return c.trim(); }); };
      var sep = rows.length > 1 && /^[\s|:-]+$/.test(rows[1]);
      var head = sep ? cells(rows[0]) : null; var body = rows.slice(sep ? 2 : 0).map(cells);
      out += '<div class="tbl"><table>' + (head ? '<tr>' + head.map(function(c) { return '<th>' + inl(c) + '</th>'; }).join('') + '</tr>' : '') + body.map(function(r) { return '<tr>' + r.map(function(c) { return '<td>' + inl(c) + '</td>'; }).join('') + '</tr>'; }).join('') + '</table></div>'; continue;
    }
    if (!l.trim()) { flush(); i++; continue; }
    para.push(l); i++;
  }
  flush(); return out;
}

function copyText(text) {
  if (navigator.clipboard && navigator.clipboard.writeText) {
    return navigator.clipboard.writeText(text).catch(function() { return legacyCopy(text); });
  }
  return Promise.resolve(legacyCopy(text));
}

function legacyCopy(text) {
  var ta = document.createElement('textarea');
  ta.value = text;
  ta.style.cssText = 'position:fixed;left:-9999px;top:0;opacity:0';
  document.body.appendChild(ta);
  ta.select();
  try { document.execCommand('copy'); } catch (e) {}
  document.body.removeChild(ta);
}

{
  document.addEventListener('click', function(e) {
    var btn = e.target.closest && e.target.closest('[data-copy]');
    if (!btn) return;
    var box = btn.closest('.code');
    var codeEl = box && box.querySelector('code');
    if (!codeEl) return;
    Promise.resolve(copyText(codeEl.textContent)).then(function() {
      btn.textContent = 'Copiado';
      setTimeout(function() { btn.textContent = 'Copiar'; }, 1500);
    });
  });
}
