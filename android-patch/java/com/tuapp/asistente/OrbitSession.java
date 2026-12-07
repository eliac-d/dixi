package com.tuapp.asistente;

import android.Manifest;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.service.voice.VoiceInteractionSession;
import android.speech.RecognitionListener;
import android.speech.RecognitionService;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.speech.tts.TextToSpeech;
import android.view.View;
import android.webkit.JavascriptInterface;
import android.webkit.MimeTypeMap;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import org.json.JSONObject;
import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;

public class OrbitSession extends VoiceInteractionSession {
    private static final String APP_ORIGIN = "https://localhost";
    private static final String PAGE = "/bubbleWebView.html";
    private static final String FILE_PAGE = "file:///android_asset/public/bubbleWebView.html";

    private final Handler main = new Handler(Looper.getMainLooper());
    private WebView webView;
    private SpeechRecognizer speechRecognizer;
    private TextToSpeech tts;
    private FrameLayout rootLayout;
    private boolean pageReady = false;
    private boolean usingFallback = false;
    private boolean closing = false;
    private long lastRms = 0;

    public OrbitSession(Context context) {
        super(context);
    }

    private void js(final String script) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (webView != null) webView.evaluateJavascript(script, null);
            }
        });
    }

    private ComponentName findGoogleRecognizer() {
        PackageManager pm = getContext().getPackageManager();
        List<ResolveInfo> list = pm.queryIntentServices(new Intent(RecognitionService.SERVICE_INTERFACE), 0);
        if (list == null) return null;
        String self = getContext().getPackageName();
        ComponentName fallback = null;
        for (ResolveInfo info : list) {
            if (info.serviceInfo == null) continue;
            String pkg = info.serviceInfo.packageName;
            if (self.equals(pkg)) continue;
            ComponentName cn = new ComponentName(pkg, info.serviceInfo.name);
            if ("com.google.android.googlequicksearchbox".equals(pkg) || "com.google.android.as".equals(pkg)) {
                return cn;
            }
            if (fallback == null) fallback = cn;
        }
        return fallback;
    }

    @Override
    public View onCreateContentView() {
        rootLayout = new FrameLayout(getContext());
        rootLayout.setBackgroundColor(Color.TRANSPARENT);

        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT
        );

        webView = new WebView(getContext());
        webView.setLayoutParams(params);

        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(true);
        settings.setAllowUniversalAccessFromFileURLs(true);
        settings.setMediaPlaybackRequiresUserGesture(false);

        webView.setBackgroundColor(Color.TRANSPARENT);
        webView.setLongClickable(false);
        webView.setHapticFeedbackEnabled(false);
        webView.setOnLongClickListener(new View.OnLongClickListener() {
            @Override
            public boolean onLongClick(View v) {
                return true;
            }
        });

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri u = request.getUrl();
                if (!"localhost".equals(u.getHost())) return super.shouldInterceptRequest(view, request);
                String path = u.getPath();
                if (path == null || path.equals("/")) path = "/index.html";
                try {
                    InputStream is = getContext().getAssets().open("public" + path);
                    String ext = MimeTypeMap.getFileExtensionFromUrl(path);
                    String mime = ext == null ? null : MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
                    if (path.endsWith(".js")) mime = "application/javascript";
                    if (mime == null) mime = "text/plain";
                    return new WebResourceResponse(mime, "UTF-8", is);
                } catch (Exception e) {
                    return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found",
                        new HashMap<String, String>(), new ByteArrayInputStream(new byte[0]));
                }
            }

            @Override
            public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse errorResponse) {
                super.onReceivedHttpError(view, request, errorResponse);
                if (request.isForMainFrame() && !usingFallback) {
                    usingFallback = true;
                    view.loadUrl(FILE_PAGE);
                }
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                pageReady = true;
            }
        });

        webView.addJavascriptInterface(new WebAppInterface(), "AndroidBridge");
        webView.loadUrl(APP_ORIGIN + PAGE);

        rootLayout.addView(webView);

        ComponentName rec = findGoogleRecognizer();
        try {
            if (rec != null) {
                speechRecognizer = SpeechRecognizer.createSpeechRecognizer(getContext(), rec);
            } else if (SpeechRecognizer.isRecognitionAvailable(getContext())) {
                speechRecognizer = SpeechRecognizer.createSpeechRecognizer(getContext());
            }
        } catch (Throwable t) {
            speechRecognizer = null;
        }
        if (speechRecognizer != null) setupSpeechRecognizer();

        tts = new TextToSpeech(getContext(), new TextToSpeech.OnInitListener() {
            @Override
            public void onInit(int status) {
                if (status == TextToSpeech.SUCCESS && tts != null) tts.setLanguage(new Locale("es", "ES"));
            }
        });

        return rootLayout;
    }

    @Override
    public void onShow(Bundle args, int showFlags) {
        super.onShow(args, showFlags);
        closing = false;
        if (pageReady) js("window.onSessionShow && window.onSessionShow()");
    }

    @Override
    public void onHide() {
        super.onHide();
        stopEverything();
        js("window.onSessionHide && window.onSessionHide()");
    }

    @Override
    public void onBackPressed() {
        closeNow();
    }

    @Override
    public void onDestroy() {
        stopEverything();
        if (speechRecognizer != null) {
            try { speechRecognizer.destroy(); } catch (Throwable ignored) {}
            speechRecognizer = null;
        }
        if (tts != null) {
            try { tts.shutdown(); } catch (Throwable ignored) {}
            tts = null;
        }
        if (webView != null) {
            try { webView.destroy(); } catch (Throwable ignored) {}
            webView = null;
        }
        super.onDestroy();
    }

    private void closeNow() {
        if (closing) return;
        closing = true;
        stopEverything();
        finish();
    }

    private void stopEverything() {
        if (speechRecognizer != null) {
            try { speechRecognizer.cancel(); } catch (Throwable ignored) {}
        }
        if (tts != null) {
            try { tts.stop(); } catch (Throwable ignored) {}
        }
    }

    private void startListeningInternal() {
        if (speechRecognizer == null) {
            js("window.onMicError && window.onMicError(4)");
            return;
        }
        if (getContext().checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            try {
                Intent i = new Intent(getContext(), MainActivity.class);
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(i);
            } catch (Throwable ignored) {}
            js("window.onMicError && window.onMicError(9)");
            return;
        }
        if (tts != null) {
            try { tts.stop(); } catch (Throwable ignored) {}
        }
        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "es-ES");
        intent.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true);
        intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1);
        try { speechRecognizer.cancel(); } catch (Throwable ignored) {}
        try {
            speechRecognizer.startListening(intent);
        } catch (Throwable t) {
            js("window.onMicError && window.onMicError(5)");
        }
    }

    private void setupSpeechRecognizer() {
        speechRecognizer.setRecognitionListener(new RecognitionListener() {
            @Override public void onReadyForSpeech(Bundle params) { js("window.onListening && window.onListening(true)"); }
            @Override public void onBeginningOfSpeech() {}
            @Override
            public void onRmsChanged(float rmsdB) {
                long now = System.currentTimeMillis();
                if (now - lastRms < 70) return;
                lastRms = now;
                js("window.onMicLevel && window.onMicLevel(" + rmsdB + ")");
            }
            @Override public void onBufferReceived(byte[] buffer) {}
            @Override public void onEndOfSpeech() { js("window.onListening && window.onListening(false)"); }
            @Override
            public void onError(int error) {
                js("window.onListening && window.onListening(false)");
                js("window.onMicError && window.onMicError(" + error + ")");
            }
            @Override
            public void onResults(Bundle results) {
                ArrayList<String> matches = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
                if (matches != null && !matches.isEmpty()) {
                    js("window.onSpeechResult && window.onSpeechResult(" + JSONObject.quote(matches.get(0)) + ")");
                } else {
                    js("window.onMicError && window.onMicError(7)");
                }
            }
            @Override
            public void onPartialResults(Bundle partialResults) {
                ArrayList<String> matches = partialResults.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
                if (matches != null && !matches.isEmpty()) {
                    js("window.onPartialSpeech && window.onPartialSpeech(" + JSONObject.quote(matches.get(0)) + ")");
                }
            }
            @Override public void onEvent(int eventType, Bundle params) {}
        });
    }

    private SharedPreferences prefs() {
        return getContext().getSharedPreferences("orbit_history", Context.MODE_PRIVATE);
    }

    private class WebAppInterface {
        @JavascriptInterface
        public void startListening() {
            main.post(new Runnable() {
                @Override
                public void run() { startListeningInternal(); }
            });
        }

        @JavascriptInterface
        public void stopListening() {
            main.post(new Runnable() {
                @Override
                public void run() {
                    if (speechRecognizer != null) {
                        try { speechRecognizer.cancel(); } catch (Throwable ignored) {}
                    }
                }
            });
        }

        @JavascriptInterface
        public void speak(final String text) {
            main.post(new Runnable() {
                @Override
                public void run() {
                    if (tts != null) tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "orbit");
                }
            });
        }

        @JavascriptInterface
        public void stopSpeaking() {
            main.post(new Runnable() {
                @Override
                public void run() {
                    if (tts != null) {
                        try { tts.stop(); } catch (Throwable ignored) {}
                    }
                }
            });
        }

        @JavascriptInterface
        public void closeSession() {
            main.post(new Runnable() {
                @Override
                public void run() { closeNow(); }
            });
        }

        @JavascriptInterface
        public void saveChat(String json) {
            prefs().edit().putString("history", json).apply();
        }

        @JavascriptInterface
        public String loadChat() {
            return prefs().getString("history", "[]");
        }

        @JavascriptInterface
        public void saveVoice(String v) {
            prefs().edit().putString("voice", v).apply();
        }

        @JavascriptInterface
        public String loadVoice() {
            return prefs().getString("voice", "");
        }
    }
}