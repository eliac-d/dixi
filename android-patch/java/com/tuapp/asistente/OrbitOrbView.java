package com.tuapp.asistente;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.SweepGradient;
import android.view.View;
import android.view.animation.LinearInterpolator;

public class OrbitOrbView extends View {
    public static final int STATE_IDLE = 0;
    public static final int STATE_LISTENING = 1;
    public static final int STATE_THINKING = 2;
    public static final int STATE_SPEAKING = 3;

    private int state = STATE_IDLE;
    private String mood = "neutral";

    private float targetLevel = 0f;
    private float currentLevel = 0f;

    private float targetLookX = 0f;
    private float targetLookY = 0f;
    private float lookX = 0f;
    private float lookY = 0f;

    private float targetTilt = 0f;
    private float currentTilt = 0f;

    private float bounceOffset = 0f;
    private float bounceVel = 0f;

    private float auraAngle = 0f;
    private float blinkAmount = 0f;
    private long nextBlinkMs = 0L;
    private long lastMoodResetMs = 0L;
    private long lastFrameNs = 0L;
    private float animTime = 0f;

    private final Paint auraPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint ringPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint headPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint visorPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint eyePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint browPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint textPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

    private final RectF ovalRect = new RectF();
    private final RectF visorRect = new RectF();
    private final RectF eyeRect = new RectF();
    private final Path heartPath = new Path();
    private final Matrix sweepMatrix = new Matrix();

    private SweepGradient listeningSweep;
    private SweepGradient thinkingSweep;
    private SweepGradient speakingSweep;
    private RadialGradient headGradient;
    private float lastW = 0f;
    private float lastH = 0f;

    private ValueAnimator frameLoop;

    public OrbitOrbView(Context context) {
        super(context);
        setLayerType(View.LAYER_TYPE_HARDWARE, null);

        visorPaint.setColor(0xFF050508);
        visorPaint.setStyle(Paint.Style.FILL);

        eyePaint.setColor(Color.WHITE);
        eyePaint.setStyle(Paint.Style.FILL);

        browPaint.setColor(Color.WHITE);
        browPaint.setStyle(Paint.Style.FILL);

        ringPaint.setStyle(Paint.Style.STROKE);
        ringPaint.setStrokeCap(Paint.Cap.ROUND);

        textPaint.setColor(0xD9FFFFFF);
        textPaint.setTextAlign(Paint.Align.CENTER);
        textPaint.setFakeBoldText(true);

        nextBlinkMs = System.currentTimeMillis() + 2600;
        setupLoop();
    }

    private void setupLoop() {
        frameLoop = ValueAnimator.ofFloat(0f, 1f);
        frameLoop.setDuration(1000L);
        frameLoop.setRepeatCount(ValueAnimator.INFINITE);
        frameLoop.setInterpolator(new LinearInterpolator());
        frameLoop.addUpdateListener(new ValueAnimator.AnimatorUpdateListener() {
            @Override
            public void onAnimationUpdate(ValueAnimator animation) {
                stepFrame();
            }
        });
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        lastFrameNs = System.nanoTime();
        if (frameLoop != null && !frameLoop.isStarted()) {
            frameLoop.start();
        }
    }

    @Override
    protected void onDetachedFromWindow() {
        if (frameLoop != null) {
            frameLoop.cancel();
        }
        super.onDetachedFromWindow();
    }

    public void setState(int newState) {
        this.state = newState;
        if (newState == STATE_IDLE) {
            targetLookX = 0f;
            targetLookY = 0f;
            targetLevel = 0f;
        } else if (newState == STATE_LISTENING) {
            setMood("curious", 0);
        } else if (newState == STATE_THINKING) {
            setMood("neutral", 0);
        }
    }

    public void setMood(String newMood, long durationMs) {
        if (newMood == null || newMood.isEmpty()) newMood = "neutral";
        this.mood = newMood;
        if (durationMs > 0) {
            this.lastMoodResetMs = System.currentTimeMillis() + durationMs;
        } else {
            this.lastMoodResetMs = 0L;
        }
        if ("sarcastic".equals(newMood)) targetTilt = 5f;
        else if ("curious".equals(newMood)) targetTilt = -7f;
        else if ("sleepy".equals(newMood)) targetTilt = -3f;
        else if ("wink".equals(newMood)) targetTilt = 4f;
        else targetTilt = 0f;
    }

    public void setTargetLevel(float level) {
        this.targetLevel = Math.max(0f, Math.min(1f, level));
    }

    public void look(float x, float y) {
        this.targetLookX = Math.max(-1f, Math.min(1f, x));
        this.targetLookY = Math.max(-1f, Math.min(1f, y));
    }

    public void hop() {
        bounceVel = -0.18f;
    }

