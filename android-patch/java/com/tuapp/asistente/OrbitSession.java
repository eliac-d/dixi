package com.tuapp.asistente;

import android.Manifest;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.media.AudioAttributes;
import android.media.MediaPlayer;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.service.voice.VoiceInteractionSession;
import android.speech.RecognitionListener;
import android.speech.RecognitionService;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.speech.tts.TextToSpeech;
import android.speech.tts.UtteranceProgressListener;
import android.view.View;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Future;

public class OrbitSession extends VoiceInteractionSession implements OrbitCapsuleSheet.Listener {

    private final Handler main = new Handler(Looper.getMainLooper());
    private OrbitCapsuleSheet capsule;
    private OrbitApiClient apiClient;
    private SpeechRecognizer speechRecognizer;
    private TextToSpeech tts;
    private MediaPlayer mediaPlayer;

    private boolean closing = false;
    private boolean busy = false;
    private boolean isListening = false;
    private boolean voiceTurn = false;
    private boolean retryOnBusy = true;
    private int runId = 0;

    private final Runnable pulseRunnable = new Runnable() {
        @Override
        public void run() {
            if (capsule != null && capsule.getState() == OrbitOrbView.STATE_SPEAKING) {
                float t = (System.currentTimeMillis() % 10000L) / 1000f;
                float level = (float) (0.25 + 0.45 * ((Math.sin(t * 11.0) + 1.0) * 0.5));
                capsule.setAudioLevel(level);
                main.postDelayed(this, 33);
            }
        }
    };

    public OrbitSession(Context context) {
        super(context);
    }

    @Override
    public View onCreateContentView() {
        apiClient = new OrbitApiClient(getContext());
        capsule = new OrbitCapsuleSheet(getContext(), this);

        initSpeechRecognizer();

        tts = new TextToSpeech(getContext(), new TextToSpeech.OnInitListener() {
            @Override
            public void onInit(int status) {
                if (status == TextToSpeech.SUCCESS && tts != null) {
                    tts.setLanguage(new Locale("es", "ES"));
                }
            }
        });
        tts.setOnUtteranceProgressListener(new UtteranceProgressListener() {
            @Override
            public void onStart(String utteranceId) {
                main.post(new Runnable() {
                    @Override
                    public void run() {
                        if (capsule != null) {
                            capsule.setState(OrbitOrbView.STATE_SPEAKING);
                            startSpeakPulse();
                        }
                    }
                });
            }

            @Override
            public void onDone(String utteranceId) {
                onTtsSequenceFinished(utteranceId);
            }

            @Override
            @SuppressWarnings("deprecation")
            public void onError(String utteranceId) {
                onTtsSequenceFinished(utteranceId);
            }
        });

        return capsule;
    }

    @Override
    public void onShow(Bundle args, int showFlags) {
        super.onShow(args, showFlags);
        closing = false;
        if (capsule != null) {
            capsule.resetUI();
            capsule.animateIn();
            main.postDelayed(new Runnable() {
                @Override
                public void run() {
                    if (!closing && !busy) {
                        startListeningInternal();
                    }
                }
            }, 180);
        }
    }

    @Override
    public void onHide() {
        super.onHide();
        stopEverything();
        if (capsule != null) {
            capsule.resetUI();
        }
    }

    @Override
    public void onBackPressed() {
        onCloseRequested();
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
        releaseMediaPlayer();
        super.onDestroy();
    }

    // --- OrbitCapsuleSheet.Listener ---

    @Override
    public void onCloseRequested() {
        if (closing) return;
        closing = true;
        stopEverything();
        if (capsule != null) {
            capsule.animateOut(new Runnable() {
                @Override
                public void run() {
                    finish();
                }
            });
        } else {
            finish();
        }
    }

    @Override
    public void onMicClicked() {
        if (busy) return;
        if (isListening) {
            stopListeningInternal();
        } else {
            startListeningInternal();
        }
    }

    @Override
    public void onOrbClicked() {
        int st = capsule != null ? capsule.getState() : OrbitOrbView.STATE_IDLE;
        if (st == OrbitOrbView.STATE_SPEAKING || st == OrbitOrbView.STATE_THINKING || busy) {
            interruptTurn();
            return;
        }
        if (isListening) {
            stopListeningInternal();
        } else {
            startListeningInternal();
        }
    }

    @Override
    public void onSendText(String text) {
        voiceTurn = false;
        submitQuery(text);
    }

    // --- Speech Recognition ---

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

