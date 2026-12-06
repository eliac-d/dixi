package com.tuapp.asistente;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.RectF;
import android.graphics.Shader;
import android.os.Handler;
import android.os.Looper;
import android.view.MotionEvent;
import android.view.View;
import java.util.Random;

public class OrbView extends View {
    private Paint orbPaint;
    private Paint innerPaint;
    private Paint eyePaint;
    private Paint glowPaint;
    
    private String state = "idle";
    private String mood = "neutral";
    private boolean asleep = false;
    private long startTime = System.currentTimeMillis();
    private long lastInteraction = System.currentTimeMillis();
    
    private float lookX = 0f;
    private float lookY = 0f;
    private float targetLookX = 0f;
    private float targetLookY = 0f;
    
    private Handler handler = new Handler(Looper.getMainLooper());
    private Runnable invalidator;
    private Runnable lifeRunnable;
    private Random random = new Random();

    public OrbView(Context context) {
        super(context);
        
        orbPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        innerPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        innerPaint.setColor(Color.BLACK);
        
        eyePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        eyePaint.setColor(Color.WHITE);
        
        glowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

        invalidator = new Runnable() {
            @Override
            public void run() {
                invalidate();
                handler.postDelayed(this, 16); // ~60fps
            }
        };
        
        lifeRunnable = new Runnable() {
            @Override
            public void run() {
                if (state.equals("idle")) {
                    performRandomAction();
                }
                handler.postDelayed(this, 1700 + random.nextInt(2600));
            }
        };
    }

    public void setState(String newState) {
        this.state = newState;
        if (!newState.equals("idle")) {
            lastInteraction = System.currentTimeMillis();
            asleep = false;
        }
    }

    public void setMood(String newMood, long duration) {
        this.mood = newMood;
        if (duration > 0) {
            handler.postDelayed(new Runnable() {
                @Override
                public void run() {
                    mood = asleep ? "sleepy" : "neutral";
                }
            }, duration);
        }
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        handler.post(invalidator);
        handler.post(lifeRunnable);
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        handler.removeCallbacks(invalidator);
        handler.removeCallbacks(lifeRunnable);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        if (event.getAction() == MotionEvent.ACTION_DOWN) {
            lastInteraction = System.currentTimeMillis();
            if (asleep) {
                asleep = false;
                setMood("surprised", 900);
            }
            return true;
        }
        return super.onTouchEvent(event);
    }

    private void performRandomAction() {
        if (asleep) return;
        int action = random.nextInt(100);
        if (action < 30) {
            targetLookX = (random.nextFloat() * 18f) - 9f;
            targetLookY = (random.nextFloat() * 12f) - 6f;
        } else if (action < 45) {
            setMood("sarcastic", 1900);
        } else if (action < 55) {
            setMood("happy", 1500);
        } else if (action < 65) {
            setMood("curious", 1700);
        } else if (action < 75) {
            setMood("sleepy", 1100);
        } else if (action < 85) {
            setMood("surprised", 900);
        } else if (action < 95) {
            setMood("love", 1800);
        } else {
            setMood("wink", 1100);
        }
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        float w = getWidth();
        float h = getHeight();
        float cx = w / 2f;
        float cy = h / 2f;
        float baseR = Math.min(w, h) * 0.45f;
        long t = System.currentTimeMillis() - startTime;
        
        // Interpolación suave del movimiento de los ojos
        lookX += (targetLookX - lookX) * 0.1f;
        lookY += (targetLookY - lookY) * 0.1f;

        // Animación de respiración (breathe)
        float breath = 1f + 0.04f * (float) Math.sin(t / 2200.0 * Math.PI);
        // Animación de flotación (float)
        float floatY = (float) Math.sin(t / 6000.0 * Math.PI) * (h * 0.03f);
        
        float r = baseR * breath;
        float orbCy = cy + floatY;

        // Glow para estados de escucha/pensamiento
        if (state.equals("listening") || state.equals("thinking") || state.equals("speaking")) {
            float glowAlpha = 0.3f + 0.3f * (float) Math.sin(t / 400.0 * Math.PI);
            int glowColor = state.equals("listening") ? Color.argb((int)(glowAlpha * 255), 130, 185, 255) :
                            state.equals("speaking") ? Color.argb((int)(glowAlpha * 255), 255, 122, 184) :
                            Color.argb((int)(glowAlpha * 255), 178, 123, 255);
            glowPaint.setColor(glowColor);
            canvas.drawCircle(cx, orbCy, r * 1.2f, glowPaint);
        }

        // Gradiente radial para simular el SVG del orbe
        RadialGradient gradient = new RadialGradient(
            cx - r * 0.2f, orbCy - r * 0.3f, r * 1.2f,
            new int[]{Color.WHITE, Color.parseColor("#EBEBEB")},
            new float[]{0f, 1f},
            Shader.TileMode.CLAMP
        );
        orbPaint.setShader(gradient);
        canvas.drawCircle(cx, orbCy, r, orbPaint);
        orbPaint.setShader(null);

        // Óvalo interior negro
        float innerW = r * 1.31f;
        float innerH = r * 0.96f;
        float innerLeft = cx - innerW / 2;
        float innerTop = orbCy - innerH / 2;
        
        // Ajustes de "mood" para el óvalo
        if (mood.equals("sad")) {
            innerTop += innerH * 0.05f;
        } else if (mood.equals("angry")) {
            innerTop -= innerH * 0.05f;
        }
        
        RectF innerRect = new RectF(innerLeft, innerTop, innerLeft + innerW, innerTop + innerH);
        canvas.drawOval(innerRect, innerPaint);

        // Dibujar ojos según el estado y mood
        drawEyes(canvas, cx, orbCy, r, innerRect, t);
    }

