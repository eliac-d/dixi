package com.tuapp.asistente;

import android.content.Context;
import android.graphics.Color;
import android.os.Bundle;
import android.service.voice.VoiceInteractionSession;
import android.view.View;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.WebSettings;

public class OrbitSession extends VoiceInteractionSession {
    private WebView webView;

    public OrbitSession(Context context) {
        super(context);
    }

    @Override
    public View onCreateContentView() {
        webView = new WebView(getContext());
        
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        
        webView.setBackgroundColor(Color.TRANSPARENT);
        webView.setWebViewClient(new WebViewClient());
        
        webView.loadUrl("file:///android_asset/public/bubbleWebView.html");
        
        return webView;
    }

    @Override
    public void onShow(Bundle args, int showFlags) {
        super.onShow(args, showFlags);
    }
}