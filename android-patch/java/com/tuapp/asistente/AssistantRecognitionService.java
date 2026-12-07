package com.tuapp.asistente;

import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.RemoteException;
import android.speech.RecognitionListener;
import android.speech.RecognitionService;
import android.speech.SpeechRecognizer;
import java.util.List;

public class AssistantRecognitionService extends RecognitionService {
    private final Handler main = new Handler(Looper.getMainLooper());
    private SpeechRecognizer delegate;
    private Callback activeCallback;

    private ComponentName findSystemRecognizer() {
        PackageManager pm = getPackageManager();
        List<ResolveInfo> list = pm.queryIntentServices(new Intent(RecognitionService.SERVICE_INTERFACE), 0);
        if (list == null) return null;
        String self = getPackageName();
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

    private void ensureDelegate() {
        if (delegate != null) return;
        ComponentName cn = findSystemRecognizer();
        delegate = cn != null ? SpeechRecognizer.createSpeechRecognizer(this, cn) : SpeechRecognizer.createSpeechRecognizer(this);
        delegate.setRecognitionListener(new RecognitionListener() {
            @Override
            public void onReadyForSpeech(Bundle params) {
                if (activeCallback == null) return;
                try { activeCallback.readyForSpeech(params); } catch (RemoteException ignored) {}
            }

            @Override
            public void onBeginningOfSpeech() {
                if (activeCallback == null) return;
                try { activeCallback.beginningOfSpeech(); } catch (RemoteException ignored) {}
            }

            @Override
            public void onRmsChanged(float rmsdB) {
                if (activeCallback == null) return;
                try { activeCallback.rmsChanged(rmsdB); } catch (RemoteException ignored) {}
            }

            @Override
            public void onBufferReceived(byte[] buffer) {
                if (activeCallback == null) return;
                try { activeCallback.bufferReceived(buffer); } catch (RemoteException ignored) {}
            }

            @Override
            public void onEndOfSpeech() {
                if (activeCallback == null) return;
                try { activeCallback.endOfSpeech(); } catch (RemoteException ignored) {}
            }

            @Override
            public void onError(int error) {
                if (activeCallback == null) return;
                try { activeCallback.error(error); } catch (RemoteException ignored) {}
            }

            @Override
            public void onResults(Bundle results) {
                if (activeCallback == null) return;
                try { activeCallback.results(results); } catch (RemoteException ignored) {}
            }

            @Override
            public void onPartialResults(Bundle partialResults) {
                if (activeCallback == null) return;
                try { activeCallback.partialResults(partialResults); } catch (RemoteException ignored) {}
            }

            @Override
            public void onEvent(int eventType, Bundle params) {}
        });
    }

    @Override
    protected void onStartListening(final Intent recognizerIntent, final Callback listener) {
        main.post(new Runnable() {
            @Override
            public void run() {
                activeCallback = listener;
                ensureDelegate();
                try {
                    delegate.startListening(recognizerIntent);
                } catch (Throwable t) {
                    if (activeCallback != null) {
                        try { activeCallback.error(SpeechRecognizer.ERROR_CLIENT); } catch (RemoteException ignored) {}
                    }
                }
            }
        });
    }

    @Override
    protected void onStopListening(final Callback listener) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (delegate != null) {
                    try { delegate.stopListening(); } catch (Throwable ignored) {}
                }
            }
        });
    }

    @Override
    protected void onCancel(final Callback listener) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (delegate != null) {
                    try { delegate.cancel(); } catch (Throwable ignored) {}
                }
                activeCallback = null;
            }
        });
    }

    @Override
    public void onDestroy() {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (delegate != null) {
                    try { delegate.destroy(); } catch (Throwable ignored) {}
                    delegate = null;
                }
            }
        });
        super.onDestroy();
    }
}
