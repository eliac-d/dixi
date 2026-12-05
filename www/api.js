const CONFIG = {
  API_KEY: 'dix_hd9b9m2orplb',
  API_BASE: 'https://dixhub.one/v1',
  LANG: 'es-ES',
  TTS_VOICE: localStorage.getItem('dixhub_tts_voice') || '3'
};

let audioCtx = null;
let analyser = null;
let sources = [];
let nextStart = 0;
let ttsCtrl = null;
let currentAudio = null;
let runId = 0;
let rafId = null;

const root = document.documentElement;

function unlockAudio() {
  if (!audioCtx) {
    audioCtx = new (window.AudioContext || window.webkitAudioContext)();
    analyser = audioCtx.createAnalyser();
    analyser.fftSize = 256;
    analyser.smoothingTimeConstant = 0.8;
    analyser.connect(audioCtx.destination);
  }
  if (audioCtx.state === 'suspended') audioCtx.resume();
}

async function callAI(message) {
  const url = `${CONFIG.API_BASE}/nova?text=${encodeURIComponent(message)}`;
  const res = await fetch(url, { headers: { 'x-api-key': CONFIG.API_KEY } });
  if (!res.ok) throw new Error('AI HTTP ' + res.status);
  const data = await res.json();
  if (data && data.success === false) throw new Error('AI error');
  return (data && data.data && data.data.response) || '';
}

async function fetchTTS(text, voice, signal) {
  const url = `${CONFIG.API_BASE}/tts?text=${encodeURIComponent(text)}&t=${voice}`;
  const res = await fetch(url, { headers: { 'x-api-key': CONFIG.API_KEY }, signal });
  if (!res.ok) throw new Error('TTS HTTP ' + res.status);
  return await res.arrayBuffer();
}

