package tech.kousozo.tahoe.arcade;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.SystemClock;
import android.view.View;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import java.util.Random;

/**
 * 100% Native Hardware-Accelerated 60 FPS Android Canvas Engine for Tahoe Arcade.
 * Zero WebView overhead, zero emojis. Implements .agents/skills/game-feel (trauma^2 shake,
 * real-time hit-stop, squash/stretch, particles, score pops) and input-systems (0.16s action buffer).
 * Supports both Fullscreen Playable Mode and Hub Live Preview Mode.
 */
public class NativeArcadeGameView extends View {
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private final RectF rect = new RectF();
    private final Random rng = new Random();

    private boolean previewMode = false;
    private String gameId = "drift";
    private String previewTitle = "Tahoe Drift Turbo";
    private int previewAccent = 0xFFFF4D00;

    private long lastNs = 0L;
    private float pvTime = 0f;
    private boolean running = false;

    // Pro game-feel juice state
    private float trauma = 0f;
    private float shakeT = 0f;
    private float hitStopLeft = 0f;

    private static class Particle {
        float x, y, vx, vy, life;
        int color;
        Particle(float x, float y, float vx, float vy, int color, float life) {
            this.x = x; this.y = y; this.vx = vx; this.vy = vy; this.color = color; this.life = life;
        }
    }
    private static class Pop {
        float x, y, life;
        String text;
        int color;
        Pop(float x, float y, String text, int color) {
            this.x = x; this.y = y; this.text = text; this.color = color; this.life = 0.9f;
        }
    }
    private final List<Particle> particles = new ArrayList<>();
    private final List<Pop> pops = new ArrayList<>();

    // Sound helper (lightweight native Android tone)
    private ToneGenerator tones;
    private boolean soundOn = true;

    // === GAME 1: TAHOE DRIFT TURBO ===
    private static class TrafficCar {
        float lane, z;
        int color;
        boolean passed;
        TrafficCar(float lane, int color) { this.lane = lane; this.z = 0.02f; this.color = color; }
    }
    private float dX = 0f, dVx = 0f, dSteer = 0f, dSpeed = 1f, dNitro = 1f, dBoost = 0f, dDist = 0f, dScore = 0f, dSquash = 1f;
    private float dSpawnT = 0.6f, dBoostBuffer = 0f;
    private boolean dBraking = false;
    private int dCombo = 1;
    private final List<TrafficCar> dCars = new ArrayList<>();

    // === GAME 2: LUCKY GRAB PRO ===
    private static class Capsule {
        float x, y, r;
        int topColor, midColor, botColor, pts;
        boolean gem, alive = true;
    }
    private float cX = 0.5f, cVx = 0f, cY = 0.22f, cSway = 0f, cVsway = 0f, cOpen = 1f, cTimer = 30f;
    private String cState = "idle"; // idle | down | grab | up
    private float cGrabHold = 0f;
    private int cScore = 0, cWins = 0;
    private Capsule cGrabbed = null;
    private final List<Capsule> cBalls = new ArrayList<>();

    // === GAME 3: TAHOE DANCE PRO ===
    private int daScore = 0, daCombo = 0, daTarget = 0;
    private float daBeatT = 0f, daPulse = 0f;
    private static final String[] DA_DIRS = {"KIRI", "ATAS", "KANAN", "BAWAH"};

    // === GAME 4: REFLEX PARTY ===
    private int rxScore = 0, rxTarget = 0;
    private boolean rxBomb = false;
    private float rxTimer = 2.2f;
    private static final int[] RX_COLS = {0xFF22C55E, 0xFFEF4444, 0xFF2563EB, 0xFFEAB308};
    private static final String[] RX_LBLS = {"A · HIJAU", "B · MERAH", "X · BIRU", "Y · KUNING"};

    public interface HudListener {
        void onHudUpdate(String leftText, String rightHint);
    }
    private HudListener hudListener;

    public NativeArcadeGameView(Context context) {
        super(context);
        setLayerType(LAYER_TYPE_HARDWARE, null);
        try { tones = new ToneGenerator(AudioManager.STREAM_MUSIC, 65); } catch (Exception ignored) {}
    }

    public void setHudListener(HudListener l) { this.hudListener = l; }
    public void setSoundOn(boolean on) { this.soundOn = on; }

    public void setPreview(String id, String title, int accent) {
        this.previewMode = true;
        this.gameId = id == null ? "drift" : id;
        this.previewTitle = title == null ? "" : title;
        this.previewAccent = accent;
        startLoop();
    }

    public void startGame(String id) {
        this.previewMode = false;
        this.gameId = id;
        trauma = 0f; hitStopLeft = 0f; particles.clear(); pops.clear();
        if ("drift".equals(id)) initDrift();
        else if ("claw".equals(id)) initClaw();
        else if ("dance".equals(id)) initDance();
        else if ("reflex".equals(id)) initReflex();
        startLoop();
    }

    public void startLoop() {
        running = true;
        lastNs = SystemClock.elapsedRealtimeNanos();
        postInvalidateOnAnimation();
    }

    public void stopLoop() {
        running = false;
    }

