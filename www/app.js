var state = 'idle';
var previewing = false;
var previewAudio = null;
var finishType = null;
var typeTimer = null;
var isDictating = false;
var dictationId = 0;
var activeWebRec = null;
var chatHistory = [];
var currentSessionIndex = -1;
var activeSpeakBtn = null;

var CapacitorPlugins = window.Capacitor && window.Capacitor.Plugins ? window.Capacitor.Plugins : {};
var SpeechRecognition = CapacitorPlugins.SpeechRecognition;
var AppLauncher = CapacitorPlugins.AppLauncher;
var App = CapacitorPlugins.App;
var TextToSpeech = CapacitorPlugins.TextToSpeech;
var NativeFloatingBubble = CapacitorPlugins.NativeFloatingBubble;
var InstalledApps = CapacitorPlugins.InstalledApps;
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
var autoReadBtn = document.getElementById('autoReadBtn');
var profileBtn = document.getElementById('profileBtn');
var logoutBtn = document.getElementById('logoutBtn');

var APP_MAP = {
  'x': ['com.twitter.android'],
  'twitter': ['com.twitter.android'],
  'whatsapp': ['com.whatsapp'],
  'whatsapp business': ['com.whatsapp.w4b'],
  'facebook': ['com.facebook.katana'],
  'messenger': ['com.facebook.orca'],
  'instagram': ['com.instagram.android'],
  'youtube': ['com.google.android.youtube'],
  'tiktok': ['com.zhiliaoapp.musically', 'com.ss.android.ugc.trill'],
  'spotify': ['com.spotify.music'],
  'telegram': ['org.telegram.messenger'],
  'gmail': ['com.google.android.gm'],
  'chrome': ['com.android.chrome'],
  'maps': ['com.google.android.apps.maps'],
  'google maps': ['com.google.android.apps.maps'],
  'calendario': ['com.google.android.calendar', 'com.android.calendar'],
  'reloj': ['com.google.android.deskclock', 'com.android.deskclock'],
  'calculadora': ['com.google.android.calculator', 'com.miui.calculator', 'com.android.calculator2'],
  'camara': ['com.android.camera', 'com.android.camera2', 'com.google.android.GoogleCamera'],
  'galeria': ['com.miui.gallery', 'com.google.android.apps.photos', 'com.android.gallery3d'],
  'fotos': ['com.google.android.apps.photos'],
  'telefono': ['com.google.android.dialer', 'com.android.dialer'],
  'contactos': ['com.google.android.contacts', 'com.android.contacts'],
  'mensajes': ['com.google.android.apps.messaging', 'com.android.mms'],
  'ajustes': ['com.android.settings'],
  'configuracion': ['com.android.settings'],
  'play store': ['com.android.vending']
};

var NOT_FOUND_MESSAGES = [
  "No encontré la aplicación {app} en tu dispositivo. ¿Estás seguro de que la tienes instalada?",
  "Parece que no tienes {app} instalada en este teléfono.",
  "Busqué en tu dispositivo pero no encontré ninguna aplicación llamada {app}.",
  "Lo siento, no pude encontrar {app}. Quizás necesitas descargarla primero.",
  "No logré abrir {app}. Verifica si está instalada o si el nombre está bien escrito."
];

function normalizeText(s) {
  return String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();
}

function displayName(q) {
  return q.charAt(0).toUpperCase() + q.slice(1);
}

async function loadInstalledApps() {
  if (!InstalledApps) return;
  try {
    var result = await InstalledApps.getInstalledApps({ includeSystemApps: false });
    var apps = (result && result.apps) || [];
    var simplified = apps.map(function(a) {
      return {
        packageName: a.packageName,
        appName: a.appName || a.name || ''
      };
    });
    localStorage.setItem('orbit_installed_apps', JSON.stringify(simplified));
    localStorage.setItem('orbit_installed_apps_ts', Date.now().toString());
  } catch (e) {}
}

