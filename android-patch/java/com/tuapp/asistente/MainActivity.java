package com.tuapp.asistente;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try {
            if (getBridge() != null && getBridge().getWebView() != null) {
                WebView wv = getBridge().getWebView();
                wv.addJavascriptInterface(new AppBridge(), "AndroidBridge");
            }
        } catch (Throwable ignored) {}
    }

    private SharedPreferences prefs() {
        return getSharedPreferences("orbit_history", Context.MODE_PRIVATE);
    }

    private class AppBridge {
        @JavascriptInterface
        public void saveChat(String json) {
            prefs().edit().putString("history", json == null ? "[]" : json).apply();
        }

        @JavascriptInterface
        public String loadChat() {
            return prefs().getString("history", "[]");
        }

        @JavascriptInterface
        public void saveVoice(String v) {
            prefs().edit().putString("voice", v == null ? "" : v).apply();
        }

        @JavascriptInterface
        public String loadVoice() {
            return prefs().getString("voice", "");
        }

        @JavascriptInterface
        public void saveApiKey(String key) {
            prefs().edit().putString("api_key", key == null ? "" : key).apply();
        }

        @JavascriptInterface
        public String loadApiKey() {
            return prefs().getString("api_key", "");
        }

        @JavascriptInterface
        public void saveModel(String model) {
            prefs().edit().putString("ai_model", model == null ? "chat" : model).apply();
        }

        @JavascriptInterface
        public String loadModel() {
            return prefs().getString("ai_model", "chat");
        }
    }
}
