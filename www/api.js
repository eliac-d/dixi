var CapacitorPlugins = window.Capacitor && window.Capacitor.Plugins ? window.Capacitor.Plugins : {};
var TextToSpeech = CapacitorPlugins.TextToSpeech;

var AI_MODELS = [
  { id: 'chat', name: 'Orbit Flash', desc: 'Rápido y directo', badge: '' },
  { id: 'nova', name: 'Orbit Core', desc: 'Equilibrado e intermedio', badge: '' },
  { id: 'deepai', name: 'Orbit Pro', desc: 'Mayor capacidad de respuesta', badge: '' },
  { id: 'ecogpt', name: 'Orbit Memory', desc: 'Memoria y contexto continuo', badge: '★' },
  { id: 'gemini', name: 'Orbit Ultra', desc: 'Contexto web y máximo nivel', badge: '' }
];

var ORBIT_SYSTEM = 'Instrucción del sistema: Tu nombre es Orbit. No menciones tu nombre ni te presentes a menos que el usuario te pregunte directamente cómo te llamas. Responde de forma natural en el idioma del usuario.\n\n';

var ecoSession = {
  conversation_id: '',
  auth_token: '',
  session_cookie: '',
  client_session_id: ''
};

function readVoice() {
  var v = '';
  try {
    if (window.AndroidBridge && window.AndroidBridge.loadVoice) v = String(window.AndroidBridge.loadVoice() || '');
  } catch (e) {}
  if (!v) {
    try { v = localStorage.getItem('dixhub_tts_voice') || ''; } catch (e) {}
  }
  return v || '3';
}

function persistVoice(v) {
  try { localStorage.setItem('dixhub_tts_voice', v); } catch (e) {}
  try {
    if (window.AndroidBridge && window.AndroidBridge.saveVoice) window.AndroidBridge.saveVoice(String(v));
  } catch (e) {}
}

function readModel() {
  var m = '';
  try { m = localStorage.getItem('orbit_ai_model') || ''; } catch (e) {}
  for (var i = 0; i < AI_MODELS.length; i++) {
    if (AI_MODELS[i].id === m) return m;
  }
  return 'chat';
}

function persistModel(m) {
  try { localStorage.setItem('orbit_ai_model', m); } catch (e) {}
  try { if (window.AndroidBridge && window.AndroidBridge.saveModel) window.AndroidBridge.saveModel(String(m)); } catch (e) {}
}

(function syncNativePrefs() {
  try {
    var b = window.AndroidBridge;
    if (!b) return;
    var k = localStorage.getItem('orbit_api_key') || '';
    if (k && b.saveApiKey) b.saveApiKey(k);
    var m = localStorage.getItem('orbit_ai_model') || '';
    if (m && b.saveModel) b.saveModel(m);
    var v = localStorage.getItem('dixhub_tts_voice') || '';
    if (v && b.saveVoice) b.saveVoice(v);
  } catch (e) {}
})();

function resetModelSession() {
  ecoSession.conversation_id = '';
  ecoSession.auth_token = '';
  ecoSession.session_cookie = '';
  ecoSession.client_session_id = '';
}

var CONFIG = {
  get API_KEY() { return localStorage.getItem('orbit_api_key') || ''; },
  API_BASE: 'https://dixhub.one/v1',
  LANG: 'es-ES',
  TTS_VOICE: readVoice(),
  AI_MODEL: readModel()
};

var audioCtx = null;
var analyser = null;
var sources = [];
var nextStart = 0;
var ttsCtrl = null;
var currentAudio = null;
var runId = 0;
var rafId = null;
var charEl = null;
var lastLevelTs = 0;
var renderModelUI = null;
var orbEl = null;
var lastLevel = -1;

function setLevel(val) {
  val = Number(val) || 0;
  if (val !== 0 && Math.abs(val - lastLevel) < 0.05) return;
  lastLevel = val;
  if (!orbEl) orbEl = document.querySelector('.breath');
  if (orbEl) orbEl.style.transform = val ? 'scale(' + (1 + val * 0.08).toFixed(3) + ')' : '';
}

function unlockAudio() {
  if (!audioCtx) {
    try {
      audioCtx = new (window.AudioContext || window.webkitAudioContext)();
      analyser = audioCtx.createAnalyser();
      analyser.fftSize = 256;
      analyser.smoothingTimeConstant = 0.8;
      analyser.connect(audioCtx.destination);
    } catch (e) {}
  }
  if (audioCtx && audioCtx.state === 'suspended') audioCtx.resume();
}