    public void release() {
        running = false;
        if (tones != null) { try { tones.release(); } catch (Exception ignored) {} tones = null; }
    }

    private void sfx(int toneType, int durMs) {
        if (!soundOn || tones == null) return;
        try { tones.startTone(toneType, durMs); } catch (Exception ignored) {}
    }

    private void addTrauma(float a) { trauma = Math.min(1f, trauma + a); }
    private void hitStop(float sec) { hitStopLeft = Math.max(hitStopLeft, sec); }
    private void burst(float x, float y, int color, int n) {
        for (int i = 0; i < n; i++) {
            double a = rng.nextDouble() * Math.PI * 2.0;
            float sp = 110f + rng.nextFloat() * 260f;
            particles.add(new Particle(x, y, (float) Math.cos(a) * sp, (float) Math.sin(a) * sp, color, 0.45f + rng.nextFloat() * 0.25f));
        }
    }

    // === INPUT API (CALLED BY BOTH TV REMOTE & PHONE CONTROLLER) ===
    public void onSteer(float dx) {
        if ("drift".equals(gameId)) dSteer = Math.max(-1f, Math.min(1f, dx));
        else if ("claw".equals(gameId) && "idle".equals(cState)) { cVx = dx * 0.62f; cVsway -= dx * 1.6f; }
    }
    public void onPrimaryAction() {
        if ("drift".equals(gameId)) dBoostBuffer = 0.16f;
        else if ("claw".equals(gameId) && "idle".equals(cState)) { cState = "down"; cVx = 0f; sfx(ToneGenerator.TONE_PROP_BEEP, 80); }
        else if ("dance".equals(gameId)) danceHit();
        else if ("reflex".equals(gameId)) reflexPress(0);
    }
    public void onBrake(boolean on) { dBraking = on; }
    public void onReflexPress(int idx) { if ("reflex".equals(gameId)) reflexPress(idx); }
    public void onDanceMove() { if ("dance".equals(gameId)) danceHit(); }

    private void initDrift() {
        dX = 0f; dVx = 0f; dSteer = 0f; dSpeed = 1f; dNitro = 1f; dBoost = 0f; dBraking = false;
        dScore = 0f; dCombo = 1; dDist = 0f; dSpawnT = 0.6f; dBoostBuffer = 0f; dSquash = 1f;
        dCars.clear();
    }

    private void initClaw() {
        cX = 0.5f; cVx = 0f; cY = 0.22f; cState = "idle"; cOpen = 1f; cGrabbed = null; cTimer = 30f;
        cBalls.clear();
        int[][] pal = {
            {0xFFD9FF66, 0xFF84CC16, 0xFF365314, 250, 0},
            {0xFFFF85C0, 0xFFEC4899, 0xFF831843, 300, 0},
            {0xFF7DD3FC, 0xFF2563EB, 0xFF1E3A8A, 200, 0},
            {0xFFFEF08A, 0xFFEAB308, 0xFF854D0E, 220, 0},
            {0xFFFFFFFF, 0xFFE2E8F0, 0xFF64748B, 180, 0},
            {0xFFFED7AA, 0xFFFB923C, 0xFF9A3412, 260, 0},
            {0xFFC4B5FD, 0xFF7C3AED, 0xFF2E1065, 500, 1}
        };
        for (int i = 0; i < 28; i++) {
            Capsule b = new Capsule();
            int row = i / 10;
            int[] c = pal[i % pal.length];
            b.x = 0.14f + (i % 10) * 0.08f + (rng.nextFloat() - 0.5f) * 0.025f;
            b.y = 0.85f - row * 0.075f + (rng.nextFloat() - 0.5f) * 0.015f;
            b.r = 34f + (i % 3) * 4f;
            b.topColor = c[0]; b.midColor = c[1]; b.botColor = c[2]; b.pts = c[3]; b.gem = c[4] == 1;
            cBalls.add(b);
        }
    }

    private void initDance() { daScore = 0; daCombo = 0; daBeatT = 0f; daTarget = 0; daPulse = 0f; }
    private void danceHit() {
        daCombo++; daScore += 100 + daCombo * 15; daPulse = 1f;
        addTrauma(0.24f); sfx(ToneGenerator.TONE_PROP_ACK, 70);
        pops.add(new Pop(getWidth() * 0.5f, getHeight() * 0.36f, "PERFECT +" + (100 + daCombo * 15), 0xFFA8FF1A));
        daTarget = (daTarget + 1 + rng.nextInt(3)) % 4;
    }

