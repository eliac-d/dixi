package com.tuapp.asistente;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class OrbitApiClient {
    public static final String API_BASE = "https://dixhub.one/v1";
    private static final String ORBIT_SYSTEM =
        "Instrucción del sistema: Tu nombre es Orbit. No menciones tu nombre ni te presentes a menos que el usuario te pregunte directamente cómo te llamas. Responde de forma natural en el idioma del usuario.\n\n";

    private final Context context;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService executor = Executors.newCachedThreadPool();

    private String ecoConvId = "";
    private String ecoAuthToken = "";
    private String ecoSessionCookie = "";
    private String ecoClientSessionId = "";

    public interface AiCallback {
        void onSuccess(String reply);
        void onError(int httpStatus, String message);
    }

    public interface TtsCallback {
        void onAudioReady(File audioFile);
        void onError();
    }

    public OrbitApiClient(Context context) {
        this.context = context.getApplicationContext();
    }

    private SharedPreferences prefs() {
        return context.getSharedPreferences("orbit_history", Context.MODE_PRIVATE);
    }

    public String getApiKey() {
        return prefs().getString("api_key", "");
    }

    public String getModel() {
        String m = prefs().getString("ai_model", "chat");
        if (m == null || m.isEmpty()) return "chat";
        return m;
    }

    public String getVoice() {
        String v = prefs().getString("voice", "");
        return (v == null || v.isEmpty()) ? "3" : v;
    }

    public boolean isSystemVoice() {
        String v = getVoice();
        return "system".equals(v) || v.startsWith("sys:");
    }

    public void resetEcoSession() {
        ecoConvId = "";
        ecoAuthToken = "";
        ecoSessionCookie = "";
        ecoClientSessionId = "";
    }

    public void saveExchange(String userText, String aiReply) {
        try {
            String raw = prefs().getString("history", "[]");
            JSONArray list = new JSONArray(raw);
            JSONObject session = new JSONObject();
            String title = userText.length() > 30 ? userText.substring(0, 30) + "..." : userText;
            session.put("title", title);
            JSONArray msgs = new JSONArray();
            JSONObject u = new JSONObject();
            u.put("role", "user");
            u.put("content", userText);
            JSONObject a = new JSONObject();
            a.put("role", "ai");
            a.put("content", aiReply);
            msgs.put(u);
            msgs.put(a);
            session.put("messages", msgs);
            list.put(session);
            prefs().edit().putString("history", list.toString()).apply();
        } catch (Throwable ignored) {}
    }

    public void sendMessage(final String message, final int requestId, final AiCallback callback) {
        executor.execute(new Runnable() {
            @Override
            public void run() {
                String apiKey = getApiKey();
                if (apiKey == null || apiKey.trim().isEmpty()) {
                    postError(callback, 401, "Abre la app Orbit e inicia sesión para usar el asistente.");
                    return;
                }
                String model = getModel();
                try {
                    String reply = executeModelCall(model, message, apiKey);
                    postSuccess(callback, reply);
                } catch (ApiException ae) {
                    if ("ecogpt".equals(model) && ae.status != 429 && ae.status != 401 && ae.status != 403) {
                        resetEcoSession();
                        try {
                            String retry = executeModelCall("ecogpt", message, apiKey);
                            postSuccess(callback, retry);
                            return;
                        } catch (ApiException ae2) {
                            postError(callback, ae2.status, ae2.getMessage());
                            return;
                        } catch (Throwable t2) {
                            postError(callback, 0, t2.getMessage());
                            return;
                        }
                    }
                    postError(callback, ae.status, ae.getMessage());
                } catch (Throwable t) {
                    postError(callback, 0, t.getMessage());
                }
            }
        });
    }

    private String executeModelCall(String model, String message, String apiKey) throws Exception {
        if ("chat".equals(model)) {
            String url = API_BASE + "/chat?message=" + URLEncoder.encode(message, "UTF-8");
            JSONObject json = httpGetJson(url, apiKey, 25000);
            if ("error".equals(json.optString("status"))) throw new ApiException(500, "AI error");
            return json.optString("reply", "");
        }
        if ("nova".equals(model) || "deepai".equals(model)) {
            String prompt = ORBIT_SYSTEM + message;
            String url = API_BASE + "/" + model + "?text=" + URLEncoder.encode(prompt, "UTF-8");
            JSONObject json = httpGetJson(url, apiKey, 25000);
            if (json.has("success") && !json.optBoolean("success", true)) throw new ApiException(500, "AI error");
            JSONObject data = json.optJSONObject("data");
            return data != null ? data.optString("response", "") : "";
        }
        if ("ecogpt".equals(model)) {
            boolean first = ecoConvId.isEmpty();
            JSONObject body = new JSONObject();
            body.put("message", first ? (ORBIT_SYSTEM + message) : message);
            if (!ecoConvId.isEmpty()) body.put("conversation_id", ecoConvId);
            if (!ecoAuthToken.isEmpty()) body.put("auth_token", ecoAuthToken);
            if (!ecoSessionCookie.isEmpty()) body.put("session_cookie", ecoSessionCookie);
            if (!ecoClientSessionId.isEmpty()) body.put("client_session_id", ecoClientSessionId);
            JSONObject json = httpPostJson(API_BASE + "/ecogpt", body, apiKey, 30000);
            if (json.has("ok") && !json.optBoolean("ok", true)) throw new ApiException(500, "AI error");
            if (!json.optString("conversation_id", "").isEmpty()) ecoConvId = json.optString("conversation_id");
            if (!json.optString("auth_token", "").isEmpty()) ecoAuthToken = json.optString("auth_token");
            if (!json.optString("session_cookie", "").isEmpty()) ecoSessionCookie = json.optString("session_cookie");
            if (!json.optString("client_session_id", "").isEmpty()) ecoClientSessionId = json.optString("client_session_id");
            return json.optString("reply", "");
        }
        // gemini (default fallback)
        JSONObject body = new JSONObject();
        body.put("text", ORBIT_SYSTEM + message);
        JSONObject json = httpPostJson(API_BASE + "/gemini", body, apiKey, 25000);
        if (json.has("success") && !json.optBoolean("success", true)) throw new ApiException(500, "AI error");
        JSONObject data = json.optJSONObject("data");
        return data != null ? data.optString("response", "") : "";
    }

    public File fetchTtsSync(String chunk, String voice) {
        HttpURLConnection conn = null;
        try {
            String apiKey = getApiKey();
            String urlStr = API_BASE + "/tts?text=" + URLEncoder.encode(chunk, "UTF-8")
                + "&t=" + URLEncoder.encode(voice, "UTF-8");
            conn = (HttpURLConnection) new URL(urlStr).openConnection();
            conn.setRequestMethod("GET");
            conn.setConnectTimeout(15000);
            conn.setReadTimeout(15000);
            conn.setRequestProperty("x-api-key", apiKey);
            int code = conn.getResponseCode();
            if (code < 200 || code >= 300) return null;

            File out = File.createTempFile("orbit_tts_", ".mp3", context.getCacheDir());
            try (InputStream is = conn.getInputStream();
                 FileOutputStream fos = new FileOutputStream(out)) {
                byte[] buf = new byte[8192];
                int n;
                while ((n = is.read(buf)) != -1) {
                    fos.write(buf, 0, n);
                }
            }
            return out;
        } catch (Throwable t) {
            return null;
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    public ExecutorService getExecutor() {
        return executor;
    }

    private JSONObject httpGetJson(String urlStr, String apiKey, int timeoutMs) throws Exception {
        HttpURLConnection conn = null;
        try {
            conn = (HttpURLConnection) new URL(urlStr).openConnection();
            conn.setRequestMethod("GET");
            conn.setConnectTimeout(timeoutMs);
            conn.setReadTimeout(timeoutMs);
            conn.setRequestProperty("x-api-key", apiKey);
            return readJsonResponse(conn);
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    private JSONObject httpPostJson(String urlStr, JSONObject body, String apiKey, int timeoutMs) throws Exception {
        HttpURLConnection conn = null;
        try {
            conn = (HttpURLConnection) new URL(urlStr).openConnection();
            conn.setRequestMethod("POST");
            conn.setDoOutput(true);
            conn.setConnectTimeout(timeoutMs);
            conn.setReadTimeout(timeoutMs);
            conn.setRequestProperty("x-api-key", apiKey);
            conn.setRequestProperty("Content-Type", "application/json");
            byte[] bytes = body.toString().getBytes(StandardCharsets.UTF_8);
            try (OutputStream os = conn.getOutputStream()) {
                os.write(bytes);
            }
            return readJsonResponse(conn);
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    private JSONObject readJsonResponse(HttpURLConnection conn) throws Exception {
        int code = conn.getResponseCode();
        if (code < 200 || code >= 300) {
            throw new ApiException(code, "HTTP " + code);
        }
        StringBuilder sb = new StringBuilder();
        try (BufferedReader br = new BufferedReader(new InputStreamReader(conn.getInputStream(), StandardCharsets.UTF_8))) {
            String line;
            while ((line = br.readLine()) != null) {
                sb.append(line);
            }
        }
        return new JSONObject(sb.toString());
    }

    private void postSuccess(final AiCallback cb, final String reply) {
        main.post(new Runnable() {
            @Override
            public void run() {
                cb.onSuccess(reply);
            }
        });
    }

    private void postError(final AiCallback cb, final int status, final String msg) {
        main.post(new Runnable() {
            @Override
            public void run() {
                cb.onError(status, msg);
            }
        });
    }

    public static String toSpeech(String raw) {
        if (raw == null) return "";
        String t = raw.replace("\r\n", "\n").replace("\r", "\n");
        t = t.replaceAll("```[\\s\\S]*?(```|$)", "\nTe dejé el código en pantalla.\n");
        t = t.replaceAll("!\\[[^\\]]*\\]\\([^)]*\\)", " ");
        t = t.replaceAll("\\[([^\\]]+)\\]\\([^)]*\\)", "$1");
        t = t.replaceAll("(?i)https?://\\S+|www\\.\\S+", " enlace ");
        t = t.replaceAll("`([^`\\n]*)`", "$1");
        t = t.replaceAll("<[^>]+>", " ");
        t = t.replaceAll("(?m)^\\s{0,3}#{1,6}\\s*", "");
        t = t.replaceAll("(?m)^\\s*[-*+•]\\s+", "");
        t = t.replaceAll("(?m)^\\s*\\d{1,3}[.)]\\s+", "");
        t = t.replaceAll("(?m)^\\s*>\\s?", "");
        t = t.replaceAll("\\*\\*|__|~~", "");
        t = t.replace("%", " por ciento").replace("&", " y ");
        t = t.replaceAll("\\s+", " ").trim();
        return t;
    }

    public static List<String> splitSpeechChunks(String text) {
        List<String> out = new ArrayList<>();
        if (text == null || text.trim().isEmpty()) return out;
        Pattern p = Pattern.compile("[^.!?¡¿]+[.!?]+|[^.!?¡¿]+$");
        Matcher m = p.matcher(text.trim());
        List<String> raw = new ArrayList<>();
        while (m.find()) {
            String s = m.group().trim();
            if (s.isEmpty()) continue;
            while (s.length() > 160) {
                int cut = s.lastIndexOf(',', 160);
                if (cut < 60) cut = s.lastIndexOf(' ', 160);
                if (cut < 40) cut = 160;
                raw.add(s.substring(0, cut + 1).trim());
                s = s.substring(cut + 1).trim();
            }
            if (!s.isEmpty()) raw.add(s);
        }
        for (String c : raw) {
            if (!out.isEmpty() && out.get(out.size() - 1).length() < 24) {
                int last = out.size() - 1;
                out.set(last, out.get(last) + " " + c);
            } else {
                out.add(c);
            }
        }
        return out;
    }

    public static String detectMood(String t) {
        if (t == null) return "neutral";
        String low = t.toLowerCase();
        if (low.matches(".*(😡|🤬|😤|odio|enojad|furios|molest).*")) return "angry";
        if (low.matches(".*(😢|😭|😞|🥺|triste|lo siento|lament|perdón|perdon).*")) return "sad";
        if (low.matches(".*(😨|😱|😰|asust|miedo|peligro|pánico|panico).*")) return "scared";
        if (low.matches(".*(😮|😲|🤯|wow|increíble|increible|sorprend|guau).*")) return "surprised";
        if (low.matches(".*(😍|🥰|😘|❤️|💕|te amo|te quiero|amor|cariño).*")) return "love";
        if (low.matches(".*(😂|🤣|😆|jaja|jeje|haha|lol|gracios).*")) return "laugh";
        if (low.matches(".*(😉|😜|guiño).*")) return "wink";
        if (low.matches(".*(😴|🥱|sueño|dormir|buenas noches).*")) return "sleepy";
        if (low.matches(".*(😄|😊|😁|🙂|gracias|genial|excelente|feliz|me encanta|hola|buenos días).*")) return "happy";
        if (low.contains("?") || low.contains("¿")) return "curious";
        return "neutral";
    }

    private static class ApiException extends Exception {
        final int status;
        ApiException(int status, String msg) {
            super(msg);
            this.status = status;
        }
    }
}
