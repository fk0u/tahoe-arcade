package tech.kousozo.tahoe.arcade;

import android.os.Handler;
import android.os.Looper;
import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONObject;

/**
 * A Tahoe Arcade party room on the Tahoe server: the TV opens a room and gets a 6-letter code, phones open
 * {@link #BASE}/play?c=CODE from any network, and the server relays messages both ways (server/src/arcade.mjs in
 * tahoe-tv). Callbacks run on the main thread. If the server forgot the room (it was away too long), a new one is made
 * and {@link Listener#onRoom} reports the new code.
 */
public final class ArcadeRoom {
    public static final String DEFAULT_BASE = "https://tahoe.kousozo.tech";
    /** The Tahoe server; a test build can point it elsewhere (intent extra "party_server"). */
    public static volatile String BASE = DEFAULT_BASE;

    public interface Listener {
        void onRoom(String code, String playUrl);
        void onJoin(String pid, String name);
        void onLeave(String pid);
        void onMessage(String pid, JSONObject data);
        void onStatus(boolean online);
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService sender = Executors.newSingleThreadExecutor();
    private final Listener listener;
    private volatile boolean closed;
    private volatile String code, key;
    private volatile HttpURLConnection stream;
    private Thread reader;

    public ArcadeRoom(Listener listener) { this.listener = listener; }

    public String code() { return code; }
    public String playUrl() { return code == null ? null : BASE + "/play?c=" + code; }

    public void open() {
        reader = new Thread(this::run, "arcade-room");
        reader.setDaemon(true);
        reader.start();
    }

    /** Sends to one phone ({@code to} = its pid) or every phone ({@code "*"}). */
    public void send(String to, JSONObject data) {
        final String c = code, k = key;
        if (c == null || closed) return;
        final String body;
        try { body = new JSONObject().put("to", to).put("data", data).toString(); } catch (Exception e) { return; }
        sender.execute(() -> {
            try { post(BASE + "/api/arcade/host/send?code=" + c + "&key=" + k, body); } catch (Exception ignored) { }
        });
    }

    public void close() {
        closed = true;
        HttpURLConnection s = stream;
        if (s != null) try { s.disconnect(); } catch (Exception ignored) { }
        if (reader != null) reader.interrupt();
        sender.shutdownNow();
    }

    private void run() {
        int backoff = 1000;
        while (!closed) {
            try {
                if (code == null) {
                    JSONObject r = new JSONObject(post(BASE + "/api/arcade/rooms", "{}"));
                    code = r.getString("code"); key = r.getString("key");
                    final String c = code, u = playUrl();
                    main.post(() -> listener.onRoom(c, u));
                }
                HttpURLConnection h = (HttpURLConnection) new URL(BASE + "/api/arcade/host?code=" + code + "&key=" + key).openConnection();
                h.setConnectTimeout(10_000);
                h.setReadTimeout(70_000); // the server pings every 25 s
                h.setRequestProperty("Accept", "text/event-stream");
                stream = h;
                int st = h.getResponseCode();
                if (st == 404) { code = null; key = null; continue; } // the server forgot the room: make a new one
                if (st != 200) throw new IllegalStateException("HTTP " + st);
                main.post(() -> listener.onStatus(true));
                backoff = 1000;
                read(h.getInputStream());
            } catch (Exception e) {
                if (closed) break;
                android.util.Log.w("ArcadeRoom", "room connection: " + e);
            }
            if (closed) break;
            main.post(() -> listener.onStatus(false));
            try { Thread.sleep(backoff); } catch (InterruptedException e) { break; }
            backoff = Math.min(15_000, backoff * 2);
        }
    }

    private void read(InputStream in) throws Exception {
        BufferedReader br = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8));
        String line, event = null;
        StringBuilder data = new StringBuilder();
        while (!closed && (line = br.readLine()) != null) {
            if (line.isEmpty()) {
                if (event != null && data.length() > 0) dispatch(event, data.toString());
                event = null; data.setLength(0);
            } else if (line.startsWith("event:")) event = line.substring(6).trim();
            else if (line.startsWith("data:")) data.append(line.substring(5).trim());
        }
    }

    private void dispatch(String event, String raw) {
        try {
            JSONObject o = new JSONObject(raw);
            switch (event) {
                case "hello": {
                    org.json.JSONArray ps = o.optJSONArray("players");
                    if (ps != null) for (int i = 0; i < ps.length(); i++) {
                        JSONObject p = ps.getJSONObject(i);
                        final String pid = p.getString("pid"), name = p.optString("name");
                        if (p.optBoolean("online")) main.post(() -> listener.onJoin(pid, name));
                    }
                    break;
                }
                case "join": { final String pid = o.getString("pid"), name = o.optString("name"); main.post(() -> listener.onJoin(pid, name)); break; }
                case "leave": { final String pid = o.getString("pid"); main.post(() -> listener.onLeave(pid)); break; }
                case "msg": {
                    final String pid = o.getString("pid"); final JSONObject d = o.optJSONObject("data");
                    if (d != null) main.post(() -> listener.onMessage(pid, d));
                    break;
                }
                default: break;
            }
        } catch (Exception ignored) { }
    }

    private static String post(String url, String body) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(10_000);
        c.setReadTimeout(10_000);
        c.setRequestMethod("POST");
        c.setDoOutput(true);
        c.setRequestProperty("Content-Type", "application/json");
        byte[] b = body.getBytes(StandardCharsets.UTF_8);
        try (OutputStream o = c.getOutputStream()) { o.write(b); }
        int st = c.getResponseCode();
        InputStream in = st < 400 ? c.getInputStream() : c.getErrorStream();
        StringBuilder sb = new StringBuilder();
        if (in != null) try (BufferedReader r = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            String l; while ((l = r.readLine()) != null) sb.append(l);
        }
        c.disconnect();
        if (st >= 400) throw new IllegalStateException("HTTP " + st);
        return sb.toString();
    }
}