function startLevelLoop() {
  cancelAnimationFrame(rafId);
  const data = new Uint8Array(analyser.frequencyBinCount);
  const loop = () => {
    analyser.getByteFrequencyData(data);
    let sum = 0;
    for (let i = 0; i < data.length; i++) sum += data[i];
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
  return new Promise((resolve) => {
    const src = audioCtx.createBufferSource();
    src.buffer = audioBuffer;
    src.connect(analyser);
    const when = Math.max(audioCtx.currentTime + 0.03, nextStart);
    nextStart = when + audioBuffer.duration;
    sources.push(src);
    setTimeout(onStart, Math.max(0, (when - audioCtx.currentTime) * 1000));
    src.onended = () => {
      sources = sources.filter((x) => x !== src);
      resolve();
    };
    src.start(when);
  });
}

function playBlob(buffer) {
  return new Promise((resolve) => {
    const url = URL.createObjectURL(new Blob([buffer], { type: 'audio/mpeg' }));
    const audio = new Audio(url);
    currentAudio = audio;
    const done = () => {
      URL.revokeObjectURL(url);
      if (currentAudio === audio) currentAudio = null;
      resolve();
    };
    audio.onended = done;
    audio.onerror = done;
    audio.play().catch(done);
  });
}

const isSys = (v) => v === 'system' || v.startsWith('sys:');

function findVoice(v) {
  if (!v.startsWith('sys:')) return null;
  return speechSynthesis.getVoices().find((x) => x.name === v.slice(4)) || null;
}

function speakSystem(chunks, v, id, base, onFirst, setMood) {
  return new Promise((resolve) => {
    try {
      speechSynthesis.cancel();
      const voice = findVoice(v);
      let first = true;
      chunks.forEach((c, i) => {
        const u = new SpeechSynthesisUtterance(c);
        u.lang = voice ? voice.lang : CONFIG.LANG;
        if (voice) u.voice = voice;
        u.onstart = () => {
          if (id !== runId) return;
          if (first) { first = false; onFirst && onFirst(); }
          if (setMood) setMood(moodOf(c) || base);
        };
        if (i === chunks.length - 1) { u.onend = resolve; u.onerror = resolve; }
        else u.onerror = () => {};
        speechSynthesis.speak(u);
      });
      const t0 = performance.now();
      const pulse = () => {
        if (!speechSynthesis.speaking || id !== runId) return root.style.setProperty('--level', 0);
        const t = (performance.now() - t0) / 1000;
        root.style.setProperty('--level', (((Math.sin(t * 11) + 1) / 2) * 0.6).toFixed(3));
        rafId = requestAnimationFrame(pulse);
      };
      pulse();
    } catch (e) { resolve(); }
  });
}

function toSpeech(t) {
  let codeSaid = false;
  t = t.replace(/```[\s\S]*?(```|$)/g, () => {
    if (codeSaid) return ' ';
    codeSaid = true;
    return '\nTe dejé el código en pantalla.\n';
  });
  t = t.replace(/!\[[^\]]*\]\([^)]*\)/g, ' ');
  t = t.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1');
  t = t.replace(/https?:\/\/\S+|www\.\S+/gi, ' enlace ');
  t = t.replace(/`([^`\n]*)`/g, (m, c) => (/[(){}\[\];=<>\\\/|$#@]/.test(c) || c.length > 30 ? ' ' : c));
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
  t = t.split(/\n+/).map((l) => l.replace(/\s+/g, ' ').trim()).filter((l) => /[\p{L}\p{N}]/u.test(l)).map((l) => (/[.!?:;,]$/.test(l) ? l : l + '.')).join(' ');
  t = t.replace(/\s+([.,;:!?])/g, '$1').replace(/[,;:]+\s*([.!?])/g, '$1').replace(/([.!?])(\s*[.!?])+/g, '$1');
  return t.replace(/\s+/g, ' ').trim();
}

function splitText(text) {
  const sentences = text.match(/[^.!?¡¿]+[.!?]+|[^.!?¡¿]+$/g) || (text ? [text] : []);
  const out = [];
  for (const s of sentences) {
    let t = s.trim();
    if (!t) continue;
    while (t.length > 160) {
      let cut = t.lastIndexOf(',', 160);
      if (cut < 60) cut = t.lastIndexOf(' ', 160);
      if (cut < 40) cut = 160;
      out.push(t.slice(0, cut + 1).trim());
      t = t.slice(cut + 1).trim();
    }
    if (t) out.push(t);
  }
  const merged = [];
  for (const c of out) {
    if (merged.length && merged[merged.length - 1].length < 24) merged[merged.length - 1] += ' ' + c;
    else merged.push(c);
  }
  return merged.filter((c) => /[\p{L}\p{N}]/u.test(c));
}

async function speak(raw, id, onFirst, setMood) {
  unlockAudio();
  const chunks = splitText(toSpeech(raw));
  if (!chunks.length) return;
  const base = moodOf(raw) || 'neutral';
  const voice = CONFIG.TTS_VOICE;
  
  if (isSys(voice)) return speakSystem(chunks, voice, id, base, onFirst, setMood);

  const ctrl = new AbortController();
  ttsCtrl = ctrl;
  nextStart = 0;

  const jobs = chunks.map((chunk) =>
    fetchTTS(chunk, voice, ctrl.signal)
      .then((buf) => audioCtx.decodeAudioData(buf.slice(0)).catch(() => ({ raw: buf })))
      .catch(() => null)
  );

  startLevelLoop();
  let tail = Promise.resolve();
  let first = true;
  
  const started = (c) => () => {
    if (id !== runId) return;
    if (first) { first = false; onFirst && onFirst(); }
    if (setMood) setMood(moodOf(c) || base);
  };

  for (let i = 0; i < jobs.length; i++) {
    const item = await jobs[i];
    if (ctrl.signal.aborted || id !== runId) return;
    if (!item) continue;
    if (item.raw) {
      await tail;
      if (ctrl.signal.aborted || id !== runId) return;
      started(chunks[i])();
      await playBlob(item.raw);
      nextStart = 0;
      tail = Promise.resolve();
    } else {
      tail = scheduleBuffer(item, started(chunks[i]));
    }
  }
  await tail;
  if (id === runId) stopLevelLoop();
}

function stopAll() {
  runId++;
  if (ttsCtrl) { try { ttsCtrl.abort(); } catch (_) {} ttsCtrl = null; }
  sources.forEach((s) => { try { s.onended = null; s.stop(); } catch (_) {} });
  sources = [];
  nextStart = 0;
  if (currentAudio) { try { currentAudio.pause(); } catch (_) {} currentAudio = null; }
  try { speechSynthesis.cancel(); } catch (_) {}
  stopLevelLoop();
}