    private void initReflex() { rxScore = 0; nextReflex(); }
    private void nextReflex() { rxTarget = rng.nextInt(4); rxBomb = rng.nextFloat() < 0.22f; rxTimer = 2.3f; }
    private void reflexPress(int idx) {
        float cx = getWidth() * 0.5f, cy = getHeight() * 0.42f;
        if (rxBomb) {
            rxScore = Math.max(0, rxScore - 100);
            addTrauma(0.75f); hitStop(0.08f); burst(cx, cy, 0xFFEF4444, 22);
            pops.add(new Pop(cx, cy, "BOMB! -100", 0xFFEF4444));
            sfx(ToneGenerator.TONE_PROP_NACK, 140);
        } else if (idx == rxTarget) {
            rxScore += 150; addTrauma(0.22f); burst(cx, cy, RX_COLS[idx], 14);
            pops.add(new Pop(cx, cy, "CEPAT +150", 0xFFA8FF1A));
            sfx(ToneGenerator.TONE_PROP_ACK, 65);
        } else {
            pops.add(new Pop(cx, cy, "SALAH WARNA", 0xFFFACC15));
            sfx(ToneGenerator.TONE_PROP_NACK, 90);
        }
        nextReflex();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        int w = getWidth(), h = getHeight();
        if (w <= 0 || h <= 0) return;

        long now = SystemClock.elapsedRealtimeNanos();
        float realDt = lastNs == 0L ? 0.016f : Math.min(0.05f, (now - lastNs) / 1_000_000_000f);
        lastNs = now;

        if (previewMode) {
            pvTime += realDt;
            drawLivePreview(canvas, w, h, pvTime);
        } else {
            stepJuice(realDt);
            float dt = hitStopLeft > 0f ? realDt * 0.05f : realDt;
            float sh = trauma * trauma;
            float ox = 15f * sh * (float) Math.sin(shakeT * 1.7f);
            float oy = 11f * sh * (float) Math.sin(shakeT * 2.3f);
            canvas.save();
            canvas.translate(ox, oy);
            if ("drift".equals(gameId)) drawDrift(canvas, w, h, dt);
            else if ("claw".equals(gameId)) drawClaw(canvas, w, h, dt);
            else if ("dance".equals(gameId)) drawDance(canvas, w, h, dt);
            else if ("reflex".equals(gameId)) drawReflex(canvas, w, h, dt);
            drawJuiceOverlay(canvas);
            canvas.restore();
        }

        if (running) postInvalidateOnAnimation();
    }

    private void stepJuice(float realDt) {
        shakeT += realDt * 30f;
        trauma = Math.max(0f, trauma - 1.5f * realDt);
        if (hitStopLeft > 0f) hitStopLeft = Math.max(0f, hitStopLeft - realDt);
        Iterator<Particle> pit = particles.iterator();
        while (pit.hasNext()) {
            Particle pt = pit.next();
            pt.x += pt.vx * realDt; pt.y += pt.vy * realDt; pt.vy += 420f * realDt; pt.life -= realDt;
            if (pt.life <= 0f) pit.remove();
        }
        Iterator<Pop> popIt = pops.iterator();
        while (popIt.hasNext()) {
            Pop po = popIt.next();
            po.y -= 60f * realDt; po.life -= realDt;
            if (po.life <= 0f) popIt.remove();
        }
    }

    private void drawJuiceOverlay(Canvas c) {
        for (Particle pt : particles) {
            p.setStyle(Paint.Style.FILL);
            p.setColor(pt.color);
            p.setAlpha(Math.min(255, (int) (pt.life * 400)));
            c.drawRect(pt.x - 4, pt.y - 4, pt.x + 4, pt.y + 4, p);
        }
        p.setAlpha(255);
        p.setTextAlign(Paint.Align.CENTER);
        p.setTypeface(Typeface.DEFAULT_BOLD);
        p.setTextSize(34f);
        for (Pop po : pops) {
            int alpha = Math.min(255, (int) (po.life * 380));
            p.setColor(Color.argb(alpha, 8, 12, 22));
            c.drawText(po.text, po.x + 2, po.y + 2, p);
            p.setColor((po.color & 0x00FFFFFF) | (alpha << 24));
            c.drawText(po.text, po.x, po.y, p);
        }
    }

