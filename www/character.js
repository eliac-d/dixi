let mood = 'neutral';
let asleep = false;
let lastActive = Date.now();
let ptrT = 0;
let moodT = null;
const $ = (id) => document.getElementById(id);
const char = $('char');
const lean = $('lean');
const eyes = $('eyes');
const symEl = $('sym');
const rand = (a, b) => a + Math.random() * (b - a);
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

const rest = () => (asleep ? 'sleepy' : 'neutral');

function setMood(m, ms) {
  clearTimeout(moodT);
  mood = m;
  char.dataset.mood = m;
  if (ms) moodT = setTimeout(() => setMood(rest()), ms);
}

function look(x, y) {
  eyes.style.setProperty('--lx', x.toFixed(1));
  eyes.style.setProperty('--ly', y.toFixed(1));
  lean.style.setProperty('--bx', (x * 0.3).toFixed(2));
}

function bump(cls) {
  char.classList.remove('hop', 'wiggle', 'nod');
  void char.offsetWidth;
  char.classList.add(cls);
  setTimeout(() => char.classList.remove(cls), 900);
}

function touch() {
  lastActive = Date.now();
  if (asleep) {
    asleep = false;
    setMood('surprised', 900);
    bump('hop');
  }
}

addEventListener('pointermove', (e) => {
  if (asleep) return touch();
  const r = char.getBoundingClientRect();
  const dx = (e.clientX - (r.left + r.width / 2)) / innerWidth * 2;
  const dy = (e.clientY - (r.top + r.height / 2)) / innerHeight * 2;
  look(clamp(dx * 12, -9, 9), clamp(dy * 9, -6, 8));
  ptrT = Date.now();
  lastActive = Date.now();
});
addEventListener('pointerdown', touch);

function life() {
  const idle = window.state === 'idle' && !window.previewing && document.activeElement !== $('textInput');
  if (idle) {
    if (!asleep && Date.now() - lastActive > 50000) {
      asleep = true;
      setMood('sleepy');
      look(0, 6);
    } else if (!asleep && mood === 'neutral' && Date.now() - ptrT > 3500) {
      const r = Math.random();
      if (r < 0.45) look(rand(-9, 9), rand(-5, 6));
      else if (r < 0.58) { setMood('sarcastic', 1900); look(rand(5, 8) * (Math.random() < 0.5 ? -1 : 1), -1); }
      else if (r < 0.68) { setMood('happy', 1500); bump('hop'); }
      else if (r < 0.76) bump('wiggle');
      else if (r < 0.84) { setMood('curious', 1700); look(rand(-6, 6), -4); }
      else if (r < 0.9) setMood('sleepy', 1100);
      else if (r < 0.95) setMood('surprised', 900);
      else look(0, 0);
    }
  } else if (window.state === 'speaking') {
    look(rand(-3, 3), rand(-2, 2));
  }
  setTimeout(life, 1700 + Math.random() * 2600);
}
life();

let symTimer = null;
function startSymbols() {
  stopSymbols();
  const tick = () => {
    let s = '';
    for (let i = 0; i < 4; i++) s += SYMBOLS[(Math.random() * SYMBOLS.length) | 0] + (i < 3 ? ' ' : '');
    symEl.textContent = s;
  };
  tick();
  symTimer = setInterval(tick, 100);
}
function stopSymbols() {
  clearInterval(symTimer);
  symTimer = null;
  symEl.textContent = '';
}