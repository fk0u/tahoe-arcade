package tech.kousozo.tahoe.arcade;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.SystemClock;
import android.view.View;
import com.google.zxing.BarcodeFormat;
import com.google.zxing.EncodeHintType;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Tahoe Arcade party mode, drawn natively at 60 FPS: a lobby that shows the room code and its QR, the players who joined
 * from their phones, and the party games they vote for; then the games themselves (Kuis Nusantara, Reaksi Kilat, Sumo
 * Dorong, Balap Ketuk). Each phone shows the controller the current moment needs (website/play.html in tahoe-tv).
 * The first player still connected leads the room: they pick and start. The TV remote can do the same.
 */
public final class PartyView extends View implements ArcadeRoom.Listener {
    /** Called when the party is left (BACK in the lobby). */
    public interface Host { void leaveParty(); }

    static final int[] COLORS = {0xFF38BDF8, 0xFFF43F5E, 0xFF22C55E, 0xFFEAB308, 0xFFA855F7, 0xFFF97316, 0xFF14B8A6, 0xFFEC4899};
    static final int[] ANSWER = {0xFFF43F5E, 0xFF3B82F6, 0xFFEAB308, 0xFF22C55E};
    static final String[][] GAMES = {
            {"quiz", "Kuis Nusantara", "Tebak cepat soal Indonesia"},
            {"reflex", "Reaksi Kilat", "Tekan saat layar hijau"},
            {"sumo", "Sumo Dorong", "Dorong lawan keluar arena"},
            {"tap", "Balap Ketuk", "Ketuk secepatnya ke finis"},
    };
    private static final float W = 1920f, H = 1080f;

    static final class Player {
        final String pid; String name; final int color; boolean online = true; final long joined;
        int score, round; // round: points from the game in progress
        float x, y, vx, vy, sx, sy; boolean alive, dash; long dashAt; // sumo
        int answer = -1; long answerAt; // quiz
        long tapAt; int progress; long lastTap; int tapsThisSec; long tapSec; // reflex, tap race
        boolean falseStart; int streak; float pop = 1f; long popAt; float trailX, trailY;
        Player(String pid, String name, int color) { this.pid = pid; this.name = name; this.color = color; this.joined = SystemClock.uptimeMillis(); }
    }

    private enum S { LOBBY, INTRO, PLAY, REVEAL, RESULTS }