function getInstalledAppsCache() {
  try {
    var raw = localStorage.getItem('orbit_installed_apps');
    return raw ? JSON.parse(raw) : [];
  } catch (e) { return []; }
}

function cacheAge() {
  try {
    var ts = parseInt(localStorage.getItem('orbit_installed_apps_ts') || '0', 10);
    return Date.now() - ts;
  } catch (e) { return Infinity; }
}

function getLearnedAliases() {
  try {
    var raw = localStorage.getItem('orbit_app_aliases_v2');
    return raw ? JSON.parse(raw) : {};
  } catch (e) { return {}; }
}

function saveLearnedAlias(spokenName, packageName) {
  try {
    var aliases = getLearnedAliases();
    aliases[normalizeText(spokenName)] = packageName;
    localStorage.setItem('orbit_app_aliases_v2', JSON.stringify(aliases));
  } catch (e) {}
}

function parseOpenQuery(text) {
  var t = normalizeText(text);
  var m = t.match(/\b(?:abre|abrir|abreme|abrime|abra|inicia|iniciar|ejecuta|ejecutar|lanza|lanzar)\s+(?:(?:la|el|mi)\s+)?(?:(?:app|aplicacion)\s+(?:de\s+)?)?(.+)/);
  if (!m) return null;
  var raw = m[1].trim();
  if (/^[a-z0-9_]+(\.[a-z0-9_]+)+$/.test(raw)) return raw;
  var q = raw
    .replace(/[.,;:!?¿¡"']/g, ' ')
    .replace(/\s+/g, ' ')
    .replace(/\s+(por favor|porfa|ahora|ya|please)$/, '')
    .trim();
  if (!q || q.split(' ').length > 4) return null;
  return q;
}

function scoreApp(n, q) {
  if (!n || !q) return 0;
  if (n === q) return 100;
  if (q.length >= 2 && n.indexOf(q) === 0) return 80 - Math.min(20, n.length - q.length);
  if (q.length >= 3 && n.indexOf(q) !== -1) return 60 - Math.min(20, n.length - q.length);
  if (n.length >= 3 && q.indexOf(n) !== -1) return 30 + Math.min(20, n.length);
  return 0;
}

function findApp(query) {
  if (/^[a-z0-9_]+(\.[a-z0-9_]+)+$/.test(query)) {
    return { packages: [query], appName: query };
  }

  var aliases = getLearnedAliases();
  if (aliases[query]) {
    return { packages: [aliases[query]], appName: displayName(query) };
  }

  var apps = getInstalledAppsCache();
  var best = null;
  var bestScore = 0;
  apps.forEach(function(a) {
    var s = scoreApp(normalizeText(a.appName), query);
    if (s > bestScore) { bestScore = s; best = a; }
  });

  if (best && bestScore >= 100) {
    return { packages: [best.packageName], appName: best.appName };
  }

  if (APP_MAP[query]) {
    return { packages: APP_MAP[query], appName: displayName(query) };
  }

  if (best) {
    return { packages: [best.packageName], appName: best.appName };
  }

  return null;
}

async function launchPackage(pkg) {
  if (!AppLauncher) return false;
  try {
    var res = await AppLauncher.openUrl({ url: pkg });
    return !!(res && res.completed !== false);
  } catch (e) {
    return false;
  }
}

async function tryOpenApp(text) {
  var query = parseOpenQuery(text);
  if (!query) return false;

  if (!getInstalledAppsCache().length) {
    await loadInstalledApps();
  }

  var result = findApp(query);
  if (!result && cacheAge() > 600000) {
    await loadInstalledApps();
    result = findApp(query);
  }
  if (!result) return false;

  addMessage('user', text);
  if (currentSessionIndex === -1) {
    chatHistory.push({ title: text.substring(0, 30) + (text.length > 30 ? '...' : ''), messages: [] });
    currentSessionIndex = chatHistory.length - 1;
  }
  var currentChat = chatHistory[currentSessionIndex];
  currentChat.messages.push({ role: 'user', content: text });
  saveHistory();

  var aiBody = addMessage('ai');
  aiBody.textContent = 'Abriendo ' + result.appName + '...';
  document.body.classList.add('chat');
  scrollDown();

  if (!AppLauncher) {
    aiBody.textContent = 'Falta el plugin para abrir aplicaciones.';
    return true;
  }

  if (NativeFloatingBubble) {
    try { await NativeFloatingBubble.show(); } catch (e) {}
  }

  var opened = null;
  for (var i = 0; i < result.packages.length; i++) {
    if (await launchPackage(result.packages[i])) {
      opened = result.packages[i];
      break;
    }
  }

  if (opened) {
    saveLearnedAlias(query, opened);
    return true;
  }

  if (NativeFloatingBubble && typeof NativeFloatingBubble.hide === 'function') {
    try { await NativeFloatingBubble.hide(); } catch (e) {}
  }
  var randomMsg = NOT_FOUND_MESSAGES[Math.floor(Math.random() * NOT_FOUND_MESSAGES.length)];
  aiBody.textContent = randomMsg.replace('{app}', result.appName || query);
  scrollDown();
  return true;
}

function haltMediaAndSpeech() {
  if (typeof stopAll === 'function') stopAll();
  if (previewAudio) {
    try { previewAudio.pause(); } catch (e) {}
    previewAudio = null;
  }
  if (TextToSpeech && typeof TextToSpeech.stop === 'function') {
    try { TextToSpeech.stop(); } catch (e) {}
  }
  if (activeSpeakBtn) {
    activeSpeakBtn.classList.remove('active');
    activeSpeakBtn.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M11 5 6 9H2v6h4l5 4z"/><path d="M15.5 8.5a5 5 0 0 1 0 7"/></svg><span>Escuchar</span>';
    activeSpeakBtn = null;
  }
  if (window.state === 'speaking') setState('idle');
}

function setupMediaSession() {
  if (!('mediaSession' in navigator)) return;
  try {
    navigator.mediaSession.metadata = new MediaMetadata({
      title: 'Orbit',
      artist: 'DixHub'
    });
    navigator.mediaSession.setActionHandler('pause', function() { haltMediaAndSpeech(); });
    navigator.mediaSession.setActionHandler('stop', function() { haltMediaAndSpeech(); });
  } catch (e) {}
}

function stopDictationOnly() {
  dictationId++;
  isDictating = false;
  if (micBtn) micBtn.classList.remove('on');
  if (activeWebRec) {
    try { activeWebRec.onresult = null; activeWebRec.onerror = null; activeWebRec.onend = null; activeWebRec.stop(); } catch (e) {}
    activeWebRec = null;
  }
  if (SpeechRecognition) {
    try { if (SpeechRecognition.removeAllListeners) SpeechRecognition.removeAllListeners(); } catch (e) {}
    try { if (SpeechRecognition.stop) SpeechRecognition.stop(); } catch (e) {}
  }
  if (window.state === 'listening') setState('idle');
}

if (App && typeof App.addListener === 'function') {
  App.addListener('backButton', function() {
    if (menu && menu.classList.contains('open')) { menu.classList.remove('open'); return; }
    if (historyPanel && historyPanel.classList.contains('open')) { historyPanel.classList.remove('open'); return; }
    if (document.body.classList.contains('chat')) { newChat(); return; }
    stopDictationOnly();
    haltMediaAndSpeech();
    if (typeof App.exitApp === 'function') App.exitApp();
  });

  App.addListener('appStateChange', function(info) {
    if (info && info.isActive === false) {
      stopDictationOnly();
      haltMediaAndSpeech();
      if (NativeFloatingBubble) {
        NativeFloatingBubble.show().catch(function(){});
      }
    } else if (info && info.isActive === true && window.state === 'idle') {
      refreshHistory();
      if (NativeFloatingBubble) {
        NativeFloatingBubble.hide().catch(function(){});
      }
    }
  });
}

if (profileBtn) {
  profileBtn.addEventListener('click', function() { window.location.href = 'profile.html'; });
}

if (logoutBtn) {
  logoutBtn.addEventListener('click', function() {
    if (confirm('¿Estás seguro de que quieres cerrar sesión?')) {
      stopDictationOnly();
      haltMediaAndSpeech();
      localStorage.removeItem('orbit_api_key');
      window.location.replace('login.html');
    }
  });
}

function readAutoRead() {
  try {
    var v = localStorage.getItem('orbit_auto_read');
    return v === null ? true : v === '1';
  } catch (e) { return true; }
}

function persistAutoRead(v) {
  try { localStorage.setItem('orbit_auto_read', v ? '1' : '0'); } catch (e) {}
}

var autoRead = readAutoRead();
if (autoReadBtn) {
  autoReadBtn.classList.toggle('on', autoRead);
  autoReadBtn.addEventListener('click', function() {
    autoRead = !autoRead;
    persistAutoRead(autoRead);
    autoReadBtn.classList.toggle('on', autoRead);
    if (!autoRead) haltMediaAndSpeech();
  });
}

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

function resizeInput() {
  if (!textInput) return;
  textInput.style.height = 'auto';
  textInput.style.height = textInput.scrollHeight + 'px';
  if (sendBtn) sendBtn.disabled = !textInput.value.trim();
}

textInput.addEventListener('input', resizeInput);

function saveHistory() {
  var json = JSON.stringify(chatHistory);
  localStorage.setItem('orbit_history', json);
  if (AndroidBridge && AndroidBridge.saveChat) AndroidBridge.saveChat(json);
  renderHistory();
}

function loadHistory() {
  var json = '[]';
  if (AndroidBridge && AndroidBridge.loadChat) json = AndroidBridge.loadChat();
  else json = localStorage.getItem('orbit_history') || '[]';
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
  if (document.visibilityState === 'hidden') {
    stopDictationOnly();
    haltMediaAndSpeech();
  } else if (document.visibilityState === 'visible' && window.state === 'idle') {
    refreshHistory();
  }
});

window.addEventListener('pagehide', function() {
  stopDictationOnly();
  haltMediaAndSpeech();
});

function renderHistory() {
  if (!historyList) return;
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

function attachAiActions(msgEl, rawText) {
  var bar = msgEl.querySelector('.msg-actions');
  if (bar) bar.remove();
  bar = document.createElement('div');
  bar.className = 'msg-actions';

  var copyBtn = document.createElement('button');
  copyBtn.type = 'button';
  copyBtn.className = 'act-btn';
  copyBtn.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg><span>Copiar</span>';
  copyBtn.addEventListener('click', function() {
    if (typeof copyText === 'function') {
      copyText(rawText).then(function() {
        var sp = copyBtn.querySelector('span');
        if (sp) sp.textContent = 'Copiado';
        setTimeout(function() { if (sp) sp.textContent = 'Copiar'; }, 1500);
      });
    }
  });

  var speakBtn = document.createElement('button');
  speakBtn.type = 'button';
  speakBtn.className = 'act-btn';
  var setBtnLabel = function(playing) {
    speakBtn.classList.toggle('active', playing);
    speakBtn.innerHTML = playing
      ? '<svg viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="6" width="12" height="12" rx="2"/></svg><span>Detener</span>'
      : '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M11 5 6 9H2v6h4l5 4z"/><path d="M15.5 8.5a5 5 0 0 1 0 7"/></svg><span>Escuchar</span>';
  };
  setBtnLabel(false);

  speakBtn.addEventListener('click', async function() {
    var wasActive = activeSpeakBtn === speakBtn;
    haltMediaAndSpeech();
    if (wasActive) return;
    var id = ++runId;
    activeSpeakBtn = speakBtn;
    setBtnLabel(true);
    setState('speaking');
    setupMediaSession();
    try {
      await speak(rawText, id, function() {
        if (id === runId) setState('speaking');
      }, typeof setMood === 'function' ? setMood : null);
    } catch (e) {}
    if (activeSpeakBtn === speakBtn) {
      activeSpeakBtn = null;
      setBtnLabel(false);
    }
    if (id === runId) setState('idle');
  });

  bar.appendChild(copyBtn);
  bar.appendChild(speakBtn);
  msgEl.appendChild(bar);
}

function newChat() {
  stopDictationOnly();
  haltMediaAndSpeech();
  document.body.classList.remove('chat');
  messagesEl.innerHTML = '';
  currentSessionIndex = -1;
  textInput.value = '';
  textInput.style.height = 'auto';
  sendBtn.disabled = true;
  if (typeof resetModelSession === 'function') resetModelSession();
  if (typeof setActiveModel === 'function') setActiveModel('chat');
  if (historyPanel) historyPanel.classList.remove('open');
  if (typeof setState === 'function') setState('idle');
}

function loadChat(index) {
  if (!messagesEl) return;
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
    if (msg.role === 'ai') attachAiActions(m, msg.content);
    messagesEl.appendChild(m);
  });
  scrollDown();
  if (historyPanel) historyPanel.classList.remove('open');
}

