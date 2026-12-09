var mood = 'neutral';
var asleep = false;
var lastActive = Date.now();
var ptrT = 0;
var moodT = null;

var getEl = function(id) { return document.getElementById(id); };
var charEl = getEl('char');
var leanEl = getEl('lean');
var eyesEl = getEl('eyes');
var symEl = getEl('sym');
var rand = function(a, b) { return a + Math.random() * (b - a); };
var clamp = function(v, a, b) { return Math.min(b, Math.max(a, v)); };

var rest = function() { return (asleep ? 'sleepy' : 'neutral'); };

function setMood(m, ms) {
  if(!charEl) return;
  clearTimeout(moodT);
  mood = m;
  charEl.dataset.mood = m;
  if (ms) moodT = setTimeout(function() { setMood(rest()); }, ms);
}

function look(x, y) {
  if(!eyesEl || !leanEl) return;
  eyesEl.style.setProperty('--lx', x.toFixed(1));
  eyesEl.style.setProperty('--ly', y.toFixed(1));
  leanEl.style.setProperty('--bx', (x * 0.3).toFixed(2));
}

function bump(cls) {
  if(!charEl) return;
  charEl.classList.remove('hop', 'wiggle', 'nod');
  void charEl.offsetWidth;
  charEl.classList.add(cls);
  setTimeout(function() { charEl.classList.remove(cls); }, 900);
}

function touch() {
  lastActive = Date.now();
  if (asleep) {
    asleep = false;
    setMood('surprised', 900);
    bump('hop');
  }
}

addEventListener('pointermove', function(e) {
  if(!charEl) return;
  if (asleep) return touch();
  var r = charEl.getBoundingClientRect();
  var dx = (e.clientX - (r.left + r.width / 2)) / innerWidth * 2;
  var dy = (e.clientY - (r.top + r.height / 2)) / innerHeight * 2;
  look(clamp(dx * 12, -9, 9), clamp(dy * 9, -6, 8));
  ptrT = Date.now();
  lastActive = Date.now();
});
addEventListener('pointerdown', touch);

function life() {
  var idle = window.state === 'idle' && !window.previewing && document.activeElement !== getEl('textInput');
  if (idle) {
    if (!asleep && Date.now() - lastActive > 50000) {
      asleep = true;
      setMood('sleepy');
      look(0, 6);
    } else if (!asleep && mood === 'neutral' && Date.now() - ptrT > 3500) {
      var r = Math.random();
      if (r < 0.36) look(rand(-9, 9), rand(-5, 6));
      else if (r < 0.46) { setMood('sarcastic', 1900); look(rand(5, 8) * (Math.random() < 0.5 ? -1 : 1), -1); }
      else if (r < 0.54) { setMood('happy', 1500); bump('hop'); }
      else if (r < 0.60) bump('wiggle');
      else if (r < 0.66) bump('nod');
      else if (r < 0.73) { setMood('curious', 1700); look(rand(-6, 6), -4); }
      else if (r < 0.78) setMood('sleepy', 1100);
      else if (r < 0.83) setMood('surprised', 900);
      else if (r < 0.88) { setMood('love', 1800); }
      else if (r < 0.93) { setMood('wink', 1100); bump('nod'); }
      else if (r < 0.96) { setMood('laugh', 1400); bump('hop'); }
      else look(0, 0);
    }
  } else if (window.state === 'speaking') {
    look(rand(-3, 3), rand(-2, 2));
  }
  setTimeout(life, 1700 + Math.random() * 2600);
}
life();

var symTimer = null;
function startSymbols() {
  stopSymbols();
  if(!symEl) return;
  var tick = function() {
    var s = '';
    for (var i = 0; i < 4; i++) s += (typeof SYMBOLS !== 'undefined' ? SYMBOLS[(Math.random() * SYMBOLS.length) | 0] : '◈') + (i < 3 ? ' ' : '');
    symEl.textContent = s;
  };
  tick();
  symTimer = setInterval(tick, 100);
}
function stopSymbols() {
  clearInterval(symTimer);
  symTimer = null;
  if(symEl) symEl.textContent = '';
}
