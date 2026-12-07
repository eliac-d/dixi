const { SocialLogin } = window.Capacitor.Plugins;

const AUTH_CONFIG = {
  API_BASE: 'https://dixhub.one',
  GOOGLE_WEB_CLIENT_ID: '86701782741-ib3qafka75meji3mlubu1n1vldp40sn2.apps.googleusercontent.com'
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

  loginWithGoogle: async function() {
    const errorMsg = document.getElementById('errorMsg');
    const loginBtn = document.getElementById('googleLoginBtn');
    errorMsg.textContent = '';

    try {
      await SocialLogin.initialize({
        google: {
          webClientId: AUTH_CONFIG.GOOGLE_WEB_CLIENT_ID
        }
      });

      const result = await SocialLogin.login({
        provider: 'google'
      });

      if (!result || !result.result || !result.result.idToken) {
        throw new Error('No se obtuvo el ID token de Google.');
      }

      const idToken = result.result.idToken;

      const res = await fetch(AUTH_CONFIG.API_BASE + '/v1/auth/google', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ credential: idToken })
      });
      const json = await res.json();
      
      if (json.success && json.data) {
        this.saveSession(json.data);
      } else {
        errorMsg.textContent = json.error || 'Error al verificar con DixHub.';
      }
    } catch (e) {
      errorMsg.textContent = 'Error: ' + (e.message || 'No se pudo iniciar sesión.');
    } finally {
      loginBtn.disabled = false;
      loginBtn.textContent = 'Continuar con Google';
    }
  }
};