newChatBtn.addEventListener('click', newChat);
menuBtn.addEventListener('click', function() { if (historyPanel) historyPanel.classList.add('open'); });
closeHistory.addEventListener('click', function() { if (historyPanel) historyPanel.classList.remove('open'); });

function setState(s) {
  window.state = s;
  document.body.dataset.state = s;
  if (statusEl) statusEl.textContent = { idle: 'toca para hablar', listening: 'escuchando…', thinking: 'pensando…', speaking: 'hablando…' }[s] || '';
  if (micBtn) micBtn.classList.toggle('on', s === 'listening');
  if (typeof touch === 'function') touch();
  if (s === 'thinking' && typeof startSymbols === 'function') startSymbols(); else if (typeof stopSymbols === 'function') stopSymbols();
  if (s === 'listening' && typeof setMood === 'function') setMood('curious');
  else if (typeof mood !== 'undefined' && mood === 'curious' && s !== 'listening' && typeof setMood === 'function') setMood(rest());
  if (s === 'idle' && typeof look === 'function') look(0, 0);
}

function showError(msg) {
  if (!errorEl) return;
  errorEl.textContent = msg;
  errorEl.classList.add('show');
  clearTimeout(showError._t);
  showError._t = setTimeout(function() { errorEl.classList.remove('show'); }, 4500);
  if (typeof setMood === 'function') setMood('sad', 2200);
}