    private final Host host;
    private final ArcadeRoom room;
    private final Map<String, Player> players = new LinkedHashMap<>();
    private final Map<String, String> votes = new HashMap<>();
    private final Random rnd = new Random();
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG), t = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rf = new RectF();
    private final Path path = new Path();
    private ToneGenerator tones;
    private Bitmap qr;
    private String code, url, notice;
    private boolean online;
    private long noticeUntil;
    private S state = S.LOBBY;
    private int pick = 0; // the game the room will play
    private String game;
    private long stateAt, last;
    private boolean running;

    // game state
    private List<String[]> quiz;
    private int qi, rounds, roundNo;
    private String[] q; private String[] opts; private int correct;
    private long goAt; private boolean go; private final List<Player> order = new ArrayList<>();
    private List<Player> ranking = new ArrayList<>();
    private float arenaR = 420; private boolean decoy; private long decoyUntil;

    // ---- juice (game-feel skill): one feedback() entry, trauma shake, hit-stop, particles, floaters, flash
    private static final int MAXP = 400;
    private final float[] px = new float[MAXP], py = new float[MAXP], pvx = new float[MAXP], pvy = new float[MAXP], plife = new float[MAXP], pmax = new float[MAXP], psize = new float[MAXP];
    private final int[] pcol = new int[MAXP];
    private int pnext;
    private float trauma, flash; private int flashColor; private long lastFlashAt, hitStopUntil;
    private final List<float[]> floaters = new ArrayList<>(); private final List<String> floatText = new ArrayList<>(); private final List<Integer> floatCol = new ArrayList<>();
    private final float[][] orbs = new float[14][4];
    { for (float[] o : orbs) { o[0] = rnd.nextFloat() * W; o[1] = rnd.nextFloat() * H; o[2] = 60 + rnd.nextFloat() * 220; o[3] = 6 + rnd.nextFloat() * 18; } }

    private enum Tier { SMALL, MEDIUM, LARGE }
    /** Every event goes through here so the game stays proportional: small = tick, medium = hit, large = knockout/win. */
    private void feedback(Tier tier, float x, float y, int color) {
        switch (tier) {
            case SMALL: trauma = Math.min(1, trauma + 0.12f); burst(x, y, color, 4, 260, 6); break;
            case MEDIUM: trauma = Math.min(1, trauma + 0.4f); burst(x, y, color, 12, 520, 9); hitStop(50); flash(color, 0.18f); break;
            default: trauma = Math.min(1, trauma + 0.85f); burst(x, y, color, 36, 900, 12); burst(x, y, 0xFFFFFFFF, 10, 600, 6); hitStop(120); flash(color, 0.35f); break;
        }
    }
    private void burst(float x, float y, int color, int n, float speed, float size) {
        for (int i = 0; i < n; i++) {
            int k = pnext; pnext = (pnext + 1) % MAXP;
            double a = rnd.nextDouble() * Math.PI * 2; float v = speed * (0.3f + rnd.nextFloat() * 0.7f);
            px[k] = x; py[k] = y; pvx[k] = (float) Math.cos(a) * v; pvy[k] = (float) Math.sin(a) * v - speed * 0.2f;
            pmax[k] = plife[k] = 0.45f + rnd.nextFloat() * 0.5f; psize[k] = size * (0.6f + rnd.nextFloat() * 0.8f); pcol[k] = color;
        }
    }
    private void confetti() { for (int i = 0; i < 3; i++) { int k = pnext; pnext = (pnext + 1) % MAXP; px[k] = rnd.nextFloat() * W; py[k] = -20; pvx[k] = (rnd.nextFloat() - 0.5f) * 200; pvy[k] = 200 + rnd.nextFloat() * 260; pmax[k] = plife[k] = 4; psize[k] = 8 + rnd.nextFloat() * 8; pcol[k] = COLORS[rnd.nextInt(COLORS.length)]; } }
    private void hitStop(int ms) { hitStopUntil = Math.max(hitStopUntil, SystemClock.uptimeMillis() + Math.min(150, ms)); }
    /** At most 3 flashes a second (WCAG 2.3.1). */
    private void flash(int color, float a) { long now = SystemClock.uptimeMillis(); if (now - lastFlashAt < 340) return; lastFlashAt = now; flashColor = color; flash = a; }
    private void floater(String text, float x, float y, int color) { floaters.add(new float[]{x, y, 1.2f}); floatText.add(text); floatCol.add(color); }
    private void popPlayer(Player pl) { pl.pop = 1.35f; pl.popAt = SystemClock.uptimeMillis(); }
    /** Back-overshoot ease to 1 over 180 ms. */
    private static float popScale(Player pl) {
        float u = Math.min(1, (SystemClock.uptimeMillis() - pl.popAt) / 180f);
        if (u >= 1) return 1;
        float c1 = 1.70158f, c3 = c1 + 1, e = 1 + c3 * (float) Math.pow(u - 1, 3) + c1 * (float) Math.pow(u - 1, 2);
        return pl.pop + (1 - pl.pop) * e;
    }
    private void stepFx(float realDt) {
        trauma = Math.max(0, trauma - 1.2f * realDt);
        flash = Math.max(0, flash - 1.6f * realDt);
        for (int k = 0; k < MAXP; k++) if (plife[k] > 0) {
            plife[k] -= realDt; px[k] += pvx[k] * realDt; py[k] += pvy[k] * realDt; pvy[k] += 900 * realDt; pvx[k] *= 0.985f;
        }
        for (int i = floaters.size() - 1; i >= 0; i--) { float[] f = floaters.get(i); f[1] -= 90 * realDt; f[2] -= realDt; if (f[2] <= 0) { floaters.remove(i); floatText.remove(i); floatCol.remove(i); } }
        for (float[] o : orbs) { o[0] += o[3] * realDt; if (o[0] - o[2] > W) o[0] = -o[2]; }
    }
    private void drawFx(Canvas c) {
        for (int k = 0; k < MAXP; k++) if (plife[k] > 0) {
            p.setColor(pcol[k]); p.setAlpha((int) (255 * Math.min(1, plife[k] / pmax[k] * 1.5f)));
            c.drawCircle(px[k], py[k], psize[k] * Math.max(0.3f, plife[k] / pmax[k]), p);
        }
        p.setAlpha(255);
        for (int i = 0; i < floaters.size(); i++) { float[] f = floaters.get(i); t.setAlpha((int) (255 * Math.min(1, f[2]))); text(c, floatText.get(i), f[0], f[1], 44, floatCol.get(i), Paint.Align.CENTER); }
        t.setAlpha(255);
    }

    public PartyView(Context ctx, Host host) {
        super(ctx);
        this.host = host;
        t.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
        try { tones = new ToneGenerator(AudioManager.STREAM_MUSIC, 50); } catch (Exception ignored) { }
        room = new ArcadeRoom(this);
        room.open();
        setFocusable(false);
    }

    public void release() {
        running = false;
        room.close();
        if (tones != null) { try { tones.release(); } catch (Exception ignored) { } tones = null; }
    }

    // ------------------------------------------------------------------ room events
    @Override public void onRoom(String code, String url) {
        this.code = code; this.url = url; this.qr = makeQr(url, 420);
        players.clear(); votes.clear();
        invalidate();
    }

    @Override public void onStatus(boolean online) { this.online = online; invalidate(); }

    @Override public void onJoin(String pid, String name) {
        Player pl = players.get(pid);
        if (pl == null) {
            if (players.size() >= COLORS.length) return;
            pl = new Player(pid, name, COLORS[firstFreeColor()]);
            players.put(pid, pl);
            say(pl.name + " bergabung");
            burst(W / 2, H - 80, pl.color, 20, 600, 8);
            beep(ToneGenerator.TONE_PROP_ACK, 60);
        } else { pl.online = true; if (name != null && !name.isEmpty()) pl.name = name; }
        layouts();
        invalidate();
    }

    @Override public void onLeave(String pid) {
        Player pl = players.get(pid);
        if (pl == null) return;
        pl.online = false;
        if (state == S.LOBBY) { players.remove(pid); votes.remove(pid); }
        layouts();
        invalidate();
    }

    @Override public void onMessage(String pid, JSONObject m) {
        Player pl = players.get(pid);
        if (pl == null) return;
        String type = m.optString("t");
        long now = SystemClock.uptimeMillis();
        switch (type) {
            case "pick":
                if (state != S.LOBBY) return;
                int gi = gameIndex(m.optString("game"));
                if (gi < 0) return;
                votes.put(pid, GAMES[gi][0]);
                if (pl == lead()) pick = gi; else pick = mostVoted();
                beep(ToneGenerator.TONE_PROP_BEEP, 30);
                layouts();
                break;
            case "start":
                if (pl == lead() && (state == S.LOBBY || state == S.RESULTS)) start();
                break;
            case "choice":
                if ("quiz".equals(game) && state == S.PLAY && pl.answer < 0) {
                    pl.answer = Math.max(0, Math.min(3, m.optInt("i", -1)));
                    pl.answerAt = now;
                    beep(ToneGenerator.TONE_PROP_BEEP, 25);
                    if (allAnswered()) reveal();
                }
                break;
            case "tap":
                if ("reflex".equals(game) && state == S.PLAY) reflexTap(pl, now);
                else if ("tap".equals(game) && state == S.PLAY) tapRace(pl, now);
                break;
            case "stick":
                float sx = clamp((float) m.optDouble("x", 0), -1, 1), sy = clamp((float) m.optDouble("y", 0), -1, 1);
                float mag = (float) Math.hypot(sx, sy);
                if (mag < 0.2f) { pl.sx = pl.sy = 0; }
                else { float k = Math.min(1, (mag - 0.2f) / 0.8f) / mag; pl.sx = sx * k; pl.sy = sy * k; }
                break;
            case "btn":
                if ("a".equals(m.optString("id")) && m.optBoolean("down")) pl.dash = true;
                break;
            default: break;
        }
        invalidate();
    }

    // ------------------------------------------------------------------ remote control
    /** LEFT/RIGHT/UP/DOWN/OK/BACK from the TV remote. Returns false when the party should close. */
    public boolean onKey(String key) {
        if ("BACK".equals(key)) {
            if (state == S.LOBBY) return false;
            toLobby();
            return true;
        }
        if (state == S.LOBBY) {
            if ("LEFT".equals(key) || "UP".equals(key)) { pick = (pick + GAMES.length - 1) % GAMES.length; beep(ToneGenerator.TONE_PROP_BEEP, 25); layouts(); }
            else if ("RIGHT".equals(key) || "DOWN".equals(key)) { pick = (pick + 1) % GAMES.length; beep(ToneGenerator.TONE_PROP_BEEP, 25); layouts(); }
            else if ("OK".equals(key)) start();
        } else if (state == S.RESULTS && "OK".equals(key)) toLobby();
        invalidate();
        return true;
    }

    // ------------------------------------------------------------------ flow
    private void start() {
        if (onlineCount() == 0) { say("Belum ada pemain. Scan QR di layar dengan HP."); return; }
        game = GAMES[pick][0];
        for (Player pl : players.values()) { pl.round = 0; pl.progress = 0; pl.streak = 0; }
        roundNo = 0;
        rounds = "quiz".equals(game) ? 7 : "reflex".equals(game) ? 5 : "sumo".equals(game) ? 3 : 1;
        if ("quiz".equals(game)) { quiz = new ArrayList<>(); Collections.addAll(quiz, QUIZ); Collections.shuffle(quiz, rnd); }
        votes.clear();
        nextRound();
    }

    private void nextRound() {
        roundNo++;
        set(S.INTRO);
        for (Player pl : players.values()) { pl.answer = -1; pl.tapAt = 0; pl.falseStart = false; pl.dash = false; pl.sx = pl.sy = 0; }
        order.clear();
        if ("quiz".equals(game)) {
            q = quiz.get((roundNo - 1) % quiz.size());
            List<String> o = new ArrayList<>(); for (int i = 1; i < 5; i++) o.add(q[i]);
            Collections.shuffle(o, rnd);
            opts = o.toArray(new String[0]);
            correct = o.indexOf(q[1]);
        } else if ("sumo".equals(game)) {
            List<Player> on = onlinePlayers();
            for (int i = 0; i < on.size(); i++) {
                double a = Math.PI * 2 * i / on.size() - Math.PI / 2;
                Player pl = on.get(i);
                pl.x = (float) (W / 2 + Math.cos(a) * 250); pl.y = (float) (H / 2 + 40 + Math.sin(a) * 250);
                pl.vx = pl.vy = 0; pl.alive = true; pl.dashAt = 0; arenaR = 420;
            }
        } else if ("tap".equals(game)) {
            for (Player pl : players.values()) { pl.progress = 0; pl.tapsThisSec = 0; }
        }
        sendAll(wait(roundTitle(), "Lihat layar TV"));
    }

    private void play() {
        set(S.PLAY);
        if ("quiz".equals(game)) {
            JSONObject m = layout("choices"); put(m, "q", q[0]); put(m, "options", new JSONArray(java.util.Arrays.asList(opts)));
            sendAll(m);
        } else if ("reflex".equals(game)) {
            go = false; goAt = stateAt + 1800 + rnd.nextInt(2700);
            JSONObject m = layout("tap"); put(m, "label", "TEKAN"); sendAll(m);
        } else if ("tap".equals(game)) {
            JSONObject m = layout("tap"); put(m, "label", "KETUK!"); sendAll(m);
        } else if ("sumo".equals(game)) {
            JSONObject m = layout("pad");
            try { m.put("buttons", new JSONArray().put(new JSONObject().put("id", "a").put("label", "DORONG"))); } catch (Exception ignored) { }
            sendAll(m);
        }
        beep(ToneGenerator.TONE_CDMA_PIP, 120);
    }

    private void reveal() {
        set(S.REVEAL);
        if ("quiz".equals(game)) {
            long limit = 12_000;
            for (Player pl : players.values()) {
                if (pl.answer == correct) {
                    long used = Math.max(0, pl.answerAt - playStartedAt);
                    pl.streak++;
                    pl.round = 400 + (int) (600 * Math.max(0, limit - used) / limit) / 10 * 10 + 100 * (pl.streak - 1);
                    pl.score += pl.round;
                    send(pl, result(0, "Benar! +" + pl.round, pl.streak > 1 ? "Beruntun x" + pl.streak : "Skor " + pl.score, 120));
                } else {
                    pl.round = 0; pl.streak = 0;
                    send(pl, result(0, pl.answer < 0 ? "Waktu habis" : "Salah", "Jawaban: " + opts[correct], 0));
                }
            }
        } else if ("reflex".equals(game)) {
            int[] pts = {3, 2, 1};
            for (int i = 0; i < order.size() && i < 3; i++) order.get(i).score += pts[i];
            for (Player pl : players.values()) {
                int i = order.indexOf(pl);
                if (pl.falseStart) send(pl, result(0, "Terlalu cepat", "-1 poin", 0));
                else if (i >= 0) send(pl, result(i + 1, (pl.tapAt - goAt) + " ms", i < 3 ? "+" + pts[i] + " poin" : "", i == 0 ? 150 : 40));
                else send(pl, result(0, "Tidak menekan", "", 0));
            }
        } else if ("sumo".equals(game)) {
            Player w = null;
            for (Player pl : onlinePlayers()) if (pl.alive) w = (w == null || dist(pl) < dist(w)) ? pl : w;
            if (w != null) { w.score += 3; order.clear(); order.add(w); }
            for (Player pl : onlinePlayers()) send(pl, result(0, pl == w ? "Menang ronde!" : "Keluar arena", pl == w ? "+3 poin" : "", pl == w ? 150 : 0));
        }
        if ("quiz".equals(game)) {
            float cx = 160 + (correct % 2) * 820 + 390, cy = 340 + (correct / 2) * 230 + 100;
            feedback(Tier.MEDIUM, cx, cy, ANSWER[correct]);
            for (Player pl : players.values()) if (pl.round > 0) floater("+" + pl.round, cx + rnd.nextInt(300) - 150, cy - 40, pl.color);
        }
        beep(ToneGenerator.TONE_PROP_ACK, 120);
    }

    private long playStartedAt;
    private void set(S s) { state = s; stateAt = SystemClock.uptimeMillis(); if (s == S.PLAY) playStartedAt = stateAt; }

    private void finish() {
        if ("tap".equals(game)) {
            List<Player> r = onlinePlayers();
            r.sort((a, b) -> b.progress - a.progress);
            int[] pts = {5, 3, 2, 1};
            for (int i = 0; i < r.size() && i < 4; i++) r.get(i).score += pts[i];
        }
        ranking = new ArrayList<>(players.values());
        ranking.sort((a, b) -> b.score - a.score);
        set(S.RESULTS);
        for (int i = 0; i < ranking.size(); i++) {
            Player pl = ranking.get(i);
            JSONObject m = result(i + 1, i == 0 ? "Juara!" : "Peringkat " + (i + 1), pl.score + " poin", i == 0 ? 300 : 60);
            send(pl, m);
        }
        beep(ToneGenerator.TONE_CDMA_CONFIRM, 300);
        if (!ranking.isEmpty()) feedback(Tier.LARGE, W / 2, 400, ranking.get(0).color);
    }

    private void toLobby() {
        set(S.LOBBY);
        game = null;
        for (Player pl : players.values()) pl.score = 0;
        players.values().removeIf(pl -> !pl.online);
        layouts();
    }

    // ------------------------------------------------------------------ games
    private void reflexTap(Player pl, long now) {
        if (pl.tapAt > 0 || pl.falseStart) return;
        if (!go) { pl.falseStart = true; pl.score -= 1; feedback(Tier.SMALL, W / 2, H / 2, 0xFFF43F5E); floater(pl.name + " -1", W / 2, 700, 0xFFFECACA); send(pl, result(0, "Terlalu cepat", "-1 poin", 300)); return; }
        pl.tapAt = now;
        order.add(pl);
        if (order.size() == 1) { feedback(Tier.LARGE, W / 2, 535, pl.color); floater(pl.name + "  " + (now - goAt) + " ms", W / 2, 700, 0xFFFFFFFF); }
        else feedback(Tier.SMALL, W / 2, 535, pl.color);
        boolean all = true;
        for (Player o : onlinePlayers()) if (o.tapAt == 0 && !o.falseStart) all = false;
        if (all) reveal();
    }

    private void tapRace(Player pl, long now) {
        long sec = now / 1000;
        if (sec != pl.tapSec) { pl.tapSec = sec; pl.tapsThisSec = 0; }
        if (++pl.tapsThisSec > 16) return; // no faster than a person can tap
        boolean turbo = pl.tapsThisSec >= 9;
        pl.progress += turbo ? 2 : 1;
        float lane = Math.min(100, 720f / Math.max(1, onlineCount())), y = 170 + onlinePlayers().indexOf(pl) * lane + lane / 2;
        float x = 240 + (W - 520) * Math.min(1, pl.progress / (float) TAP_GOAL);
        burst(x - 30, y, turbo ? 0xFFFACC15 : pl.color, turbo ? 3 : 1, 200, 5);
        if (turbo && pl.tapsThisSec == 9) floater("TURBO", x, y - 40, 0xFFFACC15);
        if (pl.progress >= TAP_GOAL) { feedback(Tier.LARGE, x, y, pl.color); finish(); }
    }
    private static final int TAP_GOAL = 120;

    private void sumoStep(float dt) {
        long since = SystemClock.uptimeMillis() - stateAt;
        arenaR = since < 8000 ? 420 : Math.max(240, 420 - (since - 8000) / 1000f * 8);
        float arena = arenaR, r = 46;
        long now = SystemClock.uptimeMillis();
        List<Player> on = onlinePlayers();
        for (Player pl : on) {
            if (!pl.alive) continue;
            pl.vx += pl.sx * 1100 * dt; pl.vy += pl.sy * 1100 * dt;
            if (pl.dash && now - pl.dashAt > 1200) {
                float len = (float) Math.hypot(pl.sx, pl.sy);
                if (len > 0.2f) { pl.vx += pl.sx / len * 900; pl.vy += pl.sy / len * 900; pl.dashAt = now; beep(ToneGenerator.TONE_PROP_BEEP2, 30); burst(pl.x, pl.y, pl.color, 8, 300, 7); popPlayer(pl); }
            }
            pl.dash = false;
            float fr = (float) Math.exp(-2.4 * dt);
            pl.vx *= fr; pl.vy *= fr;
            pl.x += pl.vx * dt; pl.y += pl.vy * dt;
        }
        for (int i = 0; i < on.size(); i++) for (int j = i + 1; j < on.size(); j++) {
            Player a = on.get(i), b = on.get(j);
            if (!a.alive || !b.alive) continue;
            float dx = b.x - a.x, dy = b.y - a.y, d = (float) Math.hypot(dx, dy);
            if (d <= 0 || d >= r * 2) continue;
            float nx = dx / d, ny = dy / d, overlap = r * 2 - d;
            a.x -= nx * overlap / 2; a.y -= ny * overlap / 2; b.x += nx * overlap / 2; b.y += ny * overlap / 2;
            float rel = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny;
            if (rel > 0) {
                float imp = rel * 1.15f;
                a.vx -= imp * nx; a.vy -= imp * ny; b.vx += imp * nx; b.vy += imp * ny;
                float hx = (a.x + b.x) / 2, hy = (a.y + b.y) / 2;
                feedback(rel > 700 ? Tier.MEDIUM : Tier.SMALL, hx, hy, 0xFFFFFFFF);
                popPlayer(a); popPlayer(b);
                beep(rel > 700 ? ToneGenerator.TONE_PROP_NACK : ToneGenerator.TONE_PROP_BEEP, rel > 700 ? 60 : 15);
            }
        }
        int alive = 0;
        for (Player pl : on) {
            if (pl.alive && Math.hypot(pl.x - W / 2, pl.y - (H / 2 + 40)) > arena + r * 0.4) {
                pl.alive = false;
                feedback(Tier.LARGE, pl.x, pl.y, pl.color);
                floater(pl.name + " KELUAR!", pl.x, pl.y - 60, 0xFFFFFFFF);
                JSONObject out = wait("Keluar arena", "Tunggu ronde berikutnya"); put(out, "buzz", 400); send(pl, out);
                beep(ToneGenerator.TONE_SUP_ERROR, 120);
            }
            if (pl.alive) alive++;
        }
        if (alive <= (on.size() > 1 ? 1 : 0) || SystemClock.uptimeMillis() - stateAt > 45_000) reveal();
    }

    private void update() {
        long now = SystemClock.uptimeMillis();
        float realDt = last == 0 ? 0 : Math.min(0.05f, (now - last) / 1000f);
        last = now;
        stepFx(realDt);
        float dt = now < hitStopUntil ? realDt * 0.05f : realDt;
        if (state == S.RESULTS) confetti();
        long in = now - stateAt;
        switch (state) {
            case INTRO: if (in > 3000) play(); break;
            case PLAY:
                if ("quiz".equals(game) && in > 12_000) reveal();
                else if ("reflex".equals(game)) {
                    if (!go && !decoy && roundNo > 1 && now < goAt - 700 && now - stateAt > 900 && rnd.nextInt(400) == 0) { decoy = true; decoyUntil = now + 450; beep(ToneGenerator.TONE_PROP_BEEP2, 60); }
                    if (decoy && now > decoyUntil) decoy = false;
                    if (!go && now >= goAt) { go = true; decoy = false; goAt = now; beep(ToneGenerator.TONE_CDMA_PIP, 200); flash(0xFF22C55E, 0.25f); }
                    if (go && now - goAt > 2500) reveal();
                } else if ("tap".equals(game) && in > 20_000) finish();
                else if ("sumo".equals(game)) sumoStep(dt);
                break;
            case REVEAL:
                if (in > ("quiz".equals(game) ? 4000 : 3000)) { if (roundNo >= rounds) finish(); else nextRound(); }
                break;
            case RESULTS: if (in > 15_000) toLobby(); break;
            default: break;
        }
    }

    // ------------------------------------------------------------------ what each phone shows
    private void layouts() {
        if (state != S.LOBBY) return;
        Player lead = lead();
        int[] count = new int[GAMES.length];
        for (String g : votes.values()) { int i = gameIndex(g); if (i >= 0) count[i]++; }
        for (Player pl : players.values()) {
            if (!pl.online) continue;
            JSONObject m = layout("lobby");
            JSONArray gs = new JSONArray();
            for (int i = 0; i < GAMES.length; i++) {
                try { gs.put(new JSONObject().put("id", GAMES[i][0]).put("name", GAMES[i][1]).put("desc", GAMES[i][2]).put("votes", count[i])); } catch (Exception ignored) { }
            }
            put(m, "games", gs);
            put(m, "pick", pl == lead ? GAMES[pick][0] : votes.get(pl.pid));
            put(m, "lead", pl == lead);
            put(m, "players", onlineCount());
            send(pl, m);
        }
    }

    private JSONObject layout(String v) { JSONObject m = new JSONObject(); put(m, "v", v); return m; }
    private JSONObject wait(String text, String sub) { JSONObject m = layout("wait"); put(m, "text", text); put(m, "sub", sub); return m; }
    private JSONObject result(int rank, String text, String sub, int buzz) {
        JSONObject m = layout("result"); if (rank > 0) put(m, "rank", rank); put(m, "text", text); put(m, "sub", sub); if (buzz > 0) put(m, "buzz", buzz); return m;
    }
    private void send(Player pl, JSONObject m) {
        put(m, "color", String.format("#%06X", pl.color & 0xFFFFFF)); put(m, "name", pl.name);
        room.send(pl.pid, m);
    }
    private void sendAll(JSONObject m) {
        for (Player pl : players.values()) if (pl.online) { try { send(pl, new JSONObject(m.toString())); } catch (Exception ignored) { } }
    }
    private static void put(JSONObject o, String k, Object v) { try { o.put(k, v); } catch (Exception ignored) { } }

    // ------------------------------------------------------------------ drawing
    @Override protected void onAttachedToWindow() { super.onAttachedToWindow(); running = true; last = 0; postInvalidateOnAnimation(); }
    @Override protected void onDetachedFromWindow() { running = false; super.onDetachedFromWindow(); }

    @Override protected void onDraw(Canvas c) {
        update();
        float s = Math.min(getWidth() / W, getHeight() / H);
        c.save();
        c.translate((getWidth() - W * s) / 2, (getHeight() - H * s) / 2);
        c.scale(s, s);
        p.setShader(new LinearGradient(0, 0, W, H, 0xFF0B1324, 0xFF05070D, Shader.TileMode.CLAMP));
        c.drawRect(0, 0, W, H, p);
        p.setShader(null);
        for (int i = 0; i < orbs.length; i++) { float[] o = orbs[i]; p.setColor(COLORS[i % COLORS.length]); p.setAlpha(18); c.drawCircle(o[0], o[1] + (float) Math.sin(SystemClock.uptimeMillis() / 1400.0 + i) * 30, o[2], p); }
        p.setAlpha(255);
        // trauma^2 shake from summed sines (smooth, not static); camera only
        float sh = trauma * trauma, tm = SystemClock.uptimeMillis() / 1000f * 30;
        c.save();
        c.translate(sh * 14 * (float) (Math.sin(tm * 1.7) + Math.sin(tm * 1.1)) / 2, sh * 9 * (float) Math.sin(tm * 2.3));
        c.rotate(sh * 2.5f * (float) Math.sin(tm * 1.3), W / 2, H / 2);
        switch (state) {
            case LOBBY: drawLobby(c); break;
            case RESULTS: drawResults(c); break;
            default: drawGame(c); break;
        }
        drawFx(c);
        c.restore();
        if (flash > 0) { p.setColor(flashColor); p.setAlpha((int) (255 * flash)); c.drawRect(0, 0, W, H, p); p.setAlpha(255); }
        if (notice != null && SystemClock.uptimeMillis() < noticeUntil) {
            t.setTextSize(30);
            float w = t.measureText(notice) + 60;
            rf.set(W / 2 - w / 2, H - 120, W / 2 + w / 2, H - 60);
            p.setColor(0xEE111827); c.drawRoundRect(rf, 30, 30, p);
            text(c, notice, W / 2, H - 80, 30, 0xFFFFFFFF, Paint.Align.CENTER);
        }
        c.restore();
        if (running) postInvalidateOnAnimation();
    }

    private void drawLobby(Canvas c) {
        text(c, "PARTY ROOM", 90, 120, 34, 0xFF38BDF8, Paint.Align.LEFT);
        text(c, "Main bareng pakai HP", 90, 180, 52, 0xFFFFFFFF, Paint.Align.LEFT);
        // join card
        rf.set(90, 230, 640, 900); p.setColor(0xFF111A2E); c.drawRoundRect(rf, 36, 36, p);
        if (qr != null) {
            rf.set(165, 270, 565, 670); p.setColor(0xFFFFFFFF); c.drawRoundRect(rf, 24, 24, p);
            c.drawBitmap(qr, null, new RectF(180, 285, 550, 655), null);
        } else {
            text(c, online ? "Membuat room..." : "Menghubungi server Tahoe...", 365, 470, 28, 0xFF94A3B8, Paint.Align.CENTER);
        }
        text(c, "Scan QR atau buka", 365, 720, 26, 0xFF94A3B8, Paint.Align.CENTER);
        text(c, ArcadeRoom.BASE.replaceFirst("^https?://", "") + "/play", 365, 760, 30, 0xFFFFFFFF, Paint.Align.CENTER);
        text(c, code == null ? "------" : spaced(code), 365, 850, 72, 0xFFFACC15, Paint.Align.CENTER);
        // games
        text(c, "PILIH GAME", 720, 260, 26, 0xFF94A3B8, Paint.Align.LEFT);
        int[] count = new int[GAMES.length];
        for (String g : votes.values()) { int i = gameIndex(g); if (i >= 0) count[i]++; }
        for (int i = 0; i < GAMES.length; i++) {
            float x = 720 + (i % 2) * 560, y = 290 + (i / 2) * 230;
            boolean sel = i == pick;
            rf.set(x, y, x + 530, y + 200);
            p.setColor(sel ? 0xFF1E3A5F : 0xFF111A2E); c.drawRoundRect(rf, 28, 28, p);
            if (sel) { p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(6); p.setColor(0xFF38BDF8); c.drawRoundRect(rf, 28, 28, p); p.setStyle(Paint.Style.FILL); }
            gameIcon(c, GAMES[i][0], x + 80, y + 100, sel ? 0xFF38BDF8 : 0xFF94A3B8);
            text(c, GAMES[i][1], x + 150, y + 90, 40, 0xFFFFFFFF, Paint.Align.LEFT);
            text(c, GAMES[i][2], x + 150, y + 136, 24, 0xFF94A3B8, Paint.Align.LEFT);
            if (count[i] > 0) text(c, count[i] + " suara", x + 500, y + 50, 24, 0xFF38BDF8, Paint.Align.RIGHT);
        }
        // players
        text(c, "PEMAIN " + onlineCount() + "/8", 720, 790, 26, 0xFF94A3B8, Paint.Align.LEFT);
        Player lead = lead();
        int i = 0;
        for (Player pl : players.values()) {
            if (!pl.online) continue;
            float x = 720 + (i % 4) * 275, y = 815 + (i / 4) * 80;
            rf.set(x, y, x + 260, y + 66); p.setColor(0xFF111A2E); c.drawRoundRect(rf, 33, 33, p);
            p.setColor(pl.color); c.drawCircle(x + 34, y + 33, 18, p);
            if (pl == lead) star(c, x + 34, y + 33, 10, 0xFF0B1324);
            text(c, ellipsize(pl.name, 11), x + 64, y + 44, 28, 0xFFFFFFFF, Paint.Align.LEFT);
            i++;
        }
        if (i == 0) text(c, "Belum ada pemain. Pemain pertama jadi pemandu room.", 720, 860, 28, 0xFF64748B, Paint.Align.LEFT);
        text(c, "Remote: kiri/kanan pilih game  ·  OK mulai  ·  BACK keluar", W / 2, H - 24, 22, 0xFF64748B, Paint.Align.CENTER);
        if (!online && code != null) text(c, "Menyambung ulang ke server...", W - 90, 120, 26, 0xFFF43F5E, Paint.Align.RIGHT);
    }

    private void drawGame(Canvas c) {
        long now = SystemClock.uptimeMillis(), in = now - stateAt;
        text(c, GAMES[gameIndex(game)][1].toUpperCase(), 80, 90, 30, 0xFF38BDF8, Paint.Align.LEFT);
        if (rounds > 1) text(c, "Ronde " + roundNo + "/" + rounds, W - 80, 90, 30, 0xFF94A3B8, Paint.Align.RIGHT);
        if (state == S.INTRO) {
            text(c, roundTitle(), W / 2, H / 2 - 60, 64, 0xFFFFFFFF, Paint.Align.CENTER);
            text(c, howTo(), W / 2, H / 2 + 10, 32, 0xFF94A3B8, Paint.Align.CENTER);
            float u = (in % 1000) / 1000f, scl = u < 0.18f ? 1.6f - 0.6f * (u / 0.18f) : 1f;
            text(c, String.valueOf(3 - in / 1000), W / 2, H / 2 + 190, 140 * scl, 0xFFFACC15, Paint.Align.CENTER);
            return;
        }
        switch (game) {
            case "quiz": drawQuiz(c, in); break;
            case "reflex": drawReflex(c, now); break;
            case "sumo": drawSumo(c); break;
            case "tap": drawTap(c, in); break;
            default: break;
        }
        // scoreboard strip
        float x = 80;
        for (Player pl : players.values()) {
            if (!pl.online) continue;
            p.setColor(pl.color); c.drawCircle(x + 14, H - 50, 14, p);
            String sc = ellipsize(pl.name, 8) + "  " + ("tap".equals(game) ? pl.progress : pl.score);
            text(c, sc, x + 38, H - 40, 26, 0xFFE2E8F0, Paint.Align.LEFT);
            t.setTextSize(26);
            x += t.measureText(sc) + 90;
        }
    }

    private void drawQuiz(Canvas c, long in) {
        text(c, q[0], W / 2, 250, 56, 0xFFFFFFFF, Paint.Align.CENTER);
        boolean rev = state == S.REVEAL;
        for (int i = 0; i < 4; i++) {
            float x = 160 + (i % 2) * 820, y = 340 + (i / 2) * 230;
            rf.set(x, y, x + 780, y + 200);
            boolean dim = rev && i != correct;
            p.setColor(dim ? 0xFF1E293B : ANSWER[i]); c.drawRoundRect(rf, 30, 30, p);
            text(c, opts[i], x + 390, y + 118, 48, dim ? 0xFF64748B : 0xFFFFFFFF, Paint.Align.CENTER);
            if (rev) { // who chose it
                float px = x + 40;
                for (Player pl : players.values()) if (pl.answer == i) { p.setColor(pl.color); c.drawCircle(px, y + 170, 14, p); px += 36; }
            }
        }
        if (!rev) {
            float f = Math.max(0, 1 - in / 12_000f);
            rf.set(160, 820, 160 + 1600 * f, 840); p.setColor(f < 0.25f ? 0xFFF43F5E : 0xFF38BDF8); c.drawRoundRect(rf, 10, 10, p);
            int answered = 0; for (Player pl : players.values()) if (pl.online && pl.answer >= 0) answered++;
            text(c, answered + "/" + onlineCount() + " sudah menjawab", W / 2, 900, 28, 0xFF94A3B8, Paint.Align.CENTER);
        } else {
            float x = 160;
            for (Player pl : players.values()) if (pl.round > 0) {
                String s = pl.name + " +" + pl.round;
                text(c, s, x, 900, 30, pl.color, Paint.Align.LEFT); t.setTextSize(30); x += t.measureText(s) + 50;
            }
        }
    }

    private void drawReflex(Canvas c, long now) {
        boolean green = go || state == S.REVEAL;
        rf.set(360, 170, W - 360, 900);
        p.setColor(green ? 0xFF16A34A : decoy ? 0xFFCA8A04 : 0xFFB91C1C); c.drawRoundRect(rf, 60, 60, p);
        if (!green) { float pulse = (float) (0.5 + 0.5 * Math.sin(now / 160.0)); p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(10); p.setColor(0xFFFFFFFF); p.setAlpha((int) (60 + 80 * pulse)); c.drawRoundRect(rf, 60, 60, p); p.setStyle(Paint.Style.FILL); p.setAlpha(255); }
        text(c, state == S.REVEAL ? "Hasil" : green ? "TEKAN!" : decoy ? "Kuning... jangan!" : "Tunggu...", W / 2, green && state != S.REVEAL ? 560 : 360, green && state != S.REVEAL ? 160 : 90, 0xFFFFFFFF, Paint.Align.CENTER);
        float y = 470;
        if (state == S.REVEAL || green) for (int i = 0; i < order.size(); i++) {
            Player pl = order.get(i);
            if (state != S.REVEAL && i > 2) break;
            if (state != S.REVEAL) continue;
            text(c, (i + 1) + ".  " + pl.name + "   " + (pl.tapAt - goAt) + " ms", W / 2, y, 44, 0xFFFFFFFF, Paint.Align.CENTER); y += 64;
        }
        if (state == S.REVEAL) for (Player pl : players.values()) if (pl.falseStart) { text(c, pl.name + " terlalu cepat  -1", W / 2, y, 34, 0xFFFECACA, Paint.Align.CENTER); y += 50; }
    }

    private void drawSumo(Canvas c) {
        float cx = W / 2, cy = H / 2 + 40, arena = arenaR;
        if (arena < 420) { p.setColor(0x33F43F5E); c.drawCircle(cx, cy, 440, p); }
        p.setColor(0xFF1F2937); c.drawCircle(cx, cy, arena + 20, p);
        p.setColor(0xFFD6B98C); c.drawCircle(cx, cy, arena, p);
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(10); p.setColor(0xFFFFFFFF); c.drawCircle(cx, cy, arena - 6, p); p.setStyle(Paint.Style.FILL);
        for (Player pl : onlinePlayers()) {
            if (!pl.alive) continue;
            p.setColor(0x55000000); c.drawCircle(pl.x + 6, pl.y + 10, 46, p);
            float sc = popScale(pl), sp = (float) Math.min(1, Math.hypot(pl.vx, pl.vy) / 900);
            c.save(); c.translate(pl.x, pl.y); c.rotate((float) Math.toDegrees(Math.atan2(pl.vy, pl.vx))); c.scale(sc * (1 + sp * 0.18f), sc * (1 - sp * 0.14f));
            p.setColor(pl.color); c.drawCircle(0, 0, 46, p);
            c.restore();
            boolean ready = SystemClock.uptimeMillis() - pl.dashAt > 1200;
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(6); p.setColor(ready ? 0xFFFFFFFF : 0x66FFFFFF); c.drawCircle(pl.x, pl.y, 46, p); p.setStyle(Paint.Style.FILL);
            text(c, initial(pl.name), pl.x, pl.y + 14, 40, 0xFF0B1324, Paint.Align.CENTER);
        }
        if (state == S.REVEAL) banner(c, order.isEmpty() ? "Seri" : order.get(0).name + " menang ronde!");
    }

    private void drawTap(Canvas c, long in) {
        List<Player> on = onlinePlayers();
        float top = 170, lane = Math.min(100, 720f / Math.max(1, on.size()));
        p.setColor(0xFFFFFFFF); c.drawRect(W - 220, top - 10, W - 212, top + lane * on.size(), p);
        for (int i = 0; i < on.size(); i++) {
            Player pl = on.get(i);
            float y = top + i * lane;
            rf.set(200, y + 8, W - 216, y + lane - 8); p.setColor(0xFF111A2E); c.drawRoundRect(rf, 20, 20, p);
            float f = Math.min(1, pl.progress / (float) TAP_GOAL), x = 240 + (W - 520) * f;
            boolean turbo = pl.tapsThisSec >= 9 && SystemClock.uptimeMillis() / 1000 == pl.tapSec;
            if (turbo) { p.setColor(0xFFFACC15); p.setAlpha(90); c.drawCircle(x, y + lane / 2, lane * 0.5f, p); p.setAlpha(255); }
            p.setColor(pl.color); c.drawCircle(x, y + lane / 2, lane * 0.36f, p);
            text(c, ellipsize(pl.name, 10), 180, y + lane / 2 + 12, 30, 0xFFFFFFFF, Paint.Align.RIGHT);
        }
        text(c, Math.max(0, 20 - in / 1000) + " detik", W / 2, 130, 40, 0xFFFACC15, Paint.Align.CENTER);
    }

    private void drawResults(Canvas c) {
        text(c, "HASIL " + GAMES[Math.max(0, gameIndex(game))][1].toUpperCase(), W / 2, 150, 40, 0xFF38BDF8, Paint.Align.CENTER);
        int[] podium = {1, 0, 2};
        float[] hs = {300, 420, 220};
        for (int k = 0; k < 3; k++) {
            int i = podium[k];
            if (i >= ranking.size()) continue;
            Player pl = ranking.get(i);
            float rise = Math.min(1, (SystemClock.uptimeMillis() - stateAt - k * 250) / 600f);
            if (rise <= 0) continue;
            rise = 1 - (float) Math.pow(1 - rise, 3);
            float x = W / 2 + (k - 1) * 380, base = 860 + (1 - rise) * 400;
            rf.set(x - 160, base - hs[k], x + 160, base); p.setColor(i == 0 ? 0xFFEAB308 : i == 1 ? 0xFF94A3B8 : 0xFFB45309); c.drawRoundRect(rf, 24, 24, p);
            text(c, String.valueOf(i + 1), x, base - 40, 90, 0x66000000, Paint.Align.CENTER);
            p.setColor(pl.color); c.drawCircle(x, base - hs[k] - 80, 56, p);
            text(c, initial(pl.name), x, base - hs[k] - 62, 52, 0xFF0B1324, Paint.Align.CENTER);
            text(c, ellipsize(pl.name, 12), x, base - hs[k] + 60, 40, 0xFF0B1324, Paint.Align.CENTER);
            text(c, pl.score + " poin", x, base - hs[k] + 110, 32, 0xFF0B1324, Paint.Align.CENTER);
        }
        float y = 920;
        StringBuilder rest = new StringBuilder();
        for (int i = 3; i < ranking.size(); i++) rest.append(i + 1).append(". ").append(ranking.get(i).name).append(" ").append(ranking.get(i).score).append("    ");
        if (rest.length() > 0) text(c, rest.toString().trim(), W / 2, y, 30, 0xFFE2E8F0, Paint.Align.CENTER);
        text(c, "OK atau tunggu sebentar untuk kembali ke lobi", W / 2, H - 40, 24, 0xFF64748B, Paint.Align.CENTER);
    }

    // ------------------------------------------------------------------ helpers
    private void text(Canvas c, String s, float x, float y, float size, int color, Paint.Align a) {
        t.setTextSize(size); t.setColor(color); t.setTextAlign(a);
        c.drawText(s, x, y, t);
    }

    private void gameIcon(Canvas c, String id, float cx, float cy, int color) {
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(7); p.setStrokeCap(Paint.Cap.ROUND); p.setStrokeJoin(Paint.Join.ROUND); p.setColor(color);
        path.reset();
        switch (id) {
            case "quiz":
                c.drawCircle(cx, cy, 44, p);
                path.moveTo(cx - 14, cy - 12); path.cubicTo(cx - 14, cy - 34, cx + 16, cy - 34, cx + 16, cy - 14); path.cubicTo(cx + 16, cy, cx, cy, cx, cy + 12);
                c.drawPath(path, p); c.drawPoint(cx, cy + 28, p);
                break;
            case "reflex":
                path.moveTo(cx + 6, cy - 46); path.lineTo(cx - 26, cy + 6); path.lineTo(cx + 2, cy + 6); path.lineTo(cx - 6, cy + 46); path.lineTo(cx + 26, cy - 6); path.lineTo(cx - 2, cy - 6); path.close();
                c.drawPath(path, p);
                break;
            case "sumo":
                c.drawCircle(cx, cy, 44, p); c.drawCircle(cx - 14, cy, 12, p); c.drawCircle(cx + 18, cy - 4, 12, p);
                break;
            default:
                c.drawRoundRect(new RectF(cx - 28, cy - 44, cx + 28, cy + 44), 14, 14, p);
                c.drawLine(cx - 10, cy + 30, cx + 10, cy + 30, p);
                break;
        }
        p.setStyle(Paint.Style.FILL);
    }

    private void banner(Canvas c, String s) {
        t.setTextSize(60);
        float w = t.measureText(s) + 120;
        rf.set(W / 2 - w / 2, H / 2 - 70, W / 2 + w / 2, H / 2 + 60);
        p.setColor(0xEE0B1324); c.drawRoundRect(rf, 40, 40, p);
        text(c, s, W / 2, H / 2 + 12, 60, 0xFFFFFFFF, Paint.Align.CENTER);
    }

    private void star(Canvas c, float cx, float cy, float r, int color) {
        path.reset();
        for (int i = 0; i < 10; i++) {
            double a = Math.PI / 5 * i - Math.PI / 2; float rr = i % 2 == 0 ? r : r * 0.45f;
            float x = (float) (cx + Math.cos(a) * rr), y = (float) (cy + Math.sin(a) * rr);
            if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
        }
        path.close(); p.setColor(color); c.drawPath(path, p);
    }

    static Bitmap makeQr(String text, int size) {
        try {
            Map<EncodeHintType, Object> hints = new EnumMap<>(EncodeHintType.class);
            hints.put(EncodeHintType.MARGIN, 1);
            BitMatrix m = new QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, size, size, hints);
            int[] px = new int[size * size];
            for (int y = 0; y < size; y++) for (int x = 0; x < size; x++) px[y * size + x] = m.get(x, y) ? 0xFF0A0C12 : 0xFFFFFFFF;
            return Bitmap.createBitmap(px, size, size, Bitmap.Config.ARGB_8888);
        } catch (Exception e) {
            return null;
        }
    }

    private Player lead() {
        Player best = null;
        for (Player pl : players.values()) if (pl.online && (best == null || pl.joined < best.joined)) best = pl;
        return best;
    }
    private List<Player> onlinePlayers() { List<Player> l = new ArrayList<>(); for (Player pl : players.values()) if (pl.online) l.add(pl); return l; }
    private int onlineCount() { int n = 0; for (Player pl : players.values()) if (pl.online) n++; return n; }
    private boolean allAnswered() { for (Player pl : players.values()) if (pl.online && pl.answer < 0) return false; return true; }
    private int firstFreeColor() {
        outer:
        for (int i = 0; i < COLORS.length; i++) { for (Player pl : players.values()) if (pl.color == COLORS[i]) continue outer; return i; }
        return 0;
    }
    private int mostVoted() {
        int[] n = new int[GAMES.length]; for (String g : votes.values()) { int i = gameIndex(g); if (i >= 0) n[i]++; }
        Player l = lead(); String lv = l == null ? null : votes.get(l.pid);
        if (lv != null) return gameIndex(lv);
        int best = pick; for (int i = 0; i < n.length; i++) if (n[i] > n[best]) best = i;
        return best;
    }
    private static int gameIndex(String id) { for (int i = 0; i < GAMES.length; i++) if (GAMES[i][0].equals(id)) return i; return -1; }
    private String roundTitle() {
        switch (game) {
            case "quiz": return "Soal " + roundNo;
            case "reflex": return "Ronde " + roundNo;
            case "sumo": return "Ronde " + roundNo + " - Siap dorong!";
            default: return "Siap... ketuk sebanyak mungkin!";
        }
    }
    private String howTo() {
        switch (game) {
            case "quiz": return "Jawab di HP. Makin cepat benar, makin banyak poin.";
            case "reflex": return "Tekan tombol di HP begitu layar berubah HIJAU. Terlalu cepat = minus.";
            case "sumo": return "Gerakkan stik di HP, tekan DORONG untuk menyeruduk.";
            default: return "Ketuk tombol di HP secepatnya. 20 detik, " + TAP_GOAL + " ketukan ke finis.";
        }
    }
    private float dist(Player pl) { return (float) Math.hypot(pl.x - W / 2, pl.y - (H / 2 + 40)); }
    private void say(String s) { notice = s; noticeUntil = SystemClock.uptimeMillis() + 2500; }
    private void beep(int tone, int ms) { if (tones != null) try { tones.startTone(tone, ms); } catch (Exception ignored) { } }
    private static float clamp(float v, float a, float b) { return Float.isNaN(v) ? 0 : Math.max(a, Math.min(b, v)); }
    private static String spaced(String s) { StringBuilder b = new StringBuilder(); for (char ch : s.toCharArray()) b.append(ch).append(' '); return b.toString().trim(); }
    private static String ellipsize(String s, int n) { return s.length() <= n ? s : s.substring(0, n - 1) + "."; }
    private static String initial(String s) { return s.isEmpty() ? "?" : s.substring(0, 1).toUpperCase(); }

    /** Question, correct answer, three wrong answers. Facts checked; keep them uncontroversial. */
    static final String[][] QUIZ = {
            {"Ibu kota Kalimantan Timur?", "Samarinda", "Balikpapan", "Pontianak", "Banjarmasin"},
            {"Danau terbesar di Indonesia?", "Danau Toba", "Danau Singkarak", "Danau Poso", "Danau Maninjau"},
            {"Gunung tertinggi di Indonesia?", "Puncak Jaya", "Gunung Kerinci", "Gunung Semeru", "Gunung Rinjani"},
            {"Rumah adat Minangkabau?", "Rumah Gadang", "Joglo", "Honai", "Tongkonan"},
            {"Rumah adat Honai berasal dari?", "Papua", "Sulawesi Selatan", "Bali", "Aceh"},
            {"Tari Kecak berasal dari?", "Bali", "Jawa Barat", "Aceh", "Sumatera Barat"},
            {"Tari Saman berasal dari?", "Aceh", "Bali", "Papua", "Maluku"},
            {"Angklung terbuat dari?", "Bambu", "Kayu jati", "Logam", "Kulit"},
            {"Pencipta lagu Indonesia Raya?", "W.R. Supratman", "Ismail Marzuki", "C. Simanjuntak", "Kusbini"},
            {"Tanggal Proklamasi Kemerdekaan?", "17 Agustus 1945", "28 Oktober 1928", "1 Juni 1945", "20 Mei 1908"},
            {"Sumpah Pemuda terjadi tahun?", "1928", "1908", "1945", "1938"},
            {"Komodo hidup liar di provinsi?", "Nusa Tenggara Timur", "Nusa Tenggara Barat", "Bali", "Sulawesi Utara"},
            {"Candi Borobudur ada di provinsi?", "Jawa Tengah", "DI Yogyakarta", "Jawa Timur", "Jawa Barat"},
            {"Candi Prambanan adalah candi?", "Hindu", "Buddha", "Islam", "Kristen"},
            {"Mata uang Indonesia?", "Rupiah", "Ringgit", "Baht", "Peso"},
            {"Rendang berasal dari?", "Sumatera Barat", "Sumatera Utara", "Riau", "Jambi"},
            {"Pempek makanan khas kota?", "Palembang", "Padang", "Medan", "Pekanbaru"},
            {"Selat antara Jawa dan Sumatera?", "Selat Sunda", "Selat Bali", "Selat Malaka", "Selat Makassar"},
            {"Selat antara Jawa dan Bali?", "Selat Bali", "Selat Lombok", "Selat Sunda", "Selat Madura"},
            {"Sungai terpanjang di Indonesia?", "Kapuas", "Mahakam", "Musi", "Barito"},
            {"Burung khas Papua berbulu indah?", "Cenderawasih", "Jalak Bali", "Elang Jawa", "Maleo"},
            {"Hari Pendidikan Nasional?", "2 Mei", "21 April", "1 Juni", "10 November"},
            {"Hari Kartini?", "21 April", "2 Mei", "22 Desember", "1 Oktober"},
            {"Hari Pahlawan?", "10 November", "17 Agustus", "1 Oktober", "28 Oktober"},
            {"Presiden pertama Indonesia?", "Soekarno", "Soeharto", "B.J. Habibie", "Mohammad Hatta"},
            {"Lambang negara Indonesia?", "Garuda Pancasila", "Elang Jawa", "Banteng", "Cenderawasih"},
            {"Jumlah sila Pancasila?", "5", "4", "6", "7"},
            {"Ibu Kota Nusantara ada di provinsi?", "Kalimantan Timur", "Kalimantan Selatan", "Kalimantan Tengah", "Kalimantan Utara"},
            {"Hari Batik Nasional?", "2 Oktober", "17 Agustus", "1 Oktober", "28 Oktober"},
            {"Planet terbesar di tata surya?", "Jupiter", "Saturnus", "Neptunus", "Bumi"},
            {"Gas terbanyak di atmosfer Bumi?", "Nitrogen", "Oksigen", "Karbon dioksida", "Argon"},
            {"Hewan darat tercepat?", "Cheetah", "Singa", "Kuda", "Rusa"},
            {"Pulau Bali dijuluki?", "Pulau Dewata", "Pulau Seribu Masjid", "Bumi Cenderawasih", "Serambi Mekah"},
            {"Kota Kembang adalah julukan?", "Bandung", "Bogor", "Malang", "Surabaya"},
            {"Danau Toba ada di provinsi?", "Sumatera Utara", "Sumatera Barat", "Aceh", "Riau"},
    };

}
