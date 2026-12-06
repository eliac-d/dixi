package com.tuapp.asistente;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;

public class MainActivity extends Activity {
    private static final String API_URL = "https://dixhub.one/v1/nova?text=";
    private static final String API_KEY = "dix_hd9b9m2orplb";

    private OrbView orbView;
    private LinearLayout messagesLayout;
    private EditText inputText;
    private ScrollView scrollView;
    private Handler mainHandler = new Handler(Looper.getMainLooper());
    private float density;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        density = getResources().getDisplayMetrics().density;

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.parseColor("#0C0C0F"));

        LinearLayout vertical = new LinearLayout(this);
        vertical.setOrientation(LinearLayout.VERTICAL);
        vertical.setLayoutParams(new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT
        ));
        int pad = dp(16);
        vertical.setPadding(pad, pad, pad, pad);

        FrameLayout orbContainer = new FrameLayout(this);
        LinearLayout.LayoutParams orbContainerParams = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, dp(160)
        );
        orbContainer.setLayoutParams(orbContainerParams);

        orbView = new OrbView(this);
        int orbSize = dp(140);
        FrameLayout.LayoutParams orbParams = new FrameLayout.LayoutParams(orbSize, orbSize);
        orbParams.gravity = Gravity.CENTER;
        orbView.setLayoutParams(orbParams);
        orbContainer.addView(orbView);
        vertical.addView(orbContainer);

        scrollView = new ScrollView(this);
        LinearLayout.LayoutParams scrollParams = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f
        );
        scrollView.setLayoutParams(scrollParams);
        messagesLayout = new LinearLayout(this);
        messagesLayout.setOrientation(LinearLayout.VERTICAL);
        messagesLayout.setPadding(0, dp(8), 0, dp(8));
        scrollView.addView(messagesLayout);
        vertical.addView(scrollView);

        LinearLayout inputRow = new LinearLayout(this);
        inputRow.setOrientation(LinearLayout.HORIZONTAL);
        inputRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams inputRowParams = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
        );
        inputRowParams.topMargin = dp(8);
        inputRow.setLayoutParams(inputRowParams);

        inputText = new EditText(this);
        inputText.setHint("Escribe un mensaje...");
        inputText.setTextColor(Color.WHITE);
        inputText.setHintTextColor(Color.parseColor("#666666"));
        inputText.setTextSize(16);
        inputText.setSingleLine(true);
        inputText.setImeOptions(EditorInfo.IME_ACTION_SEND);
        inputText.setPadding(dp(20), dp(14), dp(20), dp(14));
        GradientDrawable inputBg = new GradientDrawable();
        inputBg.setColor(Color.parseColor("#141417"));
        inputBg.setCornerRadius(dp(24));
        inputBg.setStroke(dp(1), Color.parseColor("#26262C"));
        inputText.setBackground(inputBg);
        LinearLayout.LayoutParams inputParams = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        inputText.setLayoutParams(inputParams);
        inputText.setOnEditorActionListener(new TextView.OnEditorActionListener() {
            @Override
            public boolean onEditorAction(TextView v, int actionId, android.view.KeyEvent event) {
                if (actionId == EditorInfo.IME_ACTION_SEND) {
                    sendMessage();
                    return true;
                }
                return false;
            }
        });

        Button sendBtn = new Button(this);
        sendBtn.setText("↑");
        sendBtn.setTextSize(18);
        sendBtn.setTextColor(Color.BLACK);
        sendBtn.setPadding(0, 0, 0, 0);
        GradientDrawable btnBg = new GradientDrawable();
        btnBg.setColor(Color.WHITE);
        btnBg.setShape(GradientDrawable.OVAL);
        sendBtn.setBackground(btnBg);
        LinearLayout.LayoutParams btnParams = new LinearLayout.LayoutParams(dp(44), dp(44));
        btnParams.leftMargin = dp(8);
        sendBtn.setLayoutParams(btnParams);
        sendBtn.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                sendMessage();
            }
        });

        inputRow.addView(inputText);
        inputRow.addView(sendBtn);
        vertical.addView(inputRow);

        root.addView(vertical);
        setContentView(root);
    }

    private int dp(int value) {
        return (int) (value * density);
    }

    private void sendMessage() {
        String text = inputText.getText().toString().trim();
        if (text.isEmpty()) return;
        inputText.setText("");
        addMessage("user", text);
        orbView.setState("thinking");

        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    String response = callAPI(text);
                    mainHandler.post(new Runnable() {
                        @Override
                        public void run() {
                            addMessage("ai", response);
                            orbView.setState("idle");
                        }
                    });
                } catch (Exception e) {
                    mainHandler.post(new Runnable() {
                        @Override
                        public void run() {
                            addMessage("ai", "Error de conexión: " + e.getMessage());
                            orbView.setState("idle");
                        }
                    });
                }
            }
        }).start();
    }

    private String callAPI(String text) throws Exception {
        String urlStr = API_URL + URLEncoder.encode(text, "UTF-8");
        HttpURLConnection conn = (HttpURLConnection) new URL(urlStr).openConnection();
        conn.setRequestMethod("GET");
        conn.setRequestProperty("x-api-key", API_KEY);
        conn.setConnectTimeout(15000);
        conn.setReadTimeout(30000);

        int code = conn.getResponseCode();
        if (code != 200) throw new Exception("HTTP " + code);

        BufferedReader reader = new BufferedReader(new InputStreamReader(conn.getInputStream(), "UTF-8"));
        StringBuilder sb = new StringBuilder();
        String line;
        while ((line = reader.readLine()) != null) sb.append(line);
        reader.close();
        conn.disconnect();

        JSONObject json = new JSONObject(sb.toString());
        if (json.has("data")) {
            JSONObject data = json.getJSONObject("data");
            if (data.has("response")) return data.getString("response");
        }
        return "Sin respuesta";
    }

    private void addMessage(String role, String text) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextColor(Color.WHITE);
        tv.setTextSize(15);
        tv.setPadding(dp(16), dp(12), dp(16), dp(12));
        tv.setLineSpacing(0, 1.3f);
        if ("user".equals(role)) {
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(Color.parseColor("#1C1C21"));
            bg.setCornerRadius(dp(18));
            tv.setBackground(bg);
            tv.setGravity(Gravity.END);
        } else {
            tv.setGravity(Gravity.START);
        }
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        );
        lp.topMargin = dp(8);
        tv.setLayoutParams(lp);
        messagesLayout.addView(tv);
        scrollView.post(new Runnable() {
            @Override
            public void run() {
                scrollView.fullScroll(View.FOCUS_DOWN);
            }
        });
    }
}