function finishDictation(myId) {
  if (!isDictating || myId !== dictationId) return;
  stopDictationOnly();
  if (textInput && textInput.value.trim()) submitText();
}

async function toggleDictation() {
  if (isDictating) {
    stopDictationOnly();
    return;
  }

  var myId = ++dictationId;

  if (!SpeechRecognition) {
    var WebSpeech = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!WebSpeech) {
      showError('Falta el plugin de micrófono en la app.');
      return;
    }
    try {
      var rec = new WebSpeech();
      activeWebRec = rec;
      rec.lang = 'es-ES';
      rec.interimResults = true;
      rec.maxAlternatives = 1;
      isDictating = true;
      if (micBtn) micBtn.classList.add('on');
      textInput.value = '';
      resizeInput();
      setState('listening');
      rec.onresult = function(ev) {
        if (!isDictating || myId !== dictationId) return;
        var resText = '';
        for (var i = 0; i < ev.results.length; i++) resText += ev.results[i][0].transcript;
        textInput.value = resText.trim();
        resizeInput();
      };
      rec.onerror = function() {
        if (myId !== dictationId) return;
        stopDictationOnly();
        showError('No se pudo activar el micrófono.');
      };
      rec.onend = function() { finishDictation(myId); };
      rec.start();
    } catch (e) {
      stopDictationOnly();
      showError('Micrófono no disponible.');
    }
    return;
  }

  try {
    var permission = await SpeechRecognition.requestPermissions();
    if (myId !== dictationId) return;
    var granted = permission && (permission.speechRecognition === 'granted' || permission.status === 'granted');
    if (!granted) {
      showError('Permiso de micrófono denegado.');
      return;
    }

    isDictating = true;
    if (micBtn) micBtn.classList.add('on');
    textInput.value = '';
    resizeInput();

    if (SpeechRecognition.removeAllListeners) await SpeechRecognition.removeAllListeners();
    if (!isDictating || myId !== dictationId) return;

    var gotPartial = false;

    SpeechRecognition.addListener('partialResults', function(data) {
      if (!isDictating || myId !== dictationId) return;
      if (data && data.matches && data.matches.length > 0) {
        gotPartial = true;
        textInput.value = data.matches[0];
        resizeInput();
      }
    });

    SpeechRecognition.addListener('listeningState', function(data) {
      if (!isDictating || myId !== dictationId) return;
      if (data && data.status === 'stopped' && gotPartial) finishDictation(myId);
    });

    setState('listening');

    var result = await SpeechRecognition.start({
      language: 'es-ES',
      maxResults: 5,
      prompt: 'Habla ahora',
      partialResults: true,
      popup: false
    });

    if (!isDictating || myId !== dictationId) return;
    if (result && result.matches && result.matches.length > 0) {
      textInput.value = result.matches[0];
      resizeInput();
      finishDictation(myId);
    } else if (gotPartial && textInput.value.trim()) {
      finishDictation(myId);
    } else {
      stopDictationOnly();
    }
  } catch (e) {
    if (myId !== dictationId) return;
    stopDictationOnly();
    showError('Micrófono no disponible.');
  }
}

