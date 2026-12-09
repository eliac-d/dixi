const AUTH_CONFIG = {
  API_BASE: 'https://dixhub.one',
  GOOGLE_WEB_CLIENT_ID: '86701782741-bg1pi4vcn2bdenth3d651l3nt55qkrrj.apps.googleusercontent.com'
};

window.AuthBridge = {
  saveSession: function(data) {
    if (data && data.apiKey) {
      localStorage.setItem('orbit_api_key', data.apiKey);
      try { if (window.AndroidBridge && window.AndroidBridge.saveApiKey) window.AndroidBridge.saveApiKey(data.apiKey); } catch (e) {}
      localStorage.setItem('orbit_user_email', data.email || '');
      window.location.href = 'app.html';
    } else if (typeof window.onAuthError === 'function') {
      window.onAuthError();
    } else {
      document.getElementById('errorMsg').textContent = 'No se pudo registrar';
    }
  },

  loginWithGoogle: async function() {
    const errorMsg = document.getElementById('errorMsg');
    const loginBtn = document.getElementById('googleLoginBtn');
    const originalHTML = loginBtn.dataset.originalHtml || loginBtn.innerHTML;
    loginBtn.dataset.originalHtml = originalHTML;
    errorMsg.textContent = '';

    try {
      const SocialLogin = window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.SocialLogin;
      if (!SocialLogin) {
        throw new Error();
      }

      await SocialLogin.initialize({
        google: {
          webClientId: AUTH_CONFIG.GOOGLE_WEB_CLIENT_ID
        }
      });

      const result = await SocialLogin.login({
        provider: 'google'
      });

      if (!result || !result.result || !result.result.idToken) {
        throw new Error();
      }

      const idToken = result.result.idToken;

      const res = await fetch(AUTH_CONFIG.API_BASE + '/v1/auth/google', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ credential: idToken })
      });

      if (!res.ok) {
        throw new Error();
      }

      const json = await res.json();

      if (json.success && json.data) {
        this.saveSession(json.data);
      } else {
        throw new Error();
      }
    } catch (e) {
      if (typeof window.onAuthError === 'function') {
        window.onAuthError();
      } else {
        errorMsg.textContent = 'No se pudo registrar';
        loginBtn.disabled = false;
        loginBtn.innerHTML = originalHTML;
      }
    }
  }
};
