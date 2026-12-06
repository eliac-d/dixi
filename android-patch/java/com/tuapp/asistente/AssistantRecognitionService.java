package com.tuapp.asistente;

import android.content.Intent;
import android.speech.RecognitionService;

public class AssistantRecognitionService extends RecognitionService {
    @Override
    protected void onStartListening(Intent recognizerIntent, Callback listener) {
    }

    @Override
    protected void onStopListening(Callback listener) {
    }

    @Override
    protected void onCancel(Callback listener) {
    }
}