var state = 'idle';
var previewing = false;
var previewAudio = null;
var finishType = null;
var typeTimer = null;
var isDictating = false;
var chatHistory = [];
var currentSessionIndex = -1;

var CapacitorPlugins = window.Capacitor && window.Capacitor.Plugins ? window.Capacitor.Plugins : {};
var SpeechRecognition = CapacitorPlugins.SpeechRecognition;
var AppLauncher = CapacitorPlugins.AppLauncher;
var App = CapacitorPlugins.App;
var TextToSpeech = CapacitorPlugins.TextToSpeech;
var AndroidBridge = window.AndroidBridge || null;

var statusEl = document.getElementById('status');
var errorEl = document.getElementById('error');
var messagesEl = document.getElementById('messages');
var textInput = document.getElementById('textInput');
var sendBtn = document.getElementById('sendBtn');
var micBtn = document.getElementById('micBtn');
var voiceBtn = document.getElementById('voiceBtn');
var voiceLabel = document.getElementById('voiceLabel');
var menu = document.getElementById('menu');
var historyPanel = document.getElementById('historyPanel');
var historyList = document.getElementById('historyList');
var menuBtn = document.getElementById('menuBtn');
var newChatBtn = document.getElementById('newChatBtn');
var closeHistory = document.getElementById('closeHistory');
var charEl = document.getElementById('char');

var isEditable = function(t) {
  if (t && t.nodeType === 3) t = t.parentNode;
  return !!(t && t.closest && t.closest('textarea, input'));
};

document.addEventListener('contextmenu', function(e) { if (!isEditable(e.target)) e.preventDefault(); });
document.addEventListener('selectstart', function(e) { if (!isEditable(e.target)) e.preventDefault(); });
document.addEventListener('dragstart', function(e) { e.preventDefault(); });
document.addEventListener('selectionchange', function() {
  var sel = window.getSelection && window.getSelection();
  if (!sel || sel.isCollapsed || !sel.rangeCount) return;
  var n = sel.anchorNode;
  if (!isEditable(n)) sel.removeAllRanges();
});

textInput.addEventListener('input', function() {
  this.style.height = 'auto';
  this.style.height = (this.scrollHeight) + 'px';
  if (this.value.length > 0) this.style.height = 'auto';
  sendBtn.disabled = !this.value.trim();
});

function saveHistory() {
  var json = JSON.stringify(chatHistory);
  localStorage.setItem('orbit_history', json);
  if (AndroidBridge && AndroidBridge.saveChat) {
    AndroidBridge.saveChat(json);
  }
  renderHistory();
}

function loadHistory() {
  var json = "[]";
  if (AndroidBridge && AndroidBridge.loadChat) {
    json = AndroidBridge.loadChat();
  } else {
    json = localStorage.getItem('orbit_history') || "[]";
  }
  chatHistory = JSON.parse(json);
  renderHistory();
}

function refreshHistory() {
  if (!AndroidBridge || !AndroidBridge.loadChat) return;
  try {
    var data = JSON.parse(AndroidBridge.loadChat() || '[]');
    if (Array.isArray(data) && JSON.stringify(data) !== JSON.stringify(chatHistory)) {
      chatHistory = data;
      if (currentSessionIndex >= chatHistory.length) currentSessionIndex = -1;
      renderHistory();
    }
  } catch (e) {}
}

document.addEventListener('visibilitychange', function() {
  if (document.visibilityState === 'visible' && window.state === 'idle') refreshHistory();
});

function renderHistory() {
  if(!historyList) return;
  historyList.innerHTML = '';
  if (chatHistory.length === 0) {
    historyList.innerHTML = '<p style="color:#666;font-size:0.9rem;">No hay conversaciones.</p>';
    return;
  }
  chatHistory.forEach(function(chat, index) {
    var div = document.createElement('div');
    div.className = 'history-item';
    div.textContent = chat.title || 'Conversación ' + (index + 1);
    div.onclick = function() { loadChat(index); };
    historyList.appendChild(div);
  });
}