    private void stepFrame() {
        long nowNs = System.nanoTime();
        float dt = (lastFrameNs == 0L) ? 0.016f : Math.min(0.05f, (nowNs - lastFrameNs) / 1_000_000_000f);
        lastFrameNs = nowNs;
        animTime += dt;

        long nowMs = System.currentTimeMillis();
        if (lastMoodResetMs > 0 && nowMs >= lastMoodResetMs) {
            lastMoodResetMs = 0L;
            if (state == STATE_LISTENING) setMood("curious", 0);
            else setMood("neutral", 0);
        }

        // Smooth audio level interpolation
        float levelSpeed = (targetLevel > currentLevel) ? 18f : 9f;
        currentLevel += (targetLevel - currentLevel) * Math.min(1f, dt * levelSpeed);

        // Smooth eye gaze & tilt
        lookX += (targetLookX - lookX) * Math.min(1f, dt * 8f);
        lookY += (targetLookY - lookY) * Math.min(1f, dt * 8f);
        currentTilt += (targetTilt - currentTilt) * Math.min(1f, dt * 8f);

        // Spring bounce for hop
        if (Math.abs(bounceOffset) > 0.001f || Math.abs(bounceVel) > 0.001f) {
            float stiffness = 220f;
            float damping = 14f;
            float force = -stiffness * bounceOffset - damping * bounceVel;
            bounceVel += force * dt;
            bounceOffset += bounceVel * dt;
        } else {
            bounceOffset = 0f;
            bounceVel = 0f;
        }

        // Rotate aura
        float spinRate = (state == STATE_THINKING) ? 210f : (state == STATE_LISTENING || state == STATE_SPEAKING ? 110f : 32f);
        auraAngle = (auraAngle + spinRate * dt) % 360f;

        // Natural blinking
        if (nowMs >= nextBlinkMs) {
            float elapsed = (nowMs - nextBlinkMs) / 1000f;
            if (elapsed < 0.14f) {
                blinkAmount = (float) Math.sin((elapsed / 0.14f) * Math.PI);
            } else {
                blinkAmount = 0f;
                nextBlinkMs = nowMs + 2400 + (long) (Math.random() * 2800);
            }
        }

        // Subtle idle eye movement when speaking
        if (state == STATE_SPEAKING && Math.random() < 0.04) {
            targetLookX = (float) (Math.random() * 0.5 - 0.25);
            targetLookY = (float) (Math.random() * 0.3 - 0.15);
        }

        invalidate();
    }