function onCharTap() {
  if (typeof bump === 'function') bump('hop');
  charEl.classList.add('spinning');
  if (typeof setMood === 'function') setMood('happy', 1500);
  setTimeout(function() { charEl.classList.remove('spinning'); }, 1500);
}

if (charEl) charEl.addEventListener('click', onCharTap);
if (micBtn) micBtn.addEventListener('click', toggleDictation);
if (sendBtn) sendBtn.addEventListener('click', submitText);

async function submitText() {
  if (!textInput) return;
  var txt = textInput.value.trim();
  if (!txt) return;
  stopDictationOnly();
  if (typeof unlockAudio === 'function') unlockAudio();
  textInput.value = '';
  textInput.style.height = 'auto';
  if (sendBtn) sendBtn.disabled = true;
  if (typeof bump === 'function') bump('nod');

  var handledLocally = await tryOpenApp(txt);
  if (handledLocally) return;

  runPipeline(txt);
}

async function runPipeline(text) {
  haltMediaAndSpeech();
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
  var aiMsg = aiBody.parentElement;
  showDots(aiBody);
  setState('thinking');

  var revealed = false;
  var fallback = null;

  var reveal = function(reply) {
    if (revealed) return;
    revealed = true;
    if (id !== runId) aiBody.innerHTML = md(reply);
    else typeInto(aiBody, reply);
    attachAiActions(aiMsg, reply);
    currentChat.messages.push({ role: 'ai', content: reply });
    saveHistory();
  };

  try {
    var reply = await callAI(text);
    if (id !== runId) return;
    if (!reply) { aiBody.textContent = 'No recibí respuesta.'; return setState('idle'); }

    if (!autoRead) {
      reveal(reply);
      if (typeof setMood === 'function' && typeof moodOf === 'function') setMood(moodOf(reply) || 'neutral', 1600);
      setState('idle');
      return;
    }

    setupMediaSession();
    fallback = setTimeout(function() { reveal(reply); }, 1200);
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
  if (!messagesEl) return { innerHTML: '', parentElement: null, closest: function() { return null; } };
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

function scrollDown() { if (messagesEl) messagesEl.scrollTop = messagesEl.scrollHeight; }
function showDots(body) { body.innerHTML = '<span class="dots"><span></span><span></span><span></span></span>'; }

function typeInto(body, text) {
  clearInterval(typeTimer);
  var chars = Array.from(text);
  var step = chars.length > 1500 ? Math.max(8, Math.round(chars.length / 55)) : Math.max(2, Math.round(chars.length / 90));
  var i = 0;
  finishType = function() {
    clearInterval(typeTimer);
    body.innerHTML = md(text);
    scrollDown();
    finishType = null;
  };
  typeTimer = setInterval(function() {
    i += step;
    if (i >= chars.length) return finishType();
    body.innerHTML = md(chars.slice(0, i).join(''));
    scrollDown();
  }, 45);
}

var FEM = /helena|sabina|laura|paulina|m[oó]nica|elvira|dalia|luc[ií]a|female|mujer|sof[ií]a|paloma|elena|camila|catalina|marisol|esperanza|salom[eé]|ximena|valentina|florencia|mar[ií]a/i;
var MAS = /pablo|jorge|ra[uú]l|diego|[aá]lvaro|male|hombre|juan|carlos|enrique|miguel|pedro|alonso|arnau|tom[aá]s|gonzalo|andr[eé]s|luciano|jaime|bernardo/i;
function gender(name) { if (FEM.test(name)) return 'mujer'; if (MAS.test(name)) return 'hombre'; return ''; }
function optHtml(v, name, tag) { return '<button class="opt" data-v="' + esc(v) + '"><span class="dot"></span><span class="name">' + esc(name) + '</span><span class="tag">' + tag + '</span></button>'; }
function voiceName(v) { if (v === 'system') return 'Predeterminada'; if (v.startsWith('sys:')) return v.slice(4).replace(/^(Microsoft|Google)\s*/i, ''); return 'Voz ' + v; }

function buildMenu() {
  if (!menu) return;
  var h = '<h4>Voces Dix</h4>';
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
  if (voiceLabel) voiceLabel.textContent = voiceName(v);
  if (menu) menu.querySelectorAll('.opt').forEach(function(b) { b.classList.toggle('active', b.dataset.v === v); });
}

async function previewVoice(voice, btn) {
  if (typeof unlockAudio === 'function') unlockAudio();
  haltMediaAndSpeech();
  setState('idle'); window.previewing = true; btn.classList.add('loading');
  try {
    var sample = 'Hola, esta es mi voz.';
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
      if (typeof setMood === 'function') setMood('happy', 1200);
    }
    btn.classList.remove('invalid');
  } catch (e) { btn.classList.add('invalid'); showError('Voz no disponible'); }
  finally { btn.classList.remove('loading'); window.previewing = false; }
}

if (voiceBtn) voiceBtn.addEventListener('click', function(e) { e.stopPropagation(); if (menu) menu.classList.toggle('open'); });

document.addEventListener('click', function(e) {
  if (menu && !menu.contains(e.target) && voiceBtn && !voiceBtn.contains(e.target)) menu.classList.remove('open');
  if (historyPanel && historyPanel.classList.contains('open') && !historyPanel.contains(e.target) && e.target !== menuBtn && !menuBtn.contains(e.target)) {
    historyPanel.classList.remove('open');
  }
});

buildMenu();
setActiveVoice(CONFIG.TTS_VOICE);
loadHistory();
loadInstalledApps();

(function() {
  if (!SpeechRecognition || !SpeechRecognition.checkPermissions) return;
  SpeechRecognition.checkPermissions().then(function(p) {
    var s = p && (p.speechRecognition || p.status);
    if (s && s !== 'granted' && s !== 'denied') SpeechRecognition.requestPermissions().catch(function() {});
  }).catch(function() {});
})();