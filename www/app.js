var state = 'idle';
var previewing = false;
var previewAudio = null;
var finishType = null;
var typeTimer = null;
var isListeningNative = false;

const { SpeechRecognition, AppLauncher, FloatingBubble } = Capacitor.Plugins;

const statusEl = document.getElementById('status');
const errorEl = document.getElementById('error');
const messagesEl = document.getElementById('messages');
const textInput = document.getElementById('textInput');
const sendBtn = document.getElementById('sendBtn');
const micBtn = document.getElementById('micBtn');
const voiceBtn = document.getElementById('voiceBtn');
const voiceLabel = document.getElementById('voiceLabel');
const menu = document.getElementById('menu');

function setState(s) {
  window.state = s;
  document.body.dataset.state = s;
  if(statusEl) statusEl.textContent = { idle: 'toca para hablar', listening: 'escuchando…', thinking: 'pensando…', speaking: 'hablando…' }[s] || '';
  if(micBtn) micBtn.classList.toggle('on', s === 'listening');
  touch();
  if (s === 'thinking') startSymbols(); else stopSymbols();
  if (s === 'listening') setMood('curious');
  else if (mood === 'curious' && s !== 'listening') setMood(rest());
  if (s === 'idle') look(0, 0);
}

function showError(msg) {
  if(!errorEl) return;
  errorEl.textContent = msg;
  errorEl.classList.add('show');
  clearTimeout(showError._t);
  showError._t = setTimeout(() => errorEl.classList.remove('show'), 4500);
  setMood('sad', 2200);
}

async function startListeningNative() {
  if (state !== 'idle') return;
  unlockAudio();
  finalTranscript = '';
  gotResult = false;
  setState('listening');
  
  try {
    const permission = await SpeechRecognition.requestPermissions();
    if (permission.speechRecognition !== 'granted') {
      showError('Permiso de micrófono denegado');
      setState('idle');
      return;
    }

    SpeechRecognition.removeAllListeners();
    
    SpeechRecognition.addListener('partialResults', (data) => {
      if (data.matches && data.matches.length > 0) {
        finalTranscript = data.matches[0];
        gotResult = true;
      }
    });

    SpeechRecognition.addListener('listeningState', (data) => {
      if (data.status === 'stopped') {
        isListeningNative = false;
        if (gotResult && finalTranscript.trim()) {
          runPipeline(finalTranscript.trim());
        } else {
          setState('idle');
        }
      }
    });

    await SpeechRecognition.start({
      language: 'es-ES',
      maxResults: 1,
      partialResults: true,
      popup: false
    });
    
    isListeningNative = true;
  } catch (e) {
    showError('No se pudo activar el micrófono nativo');
    setState('idle');
  }
}

function stopListeningNative() {
  if (isListeningNative) {
    SpeechRecognition.stop();
    isListeningNative = false;
  }
}

function onCharTap() {
  if (window.previewing) return;
  unlockAudio();
  if (state === 'idle') startListeningNative();
  else if (state === 'listening') stopListeningNative();
  else {
    stopAll();
    setState('idle');
    setMood('angry', 1000);
  }
}

if(char) char.addEventListener('click', onCharTap);
if(micBtn) micBtn.addEventListener('click', onCharTap);

if(textInput) textInput.addEventListener('input', () => {
  sendBtn.disabled = !textInput.value.trim();
  touch();
  look(0, 7);
});
if(textInput) textInput.addEventListener('blur', () => look(0, 0));
if(textInput) textInput.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && !e.isComposing) submitText();
});
if(sendBtn) sendBtn.addEventListener('click', submitText);

function submitText() {
  const txt = textInput.value.trim();
  if (!txt) return;
  unlockAudio();
  textInput.value = '';
  sendBtn.disabled = true;
  if (state === 'listening') stopListeningNative();
  bump('nod');
  runPipeline(txt);
}