    private void initSpeechRecognizer() {
        if (speechRecognizer != null) {
            try { speechRecognizer.destroy(); } catch (Throwable ignored) {}
            speechRecognizer = null;
        }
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
        if (speechRecognizer != null) {
            setupRecognitionListener();
        }
    }

    private void startListeningInternal() {
        if (busy || closing) return;
        if (speechRecognizer == null) {
            initSpeechRecognizer();
        }
        if (speechRecognizer == null) {
            if (capsule != null) capsule.showLiveTranscript("El servicio de voz no está disponible.", true);
            return;
        }
        if (getContext().checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            try {
                Intent i = new Intent(getContext(), MainActivity.class);
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(i);
            } catch (Throwable ignored) {}
            if (capsule != null) {
                capsule.showLiveTranscript("Falta el permiso del micrófono. Ábrelo desde Orbit.", true);
            }
            return;
        }

        stopSpeakingOnly();
        if (capsule != null) {
            capsule.clearLiveTranscript();
            capsule.setState(OrbitOrbView.STATE_LISTENING);
        }

        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "es-ES");
        intent.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true);
        intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1);
        // Prevent premature cutoffs during natural pauses
        intent.putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500L);
        intent.putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 2000L);
        intent.putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS, 1500L);

        isListening = true;
        retryOnBusy = true;
        try {
            speechRecognizer.startListening(intent);
        } catch (Throwable t) {
            isListening = false;
            if (capsule != null) {
                capsule.setState(OrbitOrbView.STATE_IDLE);
                capsule.showLiveTranscript("No pude iniciar el micrófono.", true);
            }
        }
    }

    private void stopListeningInternal() {
        isListening = false;
        if (speechRecognizer != null) {
            try { speechRecognizer.stopListening(); } catch (Throwable ignored) {}
        }
        if (capsule != null) {
            capsule.setAudioLevel(0f);
            if (!busy) capsule.setState(OrbitOrbView.STATE_IDLE);
        }
    }

    private void setupRecognitionListener() {
        speechRecognizer.setRecognitionListener(new RecognitionListener() {
            @Override
            public void onReadyForSpeech(Bundle params) {
                isListening = true;
                if (capsule != null && !busy) {
                    capsule.setState(OrbitOrbView.STATE_LISTENING);
                }
            }

            @Override
            public void onBeginningOfSpeech() {}

            @Override
            public void onRmsChanged(float rmsdB) {
                if (!isListening || capsule == null) return;
                float norm = Math.max(0f, Math.min(1f, (rmsdB + 2f) / 12f));
                capsule.setAudioLevel(norm);
            }

            @Override
            public void onBufferReceived(byte[] buffer) {}

            @Override
            public void onEndOfSpeech() {
                isListening = false;
                if (capsule != null) {
                    capsule.setAudioLevel(0f);
                }
            }

            @Override
            public void onError(int error) {
                isListening = false;
                if (capsule != null) capsule.setAudioLevel(0f);

                if (error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY && retryOnBusy) {
                    retryOnBusy = false;
                    initSpeechRecognizer();
                    main.postDelayed(new Runnable() {
                        @Override
                        public void run() {
                            if (!closing && !busy) startListeningInternal();
                        }
                    }, 150);
                    return;
                }

                if (busy || error == SpeechRecognizer.ERROR_CLIENT) return;

                if (capsule != null) {
                    capsule.setState(OrbitOrbView.STATE_IDLE);
                    String msg = mapMicError(error);
                    capsule.showLiveTranscript(msg, true);
                    if (error != SpeechRecognizer.ERROR_NO_MATCH && error != SpeechRecognizer.ERROR_SPEECH_TIMEOUT) {
                        capsule.setMood("sad", 1800);
                    }
                }
            }

            @Override
            public void onResults(Bundle results) {
                isListening = false;
                if (capsule != null) capsule.setAudioLevel(0f);
                ArrayList<String> matches = results != null
                    ? results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) : null;
                if (matches != null && !matches.isEmpty() && !matches.get(0).trim().isEmpty()) {
                    voiceTurn = true;
                    submitQuery(matches.get(0).trim());
                } else {
                    if (capsule != null) {
                        capsule.setState(OrbitOrbView.STATE_IDLE);
                        capsule.showLiveTranscript("No te entendí. Toca el micrófono para intentar de nuevo.", true);
                    }
                }
            }

            @Override
            public void onPartialResults(Bundle partialResults) {
                ArrayList<String> matches = partialResults != null
                    ? partialResults.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) : null;
                if (matches != null && !matches.isEmpty() && capsule != null) {
                    capsule.showLiveTranscript(matches.get(0), false);
                }
            }

            @Override
            public void onEvent(int eventType, Bundle params) {}
        });
    }

    private String mapMicError(int code) {
        switch (code) {
            case SpeechRecognizer.ERROR_NETWORK:
            case SpeechRecognizer.ERROR_NETWORK_TIMEOUT:
                return "Sin conexión para reconocer tu voz.";
            case SpeechRecognizer.ERROR_AUDIO:
                return "No pude acceder al audio del micrófono.";
            case SpeechRecognizer.ERROR_SERVER:
                return "El servicio de voz no respondió.";
            case SpeechRecognizer.ERROR_SPEECH_TIMEOUT:
                return "No te escuché. Toca el micrófono para intentar de nuevo.";
            case SpeechRecognizer.ERROR_NO_MATCH:
                return "No te entendí. Toca el micrófono para intentar de nuevo.";
            case SpeechRecognizer.ERROR_RECOGNIZER_BUSY:
                return "El micrófono está ocupado. Intenta de nuevo.";
            case SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS:
                return "Falta el permiso del micrófono. Ábrelo desde Orbit.";
            default:
                return "No pude usar el micrófono (código " + code + ").";
        }
    }

    // --- AI Query & TTS ---

    private void submitQuery(final String text) {
        if (text == null || text.trim().isEmpty() || busy) return;
        busy = true;
        final boolean viaVoice = voiceTurn;
        voiceTurn = false;
        final int currentRun = ++runId;

        stopSpeakingOnly();
        if (isListening && speechRecognizer != null) {
            isListening = false;
            try { speechRecognizer.cancel(); } catch (Throwable ignored) {}
        }

        if (capsule != null) {
            capsule.clearLiveTranscript();
            capsule.showQuery(text);
            capsule.showThinkingCard();
            capsule.setState(OrbitOrbView.STATE_THINKING);
        }

        apiClient.sendMessage(text, currentRun, new OrbitApiClient.AiCallback() {
            @Override
            public void onSuccess(String reply) {
                if (currentRun != runId || closing) return;
                if (reply == null || reply.trim().isEmpty()) {
                    if (capsule != null) capsule.showAiReply("No recibí respuesta.");
                    finishTurn(currentRun, false);
                    return;
                }
                apiClient.saveExchange(text, reply);
                if (capsule != null) {
                    capsule.showAiReply(reply);
                    String mood = OrbitApiClient.detectMood(reply);
                    capsule.setMood("neutral".equals(mood) ? "happy" : mood, 1800);
                }
                speakReply(reply, currentRun, viaVoice);
            }

            @Override
            public void onError(int httpStatus, String message) {
                if (currentRun != runId || closing) return;
                String err;
                if (httpStatus == 429) err = "Llegaste al límite diario de solicitudes.";
                else if (httpStatus == 401 || httpStatus == 403) err = message != null && message.contains("Abre") ? message : "Tu API Key no es válida. Vuelve a iniciar sesión en Orbit.";
                else if (httpStatus == 0) err = "La respuesta tardó demasiado. Intenta de nuevo.";
                else err = "Error de conexión (" + (message != null ? message : httpStatus) + ").";

                if (capsule != null) {
                    capsule.showAiReply(err);
                    capsule.setMood("sad", 2200);
                }
                finishTurn(currentRun, false);
            }
        });
    }

    private void speakReply(String rawReply, final int currentRun, final boolean viaVoice) {
        String speechText = OrbitApiClient.toSpeech(rawReply);
        final List<String> chunks = OrbitApiClient.splitSpeechChunks(speechText);
        if (chunks.isEmpty()) {
            finishTurn(currentRun, viaVoice);
            return;
        }

        if (apiClient.isSystemVoice()) {
            if (tts == null) {
                finishTurn(currentRun, viaVoice);
                return;
            }
            String joined = android.text.TextUtils.join(" ", chunks);
            Bundle params = new Bundle();
            tts.speak(joined, TextToSpeech.QUEUE_FLUSH, params, "orbit_" + currentRun + "_" + (viaVoice ? "v" : "t"));
            return;
        }

        // Online Dixhub TTS: pre-fetch chunks in parallel, play sequentially
        final String voice = apiClient.getVoice();
        final List<Future<File>> futures = new ArrayList<>();
        for (final String chunk : chunks) {
            futures.add(apiClient.getExecutor().submit(new java.util.concurrent.Callable<File>() {
                @Override
                public File call() {
                    if (currentRun != runId || closing) return null;
                    return apiClient.fetchTtsSync(chunk, voice);
                }
            }));
        }

        apiClient.getExecutor().execute(new Runnable() {
            @Override
            public void run() {
                for (int i = 0; i < futures.size(); i++) {
                    if (currentRun != runId || closing) break;
                    File f = null;
                    try {
                        f = futures.get(i).get();
                    } catch (Throwable ignored) {}
                    if (currentRun != runId || closing) {
                        if (f != null) f.delete();
                        break;
                    }
                    if (f == null || !f.exists()) continue;

                    final int idx = i;
                    main.post(new Runnable() {
                        @Override
                        public void run() {
                            if (currentRun == runId && capsule != null) {
                                capsule.setState(OrbitOrbView.STATE_SPEAKING);
                                capsule.setMood(OrbitApiClient.detectMood(chunks.get(idx)), 0);
                                startSpeakPulse();
                            }
                        }
                    });
                    playFileBlocking(f, currentRun);
                    f.delete();
                }

                main.post(new Runnable() {
                    @Override
                    public void run() {
                        if (currentRun == runId) {
                            finishTurn(currentRun, viaVoice);
                        }
                    }
                });
            }
        });
    }

    private void playFileBlocking(File file, int currentRun) {
        final Object lock = new Object();
        final boolean[] done = {false};
        main.post(new Runnable() {
            @Override
            public void run() {
                if (currentRun != runId || closing) {
                    synchronized (lock) { done[0] = true; lock.notifyAll(); }
                    return;
                }
                try {
                    releaseMediaPlayer();
                    mediaPlayer = new MediaPlayer();
                    mediaPlayer.setAudioAttributes(new AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ASSISTANT)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build());
                    mediaPlayer.setDataSource(file.getAbsolutePath());
                    mediaPlayer.setOnCompletionListener(new MediaPlayer.OnCompletionListener() {
                        @Override
                        public void onCompletion(MediaPlayer mp) {
                            synchronized (lock) { done[0] = true; lock.notifyAll(); }
                        }
                    });
                    mediaPlayer.setOnErrorListener(new MediaPlayer.OnErrorListener() {
                        @Override
                        public boolean onError(MediaPlayer mp, int what, int extra) {
                            synchronized (lock) { done[0] = true; lock.notifyAll(); }
                            return true;
                        }
                    });
                    mediaPlayer.prepare();
                    mediaPlayer.start();
                } catch (Throwable t) {
                    synchronized (lock) { done[0] = true; lock.notifyAll(); }
                }
            }
        });

        synchronized (lock) {
            while (!done[0] && currentRun == runId && !closing) {
                try { lock.wait(1000); } catch (InterruptedException e) { break; }
            }
        }
    }

    private void onTtsSequenceFinished(final String utteranceId) {
        main.post(new Runnable() {
            @Override
            public void run() {
                boolean vv = utteranceId != null && utteranceId.endsWith("_v");
                finishTurn(runId, vv);
            }
        });
    }

    private void finishTurn(int currentRun, boolean viaVoice) {
        if (currentRun != runId) return;
        stopSpeakPulse();
        busy = false;
        if (capsule != null) {
            capsule.setAudioLevel(0f);
            capsule.setState(OrbitOrbView.STATE_IDLE);
        }
        if (viaVoice && !closing) {
            main.postDelayed(new Runnable() {
                @Override
                public void run() {
                    if (!busy && !closing && capsule != null && capsule.getState() == OrbitOrbView.STATE_IDLE) {
                        startListeningInternal();
                    }
                }
            }, 600);
        }
    }

    private void startSpeakPulse() {
        main.removeCallbacks(pulseRunnable);
        main.post(pulseRunnable);
    }

    private void stopSpeakPulse() {
        main.removeCallbacks(pulseRunnable);
    }

    private void interruptTurn() {
        runId++;
        busy = false;
        stopSpeakingOnly();
        if (capsule != null) {
            capsule.setAudioLevel(0f);
            capsule.setState(OrbitOrbView.STATE_IDLE);
        }
    }

    private void stopSpeakingOnly() {
        stopSpeakPulse();
        if (tts != null) {
            try { tts.stop(); } catch (Throwable ignored) {}
        }
        releaseMediaPlayer();
    }

    private void releaseMediaPlayer() {
        if (mediaPlayer != null) {
            try {
                if (mediaPlayer.isPlaying()) mediaPlayer.stop();
            } catch (Throwable ignored) {}
            try { mediaPlayer.release(); } catch (Throwable ignored) {}
            mediaPlayer = null;
        }
    }

    private void stopEverything() {
        runId++;
        busy = false;
        isListening = false;
        if (speechRecognizer != null) {
            try { speechRecognizer.cancel(); } catch (Throwable ignored) {}
        }
        stopSpeakingOnly();
    }
}