    // ========== NATIVE 60 FPS GAME 1: TAHOE DRIFT TURBO ==========
    private void drawDrift(Canvas c, int w, int h, float dt) {
        if (dBoostBuffer > 0f) {
            dBoostBuffer -= dt;
            if (dNitro >= 0.25f && dBoost <= 0f) {
                dBoost = 1.4f; dNitro = Math.max(0f, dNitro - 0.35f); dBoostBuffer = 0f; dSquash = 1.24f;
                addTrauma(0.36f); burst(w * 0.5f + dX * w * 0.28f, h * 0.84f, 0xFFFF4D00, 16);
                pops.add(new Pop(w * 0.5f + dX * w * 0.28f, h * 0.68f, "TURBO NITRO!", 0xFFFF4D00));
                sfx(ToneGenerator.TONE_PROP_ACK, 90);
            }
        }
        float targetSpd = dBraking ? 0.68f : (dBoost > 0f ? 2.15f : 1.18f + Math.min(0.65f, dDist * 0.002f));
        dSpeed += (targetSpd - dSpeed) * Math.min(1f, dt * 4.5f);
        if (dBoost > 0f) dBoost = Math.max(0f, dBoost - dt);
        else dNitro = Math.min(1f, dNitro + dt * 0.12f);
        dSquash += (1f - dSquash) * Math.min(1f, dt * 10f);

        dVx += (dSteer * 2.5f - dVx) * Math.min(1f, dt * 10f);
        dX = Math.max(-0.92f, Math.min(0.92f, dX + dVx * dt));
        dDist += dSpeed * dt * 14f;
        dScore += dSpeed * dt * 28f * dCombo;

        dSpawnT -= dt * dSpeed;
        if (dSpawnT <= 0f) {
            dSpawnT = 0.62f + rng.nextFloat() * 0.45f;
            float[] lanes = {-0.62f, 0f, 0.62f};
            int[] cols = {0xFF38BDF8, 0xFFF43F5E, 0xFFFACC15, 0xFFA855F7};
            dCars.add(new TrafficCar(lanes[rng.nextInt(3)], cols[rng.nextInt(cols.length)]));
        }
        Iterator<TrafficCar> it = dCars.iterator();
        while (it.hasNext()) {
            TrafficCar tc = it.next();
            tc.z += dt * dSpeed * 0.72f;
            if (tc.z > 0.78f && tc.z < 0.94f) {
                float dx = Math.abs(tc.lane - dX);
                if (dx < 0.24f) {
                    it.remove(); dCombo = 1; dSpeed = 0.55f; dBoost = 0f; dSquash = 0.76f;
                    addTrauma(0.85f); hitStop(0.09f);
                    burst(w * 0.5f + dX * w * 0.28f, h * 0.8f, 0xFFFACC15, 26);
                    pops.add(new Pop(w * 0.5f + dX * w * 0.28f, h * 0.66f, "CRASH!", 0xFFEF4444));
                    sfx(ToneGenerator.TONE_PROP_NACK, 160);
                    continue;
                } else if (!tc.passed && dx < 0.52f) {
                    tc.passed = true; dCombo = Math.min(8, dCombo + 1);
                    int bonus = 150 * dCombo; dScore += bonus; dNitro = Math.min(1f, dNitro + 0.18f);
                    addTrauma(0.22f);
                    pops.add(new Pop(w * 0.5f + dX * w * 0.28f, h * 0.68f, "NEAR MISS +" + bonus, 0xFFA8FF1A));
                    sfx(ToneGenerator.TONE_PROP_BEEP2, 70);
                }
            }
            if (tc.z > 1.12f) it.remove();
        }

        // Render Synthwave Sunset Highway
        float hor = h * 0.44f;
        p.setStyle(Paint.Style.FILL);
        p.setShader(new LinearGradient(0, 0, 0, hor, new int[]{0xFF09071A, 0xFF3B0764, 0xFFEA580C}, null, Shader.TileMode.CLAMP));
        c.drawRect(-30, -30, w + 30, hor + 10, p);
        p.setShader(new LinearGradient(0, hor - 140, 0, hor, 0xFFFEF08A, 0xFFF43F5E, Shader.TileMode.CLAMP));
        c.drawCircle(w * 0.5f, hor - 24, h * 0.13f, p);
        p.setShader(null);

        p.setColor(0xFF0F172A); c.drawRect(-30, hor, w + 30, h + 30, p);
        float topW = w * 0.14f, botW = w * 0.86f;
        path.reset();
        path.moveTo(w * 0.5f - topW * 0.5f, hor); path.lineTo(w * 0.5f + topW * 0.5f, hor);
        path.lineTo(w * 0.5f + botW * 0.5f, h); path.lineTo(w * 0.5f - botW * 0.5f, h);
        path.close();
        p.setColor(0xFF1E293B); c.drawPath(path, p);

        for (int i = 0; i < 12; i++) {
            float p1 = ((i / 12f) + (dDist * 0.08f)) % 1f;
            float p2 = Math.min(1f, p1 + 0.05f);
            float y1 = hor + p1 * p1 * (h - hor), y2 = hor + p2 * p2 * (h - hor);
            float w1 = topW + (botW - topW) * (p1 * p1);
            p.setColor(i % 2 == 0 ? 0xFFFF4D00 : 0xFFF8FAFC);
            float cw = 12f * p1 + 3f;
            c.drawRect(w * 0.5f - w1 * 0.5f - cw, y1, w * 0.5f - w1 * 0.5f, Math.max(y1 + 2, y2), p);
            c.drawRect(w * 0.5f + w1 * 0.5f, y1, w * 0.5f + w1 * 0.5f + cw, Math.max(y1 + 2, y2), p);
            p.setColor(0x70FFFFFF);
            c.drawRect(w * 0.5f - w1 * 0.17f, y1, w * 0.5f - w1 * 0.17f + 4f * p1 + 1f, Math.max(y1 + 2, y2), p);
            c.drawRect(w * 0.5f + w1 * 0.17f, y1, w * 0.5f + w1 * 0.17f + 4f * p1 + 1f, Math.max(y1 + 2, y2), p);
        }

        for (TrafficCar tc : dCars) {
            float pz = tc.z * tc.z;
            float cy = hor + pz * (h - hor);
            float rw = topW + (botW - topW) * pz;
            float cx = w * 0.5f + tc.lane * (rw * 0.42f);
            float cw = 22f + pz * 115f, ch = 14f + pz * 62f;
            p.setColor(tc.color); c.drawRect(cx - cw * 0.5f, cy - ch, cx + cw * 0.5f, cy, p);
            p.setColor(0xFF090D16); c.drawRect(cx - cw * 0.34f, cy - ch * 0.85f, cx + cw * 0.34f, cy - ch * 0.51f, p);
            p.setColor(0xFFFEF08A);
            c.drawRect(cx - cw * 0.42f, cy - ch * 0.25f, cx - cw * 0.22f, cy - ch * 0.09f, p);
            c.drawRect(cx + cw * 0.22f, cy - ch * 0.25f, cx + cw * 0.42f, cy - ch * 0.09f, p);
        }

        // Player Supercar
        float px = w * 0.5f + dX * (botW * 0.36f), py = h * 0.85f;
        c.save();
        c.translate(px, py);
        c.rotate(dVx * 5.5f);
        c.scale(2f - dSquash, dSquash);
        p.setColor(dBoost > 0f ? 0x88FF4D00 : 0x5538BDF8);
        rect.set(-80, -10, 80, 34); c.drawOval(rect, p);
        p.setColor(0xFFF8FAFC); c.drawRect(-64, -38, 64, 14, p);
        p.setColor(0xFFFF4D00); c.drawRect(-58, -18, 58, -2, p);
        p.setColor(0xFF0F172A); c.drawRect(-42, -58, 42, -34, p);
        p.setColor(0xFFEF4444); c.drawRect(-54, -14, -28, -4, p); c.drawRect(28, -14, 54, -4, p);
        if (dBoost > 0f) {
            float fl = 24f + rng.nextFloat() * 30f;
            p.setColor(0xFF38BDF8); c.drawRect(-34, 12, -18, 12 + fl, p); c.drawRect(18, 12, 34, 12 + fl, p);
            p.setColor(0xFFFEF08A); c.drawRect(-30, 12, -22, 12 + fl * 0.6f, p); c.drawRect(22, 12, 30, 12 + fl * 0.6f, p);
        }
        c.restore();

        if (hudListener != null) {
            int kmh = Math.round(140f * dSpeed + (dBoost > 0f ? 115f : 0f));
            hudListener.onHudUpdate("SKOR: " + (int) dScore + "   |   " + kmh + " KM/H   |   NITRO: " + Math.round(dNitro * 100) + "%", "◀ ▶ BELOK  ·  OK / RT NITRO  ·  BACK HUB");
        }
    }