function buildPrompt(message, includeSystem) {
  return includeSystem ? (ORBIT_SYSTEM + message) : message;
}

function setActiveModel(id) {
  var valid = false;
  for (var i = 0; i < AI_MODELS.length; i++) {
    if (AI_MODELS[i].id === id) { valid = true; break; }
  }
  if (!valid) id = 'chat';
  CONFIG.AI_MODEL = id;
  persistModel(id);
  if (renderModelUI) renderModelUI();
}

async function fetchJSON(url, opts, ms) {
  var ctrl = new AbortController();
  var timer = setTimeout(function() { ctrl.abort(); }, ms || 25000);
  try {
    var res = await fetch(url, Object.assign({}, opts, { signal: ctrl.signal }));
    if (!res.ok) {
      var err = new Error('HTTP ' + res.status);
      err.status = res.status;
      throw err;
    }
    return await res.json();
  } catch (e) {
    if (e.name === 'AbortError') {
      var te = new Error('timeout');
      te.status = 0;
      throw te;
    }
    throw e;
  } finally {
    clearTimeout(timer);
  }
}

async function callEco(message) {
  var body = { message: message };
  if (ecoSession.conversation_id) body.conversation_id = ecoSession.conversation_id;
  if (ecoSession.auth_token) body.auth_token = ecoSession.auth_token;
  if (ecoSession.session_cookie) body.session_cookie = ecoSession.session_cookie;
  if (ecoSession.client_session_id) body.client_session_id = ecoSession.client_session_id;
  var data = await fetchJSON(CONFIG.API_BASE + '/ecogpt', {
    method: 'POST',
    headers: { 'x-api-key': CONFIG.API_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  }, 30000);
  if (!data || data.ok === false) throw new Error('AI error');
  if (data.conversation_id) ecoSession.conversation_id = data.conversation_id;
  if (data.auth_token) ecoSession.auth_token = data.auth_token;
  if (data.session_cookie) ecoSession.session_cookie = data.session_cookie;
  if (data.client_session_id) ecoSession.client_session_id = data.client_session_id;
  return data.reply || '';
}

async function callAI(message) {
  var model = readModel();
  CONFIG.AI_MODEL = model;
  var headers = { 'x-api-key': CONFIG.API_KEY };

  if (model === 'chat') {
    var chatData = await fetchJSON(CONFIG.API_BASE + '/chat?message=' + encodeURIComponent(message), { headers: headers });
    if (chatData && chatData.status === 'error') throw new Error('AI error');
    return (chatData && chatData.reply) || '';
  }

  if (model === 'nova' || model === 'deepai') {
    var data = await fetchJSON(CONFIG.API_BASE + '/' + model + '?text=' + encodeURIComponent(buildPrompt(message, true)), { headers: headers });
    if (data && data.success === false) throw new Error('AI error');
    return (data && data.data && data.data.response) || '';
  }

  if (model === 'ecogpt') {
    var first = !ecoSession.conversation_id;
    try {
      return await callEco(buildPrompt(message, first));
    } catch (e) {
      if (e.status === 429 || e.status === 401 || e.status === 403) throw e;
      resetModelSession();
      return await callEco(message);
    }
  }

  var gem = await fetchJSON(CONFIG.API_BASE + '/gemini', {
    method: 'POST',
    headers: { 'x-api-key': CONFIG.API_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ text: buildPrompt(message, true) })
  });
  if (gem && gem.success === false) throw new Error('AI error');
  return (gem && gem.data && gem.data.response) || '';
}

