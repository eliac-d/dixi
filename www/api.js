var CapacitorPlugins = window.Capacitor && window.Capacitor.Plugins ? window.Capacitor.Plugins : {};
var TextToSpeech = CapacitorPlugins.TextToSpeech;

var CONFIG = {
  API_KEY: 'dix_hd9b9m2orplb',
  API_BASE: 'https://dixhub.one/v1',
  LANG: 'es-ES',
  TTS_VOICE: localStorage.getItem('dixhub_tts_voice') || '3'
};

var audioCtx = null;
var analyser = null;
var sources = [];
var nextStart = 0;
var ttsCtrl = null;
var currentAudio = null;
var runId = 0;
var rafId = null;
var root = document.documentElement;

function unlockAudio() {
  if (!audioCtx) {
    try {
      audioCtx = new (window.AudioContext || window.webkitAudioContext)();
      analyser = audioCtx.createAnalyser();
      analyser.fftSize = 256;
      analyser.smoothingTimeConstant = 0.8;
      analyser.connect(audioCtx.destination);
    } catch(e) {}
  }
  if (audioCtx && audioCtx.state === 'suspended') audioCtx.resume();
}

async function callAI(message) {
  var url = CONFIG.API_BASE + '/nova?text=' + encodeURIComponent(message);
  var res = await fetch(url, { headers: { 'x-api-key': CONFIG.API_KEY } });
  if (!res.ok) throw new Error('AI HTTP ' + res.status);
  var data = await res.json();
  if (data && data.success === false) throw new Error('AI error');
  return (data && data.data && data.data.response) || '';
}

async function fetchTTS(text, voice, signal) {
  var url = CONFIG.API_BASE + '/tts?text=' + encodeURIComponent(text) + '&t=' + voice;
  var res = await fetch(url, { headers: { 'x-api-key': CONFIG.API_KEY }, signal: signal });
  if (!res.ok) throw new Error('TTS HTTP ' + res.status);
  return await res.arrayBuffer();
}

function startLevelLoop() {
  if(!analyser) return;
  cancelAnimationFrame(rafId);
  var data = new Uint8Array(analyser.frequencyBinCount);
  var loop = function() {
    analyser.getByteFrequencyData(data);
    var sum = 0;
    for (var i = 0; i < data.length; i++) sum += data[i];
    root.style.setProperty('--level', Math.min(sum / data.length / 110, 1).toFixed(3));
    rafId = requestAnimationFrame(loop);
  };
  loop();
}

function stopLevelLoop() {
  cancelAnimationFrame(rafId);
  root.style.setProperty('--level', 0);
}

function scheduleBuffer(audioBuffer, onStart) {
  return new Promise(function(resolve) {
    if(!audioCtx || !analyser) return resolve();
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

function toSpeech(t) {
  var codeSaid = false;
  t = t.replace(/```[\s\S]*?(```|$)/g, function() {
    if (codeSaid) return ' ';
    codeSaid = true;
    return '\nTe dejé el código en pantalla.\n';
  });
  t = t.replace(/!\[[^\]]*\]\([^)]*\)/g, ' ');
  t = t.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1');
  t = t.replace(/https?:\/\/\S+|www\.\S+/gi, ' enlace ');
  t = t.replace(/`([^`\n]*)`/g, function(m, c) { return (/[(){}\[\];=<>\\\/|$#@]/.test(c) || c.length > 30 ? ' ' : c); });
  t = t.replace(/<[^>]+>/g, ' ');
  t = t.replace(/^\s{0,3}#{1,6}\s*(.*)$/gm, '$1.');
  t = t.replace(/^\s*[-*+•]\s+/gm, '').replace(/^\s*\d{1,3}[.)]\s+/gm, '').replace(/^\s*>\s?/gm, '');
  t = t.replace(/^\s*\|?[-:| ]{3,}\|?\s*$/gm, ' ').replace(/\|/g, ', ');
  t = t.replace(/\d[\d.,]{9,}\d|\d{10,}/g, ' una larga numeración ');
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
  var voice = CONFIG.TTS_VOICE;

  if (isSys(voice)) {
    try {
      if (onFirst) onFirst();
      if (setMood) setMood(base);
      
      var textToSpeak = chunks.join(' ');
      var t0 = performance.now();
      var pulse = function() {
        var t = (performance.now() - t0) / 1000;
        root.style.setProperty('--level', (((Math.sin(t * 11) + 1) / 2) * 0.6).toFixed(3));
        rafId = requestAnimationFrame(pulse);
      };
      pulse();

      if (TextToSpeech) {
        await TextToSpeech.speak({ text: textToSpeak, lang: 'es-ES', rate: 1.0, pitch: 1.0, volume: 1.0 });
      }
      
      cancelAnimationFrame(rafId);
      root.style.setProperty('--level', 0);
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
      if (first) { first = false; if(onFirst) onFirst(); }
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