async function runPipeline(text) {
  stopAll();
  const id = ++runId;
  addMessage('user', text);
  const aiBody = addMessage('ai');
  showDots(aiBody);
  setState('thinking');
  const um = moodOf(text);
  if (um) setMood(um, 2000);
  let revealed = false;
  let fallback = null;
  const reveal = (reply) => {
    if (revealed) return;
    revealed = true;
    if (id !== runId) aiBody.innerHTML = md(reply);
    else typeInto(aiBody, reply);
  };
  try {
    const reply = await callAI(text);
    if (id !== runId) {
      const m = aiBody.closest('.msg');
      if (m && !revealed) m.remove();
      return;
    }
    if (!reply) {
      aiBody.textContent = 'No recibí respuesta. Intenta de nuevo.';
      setMood('sad', 2000);
      return setState('idle');
    }
    fallback = setTimeout(() => reveal(reply), 3000);
    await speak(reply, id, () => {
      if (id !== runId) return;
      clearTimeout(fallback);
      reveal(reply);
      setState('speaking');
    }, setMood);
    clearTimeout(fallback);
    reveal(reply);
    if (id === runId) {
      setMood(rest());
      setState('idle');
    }
  } catch (e) {
    console.error(e);
    clearTimeout(fallback);
    if (id !== runId) return;
    aiBody.textContent = 'No pude conectarme. Revisa tu conexión e intenta de nuevo.';
    showError('Error de conexión');
    setState('idle');
  }
}

function addMessage(role, text) {
  if(!messagesEl) return { innerHTML: '', closest: () => null };
  document.body.classList.add('chat');
  const m = document.createElement('div');
  m.className = 'msg ' + role;
  const b = document.createElement('div');
  b.className = 'body';
  if (text) b.textContent = text;
  m.appendChild(b);
  messagesEl.appendChild(m);
  scrollDown();
  return b;
}

function scrollDown() {
  if(messagesEl) messagesEl.scrollTop = messagesEl.scrollHeight;
}

function showDots(body) {
  body.innerHTML = '<span class="dots"><span></span><span></span><span></span></span>';
}

const esc = (s) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