    private void drawEyes(Canvas canvas, float cx, float cy, float r, RectF innerRect, long t) {
        float eyeW = r * 0.15f;
        float eyeH = r * 0.35f;
        float eyeOffsetX = r * 0.35f;
        float eyeOffsetY = 0f;
        
        // Blink
        long blinkPhase = t % 5500;
        float blinkScale = (blinkPhase > 4900 && blinkPhase < 5300) ? 0.1f : 1f;

        // Efectos de estado
        if (state.equals("thinking")) {
            eyeH *= 0.85f;
            eyeOffsetX += r * 0.1f;
            eyeOffsetY -= r * 0.1f;
        } else if (state.equals("listening")) {
            eyeH *= 1.2f;
        } else if (state.equals("speaking")) {
            eyeH *= (0.8f + random.nextFloat() * 0.2f); // Simula hablar
        }

        // Movimiento ocular
        float finalEyeX = lookX * (r * 0.05f);
        float finalEyeY = lookY * (r * 0.05f);

        if (mood.equals("happy") || mood.equals("laugh")) {
            // Ojos felices (arcos)
            eyeH = r * 0.2f;
            eyeW = r * 0.18f;
            eyePaint.setStyle(Paint.Style.STROKE);
            eyePaint.setStrokeWidth(r * 0.08f);
            eyePaint.setStrokeCap(Paint.Cap.ROUND);
            
            RectF leftEye = new RectF(cx - eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx - eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            RectF rightEye = new RectF(cx + eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx + eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            
            canvas.drawArc(leftEye, 180, 180, false, eyePaint);
            canvas.drawArc(rightEye, 180, 180, false, eyePaint);
            eyePaint.setStyle(Paint.Style.FILL);
        } else if (mood.equals("sad")) {
            eyeH *= 0.9f;
            eyeOffsetX += r * 0.02f;
            eyeOffsetY += r * 0.05f;
            RectF leftEye = new RectF(cx - eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx - eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            RectF rightEye = new RectF(cx + eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx + eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            
            canvas.save();
            canvas.rotate(-8, leftEye.centerX(), leftEye.centerY());
            canvas.drawOval(leftEye, eyePaint);
            canvas.restore();
            
            canvas.save();
            canvas.rotate(8, rightEye.centerX(), rightEye.centerY());
            canvas.drawOval(rightEye, eyePaint);
            canvas.restore();
        } else if (mood.equals("angry")) {
            eyePaint.setColor(Color.parseColor("#FF8080"));
            eyeH *= 0.9f;
            RectF leftEye = new RectF(cx - eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx - eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            RectF rightEye = new RectF(cx + eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx + eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            
            canvas.save();
            canvas.rotate(12, leftEye.centerX(), leftEye.centerY());
            canvas.drawOval(leftEye, eyePaint);
            canvas.restore();
            
            canvas.save();
            canvas.rotate(-12, rightEye.centerX(), rightEye.centerY());
            canvas.drawOval(rightEye, eyePaint);
            canvas.restore();
            eyePaint.setColor(Color.WHITE);
        } else if (mood.equals("surprised")) {
            eyeH *= 1.6f;
            eyeW *= 1.1f;
            RectF leftEye = new RectF(cx - eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx - eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            RectF rightEye = new RectF(cx + eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx + eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            canvas.drawOval(leftEye, eyePaint);
            canvas.drawOval(rightEye, eyePaint);
        } else if (mood.equals("sleepy")) {
            eyeH *= 0.2f;
            RectF leftEye = new RectF(cx - eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx - eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            RectF rightEye = new RectF(cx + eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx + eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            canvas.drawOval(leftEye, eyePaint);
            canvas.drawOval(rightEye, eyePaint);
        } else if (mood.equals("wink")) {
            RectF leftEye = new RectF(cx - eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx - eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            RectF rightEye = new RectF(cx + eyeOffsetX - eyeW/2 + finalEyeX, cy - eyeH/2 + finalEyeY, cx + eyeOffsetX + eyeW/2 + finalEyeX, cy + eyeH/2 + finalEyeY);
            
            canvas.drawOval(leftEye, eyePaint);
            
            eyePaint.setStyle(Paint.Style.STROKE);
            eyePaint.setStrokeWidth(r * 0.06f);
            canvas.drawArc(rightEye, 180, 180, false, eyePaint);
            eyePaint.setStyle(Paint.Style.FILL);
        } else {
            // Ojos normales (neutral, curious, sarcastic, etc.)
            if (mood.equals("curious")) {
                eyeH *= 0.9f;
                eyeOffsetY -= r * 0.05f;
            } else if (mood.equals("sarcastic")) {
                eyeH *= 0.6f;
                eyeOffsetY += r * 0.05f;
            }

            RectF leftEye = new RectF(cx - eyeOffsetX - eyeW/2 + finalEyeX, cy - (eyeH * blinkScale)/2 + finalEyeY, cx - eyeOffsetX + eyeW/2 + finalEyeX, cy + (eyeH * blinkScale)/2 + finalEyeY);
            RectF rightEye = new RectF(cx + eyeOffsetX - eyeW/2 + finalEyeX, cy - (eyeH * blinkScale)/2 + finalEyeY, cx + eyeOffsetX + eyeW/2 + finalEyeX, cy + (eyeH * blinkScale)/2 + finalEyeY);
            
            canvas.drawOval(leftEye, eyePaint);
            canvas.drawOval(rightEye, eyePaint);
        }
    }
}