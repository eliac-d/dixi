package com.tuapp.asistente;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.os.Handler;
import android.os.Looper;
import android.view.View;

public class OrbView extends View {
    private Paint whitePaint;
    private Paint blackPaint;
    private Paint glowPaint;
    private String state = "idle";
    private long startTime = System.currentTimeMillis();
    private Handler handler = new Handler(Looper.getMainLooper());
    private Runnable invalidator;

    public OrbView(Context context) {
        super(context);
        whitePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        whitePaint.setColor(Color.WHITE);
        whitePaint.setStyle(Paint.Style.FILL);

        blackPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        blackPaint.setColor(Color.BLACK);
        blackPaint.setStyle(Paint.Style.FILL);

        glowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        glowPaint.setColor(Color.argb(60, 122, 167, 255));
        glowPaint.setStyle(Paint.Style.FILL);

        invalidator = new Runnable() {
            @Override
            public void run() {
                invalidate();
                handler.postDelayed(this, 16);
            }
        };
    }

    public void setState(String state) {
        this.state = state;
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        handler.post(invalidator);
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        handler.removeCallbacks(invalidator);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        float w = getWidth();
        float h = getHeight();
        float cx = w / 2f;
        float cy = h / 2f;
        float baseR = Math.min(w, h) * 0.42f;
        long t = System.currentTimeMillis() - startTime;

        float breath = 1f + 0.04f * (float) Math.sin(t / 2200.0 * Math.PI);
        float r = baseR * breath;

        float blink = 1f;
        long blinkPhase = t % 5500;
        if (blinkPhase > 4900 && blinkPhase < 5300) {
            blink = 0.1f;
        }

        if ("listening".equals(state) || "thinking".equals(state) || "speaking".equals(state)) {
            float glow = 0.3f + 0.3f * (float) Math.sin(t / 400.0 * Math.PI);
            glowPaint.setColor(Color.argb((int) (glow * 255), 122, 167, 255));
            canvas.drawCircle(cx, cy, r * 1.2f, glowPaint);
        }

        canvas.drawCircle(cx, cy, r, whitePaint);

        RectF inner = new RectF(cx - r * 0.65f, cy - r * 0.42f, cx + r * 0.65f, cy + r * 0.42f);
        canvas.drawOval(inner, blackPaint);

        float eyeW = r * 0.15f;
        float eyeH = r * 0.35f * blink;
        float eyeOffsetY = 0f;
        float eyeOffsetX = 0f;
        if ("thinking".equals(state)) {
            eyeOffsetY = -r * 0.1f;
            eyeOffsetX = r * 0.1f;
        }

        RectF leftEye = new RectF(
            cx - r * 0.35f - eyeW / 2 + eyeOffsetX,
            cy - eyeH / 2 + eyeOffsetY,
            cx - r * 0.35f + eyeW / 2 + eyeOffsetX,
            cy + eyeH / 2 + eyeOffsetY
        );
        RectF rightEye = new RectF(
            cx + r * 0.35f - eyeW / 2 + eyeOffsetX,
            cy - eyeH / 2 + eyeOffsetY,
            cx + r * 0.35f + eyeW / 2 + eyeOffsetX,
            cy + eyeH / 2 + eyeOffsetY
        );

        canvas.drawOval(leftEye, whitePaint);
        canvas.drawOval(rightEye, whitePaint);
    }
}