function inl(s) {
  return s.split(/(`[^`\n]+`)/).map((p, k) => {
    if (k % 2) return '<code>' + esc(p.slice(1, -1)) + '</code>';
    p = esc(p);
    p = p.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');
    p = p.replace(/\*\*([^*]+)\*\*|__([^_]+)__/g, (m, a, b) => '<strong>' + (a || b) + '</strong>');
    p = p.replace(/(^|[^*\w])\*([^*\s][^*]*)\*(?!\*)/g, '$1<em>$2</em>');
    p = p.replace(/~~([^~]+)~~/g, '<del>$1</del>');
    return p;
  }).join('');
}

function md(src) {
  const L = src.replace(/\r/g, '').split('\n');
  const UL = /^\s*[-*+•]\s+/;
  const OL = /^\s*\d{1,3}[.)]\s+/;
  const TB = /^\s*\|.*\|\s*$/;
  let out = '', i = 0, para = [];
  const flush = () => {
    if (para.length) out += '<p>' + para.map(inl).join('<br>') + '</p>';
    para = [];
  };
  while (i < L.length) {
    const l = L[i];
    let m;
    if ((m = l.match(/^\s*```\s*([\w+#-]*)/))) {
      flush();
      const code = [];
      i++;
      while (i < L.length && !/^\s*```/.test(L[i])) { code.push(L[i]); i++; }
      i++;
      out += '<div class="code"><div class="code-head"><span>' + esc(m[1] || 'código') + '</span><button data-copy>Copiar</button></div><pre><code>' + esc(code.join('\n')) + '</code></pre></div>';
      continue;
    }
    if ((m = l.match(/^\s{0,3}(#{1,6})\s+(.*)$/))) {
      flush();
      const h = m[1].length < 3 ? 3 : 4;
      out += '<h' + h + '>' + inl(m[2]) + '</h' + h + '>';
      i++;
      continue;
    }
    if (/^\s*([-*_])\s*\1\s*\1[\s\-*_]*$/.test(l)) { flush(); out += '<hr>'; i++; continue; }
    if (UL.test(l) || OL.test(l)) {
      flush();
      const ord = OL.test(l);
      const re = ord ? OL : UL;
      const items = [];
      while (i < L.length && re.test(L[i])) { items.push(L[i].replace(re, '')); i++; }
      out += (ord ? '<ol>' : '<ul>') + items.map((x) => '<li>' + inl(x) + '</li>').join('') + (ord ? '</ol>' : '</ul>');
      continue;
    }
    if (/^\s*>/.test(l)) {
      flush();
      const q = [];
      while (i < L.length && /^\s*>/.test(L[i])) { q.push(L[i].replace(/^\s*>\s?/, '')); i++; }
      out += '<blockquote>' + q.map(inl).join('<br>') + '</blockquote>';
      continue;
    }
    if (TB.test(l)) {
      flush();
      const rows = [];
      while (i < L.length && TB.test(L[i])) { rows.push(L[i]); i++; }
      const cells = (r) => r.trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim());
      const sep = rows.length > 1 && /^[\s|:-]+$/.test(rows[1]);
      const head = sep ? cells(rows[0]) : null;
      const body = rows.slice(sep ? 2 : 0).map(cells);
      out += '<div class="tbl"><table>' + (head ? '<tr>' + head.map((c) => '<th>' + inl(c) + '</th>').join('') + '</tr>' : '') + body.map((r) => '<tr>' + r.map((c) => '<td>' + inl(c) + '</td>').join('') + '</tr>').join('') + '</table></div>';
      continue;
    }
    if (!l.trim()) { flush(); i++; continue; }
    para.push(l);
    i++;
  }
  flush();
  return out;
}

function typeInto(body, text) {
  clearInterval(typeTimer);
  const chars = Array.from(text);
  const step = Math.max(1, Math.round(chars.length / 350));
  let i = 0;
  finishType = () => {
    clearInterval(typeTimer);
    body.innerHTML = md(text);
    finishType = null;
  };
  typeTimer = setInterval(() => {
    i += step;
    if (i >= chars.length) return finishType();
    body.innerHTML = md(chars.slice(0, i).join(''));
    scrollDown();
  }, 20);
}

if(messagesEl) messagesEl.addEventListener('click', (e) => {
  const b = e.target.closest('[data-copy]');
  if (!b) return;
  const code = b.closest('.code').querySelector('code').textContent;
  if (navigator.clipboard) navigator.clipboard.writeText(code).then(() => {
    b.textContent = 'Copiado';
    setTimeout(() => { b.textContent = 'Copiar'; }, 1500);
  });
});

const FEM = /helena|sabina|laura|paulina|m[oó]nica|elvira|dalia|luc[ií]a|female|mujer|sof[ií]a|paloma|elena|camila|catalina|marisol|esperanza|salom[eé]|ximena|valentina|florencia|mar[ií]a/i;
const MAS = /pablo|jorge|ra[uú]l|diego|[aá]lvaro|male|hombre|juan|carlos|enrique|miguel|pedro|alonso|arnau|tom[aá]s|gonzalo|andr[eé]s|luciano|jaime|bernardo/i;

function gender(name) {
  if (FEM.test(name)) return 'mujer';
  if (MAS.test(name)) return 'hombre';
  return '';
}

function optHtml(v, name, tag) {
  return '<button class="opt" data-v="' + esc(v) + '"><span class="dot"></span><span class="name">' + esc(name) + '</span><span class="tag">' + tag + '</span></button>';
}

function voiceName(v) {
  if (v === 'system') return 'Predeterminada';
  if (v.startsWith('sys:')) return v.slice(4).replace(/^(Microsoft|Google)\s*/i, '');
  return 'Voz ' + v;
}

function buildMenu() {
  if(!menu) return;
  let h = '<h4>Voces Dix</h4>';
  for (let i = 1; i <= 10; i++) h += optHtml(String(i), 'Voz ' + i, '');
  h += '<h4>Del dispositivo</h4>' + optHtml('system', 'Predeterminada', '');
  let voices = [];
  try { voices = speechSynthesis.getVoices().filter((v) => /^es/i.test(v.lang)); } catch (_) {}
  voices.forEach((v) => { h += optHtml('sys:' + v.name, voiceName('sys:' + v.name), gender(v.name)); });
  menu.innerHTML = h;
  menu.querySelectorAll('.opt').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.v === CONFIG.TTS_VOICE);
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      if (btn.classList.contains('loading')) return;
      setActiveVoice(btn.dataset.v);
      previewVoice(btn.dataset.v, btn);
    });
  });
}

function setActiveVoice(v) {
  CONFIG.TTS_VOICE = v;
  localStorage.setItem('dixhub_tts_voice', v);
  if(voiceLabel) voiceLabel.textContent = voiceName(v);
  if(menu) menu.querySelectorAll('.opt').forEach((b) => b.classList.toggle('active', b.dataset.v === v));
}

async function previewVoice(voice, btn) {
  unlockAudio();
  stopAll();
  setState('idle');
  if (previewAudio) { try { previewAudio.pause(); } catch (_) {} previewAudio = null; }
  window.previewing = true;
  btn.classList.add('loading');
  try {
    const sample = 'Hola, esta es mi voz.';
    if (isSys(voice)) {
      await new Promise((resolve, reject) => {
        const u = new SpeechSynthesisUtterance(sample);
        const vo = findVoice(voice);
        u.lang = vo ? vo.lang : CONFIG.LANG;
        if (vo) u.voice = vo;
        u.onend = resolve;
        u.onerror = reject;
        speechSynthesis.speak(u);
      });
    } else {
      const buffer = await fetchTTS(sample, voice);
      await new Promise((resolve, reject) => {
        const url = URL.createObjectURL(new Blob([buffer], { type: 'audio/mpeg' }));
        const audio = new Audio(url);
        previewAudio = audio;
        audio.onended = () => { URL.revokeObjectURL(url); previewAudio = null; resolve(); };
        audio.onerror = () => { URL.revokeObjectURL(url); previewAudio = null; reject(); };
        audio.play().catch(reject);
      });
      setMood('happy', 1200);
    }
    btn.classList.remove('invalid');
  } catch (e) {
    btn.classList.add('invalid');
    showError('Voz no disponible');
  } finally {
    btn.classList.remove('loading');
    window.previewing = false;
  }
}

if(voiceBtn) voiceBtn.addEventListener('click', (e) => {
  e.stopPropagation();
  if(menu) menu.classList.toggle('open');
});
document.addEventListener('click', (e) => {
  if (menu && !menu.contains(e.target) && voiceBtn && !voiceBtn.contains(e.target)) menu.classList.remove('open');
});

buildMenu();
setActiveVoice(CONFIG.TTS_VOICE);
if ('speechSynthesis' in window) {
  speechSynthesis.onvoiceschanged = () => { buildMenu(); setActiveVoice(CONFIG.TTS_VOICE); };
}

async function requestNativePermissions() {
  try { await SpeechRecognition.requestPermissions(); } catch (e) {}
}

async function openAssistantSettings() {
  try {
    await AppLauncher.openUrl({ url: 'intent:#Intent;action=android.settings.VOICE_INPUT_SETTINGS;end' });
  } catch (e) { showError('No se pudieron abrir los ajustes de asistente'); }
}

async function showFloatingBubble() {
  try {
    await FloatingBubble.showFloatingBubble();
  } catch (e) {
    showError('No se pudo mostrar la burbuja flotante');
  }
}

FloatingBubble.addListener('onBubbleMessage', (data) => {
  console.log('Mensaje desde la burbuja:', data);
});

setTimeout(() => {
  requestNativePermissions();
  showFloatingBubble();
}, 2000);