    private void ensureShaders(float w, float h) {
        if (w <= 0 || h <= 0 || (w == lastW && h == lastH)) return;
        lastW = w;
        lastH = h;
        float cx = w * 0.5f;
        float cy = h * 0.5f;
        float orbR = Math.min(w, h) * 0.34f;

        headGradient = new RadialGradient(
            cx - orbR * 0.25f,
            cy - orbR * 0.32f,
            orbR * 1.45f,
            0xFFFFFFFF,
            0xFFE2E5EC,
            Shader.TileMode.CLAMP
        );

        listeningSweep = new SweepGradient(cx, cy,
            new int[]{0xFF7AA7FF, 0xFF5CE1E6, 0xFFB27BFF, 0xFF7AA7FF},
            null);
        thinkingSweep = new SweepGradient(cx, cy,
            new int[]{0xFF7AA7FF, 0xFFB27BFF, 0xFFFF7AB8, 0xFF7AA7FF},
            null);
        speakingSweep = new SweepGradient(cx, cy,
            new int[]{0xFFFF7AB8, 0xFFB27BFF, 0xFF7AA7FF, 0xFFFF7AB8},
            null);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        float w = getWidth();
        float h = getHeight();
        if (w <= 0 || h <= 0) return;

        ensureShaders(w, h);

        float cx = w * 0.5f;
        float cy = h * 0.52f;
        float baseSize = Math.min(w, h) * 0.68f;

        // Breathing + audio-reactive scale
        float breath = 1f + (float) Math.sin(animTime * 2.4f) * 0.018f;
        float audioScale = 1f + currentLevel * 0.13f;
        float totalScale = breath * audioScale;

        // Outer Google-style AI aura glow
        float auraRadius = baseSize * (0.58f + currentLevel * 0.22f);
        int auraColor;
        SweepGradient activeSweep = null;
        if (state == STATE_LISTENING) {
            auraColor = Color.argb((int) (95 + currentLevel * 110), 122, 167, 255);
            activeSweep = listeningSweep;
        } else if (state == STATE_THINKING) {
            auraColor = Color.argb(120, 178, 123, 255);
            activeSweep = thinkingSweep;
        } else if (state == STATE_SPEAKING) {
            auraColor = Color.argb((int) (105 + currentLevel * 115), 255, 122, 184);
            activeSweep = speakingSweep;
        } else {
            auraColor = Color.argb(42, 122, 167, 255);
        }

        auraPaint.setShader(new RadialGradient(
            cx, cy, auraRadius,
            new int[]{auraColor, Color.argb(0, 122, 167, 255)},
            new float[]{0.35f, 1f},
            Shader.TileMode.CLAMP
        ));
        canvas.drawCircle(cx, cy, auraRadius, auraPaint);

        // Animated gradient ring around the orb when active
        if (activeSweep != null) {
            sweepMatrix.setRotate(auraAngle, cx, cy);
            activeSweep.setLocalMatrix(sweepMatrix);
            ringPaint.setShader(activeSweep);
            float strokeW = baseSize * (0.045f + currentLevel * 0.025f);
            ringPaint.setStrokeWidth(strokeW);
            ringPaint.setAlpha(state == STATE_THINKING ? 230 : (int) (175 + currentLevel * 80));
            float rx = baseSize * 0.485f * totalScale;
            float ry = baseSize * 0.405f * totalScale;
            ovalRect.set(cx - rx, cy - ry + bounceOffset * h, cx + rx, cy + ry + bounceOffset * h);
            canvas.drawOval(ovalRect, ringPaint);
        }

        canvas.save();
        float drawCy = cy + bounceOffset * h;
        canvas.translate(cx, drawCy);
        canvas.rotate(currentTilt + lookX * 3.5f);
        canvas.scale(totalScale, totalScale);

        // White orb head
        float headRx = baseSize * 0.445f;
        float headRy = baseSize * 0.367f;
        ovalRect.set(-headRx, -headRy, headRx, headRy);
        headPaint.setShader(headGradient);
        // Offset shader back to local coords
        Matrix m = new Matrix();
        m.setTranslate(-cx, -cy);
        headGradient.setLocalMatrix(m);
        canvas.drawOval(ovalRect, headPaint);

        // Inner black visor
        float visorW = headRx * 1.31f;
        float visorH = headRy * 0.96f;
        float vx = lookX * headRx * 0.045f;
        float vy = lookY * headRy * 0.045f;
        visorRect.set(-visorW * 0.5f + vx, -visorH * 0.46f + vy, visorW * 0.5f + vx, visorH * 0.54f + vy);
        canvas.drawRoundRect(visorRect, visorH * 0.5f, visorH * 0.5f, visorPaint);

        // Eyes
        drawEyes(canvas, visorRect);

        // Sleepy 'z'
        if ("sleepy".equals(mood)) {
            textPaint.setTextSize(baseSize * 0.16f);
            float zFloat = (float) Math.sin(animTime * 2f) * baseSize * 0.02f;
            canvas.drawText("z", headRx * 0.85f, -headRy * 0.72f + zFloat, textPaint);
        }

        canvas.restore();
    }