function newChat() {
  document.body.classList.remove('chat');
  messagesEl.innerHTML = '';
  currentSessionIndex = -1;
  textInput.value = '';
  sendBtn.disabled = true;
  if(historyPanel) historyPanel.classList.remove('open');
  if(typeof setState === 'function') setState('idle');
}

function loadChat(index) {
  if(!messagesEl) return;
  messagesEl.innerHTML = '';
  currentSessionIndex = index;
  document.body.classList.add('chat');
  chatHistory[index].messages.forEach(function(msg) {
    var m = document.createElement('div');
    m.className = 'msg ' + msg.role;
    var b = document.createElement('div');
    b.className = 'body';
    if (msg.role === 'ai') b.innerHTML = md(msg.content);
    else b.textContent = msg.content;
    m.appendChild(b);
    messagesEl.appendChild(m);
  });
  scrollDown();
  if(historyPanel) historyPanel.classList.remove('open');
}

newChatBtn.addEventListener('click', newChat);
menuBtn.addEventListener('click', function() { if(historyPanel) historyPanel.classList.add('open'); });
closeHistory.addEventListener('click', function() { if(historyPanel) historyPanel.classList.remove('open'); });

function setState(s) {
  window.state = s;
  document.body.dataset.state = s;
  if(statusEl) statusEl.textContent = { idle: 'toca para hablar', listening: 'escuchando…', thinking: 'pensando…', speaking: 'hablando…' }[s] || '';
  if(micBtn) micBtn.classList.toggle('on', s === 'listening');
  if(typeof touch === 'function') touch();
  if (s === 'thinking' && typeof startSymbols === 'function') startSymbols(); else if(typeof stopSymbols === 'function') stopSymbols();
  if (s === 'listening' && typeof setMood === 'function') setMood('curious');
  else if (typeof mood !== 'undefined' && mood === 'curious' && s !== 'listening' && typeof setMood === 'function') setMood(rest());
  if (s === 'idle' && typeof look === 'function') look(0, 0);
}

function showError(msg) {
  if(!errorEl) return;
  errorEl.textContent = msg;
  errorEl.classList.add('show');
  clearTimeout(showError._t);
  showError._t = setTimeout(function() { errorEl.classList.remove('show'); }, 4500);
  if(typeof setMood === 'function') setMood('sad', 2200);
}

async function toggleDictation() {
  if (isDictating) {
    if (SpeechRecognition) SpeechRecognition.stop();
    isDictating = false;
    if(micBtn) micBtn.classList.remove('on');
    if(typeof setState === 'function') setState('idle');
    return;
  }

  if (!SpeechRecognition) {
    showError('Plugin de micrófono no listo.');
    return;
  }

  try {
    if (typeof unlockAudio === 'function') unlockAudio();
    
    isDictating = true;
    if(micBtn) micBtn.classList.add('on');
    if(typeof setState === 'function') setState('listening');
    
    textInput.value = '';
    if(sendBtn) sendBtn.disabled = true;

    var permission = await SpeechRecognition.requestPermissions();
    if (permission.speechRecognition !== 'granted') {
      showError('Permiso denegado');
      isDictating = false;
      if(micBtn) micBtn.classList.remove('on');
      if(typeof setState === 'function') setState('idle');
      return;
    }

    SpeechRecognition.removeAllListeners();
    SpeechRecognition.addListener('partialResults', function(data) {
      if (data.matches && data.matches.length > 0) {
        textInput.value = data.matches[0];
        textInput.style.height = 'auto';
        textInput.style.height = (textInput.scrollHeight) + 'px';
        if(sendBtn) sendBtn.disabled = false;
      }
    });

    SpeechRecognition.addListener('listeningState', function(data) {
      if (data.status === 'stopped') {
        isDictating = false;
        if(micBtn) micBtn.classList.remove('on');
        if(typeof setState === 'function') setState('idle');
      }
    });

    await SpeechRecognition.start({ language: 'es-ES', partialResults: true, popup: false });
  } catch (e) {
    isDictating = false;
    if(micBtn) micBtn.classList.remove('on');
    if(typeof setState === 'function') setState('idle');
    showError('Error al iniciar micrófono');
  }
}