    // ========== NATIVE 60 FPS GAME 2: LUCKY GRAB PRO ==========
    private void drawClaw(Canvas c, int w, int h, float dt) {
        if ("idle".equals(cState)) {
            cX = Math.max(0.14f, Math.min(0.86f, cX + cVx * dt));
            cVx *= (float) Math.pow(0.08, dt);
            cTimer = Math.max(0f, cTimer - dt);
            if (cTimer <= 0f) onPrimaryAction();
        } else if ("down".equals(cState)) {
            cY += 0.52f * dt;
            if (cY >= 0.72f) {
                cState = "grab"; cOpen = 0.22f; cGrabHold = 0.22f;
                sfx(ToneGenerator.TONE_PROP_BEEP2, 70);
                Capsule best = null; float bestD = 0.085f;
                for (Capsule b : cBalls) {
                    if (!b.alive) continue;
                    float d = (float) Math.hypot(b.x - cX, (b.y - 0.05f) - cY);
                    if (d < bestD) { bestD = d; best = b; }
                }
                cGrabbed = best;
            }
        } else if ("grab".equals(cState)) {
            cGrabHold -= dt;
            if (cGrabHold <= 0f) cState = "up";
        } else if ("up".equals(cState)) {
            cY -= 0.42f * dt;
            if (cGrabbed != null) { cGrabbed.x = cX; cGrabbed.y = cY + 0.06f; }
            if (cY <= 0.22f) {
                cY = 0.22f; cState = "idle"; cOpen = 1f; cTimer = 30f;
                if (cGrabbed != null) {
                    cScore += cGrabbed.pts; cWins++;
                    addTrauma(0.45f); hitStop(0.06f);
                    burst(cX * w, cY * h + 60, cGrabbed.midColor, 20);
                    pops.add(new Pop(cX * w, cY * h + 40, "JACKPOT +" + cGrabbed.pts + "!", 0xFFA8FF1A));
                    sfx(ToneGenerator.TONE_PROP_ACK, 120);
                    cGrabbed.alive = false; cGrabbed = null;
                    boolean any = false;
                    for (Capsule b : cBalls) if (b.alive) { any = true; break; }
                    if (!any) initClaw();
                } else {
                    addTrauma(0.16f);
                    pops.add(new Pop(cX * w, cY * h + 50, "COBA LAGI", 0xFFFACC15));
                    sfx(ToneGenerator.TONE_PROP_NACK, 90);
                }
            }
        }
        cVsway += (-cSway * 18f - cVsway * 4.5f) * dt; cSway += cVsway * dt;

        // Industrial Pegboard Studio Cabinet
        p.setStyle(Paint.Style.FILL);
        p.setShader(new LinearGradient(0, 0, 0, h, 0xFFAEB7C4, 0xFF5D6675, Shader.TileMode.CLAMP));
        c.drawRect(0, 0, w, h, p);
        p.setShader(null);
        p.setColor(0xFF333B49);
        path.reset(); path.moveTo(0,0); path.lineTo(w*0.09f, h*0.08f); path.lineTo(w*0.09f, h*0.8f); path.lineTo(0, h); path.close(); c.drawPath(path, p);
        path.reset(); path.moveTo(w,0); path.lineTo(w*0.91f, h*0.08f); path.lineTo(w*0.91f, h*0.8f); path.lineTo(w, h); path.close(); c.drawPath(path, p);
        p.setColor(0xFF6B7484);
        path.reset(); path.moveTo(w*0.09f, h*0.78f); path.lineTo(w*0.91f, h*0.78f); path.lineTo(w, h); path.lineTo(0, h); path.close(); c.drawPath(path, p);
        p.setColor(0xFF242B36);
        for (int y = (int) (h * 0.16f); y < h * 0.72f; y += 72) {
            for (int x = (int) (w * 0.16f); x < w * 0.86f; x += 96) c.drawCircle(x, y, 4f, p);
        }

        // Claw Shadow + Neon-Lime Spiral Claw
        float cx = cX * w, cy = cY * h;
        p.setColor(0x28000000); rect.set(cx - 56, cy + 20, cx - 4, cy + 135); c.drawOval(rect, p);
        p.setColor(0xFF1F2937); p.setStrokeWidth(4f); p.setStyle(Paint.Style.STROKE);
        c.drawLine(cx, 64, cx, cy - 36, p);
        c.save(); c.translate(cx, cy - 36); c.rotate(cSway * 12f);
        p.setStyle(Paint.Style.FILL);
        for (int i = 0; i < 6; i++) {
            p.setColor(i % 2 == 0 ? 0xFFA8FF1A : 0xFF65A30D);
            c.drawRect(-12, i * 8, 12, i * 8 + 6, p);
        }
        p.setColor(0xFF1E293B); c.drawRect(-18, 48, 18, 64, p);
        float spread = 16f + cOpen * 26f;
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(7f); p.setStrokeCap(Paint.Cap.ROUND);
        for (int side : new int[]{-1, 1}) {
            c.save(); c.translate(side * 14, 62); c.rotate(side * -spread);
            p.setColor(0xFF1F2937);
            path.reset(); path.moveTo(0, 0); path.lineTo(side * 24, 28); path.lineTo(side * 12, 58); c.drawPath(path, p);
            p.setStyle(Paint.Style.FILL); p.setColor(0xFFA8FF1A); c.drawCircle(side * 24, 28, 5.5f, p);
            p.setStyle(Paint.Style.STROKE);
            c.restore();
        }
        c.restore();

        // Glossy 3D-Shaded Capsules & Crystal Gems
        p.setStyle(Paint.Style.FILL);
        for (Capsule b : cBalls) {
            if (!b.alive) continue;
            float bx = b.x * w, by = b.y * h, r = b.r;
            if (b.gem) {
                p.setColor(b.midColor);
                path.reset();
                for (int i = 0; i < 6; i++) {
                    double a = Math.PI / 3.0 * i - Math.PI / 2.0;
                    float px2 = bx + (float) Math.cos(a) * r, py2 = by + (float) Math.sin(a) * r;
                    if (i == 0) path.moveTo(px2, py2); else path.lineTo(px2, py2);
                }
                path.close(); c.drawPath(path, p);
                p.setColor(0x66FFFFFF);
                path.reset(); path.moveTo(bx, by - r * 0.85f); path.lineTo(bx + r * 0.5f, by - r * 0.2f); path.lineTo(bx - r * 0.25f, by); path.close();
                c.drawPath(path, p);
            } else {
                p.setShader(new RadialGradient(bx - r * 0.3f, by - r * 0.35f, r * 1.15f, new int[]{b.topColor, b.midColor, b.botColor}, new float[]{0f, 0.58f, 1f}, Shader.TileMode.CLAMP));
                c.drawCircle(bx, by, r, p);
                p.setShader(null);
                p.setColor(0x78FFFFFF); c.drawCircle(bx - r * 0.32f, by - r * 0.35f, r * 0.22f, p);
                p.setColor(0xFF0F172A);
                c.drawCircle(bx - r * 0.22f, by - r * 0.05f, 3.8f, p);
                c.drawCircle(bx + r * 0.22f, by - r * 0.05f, 3.8f, p);
            }
        }

        // Countdown Ring
        float rx = w - 76f, ry = 118f;
        p.setColor(0xD80F141E); c.drawCircle(rx, ry, 34f, p);
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(5f); p.setColor(0xFFA8FF1A);
        rect.set(rx - 30, ry - 30, rx + 30, ry + 30);
        c.drawArc(rect, -90f, (cTimer / 30f) * 360f, false, p);
        p.setStyle(Paint.Style.FILL); p.setColor(Color.WHITE); p.setTextAlign(Paint.Align.CENTER); p.setTextSize(24f);
        c.drawText(String.valueOf((int) Math.ceil(cTimer)), rx, ry + 8, p);

        if (hudListener != null) {
            hudListener.onHudUpdate("SKOR: " + cScore + "   |   HADIAH: " + cWins, "◀ ▶ GESER CAPIT  ·  OK / A CAPIT  ·  BACK HUB");
        }
    }

