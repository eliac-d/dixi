document.addEventListener('DOMContentLoaded', function() {
  var API_BASE = 'https://dixhub.one/v1';
  var PLAN_NAMES = { 100: 'Free', 800: 'Inicial', 1300: 'Básico', 1800: 'Dev', 3000: 'Pro' };
  var apiKey = localStorage.getItem('orbit_api_key');

  if (!apiKey) {
    window.location.href = 'login.html';
    return;
  }

  var $ = function(id) { return document.getElementById(id); };
  var profile = null;
  var toastTimer = null;

  function fmt(n) {
    return new Intl.NumberFormat('es-ES').format(Number(n) || 0);
  }

  function formatDate(value) {
    var d = new Date(value);
    if (isNaN(d.getTime())) return '—';
    return d.toLocaleDateString('es', { day: 'numeric', month: 'long', year: 'numeric' });
  }

  function setVisible(id, on) {
    $(id).classList.toggle('hidden', !on);
  }

  function toast(msg) {
    var t = $('toast');
    t.textContent = msg;
    t.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function() { t.classList.remove('show'); }, 2000);
  }

  function showNotice(msg) {
    $('noticeText').textContent = msg;
    $('notice').classList.remove('hidden');
  }

  function hideNotice() {
    $('notice').classList.add('hidden');
  }

  function loadAvatar() {
    var avatar = null;
    try { avatar = localStorage.getItem('orbit_avatar'); } catch (e) {}
    var img = $('avatarImg');
    var initials = $('avatarInitials');
    if (avatar) {
      img.src = avatar;
      img.style.display = 'block';
      initials.style.display = 'none';
    } else {
      img.removeAttribute('src');
      img.style.display = 'none';
      initials.style.display = 'block';
    }
  }

  function updateInitials(name) {
    $('avatarInitials').textContent = String(name || 'U').substring(0, 2).toUpperCase();
  }

  function resizeImage(file, size, done) {
    var reader = new FileReader();
    reader.onerror = function() { done(null); };
    reader.onload = function(ev) {
      var img = new Image();
      img.onerror = function() { done(null); };
      img.onload = function() {
        var side = Math.min(img.width, img.height);
        var sx = (img.width - side) / 2;
        var sy = (img.height - side) / 2;
        var canvas = document.createElement('canvas');
        canvas.width = size;
        canvas.height = size;
        canvas.getContext('2d').drawImage(img, sx, sy, side, side, 0, 0, size, size);
        done(canvas.toDataURL('image/jpeg', 0.85));
      };
      img.src = ev.target.result;
    };
    reader.readAsDataURL(file);
  }

  function planName(limit) {
    return PLAN_NAMES[limit] || (fmt(limit) + '/día');
  }

  function isUnlimited() {
    return !!profile && (profile.isPremium === true || profile.role === 'admin');
  }

  function renderReset() {
    if (!profile || isUnlimited()) return;
    var now = new Date();
    var next = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1);
    var left = Math.max(0, next - now.getTime());
    var h = Math.floor(left / 36e5);
    var m = Math.floor((left % 36e5) / 6e4);
    $('resetText').textContent = 'Se reinicia en ' + h + ' h ' + m + ' min';
  }

  function layoutGrid() {
    var grid = $('statGrid');
    var boxes = Array.prototype.slice.call(grid.children);
    var visible = boxes.filter(function(b) { return !b.classList.contains('hidden'); });
    boxes.forEach(function(b) { b.classList.remove('wide'); });
    grid.classList.toggle('hidden', visible.length === 0);
    if (visible.length % 2 === 1) visible[visible.length - 1].classList.add('wide');
  }

  function layoutDetails() {
    var rows = Array.prototype.slice.call($('detailsCard').querySelectorAll('.item'));
    var any = rows.some(function(r) { return !r.classList.contains('hidden'); });
    $('detailsCard').classList.toggle('hidden', !any);
  }

  function render() {
    var isAdmin = profile.role === 'admin';
    var isPremium = profile.isPremium === true;
    var unlimited = isUnlimited();
    var limit = Math.max(1, Number(profile.dailyLimit) || 100);
    var used = Number(profile.usedToday) || 0;
    var bonus = Number(profile.bonusRequests) || 0;
    var hasPlan = isPremium || !!profile.planExpiresAt;
    var label = isAdmin ? 'Administrador' : isPremium ? 'Premium' : profile.planExpiresAt ? planName(limit) : 'Free';

    $('profileName').textContent = profile.username || 'Usuario';
    $('profileEmail').textContent = profile.email || 'Sin correo';
    updateInitials(profile.username || 'U');

    var badge = $('planBadge');
    badge.textContent = label;
    badge.className = 'badge' + (isAdmin ? ' admin' : hasPlan ? ' paid' : '');

    var bar = $('usageBar');
    var wrap = $('usageBarWrap');

    if (unlimited) {
      $('usedToday').textContent = fmt(used);
      bar.style.width = '0';
      wrap.classList.remove('full');
      setVisible('usageBarWrap', false);
      setVisible('resetText', false);
    } else {
      var percent = Math.min(100, Math.round((used / limit) * 100));
      $('usedToday').textContent = fmt(used) + ' / ' + fmt(limit);
      bar.style.width = percent + '%';
      wrap.classList.toggle('full', percent >= 100);
      setVisible('usageBarWrap', true);
      setVisible('resetText', true);
      $('remainingRequests').textContent = fmt(Math.max(0, limit - used) + bonus);
    }

    setVisible('boxRemaining', !unlimited);
    setVisible('boxBonus', bonus > 0);
    $('bonusRequests').textContent = fmt(bonus);
    layoutGrid();

    setVisible('rRole', isAdmin);
    $('dRole').textContent = 'Administrador';

    setVisible('rPlan', hasPlan && !isAdmin);
    $('dPlan').textContent = label;

    setVisible('rLimit', hasPlan && !unlimited);
    $('dLimit').textContent = fmt(limit) + ' al día';

    setVisible('rMonthly', hasPlan && !unlimited);
    $('dMonthly').textContent = fmt(profile.monthlyLimit || limit * 30);

    var showExpiry = hasPlan && !isAdmin;
    setVisible('rExpiry', showExpiry);
    if (isPremium) $('dExpiry').textContent = profile.premiumExpiresAt ? formatDate(profile.premiumExpiresAt) : 'Sin vencimiento';
    else if (profile.planExpiresAt) $('dExpiry').textContent = formatDate(profile.planExpiresAt);
    layoutDetails();

    renderReset();
  }

  function logout() {
    try { localStorage.removeItem('orbit_api_key'); } catch (e) {}
    window.location.href = 'login.html';
  }

  async function loadProfile(silent) {
    hideNotice();
    var ctrl = new AbortController();
    var timer = setTimeout(function() { ctrl.abort(); }, 20000);
    try {
      var res = await fetch(API_BASE + '/user/me', {
        method: 'GET',
        headers: { 'x-api-key': apiKey },
        signal: ctrl.signal
      });
      if (res.status === 401 || res.status === 403) {
        logout();
        return;
      }
      var json = await res.json();
      if (!res.ok || !json || !json.success || !json.data) throw new Error('profile');
      profile = json.data;
      render();
      if (silent) toast('Datos actualizados');
    } catch (e) {
      if (!profile) {
        $('profileName').textContent = 'No se pudo cargar';
        $('profileEmail').textContent = 'Revisa tu conexión';
      }
      showNotice(e.name === 'AbortError' ? 'La respuesta tardó demasiado.' : 'No se pudo cargar tu perfil.');
    } finally {
      clearTimeout(timer);
    }
  }

  $('backBtn').addEventListener('click', function() { window.location.href = 'app.html'; });
  $('avatarBox').addEventListener('click', function() { $('avatarInput').click(); });
  $('avatarBox').addEventListener('keydown', function(e) {
    if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); $('avatarInput').click(); }
  });

  $('avatarInput').addEventListener('change', function(e) {
    var file = e.target.files[0];
    e.target.value = '';
    if (!file) return;
    resizeImage(file, 256, function(data) {
      if (!data) { toast('No se pudo leer la imagen'); return; }
      try {
        localStorage.setItem('orbit_avatar', data);
        loadAvatar();
        toast('Foto actualizada');
      } catch (err) {
        toast('No se pudo guardar la foto');
      }
    });
  });

  $('refreshBtn').addEventListener('click', function() { loadProfile(true); });
  $('retryBtn').addEventListener('click', function() { loadProfile(false); });
  $('logoutBtn').addEventListener('click', logout);

  loadAvatar();
  loadProfile(false);
  setInterval(renderReset, 30000);
});
