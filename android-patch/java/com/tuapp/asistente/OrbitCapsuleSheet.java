package com.tuapp.asistente;

import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.text.Editable;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.text.method.LinkMovementMethod;
import android.text.style.BackgroundColorSpan;
import android.text.style.StyleSpan;
import android.text.style.TypefaceSpan;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.animation.DecelerateInterpolator;
import android.view.animation.LinearInterpolator;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class OrbitCapsuleSheet extends FrameLayout {

    public interface Listener {
        void onCloseRequested();
        void onMicClicked();
        void onOrbClicked();
        void onSendText(String text);
    }

    private final Listener listener;
    private final FrameLayout scrim;
    private final LinearLayout sheet;
    private final GlowBarView glowBar;
    private final OrbitOrbView orbView;
    private final TextView statusText;
    private final TextView liveText;
    private final TextView queryLine;
    private final ScrollView cardScroll;
    private final TextView aiText;
    private final HorizontalScrollView chipsScroll;
    private final EditText inputEdit;
    private final TextView micBtn;
    private final TextView sendBtn;

    private float dragStartY = 0f;
    private float dragDy = 0f;
    private boolean isDragging = false;
    private boolean hasText = false;
    private int currentState = OrbitOrbView.STATE_IDLE;

    private static final String[] CHIPS = {
        "¿Qué puedes hacer?",
        "Cuéntame un dato curioso",
        "Cuéntame un chiste",
        "Dime algo lindo",
        "¿Qué tal estás?"
    };

    public OrbitCapsuleSheet(Context context, Listener listener) {
        super(context);
        this.listener = listener;
        setBackgroundColor(Color.TRANSPARENT);

        // Scrim
        scrim = new FrameLayout(context);
        scrim.setBackgroundColor(0x45000000);
        scrim.setLayoutParams(new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        scrim.setOnClickListener(new OnClickListener() {
            @Override
            public void onClick(View v) {
                if (OrbitCapsuleSheet.this.listener != null) {
                    OrbitCapsuleSheet.this.listener.onCloseRequested();
                }
            }
        });
        addView(scrim);

        // Floating Sheet
        sheet = new LinearLayout(context);
        sheet.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable sheetBg = new GradientDrawable();
        sheetBg.setColor(0xFF0C0C0F);
        float r28 = dp(28);
        sheetBg.setCornerRadii(new float[]{r28, r28, r28, r28, 0, 0, 0, 0});
        sheet.setBackground(sheetBg);
        sheet.setClipToOutline(true);
        sheet.setClickable(true);
        LayoutParams sheetLp = new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT, Gravity.BOTTOM);
        sheetLp.topMargin = dp(24);
        sheet.setLayoutParams(sheetLp);
        scrim.addView(sheet);

        // Top animated Google-style glow bar
        glowBar = new GlowBarView(context);
        glowBar.setLayoutParams(new LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, dp(3)));
        sheet.addView(glowBar);

        // Drag area (handle + header + orb)
        LinearLayout dragArea = new LinearLayout(context);
        dragArea.setOrientation(LinearLayout.VERTICAL);
        dragArea.setLayoutParams(new LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT));
        sheet.addView(dragArea);

        // Grab handle
        View grab = new View(context);
        GradientDrawable grabBg = new GradientDrawable();
        grabBg.setColor(0xFF2C2C33);
        grabBg.setCornerRadius(dp(2));
        grab.setBackground(grabBg);
        LinearLayout.LayoutParams grabLp = new LinearLayout.LayoutParams(dp(38), dp(4));
        grabLp.gravity = Gravity.CENTER_HORIZONTAL;
        grabLp.topMargin = dp(10);
        grab.setLayoutParams(grabLp);
        dragArea.addView(grab);

        // Header
        LinearLayout header = new LinearLayout(context);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(18), dp(6), dp(14), 0);
        dragArea.addView(header);

        View spacerLeft = new View(context);
        spacerLeft.setLayoutParams(new LinearLayout.LayoutParams(dp(32), dp(32)));
        header.addView(spacerLeft);

        TextView title = new TextView(context);
        title.setText("Orbit");
        title.setTextColor(0xFF8A8A96);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setGravity(Gravity.CENTER);
        title.setLayoutParams(new LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f));
        header.addView(title);

        TextView closeBtn = new TextView(context);
        closeBtn.setText("✕");
        closeBtn.setTextColor(0xFF888888);
        closeBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        closeBtn.setGravity(Gravity.CENTER);
        GradientDrawable closeBg = new GradientDrawable();
        closeBg.setColor(0xFF1C1C21);
        closeBg.setShape(GradientDrawable.OVAL);
        closeBtn.setBackground(closeBg);
        closeBtn.setLayoutParams(new LinearLayout.LayoutParams(dp(32), dp(32)));
        closeBtn.setOnClickListener(new OnClickListener() {
            @Override
            public void onClick(View v) {
                if (OrbitCapsuleSheet.this.listener != null) {
                    OrbitCapsuleSheet.this.listener.onCloseRequested();
                }
            }
        });
        header.addView(closeBtn);

        // Orb character view
        orbView = new OrbitOrbView(context);
        LinearLayout.LayoutParams orbLp = new LinearLayout.LayoutParams(dp(140), dp(116));
        orbLp.gravity = Gravity.CENTER_HORIZONTAL;
        orbView.setLayoutParams(orbLp);
        orbView.setOnClickListener(new OnClickListener() {
            @Override
            public void onClick(View v) {
                orbView.hop();
                if (OrbitCapsuleSheet.this.listener != null) {
                    OrbitCapsuleSheet.this.listener.onOrbClicked();
                }
            }
        });
        dragArea.addView(orbView);

        // Drag-to-dismiss touch handling on dragArea
        dragArea.setOnTouchListener(new OnTouchListener() {
            @Override
            public boolean onTouch(View v, MotionEvent event) {
                switch (event.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        dragStartY = event.getRawY();
                        dragDy = 0f;
                        isDragging = false;
                        return false;
                    case MotionEvent.ACTION_MOVE:
                        float dy = Math.max(0f, event.getRawY() - dragStartY);
                        if (dy > dp(8)) isDragging = true;
                        if (isDragging) {
                            dragDy = dy;
                            sheet.setTranslationY(dy);
                            return true;
                        }
                        return false;
                    case MotionEvent.ACTION_UP:
                    case MotionEvent.ACTION_CANCEL:
                        if (isDragging) {
                            if (dragDy > dp(100)) {
                                if (OrbitCapsuleSheet.this.listener != null) {
                                    OrbitCapsuleSheet.this.listener.onCloseRequested();
                                }
                            } else {
                                sheet.animate().translationY(0f).setDuration(200)
                                    .setInterpolator(new DecelerateInterpolator()).start();
                            }
                            isDragging = false;
                            return true;
                        }
                        return false;
                }
                return false;
            }
        });

        // Status line
        statusText = new TextView(context);
        statusText.setText("Toca el micrófono o escribe");
        statusText.setTextColor(0xFF8A8A96);
        statusText.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        statusText.setGravity(Gravity.CENTER);
        statusText.setPadding(dp(16), 0, dp(16), dp(2));
        sheet.addView(statusText);

        // Live speech transcript
        liveText = new TextView(context);
        liveText.setTextColor(0xFFDCDCE5);
        liveText.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
        liveText.setGravity(Gravity.CENTER);
        liveText.setPadding(dp(22), dp(6), dp(22), dp(4));
        liveText.setMaxLines(3);
        liveText.setEllipsize(TextUtils.TruncateAt.START);
        liveText.setVisibility(GONE);
        sheet.addView(liveText);

        // User query line
        queryLine = new TextView(context);
        queryLine.setTextColor(0xFF8A8A96);
        queryLine.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        queryLine.setGravity(Gravity.CENTER);
        queryLine.setPadding(dp(20), dp(4), dp(20), 0);
        queryLine.setSingleLine(true);
        queryLine.setEllipsize(TextUtils.TruncateAt.END);
        queryLine.setVisibility(GONE);
        sheet.addView(queryLine);

        // AI Response Card
        cardScroll = new ScrollView(context);
        GradientDrawable cardBg = new GradientDrawable();
        cardBg.setColor(0xFF141417);
        cardBg.setCornerRadius(dp(20));
        cardBg.setStroke(dp(1), 0xFF26262C);
        cardScroll.setBackground(cardBg);
        cardScroll.setPadding(dp(16), dp(14), dp(16), dp(14));
        LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(
            LayoutParams.MATCH_PARENT, dp(200));
        cardLp.setMargins(dp(14), dp(8), dp(14), dp(10));
        cardScroll.setLayoutParams(cardLp);
        cardScroll.setVisibility(GONE);

        aiText = new TextView(context);
        aiText.setTextColor(0xFFECECF1);
        aiText.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        aiText.setLineSpacing(dp(3), 1.0f);
        aiText.setLinkTextColor(0xFF9DB8FF);
        aiText.setMovementMethod(LinkMovementMethod.getInstance());
        cardScroll.addView(aiText);
        sheet.addView(cardScroll);

        // Suggestion chips
        chipsScroll = new HorizontalScrollView(context);
        chipsScroll.setHorizontalScrollBarEnabled(false);
        chipsScroll.setPadding(dp(14), dp(8), dp(14), dp(4));
        LinearLayout chipsRow = new LinearLayout(context);
        chipsRow.setOrientation(LinearLayout.HORIZONTAL);
        for (final String label : CHIPS) {
            TextView chip = new TextView(context);
            chip.setText(label);
            chip.setTextColor(0xFFCFCFD8);
            chip.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f);
            chip.setPadding(dp(14), dp(9), dp(14), dp(9));
            GradientDrawable chipBg = new GradientDrawable();
            chipBg.setColor(0xFF141417);
            chipBg.setCornerRadius(dp(999));
            chipBg.setStroke(dp(1), 0xFF26262C);
            chip.setBackground(chipBg);
            LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT);
            clp.rightMargin = dp(8);
            chip.setLayoutParams(clp);
            chip.setOnClickListener(new OnClickListener() {
                @Override
                public void onClick(View v) {
                    if (OrbitCapsuleSheet.this.listener != null) {
                        OrbitCapsuleSheet.this.listener.onSendText(label);
                    }
                }
            });
            chipsRow.addView(chip);
        }
        chipsScroll.addView(chipsRow);
        sheet.addView(chipsScroll);

        // Composer wrapper
        FrameLayout composerWrap = new FrameLayout(context);
        composerWrap.setPadding(dp(14), dp(6), dp(14), dp(16));
        sheet.addView(composerWrap);

        LinearLayout composer = new LinearLayout(context);
        composer.setOrientation(LinearLayout.HORIZONTAL);
        composer.setGravity(Gravity.CENTER_VERTICAL);
        composer.setPadding(dp(8), dp(6), dp(6), dp(6));
        GradientDrawable compBg = new GradientDrawable();
        compBg.setColor(0xFF141417);
        compBg.setCornerRadius(dp(28));
        compBg.setStroke(dp(1), 0xFF26262C);
        composer.setBackground(compBg);
        composerWrap.addView(composer);

        micBtn = new TextView(context);
        micBtn.setText("🎙");
        micBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
        micBtn.setGravity(Gravity.CENTER);
        micBtn.setLayoutParams(new LinearLayout.LayoutParams(dp(40), dp(40)));
        micBtn.setOnClickListener(new OnClickListener() {
            @Override
            public void onClick(View v) {
                if (OrbitCapsuleSheet.this.listener != null) {
                    OrbitCapsuleSheet.this.listener.onMicClicked();
                }
            }
        });
        composer.addView(micBtn);

        inputEdit = new EditText(context);
        inputEdit.setHint("Habla o escribe...");
        inputEdit.setHintTextColor(0xFF666670);
        inputEdit.setTextColor(Color.WHITE);
        inputEdit.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        inputEdit.setBackgroundColor(Color.TRANSPARENT);
        inputEdit.setMaxLines(3);
        inputEdit.setImeOptions(EditorInfo.IME_ACTION_SEND);
        inputEdit.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        inputEdit.setPadding(dp(8), dp(8), dp(8), dp(8));
        inputEdit.setLayoutParams(new LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f));
        composer.addView(inputEdit);

        sendBtn = new TextView(context);
        sendBtn.setText("↑");
        sendBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18);
        sendBtn.setTypeface(Typeface.DEFAULT_BOLD);
        sendBtn.setGravity(Gravity.CENTER);
        sendBtn.setLayoutParams(new LinearLayout.LayoutParams(dp(40), dp(40)));
        updateSendButton(false);
        sendBtn.setOnClickListener(new OnClickListener() {
            @Override
            public void onClick(View v) {
                String txt = inputEdit.getText().toString().trim();
                if (!txt.isEmpty() && OrbitCapsuleSheet.this.listener != null) {
                    inputEdit.setText("");
                    OrbitCapsuleSheet.this.listener.onSendText(txt);
                }
            }
        });
        composer.addView(sendBtn);

        inputEdit.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {
                updateSendButton(s != null && s.toString().trim().length() > 0);
            }
            @Override public void afterTextChanged(Editable s) {}
        });

        inputEdit.setOnEditorActionListener(new TextView.OnEditorActionListener() {
            @Override
            public boolean onEditorAction(TextView v, int actionId, KeyEvent event) {
                if (actionId == EditorInfo.IME_ACTION_SEND ||
                    (event != null && event.getKeyCode() == KeyEvent.KEYCODE_ENTER && event.getAction() == KeyEvent.ACTION_DOWN)) {
                    String txt = inputEdit.getText().toString().trim();
                    if (!txt.isEmpty() && OrbitCapsuleSheet.this.listener != null) {
                        inputEdit.setText("");
                        OrbitCapsuleSheet.this.listener.onSendText(txt);
                    }
                    return true;
                }
                return false;
            }
        });

        // Keyboard insets handling
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            setOnApplyWindowInsetsListener(new OnApplyWindowInsetsListener() {
                @Override
                public WindowInsets onApplyWindowInsets(View v, WindowInsets insets) {
                    int imeBottom = insets.getInsets(WindowInsets.Type.ime()).bottom;
                    int navBottom = insets.getInsets(WindowInsets.Type.systemBars()).bottom;
                    scrim.setPadding(0, 0, 0, Math.max(imeBottom, navBottom));
                    return insets;
                }
            });
        } else {
            setOnApplyWindowInsetsListener(new OnApplyWindowInsetsListener() {
                @Override
                @SuppressWarnings("deprecation")
                public WindowInsets onApplyWindowInsets(View v, WindowInsets insets) {
                    scrim.setPadding(0, 0, 0, insets.getSystemWindowInsetBottom());
                    return insets;
                }
            });
        }
    }

    public void animateIn() {
        scrim.setAlpha(0f);
        scrim.animate().alpha(1f).setDuration(220).start();
        sheet.post(new Runnable() {
            @Override
            public void run() {
                sheet.setTranslationY(Math.max(sheet.getHeight(), dp(320)));
                sheet.animate()
                    .translationY(0f)
                    .setDuration(280)
                    .setInterpolator(new DecelerateInterpolator(1.6f))
                    .start();
            }
        });
    }

    public void animateOut(final Runnable onDone) {
        scrim.animate().alpha(0f).setDuration(190).start();
        sheet.animate()
            .translationY(Math.max(sheet.getHeight(), dp(400)))
            .setDuration(200)
            .setListener(new AnimatorListenerAdapter() {
                @Override
                public void onAnimationEnd(Animator animation) {
                    sheet.animate().setListener(null);
                    if (onDone != null) onDone.run();
                }
            })
            .start();
    }

    public void setState(int state) {
        this.currentState = state;
        orbView.setState(state);
        glowBar.setState(state);
        updateMicButton(state == OrbitOrbView.STATE_LISTENING);

        if (state == OrbitOrbView.STATE_IDLE) {
            statusText.setText("Toca el micrófono o escribe");
        } else if (state == OrbitOrbView.STATE_LISTENING) {
            statusText.setText("Escuchando…");
        } else if (state == OrbitOrbView.STATE_THINKING) {
            statusText.setText("Pensando…");
        } else if (state == OrbitOrbView.STATE_SPEAKING) {
            statusText.setText("Hablando · toca a Orbit para interrumpir");
        }
        updateChipsVisibility();
    }

    public int getState() {
        return currentState;
    }

    public void setMood(String mood, long durationMs) {
        orbView.setMood(mood, durationMs);
    }

    public void setAudioLevel(float level) {
        orbView.setTargetLevel(level);
    }

    public void showLiveTranscript(String text, boolean isHint) {
        if (text == null || text.isEmpty()) {
            liveText.setVisibility(GONE);
            return;
        }
        liveText.setText(text);
        liveText.setTextColor(isHint ? 0xFF8A8A96 : 0xFFDCDCE5);
        liveText.setTextSize(TypedValue.COMPLEX_UNIT_SP, isHint ? 14 : 17);
        liveText.setVisibility(VISIBLE);
    }

    public void clearLiveTranscript() {
        liveText.setText("");
        liveText.setVisibility(GONE);
    }

    public void showQuery(String text) {
        if (text == null || text.isEmpty()) {
            queryLine.setVisibility(GONE);
        } else {
            queryLine.setText(text);
            queryLine.setVisibility(VISIBLE);
        }
    }

    public void showThinkingCard() {
        hasText = true;
        shrinkOrbForCard(true);
        cardScroll.setVisibility(VISIBLE);
        aiText.setText("•••");
        updateChipsVisibility();
    }

    public void showAiReply(String markdownText) {
        hasText = true;
        shrinkOrbForCard(true);
        cardScroll.setVisibility(VISIBLE);
        aiText.setText(formatSimpleMarkdown(markdownText));
        cardScroll.post(new Runnable() {
            @Override
            public void run() {
                cardScroll.scrollTo(0, 0);
            }
        });
        updateChipsVisibility();
    }

    public void resetUI() {
        hasText = false;
        shrinkOrbForCard(false);
        inputEdit.setText("");
        queryLine.setVisibility(GONE);
        cardScroll.setVisibility(GONE);
        aiText.setText("");
        clearLiveTranscript();
        setAudioLevel(0f);
        setState(OrbitOrbView.STATE_IDLE);
    }

    private void shrinkOrbForCard(boolean compact) {
        ViewGroup.LayoutParams lp = orbView.getLayoutParams();
        int targetH = compact ? dp(86) : dp(116);
        int targetW = compact ? dp(104) : dp(140);
        if (lp.height != targetH) {
            lp.height = targetH;
            lp.width = targetW;
            orbView.setLayoutParams(lp);
        }
    }

    private void updateChipsVisibility() {
        chipsScroll.setVisibility((!hasText && currentState == OrbitOrbView.STATE_IDLE) ? VISIBLE : GONE);
    }

    private void updateMicButton(boolean active) {
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.OVAL);
        if (active) {
            bg.setColor(Color.WHITE);
            micBtn.setTextColor(Color.BLACK);
        } else {
            bg.setColor(Color.TRANSPARENT);
            micBtn.setTextColor(0xFF888888);
        }
        micBtn.setBackground(bg);
    }

    private void updateSendButton(boolean enabled) {
        sendBtn.setEnabled(enabled);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.OVAL);
        if (enabled) {
            bg.setColor(Color.WHITE);
            sendBtn.setTextColor(Color.BLACK);
        } else {
            bg.setColor(0xFF222228);
            sendBtn.setTextColor(0xFF555560);
        }
        sendBtn.setBackground(bg);
    }

    private CharSequence formatSimpleMarkdown(String src) {
        if (src == null) return "";
        String clean = src.replace("\r\n", "\n").trim();
        SpannableStringBuilder ssb = new SpannableStringBuilder();
        String[] lines = clean.split("\n");
        for (int i = 0; i < lines.length; i++) {
            String line = lines[i];
            boolean isHeading = false;
            if (line.matches("^#{1,6}\\s+.*")) {
                line = line.replaceFirst("^#{1,6}\\s+", "");
                isHeading = true;
            } else if (line.matches("^[-*+]\\s+.*")) {
                line = "• " + line.substring(2);
            }
            int start = ssb.length();
            appendInlineFormatted(ssb, line);
            if (isHeading) {
                ssb.setSpan(new StyleSpan(Typeface.BOLD), start, ssb.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            }
            if (i < lines.length - 1) ssb.append("\n");
        }
        return ssb;
    }

    private void appendInlineFormatted(SpannableStringBuilder ssb, String line) {
        Pattern p = Pattern.compile("(\\*\\*([^*]+)\\*\\*|`([^`]+)`)");
        Matcher m = p.matcher(line);
        int last = 0;
        while (m.find()) {
            ssb.append(line.substring(last, m.start()));
            if (m.group(2) != null) {
                int s = ssb.length();
                ssb.append(m.group(2));
                ssb.setSpan(new StyleSpan(Typeface.BOLD), s, ssb.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            } else if (m.group(3) != null) {
                int s = ssb.length();
                ssb.append(m.group(3));
                ssb.setSpan(new TypefaceSpan("monospace"), s, ssb.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                ssb.setSpan(new BackgroundColorSpan(0xFF1C1C21), s, ssb.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            }
            last = m.end();
        }
        ssb.append(line.substring(last));
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private static class GlowBarView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Matrix matrix = new Matrix();
        private LinearGradient grad;
        private float shift = 0f;
        private int state = OrbitOrbView.STATE_IDLE;
        private ValueAnimator anim;

        GlowBarView(Context c) {
            super(c);
            setLayerType(LAYER_TYPE_HARDWARE, null);
            anim = ValueAnimator.ofFloat(0f, 1f);
            anim.setDuration(1800L);
            anim.setRepeatCount(ValueAnimator.INFINITE);
            anim.setInterpolator(new LinearInterpolator());
            anim.addUpdateListener(new ValueAnimator.AnimatorUpdateListener() {
                @Override
                public void onAnimationUpdate(ValueAnimator animation) {
                    shift = (float) animation.getAnimatedValue();
                    invalidate();
                }
            });
        }

        void setState(int s) {
            this.state = s;
            grad = null;
            invalidate();
        }

        @Override
        protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            if (anim != null && !anim.isStarted()) anim.start();
        }

        @Override
        protected void onDetachedFromWindow() {
            if (anim != null) anim.cancel();
            super.onDetachedFromWindow();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float w = getWidth();
            float h = getHeight();
            if (w <= 0 || h <= 0) return;
            if (grad == null) {
                int[] colors;
                if (state == OrbitOrbView.STATE_LISTENING) {
                    colors = new int[]{0xFF7AA7FF, 0xFF5CE1E6, 0xFFB27BFF, 0xFF7AA7FF};
                } else if (state == OrbitOrbView.STATE_THINKING) {
                    colors = new int[]{0xFFB27BFF, 0xFF7AA7FF, 0xFFFF7AB8, 0xFFB27BFF};
                } else if (state == OrbitOrbView.STATE_SPEAKING) {
                    colors = new int[]{0xFFFF7AB8, 0xFFB27BFF, 0xFF7AA7FF, 0xFFFF7AB8};
                } else {
                    colors = new int[]{0xFF26262C, 0xFF3B3B48, 0xFF26262C};
                }
                grad = new LinearGradient(0, 0, w, 0, colors, null, Shader.TileMode.REPEAT);
            }
            matrix.setTranslate(shift * w, 0);
            grad.setLocalMatrix(matrix);
            paint.setShader(grad);
            canvas.drawRect(0, 0, w, h, paint);
        }
    }
}