function onCharTap() {
  if (typeof bump === 'function') bump('hop');
  charEl.classList.add('spinning');
  if (typeof setMood === 'function') setMood('happy', 1500);
  setTimeout(function() { charEl.classList.remove('spinning'); }, 1500);
}

if(charEl) charEl.addEventListener('click', onCharTap);
if(micBtn) micBtn.addEventListener('click', toggleDictation);

if(textInput) {
  textInput.addEventListener('keydown', function(e) {
    if (e.key === 'Enter' && !e.shiftKey) {
      e.preventDefault();
      submitText();
    }
  });
}
if(sendBtn) sendBtn.addEventListener('click', submitText);

function submitText() {
  if(!textInput) return;
  var txt = textInput.value.trim();
  if (!txt) return;
  if(typeof unlockAudio === 'function') unlockAudio();
  textInput.value = '';
  textInput.style.height = 'auto';
  if(sendBtn) sendBtn.disabled = true;
  if (isDictating && SpeechRecognition) { SpeechRecognition.stop(); isDictating = false; }
  if(typeof bump === 'function') bump('nod');
  runPipeline(txt);
}

async function runPipeline(text) {
  if(typeof stopAll === 'function') stopAll();
  var id = ++runId;

  if (currentSessionIndex === -1) {
    chatHistory.push({ title: text.substring(0, 30) + (text.length > 30 ? '...' : ''), messages: [] });
    currentSessionIndex = chatHistory.length - 1;
  }

  var currentChat = chatHistory[currentSessionIndex];
  currentChat.messages.push({ role: 'user', content: text });
  saveHistory();

  addMessage('user', text);
  var aiBody = addMessage('ai');
  showDots(aiBody);
  setState('thinking');

  var revealed = false;
  var fallback = null;

  var reveal = function(reply) {
    if (revealed) return;
    revealed = true;
    if (id !== runId) aiBody.innerHTML = md(reply);
    else typeInto(aiBody, reply);
    currentChat.messages.push({ role: 'ai', content: reply });
    saveHistory();
  };

  try {
    var reply = await callAI(text);
    if (id !== runId) return;
    if (!reply) { aiBody.textContent = 'No recibí respuesta.'; return setState('idle'); }
    fallback = setTimeout(function() { reveal(reply); }, 3000);
    await speak(reply, id, function() {
      if (id !== runId) return;
      clearTimeout(fallback);
      reveal(reply);
      setState('speaking');
    }, typeof setMood === 'function' ? setMood : null);
    clearTimeout(fallback);
    reveal(reply);
    if (id === runId) setState('idle');
  } catch (e) {
    clearTimeout(fallback);
    if (id !== runId) return;
    aiBody.textContent = 'Error de conexión.';
    setState('idle');
  }
}

function addMessage(role, text) {
  if(!messagesEl) return { innerHTML: '', closest: function() { return null; } };
  document.body.classList.add('chat');
  var m = document.createElement('div');
  m.className = 'msg ' + role;
  var b = document.createElement('div');
  b.className = 'body';
  if (text) b.textContent = text;
  m.appendChild(b);
  messagesEl.appendChild(m);
  scrollDown();
  return b;
}

function scrollDown() { if(messagesEl) messagesEl.scrollTop = messagesEl.scrollHeight; }
function showDots(body) { body.innerHTML = '<span class="dots"><span></span><span></span><span></span></span>'; }

