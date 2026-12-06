package com.tuapp.asistente;

import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.speech.tts.TextToSpeech;
import android.service.voice.VoiceInteractionSession;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.WebSettings;
import android.widget.FrameLayout;
import java.util.ArrayList;
import java.util.Locale;

public class OrbitSession extends VoiceInteractionSession {
    private WebView webView;
    private SpeechRecognizer speechRecognizer;
    private TextToSpeech tts;
    private FrameLayout rootLayout;

    public OrbitSession(Context context) {
        super(context);
    }

    @Override
    public View onCreateContentView() {
        rootLayout = new FrameLayout(getContext());
        rootLayout.setBackgroundColor(Color.TRANSPARENT);
        rootLayout.setFitsSystemWindows(true);
        
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT // Usar MATCH_PARENT asegura que el WebView ocupe el espacio y se vea
        );
        params.gravity = Gravity.BOTTOM;

        webView = new WebView(getContext());
        webView.setLayoutParams(new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT
        ));
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        
        webView.setBackgroundColor(Color.TRANSPARENT); // Transparente para que se vea el fondo del celular
        webView.setWebViewClient(new WebViewClient());
        
        webView.addJavascriptInterface(new WebAppInterface(), "AndroidBridge");
        webView.loadUrl("file:///android_asset/public/bubbleWebView.html");

        rootLayout.addView(webView, params);

        speechRecognizer = SpeechRecognizer.createSpeechRecognizer(getContext());
        setupSpeechRecognizer();

        tts = new TextToSpeech(getContext(), status -> {
            if (status == TextToSpeech.SUCCESS) tts.setLanguage(new Locale("es", "ES"));
        });

        return rootLayout;
    }

    private void setupSpeechRecognizer() {
        speechRecognizer.setRecognitionListener(new RecognitionListener() {
            @Override public void onReadyForSpeech(Bundle params) { webView.post(() -> webView.evaluateJavascript("onListening(true)", null)); }
            @Override public void onBeginningOfSpeech() {}
            @Override public void onRmsChanged(float rmsdB) {}
            @Override public void onBufferReceived(byte[] buffer) {}
            @Override public void onEndOfSpeech() { webView.post(() -> webView.evaluateJavascript("onListening(false)", null)); }
            @Override public void onError(int error) { webView.post(() -> webView.evaluateJavascript("onListening(false)", null)); }
            @Override
            public void onResults(Bundle results) {
                ArrayList<String> matches = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
                if (matches != null && !matches.isEmpty()) {
                    String text = matches.get(0).replace("'", "\\'").replace("\n", " ");
                    webView.post(() -> webView.evaluateJavascript("onSpeechResult('" + text + "')", null));
                }
            }
            @Override public void onPartialResults(Bundle partialResults) {}
            @Override public void onEvent(int eventType, Bundle params) {}
        });
    }

    private class WebAppInterface {
        @JavascriptInterface
        public void startListening() {
            Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
            intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
            intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "es-ES");
            speechRecognizer.startListening(intent);
        }
        @JavascriptInterface
        public void speak(String text) {
            tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, null);
        }
    }
}