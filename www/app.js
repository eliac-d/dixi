var state = 'idle';
var previewing = false;
var previewAudio = null;
var finishType = null;
var typeTimer = null;
var isListeningNative = false;
var chatHistory = [];

var CapacitorPlugins = window.Capacitor && window.Capacitor.Plugins ? window.Capacitor.Plugins : {};
var SpeechRecognition = CapacitorPlugins.SpeechRecognition;
var AppLauncher = CapacitorPlugins.AppLauncher;
var FloatingBubble = CapacitorPlugins.FloatingBubble;
var App = CapacitorPlugins.App;
var TextToSpeech = CapacitorPlugins.TextToSpeech;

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
var closeHistory = document.getElementById('closeHistory');

function saveHistory() {
  localStorage.setItem('orbit_history', JSON.stringify(chatHistory));
  renderHistory();
}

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
    div.onclick = function() {
      loadChat(index);
    };
    historyList.appendChild(div);
  });
}

function loadChat(index) {
  if(!messagesEl) return;
  messagesEl.innerHTML = '';
  document.body.classList.add('chat');
  chatHistory[index].messages.forEach(function(msg) {
    addMessageUI(msg.role, msg.content);
  });
  if(historyPanel) historyPanel.classList.remove('open');
}

function addMessageUI(role, text) {
  var m = document.createElement('div');
  m.className = 'msg ' + role;
  var b = document.createElement('div');
  b.className = 'body';
  if (role === 'ai') b.innerHTML = md(text);
  else b.textContent = text;
  m.appendChild(b);
  messagesEl.appendChild(m);
  scrollDown();
  return b;
}

menuBtn.addEventListener('click', function() {
  if(historyPanel) historyPanel.classList.add('open');
});
closeHistory.addEventListener('click', function() {
  if(historyPanel) historyPanel.classList.remove('open');
});