    // ========== NATIVE 60 FPS GAME 3: TAHOE DANCE PRO ==========
    private void drawDance(Canvas c, int w, int h, float dt) {
        daBeatT += dt; daPulse = Math.max(0f, daPulse - dt * 3f);
        if (daBeatT >= 0.95f) { daBeatT = 0f; daTarget = (daTarget + 1) % 4; sfx(ToneGenerator.TONE_PROP_BEEP, 40); }
        p.setStyle(Paint.Style.FILL);
        p.setShader(new LinearGradient(0, 0, 0, h, 0xFF1C0C36, 0xFF090D1A, Shader.TileMode.CLAMP));
        c.drawRect(0, 0, w, h, p); p.setShader(null);
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(2.5f); p.setColor(0x55EC4899);
        for (int i = 0; i < 8; i++) c.drawLine(0, h * 0.58f + i * 38, w, h * 0.58f + i * 38, p);

        float cx = w * 0.5f, cy = h * 0.54f - (float) Math.sin(daBeatT * Math.PI) * 22f;
        p.setColor(daPulse > 0.2f ? 0xFFA8FF1A : 0xFFF472B6); p.setStrokeWidth(12f); p.setStrokeCap(Paint.Cap.ROUND);
        c.drawCircle(cx, cy - 82, 24, p);
        c.drawLine(cx, cy - 56, cx, cy + 32, p);
        float arm = (daTarget - 1.5f) * 30f;
        c.drawLine(cx - 64, cy - 22 + arm, cx, cy - 34, p);
        c.drawLine(cx, cy - 34, cx + 64, cy - 22 - arm, p);
        c.drawLine(cx - 36, cy + 96, cx, cy + 32, p);
        c.drawLine(cx, cy + 32, cx + 36, cy + 96, p);

        p.setStyle(Paint.Style.FILL); p.setColor(0x28FFFFFF);
        rect.set(cx - 170, 96, cx + 170, 166); c.drawRoundRect(rect, 35, 35, p);
        p.setColor(Color.WHITE); p.setTextSize(34f); p.setTextAlign(Paint.Align.CENTER);
        c.drawText(DA_DIRS[daTarget], cx, 142, p);

        if (hudListener != null) {
            hudListener.onHudUpdate("SKOR: " + daScore + "   |   COMBO: " + daCombo + "x", "GOYANG HP / TEKAN OK  ·  BACK HUB");
        }
    }