    private void drawEyes(Canvas canvas, RectF visor) {
        float vw = visor.width();
        float vh = visor.height();
        float vcx = visor.centerX() + lookX * vw * 0.08f;
        float vcy = visor.centerY() + lookY * vh * 0.08f;

        float eyeGap = vw * 0.21f;
        float eyeW = vw * 0.125f;
        float eyeH = vh * 0.44f;

        if (state == STATE_LISTENING) {
            eyeH *= 1.18f;
        } else if (state == STATE_THINKING) {
            eyeH *= 0.85f;
        }

        int eyeColor = Color.WHITE;
        if ("angry".equals(mood)) eyeColor = 0xFFFF8080;
        else if ("love".equals(mood)) eyeColor = 0xFFFF5D8F;
        eyePaint.setColor(eyeColor);

        float leftH = eyeH;
        float rightH = eyeH;
        float leftW = eyeW;
        float rightW = eyeW;
        float leftYOffset = 0f;
        float rightYOffset = 0f;
        float leftRot = 0f;
        float rightRot = 0f;

        if ("happy".equals(mood) || "laugh".equals(mood)) {
            leftH = vh * 0.26f;
            rightH = vh * 0.26f;
            leftW = vw * 0.165f;
            rightW = vw * 0.165f;
            leftYOffset = -vh * 0.05f;
            rightYOffset = -vh * 0.05f;
        } else if ("sad".equals(mood)) {
            leftH = vh * 0.34f;
            rightH = vh * 0.34f;
            leftYOffset = vh * 0.07f;
            rightYOffset = vh * 0.07f;
            leftRot = -8f;
            rightRot = 8f;
        } else if ("angry".equals(mood)) {
            leftH = vh * 0.32f;
            rightH = vh * 0.32f;
            leftRot = 12f;
            rightRot = -12f;
        } else if ("surprised".equals(mood)) {
            leftH = vh * 0.62f;
            rightH = vh * 0.62f;
            leftW = vw * 0.147f;
            rightW = vw * 0.147f;
        } else if ("curious".equals(mood)) {
            leftH = vh * 0.38f;
            rightH = vh * 0.56f;
            rightW = vw * 0.141f;
        } else if ("sleepy".equals(mood)) {
            leftH = vh * 0.08f;
            rightH = vh * 0.08f;
            leftW = vw * 0.152f;
            rightW = vw * 0.152f;
            leftYOffset = vh * 0.06f;
            rightYOffset = vh * 0.06f;
        } else if ("wink".equals(mood)) {
            leftH = vh * 0.48f;
            rightH = vh * 0.08f;
            rightW = vw * 0.162f;
            rightYOffset = vh * 0.08f;
        } else if ("scared".equals(mood)) {
            leftH = vh * 0.58f;
            rightH = vh * 0.58f;
            leftW = vw * 0.105f;
            rightW = vw * 0.105f;
        } else if ("sarcastic".equals(mood)) {
            leftH = vh * 0.22f;
            rightH = vh * 0.27f;
            leftW = vw * 0.143f;
            rightW = vw * 0.143f;
        }

        if (state == STATE_THINKING) {
            leftRot = -12f;
            rightRot = 12f;
        }

        // Apply natural blink
        float blinkScale = Math.max(0.08f, 1f - blinkAmount * 0.92f);
        leftH *= blinkScale;
        rightH *= blinkScale;

        // Draw left eye
        if ("love".equals(mood)) {
            drawHeart(canvas, vcx - eyeGap, vcy + leftYOffset, vw * 0.10f);
            drawHeart(canvas, vcx + eyeGap, vcy + rightYOffset, vw * 0.10f);
        } else {
            drawSingleEye(canvas, vcx - eyeGap, vcy + leftYOffset, leftW, leftH, leftRot,
                "happy".equals(mood) || "laugh".equals(mood));
            drawSingleEye(canvas, vcx + eyeGap, vcy + rightYOffset, rightW, rightH, rightRot,
                "happy".equals(mood) || "laugh".equals(mood));
        }

        // Eyebrows for thinking / angry / sad / curious / surprised
        if (state == STATE_THINKING || "curious".equals(mood)) {
            drawBrow(canvas, vcx + eyeGap, visor.top + vh * 0.12f, vw * 0.19f, vh * 0.07f, -8f);
        } else if ("angry".equals(mood)) {
            drawBrow(canvas, vcx - eyeGap, visor.top + vh * 0.14f, vw * 0.19f, vh * 0.07f, 18f);
            drawBrow(canvas, vcx + eyeGap, visor.top + vh * 0.14f, vw * 0.19f, vh * 0.07f, -18f);
        } else if ("sad".equals(mood)) {
            drawBrow(canvas, vcx - eyeGap, visor.top + vh * 0.13f, vw * 0.19f, vh * 0.07f, -16f);
            drawBrow(canvas, vcx + eyeGap, visor.top + vh * 0.13f, vw * 0.19f, vh * 0.07f, 16f);
        }
    }

    private void drawSingleEye(Canvas canvas, float cx, float cy, float w, float h, float rot, boolean happyArc) {
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(rot);
        eyeRect.set(-w * 0.5f, -h * 0.5f, w * 0.5f, h * 0.5f);
        if (happyArc) {
            canvas.drawArc(eyeRect, 180f, 180f, true, eyePaint);
        } else {
            float r = Math.min(w, h) * 0.5f;
            canvas.drawRoundRect(eyeRect, r, r, eyePaint);
        }
        canvas.restore();
    }

    private void drawBrow(Canvas canvas, float cx, float cy, float w, float h, float rot) {
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(rot);
        eyeRect.set(-w * 0.5f, -h * 0.5f, w * 0.5f, h * 0.5f);
        canvas.drawRoundRect(eyeRect, h * 0.5f, h * 0.5f, browPaint);
        canvas.restore();
    }

    private void drawHeart(Canvas canvas, float cx, float cy, float r) {
        heartPath.reset();
        heartPath.moveTo(cx, cy + r * 0.75f);
        heartPath.cubicTo(cx - r * 1.4f, cy - r * 0.1f, cx - r * 0.75f, cy - r * 1.1f, cx, cy - r * 0.35f);
        heartPath.cubicTo(cx + r * 0.75f, cy - r * 1.1f, cx + r * 1.4f, cy - r * 0.1f, cx, cy + r * 0.75f);
        heartPath.close();
        canvas.drawPath(heartPath, eyePaint);
    }
}