function setState(s) {
  window.state = s;
  document.body.dataset.state = s;
  if(statusEl) statusEl.textContent = { idle: 'toca para hablar', listening: 'escuchando…', thinking: 'pensando…', speaking: 'hablando…' }[s] || '';
  if(micBtn) micBtn.classList.toggle('on', s === 'listening');
  if(typeof touch === 'function') touch();
  if (s === 'thinking' && typeof startSymbols === 'function') startSymbols(); 
  else if(typeof stopSymbols === 'function') stopSymbols();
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

async function startListeningNative() {
  if (state !== 'idle') return;
  if(typeof unlockAudio === 'function') unlockAudio();
  finalTranscript = '';
  gotResult = false;
  setState('listening');

  if (!SpeechRecognition) {
    showError('El plugin de micrófono no está listo.');
    setState('idle');
    return;
  }

  try {
    var permission = await SpeechRecognition.requestPermissions();
    if (permission.speechRecognition !== 'granted') {
      showError('Permiso de micrófono denegado');
      setState('idle');
      return;
    }

    SpeechRecognition.removeAllListeners();
    
    SpeechRecognition.addListener('partialResults', function(data) {
      if (data.matches && data.matches.length > 0) {
        finalTranscript = data.matches[0];
        gotResult = true;
      }
    });

    SpeechRecognition.addListener('listeningState', function(data) {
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
    showError('Error de micrófono');
    setState('idle');
  }
}

function stopListeningNative() {
  if (isListeningNative && SpeechRecognition) {
    SpeechRecognition.stop();
    isListeningNative = false;
  }
}

function onCharTap() {
  if (typeof bump === 'function') bump('hop');
  if (typeof setMood === 'function') setMood('happy', 1000);
}

var charEl = document.getElementById('char');
if(charEl) charEl.addEventListener('click', onCharTap);
if(micBtn) micBtn.addEventListener('click', startListeningNative);

if(textInput) {
  textInput.addEventListener('input', function() {
    if(sendBtn) sendBtn.disabled = !textInput.value.trim();
    if(typeof touch === 'function') touch();
    if(typeof look === 'function') look(0, 7);
  });
  textInput.addEventListener('blur', function() { if(typeof look === 'function') look(0, 0); });
  textInput.addEventListener('keydown', function(e) {
    if (e.key === 'Enter' && !e.isComposing) submitText();
  });
}
if(sendBtn) sendBtn.addEventListener('click', submitText);

function submitText() {
  if(!textInput) return;
  var txt = textInput.value.trim();
  if (!txt) return;
  if(typeof unlockAudio === 'function') unlockAudio();
  textInput.value = '';
  if(sendBtn) sendBtn.disabled = true;
  if (state === 'listening') stopListeningNative();
  if(typeof bump === 'function') bump('nod');
  runPipeline(txt);
}

async function runPipeline(text) {
  if(typeof stopAll === 'function') stopAll();
  var id = ++runId;
  
  var currentChat = chatHistory[chatHistory.length - 1];
  if (!currentChat || currentChat.messages.length > 20) {
    currentChat = { title: text.substring(0, 30) + (text.length > 30 ? '...' : ''), messages: [] };
    chatHistory.push(currentChat);
  }
  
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
    if (id !== runId) {
      var m = aiBody.closest('.msg');
      if (m && !revealed) m.remove();
      return;
    }
    if (!reply) {
      aiBody.textContent = 'No recibí respuesta.';
      return setState('idle');
    }
    fallback = setTimeout(function() { reveal(reply); }, 3000);
    await speak(reply, id, function() {
      if (id !== runId) return;
      clearTimeout(fallback);
      reveal(reply);
      setState('speaking');
    }, typeof setMood === 'function' ? setMood : null);
    clearTimeout(fallback);
    reveal(reply);
    if (id === runId) {
      setState('idle');
    }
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

function scrollDown() {
  if(messagesEl) messagesEl.scrollTop = messagesEl.scrollHeight;
}

function showDots(body) {
  body.innerHTML = '<span class="dots"><span></span><span></span><span></span></span>';
}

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
  var L = src.replace(/\r/g, '').split('\n');
  var UL = /^\s*[-*+•]\s+/;
  var OL = /^\s*\d{1,3}[.)]\s+/;
  var TB = /^\s*\|.*\|\s*$/;
  var out = '', i = 0, para = [];
  var flush = function() {
    if (para.length) out += '<p>' + para.map(inl).join('<br>') + '</p>';
    para = [];
  };
  while (i < L.length) {
    var l = L[i];
    var m;
    if ((m = l.match(/^\s*```\s*([\w+#-]*)/))) {
      flush();
      var code = [];
      i++;
      while (i < L.length && !/^\s*```/.test(L[i])) { code.push(L[i]); i++; }
      i++;
      out += '<div class="code"><div class="code-head"><span>' + esc(m[1] || 'código') + '</span><button data-copy>Copiar</button></div><pre><code>' + esc(code.join('\n')) + '</code></pre></div>';
      continue;
    }
    if ((m = l.match(/^\s{0,3}(#{1,6})\s+(.*)$/))) {
      flush();
      var h = m[1].length < 3 ? 3 : 4;
      out += '<h' + h + '>' + inl(m[2]) + '</h' + h + '>';
      i++;
      continue;
    }
    if (/^\s*([-*_])\s*\1\s*\1[\s\-*_]*$/.test(l)) { flush(); out += '<hr>'; i++; continue; }
    if (UL.test(l) || OL.test(l)) {
      flush();
      var ord = OL.test(l);
      var re = ord ? OL : UL;
      var items = [];
      while (i < L.length && re.test(L[i])) { items.push(L[i].replace(re, '')); i++; }
      out += (ord ? '<ol>' : '<ul>') + items.map(function(x) { return '<li>' + inl(x) + '</li>'; }).join('') + (ord ? '</ol>' : '</ul>');
      continue;
    }
    if (/^\s*>/.test(l)) {
      flush();
      var q = [];
      while (i < L.length && /^\s*>/.test(L[i])) { q.push(L[i].replace(/^\s*>\s?/, '')); i++; }
      out += '<blockquote>' + q.map(inl).join('<br>') + '</blockquote>';
      continue;
    }
    if (TB.test(l)) {
      flush();
      var rows = [];
      while (i < L.length && TB.test(L[i])) { rows.push(L[i]); i++; }
      var cells = function(r) { return r.trim().replace(/^\||\|$/g, '').split('|').map(function(c) { return c.trim(); }); };
      var sep = rows.length > 1 && /^[\s|:-]+$/.test(rows[1]);
      var head = sep ? cells(rows[0]) : null;
      var body = rows.slice(sep ? 2 : 0).map(cells);
      out += '<div class="tbl"><table>' + (head ? '<tr>' + head.map(function(c) { return '<th>' + inl(c) + '</th>'; }).join('') + '</tr>' : '') + body.map(function(r) { return '<tr>' + r.map(function(c) { return '<td>' + inl(c) + '</td>'; }).join('') + '</tr>'; }).join('') + '</table></div>';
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
  var chars = Array.from(text);
  var step = Math.max(1, Math.round(chars.length / 350));
  var i = 0;
  finishType = function() {
    clearInterval(typeTimer);
    body.innerHTML = md(text);
    finishType = null;
  };
  typeTimer = setInterval(function() {
    i += step;
    if (i >= chars.length) return finishType();
    body.innerHTML = md(chars.slice(0, i).join(''));
    scrollDown();
  }, 20);
}

if(messagesEl) messagesEl.addEventListener('click', function(e) {
  var b = e.target.closest('[data-copy]');
  if (!b) return;
  var code = b.closest('.code').querySelector('code').textContent;
  if (navigator.clipboard) navigator.clipboard.writeText(code).then(function() {
    b.textContent = 'Copiado';
    setTimeout(function() { b.textContent = 'Copiar'; }, 1500);
  });
});

var FEM = /helena|sabina|laura|paulina|m[oó]nica|elvira|dalia|luc[ií]a|female|mujer|sof[ií]a|paloma|elena|camila|catalina|marisol|esperanza|salom[eé]|ximena|valentina|florencia|mar[ií]a/i;
var MAS = /pablo|jorge|ra[uú]l|diego|[aá]lvaro|male|hombre|juan|carlos|enrique|miguel|pedro|alonso|arnau|tom[aá]s|gonzalo|andr[eé]s|luciano|jaime|bernardo/i;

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
  var h = '<h4>Voces Dix</h4>';
  for (var i = 1; i <= 10; i++) h += optHtml(String(i), 'Voz ' + i, '');
  h += '<h4>Del dispositivo</h4>' + optHtml('system', 'Predeterminada', '');
  menu.innerHTML = h;
  menu.querySelectorAll('.opt').forEach(function(btn) {
    btn.classList.toggle('active', btn.dataset.v === CONFIG.TTS_VOICE);
    btn.addEventListener('click', function(e) {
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
  if(menu) menu.querySelectorAll('.opt').forEach(function(b) { b.classList.toggle('active', b.dataset.v === v); });
}

async function previewVoice(voice, btn) {
  if(typeof unlockAudio === 'function') unlockAudio();
  if(typeof stopAll === 'function') stopAll();
  setState('idle');
  window.previewing = true;
  btn.classList.add('loading');
  try {
    var sample = 'Hola, esta es mi voz.';
    if (isSys(voice)) {
      if (TextToSpeech) {
        await TextToSpeech.speak({ text: sample, lang: 'es-ES', rate: 1.0, pitch: 1.0, volume: 1.0 });
      }
    } else {
      var buffer = await fetchTTS(sample, voice);
      await new Promise(function(resolve, reject) {
        var url = URL.createObjectURL(new Blob([buffer], { type: 'audio/mpeg' }));
        var audio = new Audio(url);
        previewAudio = audio;
        audio.onended = function() { URL.revokeObjectURL(url); previewAudio = null; resolve(); };
        audio.onerror = function() { URL.revokeObjectURL(url); previewAudio = null; reject(); };
        audio.play().catch(reject);
      });
      if(typeof setMood === 'function') setMood('happy', 1200);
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

if(voiceBtn) voiceBtn.addEventListener('click', function(e) {
  e.stopPropagation();
  if(menu) menu.classList.toggle('open');
});
document.addEventListener('click', function(e) {
  if (menu && !menu.contains(e.target) && voiceBtn && !voiceBtn.contains(e.target)) menu.classList.remove('open');
  if (historyPanel && historyPanel.classList.contains('open') && !historyPanel.contains(e.target) && e.target !== menuBtn && !menuBtn.contains(e.target)) {
    historyPanel.classList.remove('open');
  }
});

if(messagesEl) {
  messagesEl.addEventListener('pointerdown', function() {
    if (menu) menu.classList.remove('open');
    if (historyPanel) historyPanel.classList.remove('open');
  });
}

buildMenu();
setActiveVoice(CONFIG.TTS_VOICE);

chatHistory = JSON.parse(localStorage.getItem('orbit_history')) || [];
renderHistory();

async function initAssistant() {
  try {
    if (SpeechRecognition) {
      await SpeechRecognition.requestPermissions();
    }
    setTimeout(async function() {
      try {
        if (FloatingBubble) {
          await FloatingBubble.showFloatingBubble();
        }
        if (App) {
          await App.minimizeApp();
        }
      } catch (e) {
        console.log("Error iniciando burbuja", e);
      }
    }, 1500);
  } catch (e) {}
}

initAssistant();