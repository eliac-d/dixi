document.addEventListener('DOMContentLoaded', function() {
  var apiKey = localStorage.getItem('orbit_api_key');
  
  if (!apiKey) {
    window.location.href = 'login.html';
    return;
  }

  function loadAvatar() {
    var avatar = localStorage.getItem('orbit_avatar');
    var img = document.getElementById('avatarImg');
    var initials = document.getElementById('avatarInitials');
    
    if (avatar) {
      img.src = avatar;
      img.style.display = 'block';
      initials.style.display = 'none';
    } else {
      img.style.display = 'none';
      initials.style.display = 'block';
    }
  }

  function updateInitials(name) {
    var initials = name.substring(0, 2).toUpperCase();
    document.getElementById('avatarInitials').textContent = initials;
  }

  loadAvatar();

  document.getElementById('avatarInput').addEventListener('change', function(e) {
    var file = e.target.files[0];
    if (!file) return;

    var reader = new FileReader();
    reader.onload = function(event) {
      var base64 = event.target.result;
      localStorage.setItem('orbit_avatar', base64);
      loadAvatar();
    };
    reader.readAsDataURL(file);
  });

  fetch('https://dixhub.one/v1/user/me', {
    method: 'GET',
    headers: { 'x-api-key': apiKey }
  })
  .then(function(res) { return res.json(); })
  .then(function(json) {
    if (json.success && json.data) {
      var data = json.data;
      
      document.getElementById('profileName').textContent = data.username || 'Usuario';
      document.getElementById('profileEmail').textContent = data.email || 'Sin correo';
      updateInitials(data.username || 'U');

      var limit = data.dailyLimit || 100;
      var used = data.usedToday || 0;
      var remaining = limit - used;
      if (remaining < 0) remaining = 0;

      document.getElementById('usedToday').textContent = used + ' / ' + limit;
      document.getElementById('remainingRequests').textContent = remaining;

      var percentage = (used / limit) * 100;
      if (percentage > 100) percentage = 100;
      document.getElementById('stat-bar-fill').style.width = percentage + '%';
    } else {
      document.getElementById('profileName').textContent = 'Error de sesión';
      document.getElementById('profileEmail').textContent = 'Vuelve a iniciar sesión';
    }
  })
  .catch(function() {
    document.getElementById('profileName').textContent = 'Error de conexión';
    document.getElementById('profileEmail').textContent = 'No se pudo cargar el perfil';
  });
});