var esc = function(s) { return s.replace(/[&<>"]/g, function(c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };

function inl(s) {
  return s.split(/(`[^`\n]+`)/).map(function(p, k) {
    if (k % 2) return '<code>' + esc(p.slice(1, -1)) + '</code>';
    p = esc(p);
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

if (messagesEl) {
  messagesEl.addEventListener('click', function(e) {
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

function typeInto(body, text) {
  clearInterval(typeTimer); var chars = Array.from(text); var step = Math.max(1, Math.round(chars.length / 350)); var i = 0;
  finishType = function() { clearInterval(typeTimer); body.innerHTML = md(text); finishType = null; };
  typeTimer = setInterval(function() {
    i += step; if (i >= chars.length) return finishType();
    body.innerHTML = md(chars.slice(0, i).join('')); scrollDown();
  }, 20);
}

var FEM = /helena|sabina|laura|paulina|m[oó]nica|elvira|dalia|luc[ií]a|female|mujer|sof[ií]a|paloma|elena|camila|catalina|marisol|esperanza|salom[eé]|ximena|valentina|florencia|mar[ií]a/i;
var MAS = /pablo|jorge|ra[uú]l|diego|[aá]lvaro|male|hombre|juan|carlos|enrique|miguel|pedro|alonso|arnau|tom[aá]s|gonzalo|andr[eé]s|luciano|jaime|bernardo/i;
function gender(name) { if (FEM.test(name)) return 'mujer'; if (MAS.test(name)) return 'hombre'; return ''; }
function optHtml(v, name, tag) { return '<button class="opt" data-v="' + esc(v) + '"><span class="dot"></span><span class="name">' + esc(name) + '</span><span class="tag">' + tag + '</span></button>'; }
function voiceName(v) { if (v === 'system') return 'Predeterminada'; if (v.startsWith('sys:')) return v.slice(4).replace(/^(Microsoft|Google)\s*/i, ''); return 'Voz ' + v; }

function buildMenu() {
  if(!menu) return;
  var h = '<h4>TTS - Dix</h4>';
  for (var i = 1; i <= 10; i++) h += optHtml(String(i), 'Voz ' + i, '');
  h += '<h4>Del dispositivo</h4>' + optHtml('system', 'Predeterminada', '');
  menu.innerHTML = h;
  menu.querySelectorAll('.opt').forEach(function(btn) {
    btn.classList.toggle('active', btn.dataset.v === CONFIG.TTS_VOICE);
    btn.addEventListener('click', function(e) {
      e.stopPropagation(); if (btn.classList.contains('loading')) return;
      setActiveVoice(btn.dataset.v); previewVoice(btn.dataset.v, btn);
    });
  });
}

function setActiveVoice(v) {
  CONFIG.TTS_VOICE = v; persistVoice(v);
  if(voiceLabel) voiceLabel.textContent = voiceName(v);
  if(menu) menu.querySelectorAll('.opt').forEach(function(b) { b.classList.toggle('active', b.dataset.v === v); });
}

async function previewVoice(voice, btn) {
  if(typeof unlockAudio === 'function') unlockAudio(); if(typeof stopAll === 'function') stopAll();
  setState('idle'); window.previewing = true; btn.classList.add('loading');
  try {
    var sample = 'Hola, ¿qué tal va tu día? Esta es una de mis voces.';
    if (isSys(voice)) { if (TextToSpeech) await TextToSpeech.speak({ text: sample, lang: 'es-ES', rate: 1.0, pitch: 1.0, volume: 1.0 }); }
    else {
      var buffer = await fetchTTS(sample, voice);
      await new Promise(function(resolve, reject) {
        var url = URL.createObjectURL(new Blob([buffer], { type: 'audio/mpeg' }));
        var audio = new Audio(url); previewAudio = audio;
        audio.onended = function() { URL.revokeObjectURL(url); previewAudio = null; resolve(); };
        audio.onerror = function() { URL.revokeObjectURL(url); previewAudio = null; reject(); };
        audio.play().catch(reject);
      });
      if(typeof setMood === 'function') setMood('happy', 1200);
    }
    btn.classList.remove('invalid');
  } catch (e) { btn.classList.add('invalid'); showError('Voz no disponible'); }
  finally { btn.classList.remove('loading'); window.previewing = false; }
}

if(voiceBtn) voiceBtn.addEventListener('click', function(e) { e.stopPropagation(); if(menu) menu.classList.toggle('open'); });

document.addEventListener('click', function(e) {
  if (menu && !menu.contains(e.target) && voiceBtn && !voiceBtn.contains(e.target)) menu.classList.remove('open');
  if (historyPanel && historyPanel.classList.contains('open') && !historyPanel.contains(e.target) && e.target !== menuBtn && !menuBtn.contains(e.target)) {
    historyPanel.classList.remove('open');
  }
});

buildMenu();
setActiveVoice(CONFIG.TTS_VOICE);
loadHistory();