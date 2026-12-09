package com.tuapp.asistente;

import android.annotation.SuppressLint;
import android.app.Dialog;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.LayoutInflater;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.EditText;
import android.widget.ImageButton;
import android.widget.TextView;
import android.service.voice.VoiceInteractionSession;

public class OrbitSession extends VoiceInteractionSession {

    private Dialog dialog;
    private TextView statusText;
    private EditText textInput;
    private WebView characterWebView;
    private WebView aiWebView;

    public OrbitSession(android.content.Context context) {
        super(context);
    }

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    public View onCreateContentView() {
        LayoutInflater inflater = LayoutInflater.from(getContext());
        View view = inflater.inflate(R.layout.assistant_sheet, null);

        dialog = new Dialog(getContext());
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        dialog.setContentView(view);
        dialog.setCanceledOnTouchOutside(true);

        Window window = dialog.getWindow();
        if (window != null) {
            window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT);
            window.setGravity(Gravity.BOTTOM);
            window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        }

        statusText = view.findViewById(R.id.statusText);
        textInput = view.findViewById(R.id.textInput);
        characterWebView = view.findViewById(R.id.characterWebView);
        aiWebView = view.findViewById(R.id.aiWebView);

        characterWebView.setBackgroundColor(0x00000000);
        characterWebView.getSettings().setJavaScriptEnabled(true);
        characterWebView.setWebViewClient(new WebViewClient());
        characterWebView.loadUrl("file:///android_asset/public/character_view.html");

        aiWebView.getSettings().setJavaScriptEnabled(true);
        aiWebView.addJavascriptInterface(new WebAppInterface(), "AndroidNative");
        aiWebView.setWebViewClient(new WebViewClient());
        aiWebView.loadUrl("file:///android_asset/public/bridge.html");

        ImageButton micBtn = view.findViewById(R.id.micBtn);
        ImageButton closeBtn = view.findViewById(R.id.closeBtn);
        ImageButton sendBtn = view.findViewById(R.id.sendBtn);

        closeBtn.setOnClickListener(v -> finish());

        micBtn.setOnClickListener(v -> {
            statusText.setText("Escuchando...");
            characterWebView.evaluateJavascript("setState('listening');", null);
            aiWebView.evaluateJavascript("startListening();", null);
        });

        sendBtn.setOnClickListener(v -> {
            String text = textInput.getText().toString().trim();
            if (!text.isEmpty()) {
                statusText.setText("Pensando...");
                characterWebView.evaluateJavascript("setState('thinking');", null);
                textInput.setText("");
                String safeText = text.replace("'", "\\'").replace("\n", " ");
                aiWebView.evaluateJavascript("onUserMessage('" + safeText + "');", null);
            }
        });

        return view;
    }

    public class WebAppInterface {
        @JavascriptInterface
        public void onAIResponse(String reply) {
            statusText.post(() -> {
                statusText.setText(reply);
                characterWebView.post(() -> characterWebView.evaluateJavascript("setState('idle');", null));
            });
        }
    }

    @Override
    public void onShow(Bundle args, int showFlags) {
        super.onShow(args, showFlags);
        if (dialog != null) dialog.show();
    }

    @Override
    public void onHide() {
        super.onHide();
        if (dialog != null) dialog.dismiss();
    }
}