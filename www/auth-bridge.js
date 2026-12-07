const AUTH_CONFIG = {
  API_BASE: 'https://dixhub.one',
  GITHUB_CLIENT_ID: 'TU_GITHUB_CLIENT_ID_AQUI',
  GITHUB_REDIRECT_URI: 'https://dixhub.one/login'
};

window.AuthBridge = {
  saveSession: function(data) {
    if (data && data.apiKey) {
      localStorage.setItem('orbit_api_key', data.apiKey);
      localStorage.setItem('orbit_user_email', data.email || '');
      window.location.href = 'app.html';
    } else {
      document.getElementById('errorMsg').textContent = 'Error: No se recibió la API Key.';
    }
  },

  loginWithGoogle: async function(credential) {
    const errorMsg = document.getElementById('errorMsg');
    errorMsg.textContent = 'Verificando cuenta...';
    
    try {
      const res = await fetch(AUTH_CONFIG.API_BASE + '/v1/auth/google', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ credential: credential })
      });
      const json = await res.json();
      
      if (json.success && json.data) {
        this.saveSession(json.data);
      } else {
        errorMsg.textContent = json.error || 'Error al iniciar sesión con Google.';
      }
    } catch (e) {
      errorMsg.textContent = 'Error de conexión con DixHub.';
    }
  },

  startGithubLogin: function() {
    const url = `https://github.com/login/oauth/authorize?client_id=${AUTH_CONFIG.GITHUB_CLIENT_ID}&redirect_uri=${encodeURIComponent(AUTH_CONFIG.GITHUB_REDIRECT_URI)}&scope=user:email`;
    window.location.href = url;
  },

  checkGithubCallback: async function() {
    const urlParams = new URLSearchParams(window.location.search);
    const code = urlParams.get('code');
    
    if (code) {
      window.history.replaceState({}, document.title, window.location.pathname);
      const errorMsg = document.getElementById('errorMsg');
      errorMsg.textContent = 'Verificando GitHub...';
      
      try {
        const res = await fetch(AUTH_CONFIG.API_BASE + '/v1/auth/github', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ code: code, redirectUri: AUTH_CONFIG.GITHUB_REDIRECT_URI })
        });
        const json = await res.json();
        
        if (json.success && json.data) {
          this.saveSession(json.data);
        } else {
          errorMsg.textContent = json.error || 'Error al conectar con GitHub.';
        }
      } catch (e) {
        errorMsg.textContent = 'Error de conexión con DixHub.';
      }
    }
  }
};

if (window.location.pathname.includes('login.html')) {
    document.addEventListener('DOMContentLoaded', function() {
        window.AuthBridge.checkGithubCallback();
    });
}