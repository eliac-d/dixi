package com.tuapp.asistente;

import android.Manifest;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.speech.tts.TextToSpeech;
import android.service.voice.VoiceInteractionSession;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import java.util.ArrayList;
import java.util.Locale;

public class OrbitSession extends VoiceInteractionSession {
    private OrbView orbView;
    private SpeechRecognizer speechRecognizer;
    private TextToSpeech tts;

    public OrbitSession(Context context) {
        super(context);
    }

    @Override
    public View onCreateContentView() {
        FrameLayout root = new FrameLayout(getContext());
        root.setBackgroundColor(Color.TRANSPARENT);
        root.setFitsSystemWindows(true);

        orbView = new OrbView(getContext());
        float density = getContext().getResources().getDisplayMetrics().density;
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
            (int) (160 * density),
            (int) (160 * density)
        );
        params.gravity = Gravity.CENTER_HORIZONTAL | Gravity.TOP;
        params.topMargin = (int) (60 * density);
        root.addView(orbView, params);

        if (SpeechRecognizer.isRecognitionAvailable(getContext())) {
            speechRecognizer = SpeechRecognizer.createSpeechRecognizer(getContext());
            setupSpeechRecognizer();
        }

        tts = new TextToSpeech(getContext(), new TextToSpeech.OnInitListener() {
            @Override
            public void onInit(int status) {
                if (status == TextToSpeech.SUCCESS) {
                    tts.setLanguage(new Locale("es", "ES"));
                }
            }
        });

        return root;
    }

    @Override
    public void onShow(Bundle args, int showFlags) {
        super.onShow(args, showFlags);
        WindowManager.LayoutParams lp = getWindow().getAttributes();
        lp.gravity = Gravity.BOTTOM;
        lp.width = WindowManager.LayoutParams.MATCH_PARENT;
        lp.height = WindowManager.LayoutParams.WRAP_CONTENT;
        lp.dimAmount = 0.4f;
        lp.flags = WindowManager.LayoutParams.FLAG_DIM_BEHIND;
        getWindow().setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        getWindow().setAttributes(lp);

        startListening();
    }

    @Override
    public void onHide() {
        super.onHide();
        stopEverything();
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
        super.onDestroy();
    }

    private void stopEverything() {
        if (speechRecognizer != null) {
            try { speechRecognizer.cancel(); } catch (Throwable ignored) {}
        }
        if (tts != null) {
            try { tts.stop(); } catch (Throwable ignored) {}
        }
    }

    private void startListening() {
        if (speechRecognizer == null) return;
        if (getContext().checkCallingOrSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return;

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
        } catch (Throwable ignored) {}
    }

    private void setupSpeechRecognizer() {
        speechRecognizer.setRecognitionListener(new RecognitionListener() {
            @Override
            public void onReadyForSpeech(Bundle params) {
                if (orbView != null) orbView.setState("listening");
            }
            @Override public void onBeginningOfSpeech() {}
            @Override public void onRmsChanged(float rmsdB) {}
            @Override public void onBufferReceived(byte[] buffer) {}
            @Override
            public void onEndOfSpeech() {
                if (orbView != null) orbView.setState("thinking");
            }
            @Override
            public void onError(int error) {
                if (orbView != null) orbView.setState("idle");
            }
            @Override
            public void onResults(Bundle results) {
                ArrayList<String> matches = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
                if (matches != null && !matches.isEmpty()) {
                    speakResponse(matches.get(0));
                } else {
                    if (orbView != null) orbView.setState("idle");
                }
            }
            @Override public void onPartialResults(Bundle partialResults) {}
            @Override public void onEvent(int eventType, Bundle params) {}
        });
    }

    private void speakResponse(String text) {
        if (orbView != null) orbView.setState("speaking");
        if (tts != null) {
            tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "orbit");
            tts.setOnUtteranceProgressListener(new android.speech.tts.UtteranceProgressListener() {
                @Override public void onStart(String utteranceId) {}
                @Override
                public void onDone(String utteranceId) {
                    if (orbView != null) orbView.setState("idle");
                    startListening();
                }
                @Override
                public void onError(String utteranceId) {
                    if (orbView != null) orbView.setState("idle");
                }
            });
        }
    }
}