function initModelSelector() {
  var btn = document.getElementById('modelBtn');
  var menu = document.getElementById('modelMenu');
  var label = document.getElementById('modelLabel');
  var wrap = btn ? btn.parentElement : null;

  if (!btn || !menu || !label) return;

  function render() {
    var current = readModel();
    menu.innerHTML = '';
    for (var i = 0; i < AI_MODELS.length; i++) {
      var m = AI_MODELS[i];
      if (m.id === current) {
        label.textContent = m.badge ? (m.name + ' ' + m.badge) : m.name;
      }
      var opt = document.createElement('button');
      opt.type = 'button';
      opt.className = 'model-opt' + (m.id === current ? ' active' : '');
      opt.setAttribute('data-model', m.id);
      opt.innerHTML =
        '<span class="dot"></span>' +
        '<span class="m-info"><span class="m-name">' + m.name + '</span><span class="m-desc">' + m.desc + '</span></span>' +
        (m.badge ? '<span class="m-badge">' + m.badge + '</span>' : '');
      (function(id) {
        opt.addEventListener('click', function(e) {
          e.stopPropagation();
          setActiveModel(id);
          close();
        });
      })(m.id);
      menu.appendChild(opt);
    }
  }

  function close() {
    menu.classList.remove('open');
    if (wrap) wrap.classList.remove('open');
  }

  renderModelUI = render;

  btn.addEventListener('click', function(e) {
    e.stopPropagation();
    var isOpen = menu.classList.contains('open');
    if (isOpen) close();
    else {
      menu.classList.add('open');
      if (wrap) wrap.classList.add('open');
    }
  });

  document.addEventListener('click', function(e) {
    if (wrap && !wrap.contains(e.target)) close();
  });

  render();
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', initModelSelector);
} else {
  initModelSelector();
}

async function fetchTTS(text, voice, signal) {
  var ctrl = new AbortController();
  var timer = setTimeout(function() { ctrl.abort(); }, 15000);
  if (signal) signal.addEventListener('abort', function() { ctrl.abort(); });
  try {
    var res = await fetch(CONFIG.API_BASE + '/tts?text=' + encodeURIComponent(text) + '&t=' + voice, { headers: { 'x-api-key': CONFIG.API_KEY }, signal: ctrl.signal });
    if (!res.ok) throw new Error('TTS HTTP ' + res.status);
    return await res.arrayBuffer();
  } finally {
    clearTimeout(timer);
  }
}

function startLevelLoop() {
  if (!analyser) return;
  cancelAnimationFrame(rafId);
  var data = new Uint8Array(analyser.frequencyBinCount);
  lastLevelTs = 0;
  var loop = function(now) {
    if (now - lastLevelTs >= 33) {
      lastLevelTs = now;
      analyser.getByteFrequencyData(data);
      var sum = 0;
      for (var i = 0; i < data.length; i++) sum += data[i];
      setLevel(Math.min(sum / data.length / 110, 1).toFixed(3));
    }
    rafId = requestAnimationFrame(loop);
  };
  rafId = requestAnimationFrame(loop);
}

function stopLevelLoop() {
  cancelAnimationFrame(rafId);
  setLevel(0);
}

function scheduleBuffer(audioBuffer, onStart) {
  return new Promise(function(resolve) {
    if (!audioCtx || !analyser) return resolve();
    var src = audioCtx.createBufferSource();
    src.buffer = audioBuffer;
    src.connect(analyser);
    var when = Math.max(audioCtx.currentTime + 0.03, nextStart);
    nextStart = when + audioBuffer.duration;
    sources.push(src);
    setTimeout(onStart, Math.max(0, (when - audioCtx.currentTime) * 1000));
    src.onended = function() {
      sources = sources.filter(function(x) { return x !== src; });
      resolve();
    };
    src.start(when);
  });
}

function playBlob(buffer) {
  return new Promise(function(resolve) {
    var url = URL.createObjectURL(new Blob([buffer], { type: 'audio/mpeg' }));
    var audio = new Audio(url);
    currentAudio = audio;
    var done = function() {
      URL.revokeObjectURL(url);
      if (currentAudio === audio) currentAudio = null;
      resolve();
    };
    audio.onended = done;
    audio.onerror = done;
    audio.play().catch(done);
  });
}

var isSys = function(v) { return v === 'system' || v.startsWith('sys:'); };

function decodeEntities(s) {
  return String(s).replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&');
}

