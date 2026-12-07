var orbEl = null;
var lastLevel = -1;

function setLevel(val) {
  val = Number(val) || 0;
  if (val !== 0 && Math.abs(val - lastLevel) < 0.05) return;
  lastLevel = val;
  if (!orbEl) orbEl = document.querySelector('.breath');
  if (orbEl) orbEl.style.transform = val ? 'scale(' + (1 + val * 0.08).toFixed(3) + ')' : '';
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

async function fetchTTS(text, voice, signal) {
  var ctrl = new AbortController();
  var timer = setTimeout(function() { ctrl.abort(); }, 15000);
  signal.addEventListener('abort', function() { ctrl.abort(); });
  try {
    var res = await fetch(CONFIG.API_BASE + '/tts?text=' + encodeURIComponent(text) + '&t=' + voice, { headers: { 'x-api-key': CONFIG.API_KEY }, signal: ctrl.signal });
    if (!res.ok) throw new Error('TTS HTTP ' + res.status);
    return await res.arrayBuffer();
  } finally {
    clearTimeout(timer);
  }
}