    // ========== NATIVE 60 FPS GAME 4: REFLEX PARTY ==========
    private void drawReflex(Canvas c, int w, int h, float dt) {
        rxTimer -= dt; if (rxTimer <= 0f) nextReflex();
        p.setStyle(Paint.Style.FILL); p.setColor(0xFF090D18); c.drawRect(0, 0, w, h, p);
        float cx = w * 0.5f, cy = h * 0.48f;
        p.setColor(rxBomb ? 0xFF1F2937 : RX_COLS[rxTarget]);
        c.drawCircle(cx, cy, 145f, p);
        p.setColor(Color.WHITE); p.setTextSize(38f); p.setTextAlign(Paint.Align.CENTER);
        c.drawText(rxBomb ? "BOMB! JANGAN TEKAN" : RX_LBLS[rxTarget], cx, cy + 12, p);
        if (hudListener != null) {
            hudListener.onHudUpdate("SKOR REFLEX: " + rxScore, "A HIJAU · B MERAH · X BIRU · Y KUNING  ·  BACK HUB");
        }
    }

    // ========== HUB LIVE 60 FPS ANIMATED PREVIEW MONITOR ==========
    private void drawLivePreview(Canvas c, int w, int h, float t) {
        p.setStyle(Paint.Style.FILL);
        String nm = previewTitle.toLowerCase();
        if ("claw".equals(gameId)) {
            p.setShader(new LinearGradient(0, 0, 0, h, 0xFF9AA5B4, 0xFF4B5563, Shader.TileMode.CLAMP));
            c.drawRect(0, 0, w, h, p); p.setShader(null);
            float cx = w * 0.5f + (float) Math.sin(t * 1.8f) * (w * 0.24f);
            float cy = h * 0.22f + Math.abs((float) Math.sin(t * 1.1f)) * (h * 0.2f);
            p.setColor(0xFF1E293B); p.setStrokeWidth(3f); p.setStyle(Paint.Style.STROKE);
            c.drawLine(cx, 0, cx, cy, p);
            p.setStyle(Paint.Style.FILL); p.setColor(0xFFA8FF1A); c.drawRect(cx - 10, cy, cx + 10, cy + 20, p);
            int[] cols = {0xFFA8FF1A, 0xFFEC4899, 0xFF2563EB, 0xFFEAB308, 0xFFF8FAFC, 0xFFFB923C, 0xFF8B5CF6};
            for (int i = 0; i < 11; i++) {
                float bx = w * 0.09f + i * (w * 0.082f), by = h * 0.8f - (i % 2) * 24f + (float) Math.sin(t * 2 + i) * 3f;
                p.setColor(cols[i % cols.length]); c.drawCircle(bx, by, 20f, p);
                p.setColor(0x70FFFFFF); c.drawCircle(bx - 6, by - 6, 5f, p);
            }
        } else if ("dance".equals(gameId) || nm.contains("dance")) {
            p.setShader(new LinearGradient(0, 0, 0, h, 0xFF2A0845, 0xFF090D1A, Shader.TileMode.CLAMP));
            c.drawRect(0, 0, w, h, p); p.setShader(null);
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(2f); p.setColor(0x66EC4899);
            for (int i = 0; i < 6; i++) { float y = h * 0.58f + ((i * 22 + t * 40) % (h * 0.42f)); c.drawLine(0, y, w, y, p); }
            float cx = w * 0.5f, cy = h * 0.52f - Math.abs((float) Math.sin(t * 5.2f)) * 16f;
            p.setColor(((int) (t * 3) % 2 == 0) ? 0xFFF472B6 : 0xFFA8FF1A); p.setStrokeWidth(7f);
            c.drawCircle(cx, cy - 38, 13, p); c.drawLine(cx, cy - 25, cx, cy + 18, p);
            float wv = (float) Math.sin(t * 6) * 20f;
            c.drawLine(cx - 38, cy - 8 + wv, cx, cy - 12, p); c.drawLine(cx, cy - 12, cx + 38, cy - 8 - wv, p);
            c.drawLine(cx - 20, cy + 50, cx, cy + 18, p); c.drawLine(cx, cy + 18, cx + 20, cy + 50, p);
        } else if ("reflex".equals(gameId)) {
            p.setColor(0xFF090F1D); c.drawRect(0, 0, w, h, p);
            int act = ((int) (t * 2.2f)) % 4;
            for (int i = 0; i < 4; i++) {
                float x = w * (0.2f + i * 0.2f), y = h * 0.5f;
                p.setColor(RX_COLS[i]); p.setAlpha(i == act ? 255 : 90);
                c.drawCircle(x, y, i == act ? 32f + (float) Math.sin(t * 14) * 3f : 22f, p);
            }
            p.setAlpha(255);
        } else if ("drift".equals(gameId) || nm.contains("racing") || nm.contains("asphalt") || nm.contains("buggy") || nm.contains("riptide")) {
            p.setShader(new LinearGradient(0, 0, 0, h * 0.46f, 0xFF0F172A, previewAccent, Shader.TileMode.CLAMP));
            c.drawRect(0, 0, w, h * 0.46f, p); p.setShader(null);
            p.setColor(0xFF1E293B); c.drawRect(0, h * 0.46f, w, h, p);
            p.setColor(0xFF334155);
            path.reset(); path.moveTo(w*0.42f, h*0.46f); path.lineTo(w*0.58f, h*0.46f); path.lineTo(w*0.92f, h); path.lineTo(w*0.08f, h); path.close();
            c.drawPath(path, p);
            p.setColor(0xFFFACC15);
            for (int i = 0; i < 6; i++) {
                float pr = ((i / 6f) + t * 1.4f) % 1f;
                float y = h * 0.46f + pr * pr * h * 0.54f;
                c.drawRect(w * 0.5f - (2 + pr * 6), y, w * 0.5f + (2 + pr * 6), y + 6 + pr * 18, p);
            }
            float cx = w * 0.5f + (float) Math.sin(t * 2.4f) * (w * 0.12f);
            p.setColor(previewAccent); c.drawRect(cx - 32, h * 0.72f, cx + 32, h * 0.82f, p);
            p.setColor(0xFF0F172A); c.drawRect(cx - 20, h * 0.67f, cx + 20, h * 0.73f, p);
        } else {
            p.setColor(0xFF0B1120); c.drawRect(0, 0, w, h, p);
            for (int i = 0; i < 16; i++) {
                float sx = ((i * 67 + t * 85) % (w + 40)) - 20;
                float sy = 28 + (i * 37) % Math.max(40, h - 56);
                p.setColor(previewAccent); p.setAlpha(70 + (i % 3) * 55);
                c.drawRect(sx, sy, sx + 16 + (i % 3) * 10, sy + 6, p);
            }
            p.setAlpha(255);
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(4f); p.setColor(previewAccent);
            float cy = h * 0.48f + (float) Math.sin(t * 4) * 5f;
            c.drawCircle(w * 0.5f, cy, 44f, p);
            p.setStyle(Paint.Style.FILL); p.setColor(Color.WHITE); p.setTextAlign(Paint.Align.CENTER); p.setTextSize(20f);
            String label = previewTitle.length() > 14 ? previewTitle.substring(0, 14).toUpperCase() : previewTitle.toUpperCase();
            c.drawText(label, w * 0.5f, cy + 7, p);
        }
    }
}