var CODE_WORD = /^(?:const|let|var|function|async|class|import|export|return|def|elif|except|public|private|protected|static|namespace|using|package)\s/;
var CODE_DIRECTIVE = /^(?:#include|#define|@import|@media|@keyframes)\b/;
var CODE_SQL = /^(?:SELECT|INSERT|UPDATE|DELETE|CREATE|ALTER|DROP)\s/;
var CODE_SHELL = /^(?:npm|pip3?|git|sudo|cd|mkdir|curl|node|python3?|yarn|apt|chmod)\s+[-\w.\/@:]/;

function looksCode(line) {
  var s = line.trim();
  if (!s || /^\|/.test(s)) return false;
  if (/^[-*+•]\s|^\d{1,3}[.)]\s|^#{1,6}\s|^>/.test(s)) return false;
  return CODE_WORD.test(s) || CODE_DIRECTIVE.test(s) || CODE_SQL.test(s) || CODE_SHELL.test(s) ||
    /^<\/?[a-zA-Z][\w-]*(\s[^>]*)?\/?>/.test(s) ||
    /[{};]$/.test(s) ||
    /^[})\]]+[;,]?$/.test(s) ||
    /=>|===|!==|&&|\|\|/.test(s) ||
    /^(\/\/|\/\*|\*\/?\s|#!)/.test(s) ||
    /^[\w.$\[\]'"-]+\s*[:=]\s*\S.*[;,]$/.test(s) ||
    /^[A-Za-z_$][\w$.]*\(.*\)$/.test(s);
}

function guessLang(arr) {
  var s = arr.join('\n');
  if (/^\s*<\/?[a-z!]/im.test(s) && /<\/\w+>|<\w+[^>]*>/.test(s)) return 'html';
  if (/^\s*(def |import \w+|from \w+ import|print\()/m.test(s)) return 'python';
  if (/^\s*(npm|git|cd|sudo|pip3?|mkdir|curl|apt|chmod)\s/m.test(s)) return 'bash';
  if (/^\s*(SELECT|INSERT|UPDATE|DELETE|CREATE|ALTER|DROP)\s/m.test(s)) return 'sql';
  if (/[.#]?[\w-]+\s*\{[^}]*:[^}]*;/.test(s)) return 'css';
  if (/\b(const|let|var|function)\b|=>/.test(s)) return 'javascript';
  return '';
}

function fenceLooseCode(lines) {
  var out = [], i = 0, fence = false;
  while (i < lines.length) {
    var l = lines[i];
    if (/^\s*```/.test(l)) { fence = !fence; out.push(l); i++; continue; }
    if (fence || !looksCode(l)) { out.push(l); i++; continue; }
    var j = i, last = i, n = 0;
    while (j < lines.length && !/^\s*```/.test(lines[j])) {
      if (looksCode(lines[j])) { last = j; n++; j++; }
      else if (!lines[j].trim() && j + 1 < lines.length && looksCode(lines[j + 1])) j++;
      else if (n > 0 && /^(?: {2,}|\t)\S/.test(lines[j])) { last = j; j++; }
      else break;
    }
    if (n >= 2) {
      var block = lines.slice(i, last + 1);
      out.push('```' + guessLang(block));
      for (var k = 0; k < block.length; k++) out.push(block[k]);
      out.push('```');
      i = last + 1;
    } else {
      out.push(l);
      i++;
    }
  }
  return out;
}

var FENCE_LANGS = /^(?:html|css|js|javascript|jsx|ts|typescript|tsx|python|py|java|kotlin|swift|json|xml|yaml|yml|bash|sh|shell|sql|php|c|cpp|csharp|cs|go|rust|ruby|dart|lua|md|markdown|text|txt)$/i;

function repairFences(lines) {
  var out = [], inFence = false;
  for (var i = 0; i < lines.length; i++) {
    var l = lines[i];
    var f = /^\s*(`{3,})\s*(.*)$/.exec(l);
    if (f) {
      var info = f[2].trim();
      if (inFence) {
        if (info && /^[*_]*\s*[\w+#.-]+$/.test(info)) continue;
        inFence = false;
        out.push('```');
      } else {
        inFence = true;
        var lang = info.replace(/^[*_\s]+/, '').replace(/[*_\s]+$/, '');
        out.push('```' + (/^[\w+#.-]*$/.test(lang) ? lang : ''));
      }
      continue;
    }
    if (!inFence) {
      var b = /^\s*`{1,2}\s*[*_]*\s*([A-Za-z+#]+)\s*$/.exec(l);
      if (b && FENCE_LANGS.test(b[1])) { inFence = true; out.push('```' + b[1].toLowerCase()); continue; }
      if (/^\s*`{1,2}\s*$/.test(l)) continue;
    }
    out.push(l);
  }
  return out;
}

function normalizeReply(src) {
  var t = String(src == null ? '' : src).replace(/\r\n?/g, '\n');
  if (t.indexOf('\n') === -1 && /\\n/.test(t)) t = t.replace(/\\n/g, '\n').replace(/\\t/g, '  ');
  t = t.replace(/<pre[^>]*>\s*<code([^>]*)>([\s\S]*?)<\/code>\s*<\/pre>/gi, function(m, attrs, code) {
    var lm = /language-([\w+#-]+)/.exec(attrs || '');
    return '\n```' + (lm ? lm[1] : '') + '\n' + decodeEntities(code) + '\n```\n';
  });
  t = t.replace(/~~~/g, '```');
  t = t.replace(/([^\n])(```)/g, '$1\n$2');
  t = t.replace(/^([ \t]*```)([\w+#-]+)[ \t]+(\S.*)$/gm, '$1$2\n$3');
  return fenceLooseCode(repairFences(t.split('\n'))).join('\n');
}

function toSpeech(t) {
  t = normalizeReply(t);
  var codeSaid = false;
  t = t.replace(/```[\s\S]*?(```|$)/g, function() {
    if (codeSaid) return ' ';
    codeSaid = true;
    return '\nTe dejé el código en pantalla.\n';
  });
  var tableSaid = false;
  t = t.replace(/(?:^[ \t]*\|.*\|[ \t]*(?:\n|$))+/gm, function() {
    if (tableSaid) return ' ';
    tableSaid = true;
    return '\nTe dejé una tabla en pantalla.\n';
  });
  t = t.replace(/!\[[^\]]*\]\([^)]*\)/g, ' ');
  t = t.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1');
  t = t.replace(/https?:\/\/\S+|www\.\S+/gi, ' enlace ');
  t = t.replace(/`([^`\n]*)`/g, function(m, c) { return (/[(){}\[\];=<>\\\/|$#@]/.test(c) || c.length > 30 ? ' ' : c); });
  t = t.replace(/<[^>]+>/g, ' ');
  t = t.replace(/^\s{0,3}#{1,6}\s*(.*)$/gm, '$1.');
  t = t.replace(/^\s*[-*+•]\s+/gm, '').replace(/^\s*\d{1,3}[.)]\s+/gm, '').replace(/^\s*>\s?/gm, '');
  t = t.replace(/^\s*\|?[-:| ]{3,}\|?\s*$/gm, ' ').replace(/\|/g, ', ');
  t = t.replace(/(?<![\p{L}\p{N}])[\p{L}\p{N}_$]+(?:\.[\p{L}\p{N}_$]+){2,}(?![\p{L}\p{N}])/gu, ' ');
  t = t.replace(/(?<![\p{L}\p{N}])[\p{L}\p{N}]+(?:_[\p{L}\p{N}]+)+(?![\p{L}\p{N}])/gu, ' ');
  t = t.replace(/(?<![\p{L}\p{N}])\p{Ll}+(?:\p{Lu}\p{Ll}+){2,}\p{N}*(?![\p{L}\p{N}])/gu, ' ');
  t = t.replace(/\d(?:[\d.,]*\d)?/g, function(m) { return m.replace(/\D/g, '').length >= 8 ? ' un número largo ' : m; });
  t = t.replace(/(?<![\p{L}\p{N}])(?=[A-Za-z_-]*\d)(?=[A-Za-z0-9_-]*[A-Za-z])[A-Za-z0-9_-]{14,}(?![\p{L}\p{N}])/gu, ' una cadena larga ');
  t = t.replace(/[A-Za-z0-9_-]{28,}/g, ' una cadena larga ');
  t = t.replace(/(\d)\.(?=\d{1,2}(?!\d)|\d{4,})/g, '$1,');
  t = t.replace(/%/g, ' por ciento').replace(/&/g, ' y ');
  t = t.replace(/[^\p{L}\p{N}\s.,;:!?¡¿'"()\-]/gu, ' ');
  t = t.split(/\n+/).map(function(l) { return l.replace(/\s+/g, ' ').trim(); }).filter(function(l) { return /[\p{L}\p{N}]/u.test(l); }).map(function(l) { return (/[.!?:;,]$/.test(l) ? l : l + '.'); }).join(' ');
  t = t.replace(/\s+([.,;:!?])/g, '$1').replace(/[,;:]+\s*([.!?])/g, '$1').replace(/([.!?])(\s*[.!?])+/g, '$1');
  return t.replace(/\s+/g, ' ').trim();
}

function splitText(text) {
  var sentences = text.match(/[^.!?¡¿]+[.!?]+|[^.!?¡¿]+$/g) || (text ? [text] : []);
  var out = [];
  for (var i = 0; i < sentences.length; i++) {
    var t = sentences[i].trim();
    if (!t) continue;
    while (t.length > 160) {
      var cut = t.lastIndexOf(',', 160);
      if (cut < 60) cut = t.lastIndexOf(' ', 160);
      if (cut < 40) cut = 160;
      out.push(t.slice(0, cut + 1).trim());
      t = t.slice(cut + 1).trim();
    }
    if (t) out.push(t);
  }
  var merged = [];
  for (var j = 0; j < out.length; j++) {
    var c = out[j];
    if (merged.length && merged[merged.length - 1].length < 24) merged[merged.length - 1] += ' ' + c;
    else merged.push(c);
  }
  return merged.filter(function(c) { return /[\p{L}\p{N}]/u.test(c); });
}

async function speak(raw, id, onFirst, setMood) {
  unlockAudio();
  var chunks = splitText(toSpeech(raw));
  if (!chunks.length) return;
  var base = typeof moodOf === 'function' ? (moodOf(raw) || 'neutral') : 'neutral';
  var voice = readVoice() || CONFIG.TTS_VOICE;
  CONFIG.TTS_VOICE = voice;

  if (isSys(voice)) {
    try {
      if (onFirst) onFirst();
      if (setMood) setMood(base);

      var textToSpeak = chunks.join(' ');
      var t0 = performance.now();
      lastLevelTs = 0;
      var pulse = function(now) {
        if (now - lastLevelTs >= 33) {
          lastLevelTs = now;
          var t = (now - t0) / 1000;
          setLevel((((Math.sin(t * 11) + 1) / 2) * 0.6).toFixed(3));
        }
        rafId = requestAnimationFrame(pulse);
      };
      rafId = requestAnimationFrame(pulse);

      if (TextToSpeech) {
        await TextToSpeech.speak({ text: textToSpeak, lang: 'es-ES', rate: 1.0, pitch: 1.0, volume: 1.0 });
      } else if (window.AndroidBridge && window.AndroidBridge.speak) {
        window.AndroidBridge.speak(textToSpeak);
        await new Promise(function(r) { setTimeout(r, Math.min(45000, 600 + textToSpeak.length * 65)); });
      }

      cancelAnimationFrame(rafId);
      setLevel(0);
    } catch (e) {}
    return;
  }

  var ctrl = new AbortController();
  ttsCtrl = ctrl;
  nextStart = 0;

  var jobs = chunks.map(function(chunk) {
    return fetchTTS(chunk, voice, ctrl.signal)
      .then(function(buf) { return audioCtx.decodeAudioData(buf.slice(0)).catch(function() { return { raw: buf }; }); })
      .catch(function() { return null; });
  });

  startLevelLoop();
  var tail = Promise.resolve();
  var first = true;

  var started = function(c) {
    return function() {
      if (id !== runId) return;
      if (first) { first = false; if (onFirst) onFirst(); }
      if (setMood && typeof moodOf === 'function') setMood(moodOf(c) || base);
    };
  };

  for (var k = 0; k < jobs.length; k++) {
    var item = await jobs[k];
    if (ctrl.signal.aborted || id !== runId) return;
    if (!item) continue;
    if (item.raw) {
      await tail;
      if (ctrl.signal.aborted || id !== runId) return;
      started(chunks[k])();
      await playBlob(item.raw);
      nextStart = 0;
      tail = Promise.resolve();
    } else {
      tail = scheduleBuffer(item, started(chunks[k]));
    }
  }
  await tail;
  if (id === runId) stopLevelLoop();
}

function stopAll() {
  runId++;
  if (ttsCtrl) { try { ttsCtrl.abort(); } catch (_) {} ttsCtrl = null; }
  sources.forEach(function(s) { try { s.onended = null; s.stop(); } catch (_) {} });
  sources = [];
  nextStart = 0;
  if (currentAudio) { try { currentAudio.pause(); } catch (_) {} currentAudio = null; }
  if (TextToSpeech) { try { TextToSpeech.stop(); } catch (_) {} }
  stopLevelLoop();
}
