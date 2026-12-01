package tech.kousozo.tahoe.arcade;

import android.app.Activity;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioManager;
import android.media.ToneGenerator;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import kotlin.Unit;
import org.json.JSONArray;
import org.json.JSONObject;
import tech.kousozo.tahoetv.core.ArcadeServer;

/**
 * 100% Native Android TV PS5 / Apple Arcade Console Hub & 60 FPS Game Host.
 * ZERO WebView on TV (locked 60 FPS, minimal RAM, zero Chromium ES3 errors, zero emojis).
 * The Phone Companion Controller (/c -> Tahoe Deck Pro MK-II) remains HTML so any phone
 * on the same Wi-Fi connects instantly via browser and drives this native UI & games at <3ms latency.
 */
public class ArcadeActivity extends Activity implements PartyView.Host {
    private static class GameEntry {
        String id, pkg, name, category, controlMode, tagline, iconKind;
        boolean instant, installed;
        int accent, gradStart, gradEnd;
    }

    private final List<GameEntry> allGames = new ArrayList<>();
    private final List<GameEntry> filtered = new ArrayList<>();
    private final Handler main = new Handler(Looper.getMainLooper());

    private String activeTab = "all"; // all | native | instant
    private String mode = "hub"; // hub | party | drift | claw | dance | reflex
    private boolean drawerOpen = false;
    private int focusRow = 1; // 0=tabs, 1=ribbon, 2=cta
    private int tabIdx = 0, tileIdx = 0, ctaIdx = 0, drawerIdx = 0;

    private FrameLayout root, hubLayer, gameLayer, drawerOverlay;
    private PartyView party;
    private View heroBg;
    private HorizontalScrollView ribbonScroll;
    private LinearLayout ribbonRow;
    private final List<TextView> tabViews = new ArrayList<>();
    private final List<View> tileViews = new ArrayList<>();
    private final List<TextView> ctaViews = new ArrayList<>();
    private final List<TextView> drawerBtns = new ArrayList<>();

    private TextView hpStatusPill, clockView, heroBadges, heroTitle, heroDesc, lanFoot;
    private TextView gameHudLeft, gameHudRight, drPlayers, drUrl, drImeBtn, drA11yBtn;
    private NativeArcadeGameView previewView, fullGameView;
    private ToneGenerator uiTones;
    private int dp1;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        dp1 = Math.max(1, Math.round(getResources().getDisplayMetrics().density));
        ArcadeBridge.attach(this);
        String partyServer = getIntent() == null ? null : getIntent().getStringExtra("party_server");
        if (partyServer != null && partyServer.matches("https?://[A-Za-z0-9.:-]+")) ArcadeRoom.BASE = partyServer;
        ArcadeServer.ensureRunning(ArcadeServer.DEFAULT_PORT);
        try { uiTones = new ToneGenerator(AudioManager.STREAM_MUSIC, 45); } catch (Exception ignored) {}

        buildCatalog();
        buildUi();
        wirePhoneInput();
        applyFilter("all");
        startClockTick();
    }

    private int dp(int v) { return v * dp1; }

    private void buildCatalog() {
        allGames.clear();
        allGames.add(makeInstant("party", "Party Room", "Multiplayer 2-8 HP", "HP mana saja, kode room", "reflex",
                0xFF38BDF8, 0xFF0C4A6E, 0xFF070912,
                "Main bareng sampai 8 orang: scan QR atau ketik kode room di HP, beda jaringan pun bisa. Kuis Nusantara, Reaksi Kilat, Sumo Dorong, Balap Ketuk."));
        allGames.add(makeInstant("drift", "Tahoe Drift Turbo", "Original 60 FPS", "LS Analog + RT/A Nitro", "race",
                0xFFFF4D00, 0xFF7C2D12, 0xFF070912,
                "Game balap arcade orisinil Tahoe 60 FPS native Android! Salip mobil dengan near-miss combo, nitro boost, dan trauma screen shake."));
        allGames.add(makeInstant("claw", "Lucky Grab Pro", "Instant 60 FPS", "Stik HP / Remote TV", "claw",
                0xFFA8FF1A, 0xFF365314, 0xFF070A12,
                "Mesin capit studio native 60 FPS dengan 28 bola kapsul glossy & kristal ungu serta fisika pendulum."));
        allGames.add(makeInstant("dance", "Tahoe Dance Pro", "Motion & Rhythm", "Sensor Gerak HP / OK", "dance",
                0xFFF472B6, 0xFF701A75, 0xFF070912,
                "Panggung konser neon 60 FPS — goyangkan HP lewat Tahoe Deck Pro atau tekan remote mengikuti irama."));
        allGames.add(makeInstant("reflex", "Reflex Party", "Multiplayer Party", "Multi-HP ABXY", "reflex",
                0xFF34D399, 0xFF0F5156, 0xFF070912,
                "Adu cepat tombol warna ABXY bareng keluarga lewat stik HP, lengkap dengan mode jebakan bom."));

        try {
            JSONObject cat = ArcadeBridge.getCatalog(this);
            JSONArray arr = cat.optJSONArray("games");
            if (arr != null) {
                for (int i = 0; i < arr.length(); i++) {
                    JSONObject g = arr.getJSONObject(i);
                    GameEntry e = new GameEntry();
                    e.instant = false;
                    e.pkg = g.optString("package");
                    e.id = e.pkg;
                    e.name = g.optString("name");
                    e.category = g.optString("category", "Android TV Game");
                    e.controlMode = g.optString("controlMode", "Gamepad / D-Pad");
                    e.tagline = g.optString("tagline");
                    e.installed = g.optBoolean("installed", false);
                    e.accent = parseColorSafe(g.optString("accent", "#2563EB"), 0xFF2563EB);
                    e.gradStart = darken(e.accent, 0.45f);
                    e.gradEnd = 0xFF05070D;
                    String low = e.name.toLowerCase(Locale.US);
                    e.iconKind = (low.contains("racing") || low.contains("asphalt") || low.contains("riptide")) ? "race"
                            : (low.contains("subway") || low.contains("crossy")) ? "runner"
                            : low.contains("dance") ? "dance"
                            : low.contains("retro") ? "retro" : "pad";
                    allGames.add(e);
                }
            }
        } catch (Exception ignored) {}
    }

    private GameEntry makeInstant(String id, String name, String cat, String ctrl, String icon, int acc, int g1, int g2, String tag) {
        GameEntry e = new GameEntry();
        e.id = id; e.name = name; e.category = cat; e.controlMode = ctrl; e.iconKind = icon;
        e.instant = true; e.installed = true; e.accent = acc; e.gradStart = g1; e.gradEnd = g2; e.tagline = tag;
        return e;
    }

    private void buildUi() {
        root = new FrameLayout(this);
        root.setBackgroundColor(0xFF05070D);

        // ========== LAYER 1: NATIVE PS5 / APPLE ARCADE HUB ==========
        hubLayer = new FrameLayout(this);
        heroBg = new View(this);
        hubLayer.addView(heroBg, new FrameLayout.LayoutParams(-1, -1));

        // Top PS5 Navigation Bar
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(36), dp(14), dp(36), dp(10));

        // Brand Logo with crisp native vector gamepad icon
        LinearLayout brand = new LinearLayout(this);
        brand.setOrientation(LinearLayout.HORIZONTAL);
        brand.setGravity(Gravity.CENTER_VERTICAL);
        VectorIconView logoIcon = new VectorIconView(this, "pad", 0xFFFFFFFF, 0xFF2563EB, 0xFFEC4899);
        brand.addView(logoIcon, new LinearLayout.LayoutParams(dp(28), dp(28)));
        TextView brandTxt = makeText("Tahoe Arcade", 16, 0xFFFFFFFF, true);
        brandTxt.setPadding(dp(8), 0, dp(22), 0);
        brand.addView(brandTxt);
        topBar.addView(brand);

        String[] tabs = {"Semua", "Game TV", "Original 60 FPS", "Play Games", "Stik HP"};
        for (int i = 0; i < tabs.length; i++) {
            final int idx = i;
            TextView tv = makeText(tabs[i], 15, 0xB8FFFFFF, true);
            tv.setPadding(dp(14), dp(6), dp(14), dp(6));
            tv.setOnClickListener(v -> clickTab(idx));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
            lp.rightMargin = dp(8);
            topBar.addView(tv, lp);
            tabViews.add(tv);
        }

        View spacer = new View(this);
        topBar.addView(spacer, new LinearLayout.LayoutParams(0, 1, 1f));

        hpStatusPill = makeText("0 HP TERHUBUNG", 12, 0xFF86EFAC, true);
        hpStatusPill.setPadding(dp(12), dp(6), dp(12), dp(6));
        hpStatusPill.setBackground(pillBg(0x2822C55E, 0x6622C55E, 999));
        topBar.addView(hpStatusPill);

        clockView = makeText("18:50", 16, 0xFFF8FAFC, true);
        clockView.setPadding(dp(16), 0, 0, 0);
        topBar.addView(clockView);

        hubLayer.addView(topBar, new FrameLayout.LayoutParams(-1, dp(64), Gravity.TOP));

        // PS5 Horizontal Square Game Tile Ribbon
        ribbonScroll = new HorizontalScrollView(this);
        ribbonScroll.setHorizontalScrollBarEnabled(false);
        ribbonScroll.setClipToPadding(false);
        ribbonScroll.setPadding(dp(36), dp(8), dp(36), dp(8));
        ribbonRow = new LinearLayout(this);
        ribbonRow.setOrientation(LinearLayout.HORIZONTAL);
        ribbonRow.setGravity(Gravity.CENTER_VERTICAL);
        ribbonScroll.addView(ribbonRow);
        FrameLayout.LayoutParams ribLp = new FrameLayout.LayoutParams(-1, dp(140), Gravity.TOP);
        ribLp.topMargin = dp(66);
        hubLayer.addView(ribbonScroll, ribLp);

        // Lower-Left Hero Spotlight
        LinearLayout heroBox = new LinearLayout(this);
        heroBox.setOrientation(LinearLayout.VERTICAL);
        heroBadges = makeText("ORIGINAL 60 FPS  ·  ZERO-INSTALL", 11, 0xFFA8FF1A, true);
        heroTitle = makeText("Tahoe Drift Turbo", 38, 0xFFFFFFFF, true);
        heroTitle.setPadding(0, dp(4), 0, dp(6));
        heroDesc = makeText("", 14, 0xFFCBD5E1, false);
        heroDesc.setMaxLines(3);
        heroBox.addView(heroBadges);
        heroBox.addView(heroTitle);
        heroBox.addView(heroDesc);

        LinearLayout ctaRow = new LinearLayout(this);
        ctaRow.setOrientation(LinearLayout.HORIZONTAL);
        ctaRow.setPadding(0, dp(18), 0, 0);
        String[] ctas = {"MAIN SEKARANG", "PARTY ROOM", "STIK HP (QR)"};
        for (int i = 0; i < ctas.length; i++) {
            final int idx = i;
            TextView b = makeText(ctas[i], 13, 0xFFFFFFFF, true);
            b.setPadding(dp(22), dp(11), dp(22), dp(11));
            b.setOnClickListener(v -> triggerCta(idx));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
            lp.rightMargin = dp(10);
            ctaRow.addView(b, lp);
            ctaViews.add(b);
        }
        heroBox.addView(ctaRow);

        FrameLayout.LayoutParams heroLp = new FrameLayout.LayoutParams(dp(490), -2, Gravity.BOTTOM | Gravity.START);
        heroLp.leftMargin = dp(38);
        heroLp.bottomMargin = dp(52);
        hubLayer.addView(heroBox, heroLp);

        // Lower-Right Native 60 FPS Live Preview Monitor
        FrameLayout pvFrame = new FrameLayout(this);
        pvFrame.setBackground(pillBg(0xFF0A0F1D, 0x44FFFFFF, dp(18)));
        pvFrame.setPadding(dp(2), dp(2), dp(2), dp(2));
        previewView = new NativeArcadeGameView(this);
        pvFrame.addView(previewView, new FrameLayout.LayoutParams(-1, -1));
        TextView pvTag = makeText("LIVE PREVIEW · 60 FPS NATIVE", 10, 0xFF86EFAC, true);
        pvTag.setPadding(dp(10), dp(4), dp(10), dp(4));
        pvTag.setBackground(pillBg(0xCC060A14, 0x7722C55E, 999));
        FrameLayout.LayoutParams tagLp = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.START);
        tagLp.leftMargin = dp(12); tagLp.topMargin = dp(10);
        pvFrame.addView(pvTag, tagLp);

        FrameLayout.LayoutParams pvLp = new FrameLayout.LayoutParams(dp(380), dp(216), Gravity.BOTTOM | Gravity.END);
        pvLp.rightMargin = dp(36);
        pvLp.bottomMargin = dp(52);
        hubLayer.addView(pvFrame, pvLp);

        // Bottom Console Hint Bar
        LinearLayout foot = new LinearLayout(this);
        foot.setOrientation(LinearLayout.HORIZONTAL);
        foot.setPadding(dp(38), 0, dp(38), dp(14));
        TextView hints = makeText("◀ ▶ PILIH GAME   ·   ▲ ▼ MENU   ·   OK MAINKAN   ·   BACK KELUAR", 11, 0xFF94A3B8, true);
        foot.addView(hints, new LinearLayout.LayoutParams(0, -2, 1f));
        lanFoot = makeText("STIK HP: " + ArcadeServer.controllerUrl(), 11, 0xFFFACC15, true);
        foot.addView(lanFoot);
        hubLayer.addView(foot, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));

        root.addView(hubLayer, new FrameLayout.LayoutParams(-1, -1));

        // ========== LAYER 2: FULLSCREEN NATIVE 60 FPS GAME LAYER ==========
        gameLayer = new FrameLayout(this);
        gameLayer.setVisibility(View.GONE);
        fullGameView = new NativeArcadeGameView(this);
        fullGameView.setHudListener((left, right) -> main.post(() -> {
            if (gameHudLeft != null) gameHudLeft.setText(left);
            if (gameHudRight != null) gameHudRight.setText(right);
        }));
        gameLayer.addView(fullGameView, new FrameLayout.LayoutParams(-1, -1));

        LinearLayout hudBar = new LinearLayout(this);
        hudBar.setOrientation(LinearLayout.HORIZONTAL);
        hudBar.setPadding(dp(24), dp(14), dp(24), dp(14));
        gameHudLeft = makeText("SKOR: 0", 14, 0xFFA8FF1A, true);
        gameHudLeft.setPadding(dp(16), dp(8), dp(16), dp(8));
        gameHudLeft.setBackground(pillBg(0xD80A0E1A, 0x33FFFFFF, 999));
        hudBar.addView(gameHudLeft);
        View gSp = new View(this);
        hudBar.addView(gSp, new LinearLayout.LayoutParams(0, 1, 1f));
        gameHudRight = makeText("BACK HUB", 12, 0xFFE2E8F0, true);
        gameHudRight.setPadding(dp(14), dp(8), dp(14), dp(8));
        gameHudRight.setBackground(pillBg(0xD80A0E1A, 0x33FFFFFF, 999));
        hudBar.addView(gameHudRight);
        gameLayer.addView(hudBar, new FrameLayout.LayoutParams(-1, -2, Gravity.TOP));
        root.addView(gameLayer, new FrameLayout.LayoutParams(-1, -1));

        // ========== LAYER 3: SLIDE-IN NATIVE STIK HP (QR + BRIDGE) DRAWER ==========
        drawerOverlay = new FrameLayout(this);
        drawerOverlay.setBackgroundColor(0xB803050A);
        drawerOverlay.setVisibility(View.GONE);
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setBackgroundColor(0xFF0F1422);
        panel.setPadding(dp(26), dp(24), dp(26), dp(24));

        panel.addView(makeText("TAHOE DECK PRO · STIK HP", 18, 0xFFFFFFFF, true));
        TextView drSub = makeText("Scan QR dari kamera HP di Wi-Fi sama untuk membuka stik konsol Landscape (LT/RT, Dual Analog, D-Pad, ABXY).", 12, 0xFF94A3B8, false);
        drSub.setPadding(0, dp(6), 0, dp(12));
        panel.addView(drSub);

        ImageView qrImg = new ImageView(this);
        qrImg.setImageBitmap(PartyView.makeQr(ArcadeServer.controllerUrl(), 300));
        qrImg.setBackground(pillBg(0xFFFFFFFF, 0xFFFFFFFF, dp(14)));
        qrImg.setPadding(dp(10), dp(10), dp(10), dp(10));
        LinearLayout.LayoutParams qrLp = new LinearLayout.LayoutParams(dp(170), dp(170));
        qrLp.gravity = Gravity.CENTER_HORIZONTAL;
        panel.addView(qrImg, qrLp);

        drUrl = makeText(ArcadeServer.controllerUrl(), 12, 0xFFFACC15, true);
        drUrl.setGravity(Gravity.CENTER);
        drUrl.setPadding(0, dp(10), 0, dp(4));
        panel.addView(drUrl);

        drPlayers = makeText("Menunggu HP terhubung...", 12, 0xFF86EFAC, true);
        drPlayers.setGravity(Gravity.CENTER);
        drPlayers.setPadding(0, 0, 0, dp(14));
        panel.addView(drPlayers);

        drImeBtn = makeDrawerBtn("Virtual Gamepad (IME) — Setup", () -> ArcadeBridge.openSettings(this, "ime"));
        drA11yBtn = makeDrawerBtn("Swipe Bridge (Subway) — Setup", () -> ArcadeBridge.openSettings(this, "a11y"));
        TextView drCloseBtn = makeDrawerBtn("Tutup Panel (BACK)", this::closeDrawer);
        panel.addView(drImeBtn);
        panel.addView(drA11yBtn);
        panel.addView(drCloseBtn);
        drawerBtns.add(drImeBtn); drawerBtns.add(drA11yBtn); drawerBtns.add(drCloseBtn);

        drawerOverlay.addView(panel, new FrameLayout.LayoutParams(dp(360), -1, Gravity.END));
        root.addView(drawerOverlay, new FrameLayout.LayoutParams(-1, -1));

        setContentView(root);
    }

    private TextView makeDrawerBtn(String label, Runnable onClick) {
        TextView tv = makeText(label, 13, 0xFFF8FAFC, true);
        tv.setPadding(dp(14), dp(11), dp(14), dp(11));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(8);
        tv.setLayoutParams(lp);
        tv.setOnClickListener(v -> onClick.run());
        return tv;
    }

    private void applyFilter(String tab) {
        activeTab = tab;
        filtered.clear();
        for (GameEntry g : allGames) {
            if ("instant".equals(tab) && !g.instant) continue;
            if ("native".equals(tab) && g.instant) continue;
            filtered.add(g);
        }
        if (filtered.isEmpty()) filtered.addAll(allGames);
        tileIdx = Math.min(tileIdx, filtered.size() - 1);
        rebuildRibbonTiles();
        renderHub();
    }

    private void rebuildRibbonTiles() {
        ribbonRow.removeAllViews();
        tileViews.clear();
        for (int i = 0; i < filtered.size(); i++) {
            final int idx = i;
            GameEntry g = filtered.get(i);
            FrameLayout card = new FrameLayout(this);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(100), dp(100));
            lp.rightMargin = dp(14);
            card.setLayoutParams(lp);

            VectorIconView ic = new VectorIconView(this, g.iconKind, 0xFFFFFFFF, g.accent, g.gradStart);
            FrameLayout.LayoutParams icLp = new FrameLayout.LayoutParams(dp(44), dp(44), Gravity.CENTER);
            icLp.bottomMargin = dp(8);
            card.addView(ic, icLp);

            TextView badge = makeText(g.instant ? "60FPS" : (g.installed ? "TV" : "STORE"), 8, g.instant ? 0xFFA8FF1A : 0xFF93C5FD, true);
            badge.setPadding(dp(6), dp(2), dp(6), dp(2));
            badge.setBackground(pillBg(0xAA05070D, 0x55FFFFFF, 999));
            FrameLayout.LayoutParams bLp = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.END);
            bLp.topMargin = dp(6); bLp.rightMargin = dp(6);
            card.addView(badge, bLp);

            TextView name = makeText(g.name, 9, 0xFFF8FAFC, true);
            name.setGravity(Gravity.CENTER);
            name.setSingleLine(true);
            name.setBackgroundColor(0xC805070D);
            name.setPadding(dp(4), dp(3), dp(4), dp(3));
            card.addView(name, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));

            card.setOnClickListener(v -> {
                if (tileIdx == idx && focusRow == 1) triggerPlay();
                else { tileIdx = idx; focusRow = 1; navSound(); renderHub(); }
            });
            ribbonRow.addView(card);
            tileViews.add(card);
        }
    }

    private void renderHub() {
        // Tabs
        for (int i = 0; i < tabViews.size(); i++) {
            TextView tv = tabViews.get(i);
            boolean focused = !drawerOpen && focusRow == 0 && tabIdx == i;
            boolean active = (i == 0 && "all".equals(activeTab)) || (i == 1 && "native".equals(activeTab)) || (i == 2 && "instant".equals(activeTab));
            tv.setTextColor(focused ? 0xFF090D16 : (active ? 0xFFFFFFFF : 0x99FFFFFF));
            tv.setBackground(focused ? pillBg(0xFFFFFFFF, 0xFFFFFFFF, 999) : null);
        }

        // PS5 Ribbon Tiles
        for (int i = 0; i < tileViews.size(); i++) {
            View card = tileViews.get(i);
            GameEntry g = filtered.get(i);
            boolean focused = !drawerOpen && focusRow == 1 && tileIdx == i;
            GradientDrawable bg = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[]{g.accent, g.gradStart});
            bg.setCornerRadius(dp(focused ? 22 : 18));
            bg.setStroke(dp(focused ? 3 : 1), focused ? 0xFFFFFFFF : 0x33FFFFFF);
            card.setBackground(bg);
            card.setAlpha((tileIdx == i || focusRow != 1) ? 1f : 0.68f);
            card.animate().scaleX(focused ? 1.15f : 1f).scaleY(focused ? 1.15f : 1f).setDuration(120).start();
            if (focused) {
                int targetX = Math.max(0, i * dp(114) - dp(160));
                ribbonScroll.smoothScrollTo(targetX, 0);
            }
        }

        // Hero Spotlight & Live Preview
        if (!filtered.isEmpty()) {
            GameEntry g = filtered.get(tileIdx);
            GradientDrawable heroGrad = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[]{g.gradStart, 0xFF0A0F1E, g.gradEnd});
            heroBg.setBackground(heroGrad);
            heroBadges.setText(g.category.toUpperCase(Locale.US) + "   ·   "
                    + (g.instant ? "ZERO-INSTALL 60 FPS NATIVE" : (g.installed ? "TERPASANG DI TV" : "PLAY GAMES / STORE"))
                    + "   ·   " + g.controlMode.toUpperCase(Locale.US));
            heroTitle.setText(g.name);
            heroDesc.setText(g.tagline);
            ctaViews.get(0).setText(g.instant ? "MAIN SEKARANG" : (g.installed ? "MAIN NATIVE 60 FPS" : "INSTALL PLAY STORE"));
            previewView.setPreview("party".equals(g.id) ? "reflex" : g.id, g.name, g.accent);
        }

        // CTA Pill Buttons
        for (int i = 0; i < ctaViews.size(); i++) {
            TextView b = ctaViews.get(i);
            boolean focused = !drawerOpen && focusRow == 2 && ctaIdx == i;
            b.setTextColor(focused ? 0xFF090D16 : 0xFFFFFFFF);
            b.setBackground(pillBg(focused ? 0xFFFFFFFF : (i == 0 ? 0x38FFFFFF : 0x22FFFFFF), focused ? 0xFFFFFFFF : 0x44FFFFFF, 999));
        }

        // Drawer focus
        if (drawerOpen) {
            drImeBtn.setText(TahoeGamepadIme.inst != null ? "Virtual Gamepad (IME) — AKTIF" : "Virtual Gamepad (IME) — Aktifkan");
            drA11yBtn.setText(ArcadeKeys.inst != null ? "Swipe Bridge (Subway) — AKTIF" : "Swipe Bridge (Subway) — Aktifkan");
            for (int i = 0; i < drawerBtns.size(); i++) {
                TextView b = drawerBtns.get(i);
                boolean focused = drawerIdx == i;
                b.setTextColor(focused ? 0xFF090D16 : 0xFFF8FAFC);
                b.setBackground(pillBg(focused ? 0xFFFFFFFF : 0x18FFFFFF, focused ? 0xFFFFFFFF : 0x33FFFFFF, dp(12)));
            }
        }
        refreshPlayersStatus();
    }

    private void clickTab(int idx) {
        tabIdx = idx; focusRow = 0; okSound();
        if (idx == 0) applyFilter("all");
        else if (idx == 1) applyFilter("native");
        else if (idx == 2) applyFilter("instant");
        else if (idx == 3) openPlayGames();
        else openDrawer();
    }

    private void triggerCta(int idx) {
        if (idx == 0) triggerPlay();
        else if (idx == 1) openParty();
        else openDrawer();
    }

    private void openPlayGames() {
        okSound();
        Toast.makeText(this, "Membuka Google Play Games...", Toast.LENGTH_SHORT).show();
        ArcadeBridge.openPlayGames(this);
    }

    private void triggerPlay() {
        if (filtered.isEmpty()) return;
        GameEntry g = filtered.get(tileIdx);
        okSound();
        if ("party".equals(g.id)) {
            openParty();
        } else if (g.instant) {
            enterGame(g.id);
        } else {
            Toast.makeText(this, g.installed ? ("Membuka " + g.name + " — pakai stik HP!") : ("Membuka Play Store untuk " + g.name), Toast.LENGTH_SHORT).show();
            ArcadeServer.setGameState("native", g.name);
            ArcadeBridge.launchPackage(this, g.pkg);
        }
    }

    private void enterGame(String id) {
        mode = id;
        previewView.stopLoop();
        hubLayer.setVisibility(View.GONE);
        drawerOverlay.setVisibility(View.GONE);
        drawerOpen = false;
        gameLayer.setVisibility(View.VISIBLE);
        fullGameView.startGame(id);
        ArcadeServer.setGameState(id, "");
    }

    private void returnToHub() {
        mode = "hub";
        fullGameView.stopLoop();
        gameLayer.setVisibility(View.GONE);
        hubLayer.setVisibility(View.VISIBLE);
        ArcadeServer.setGameState("hub", "");
        renderHub();
    }

    /** Party mode: a room code on the Tahoe server that phones on any network can join. */
    private void openParty() {
        okSound();
        mode = "party";
        previewView.stopLoop();
        hubLayer.setVisibility(View.GONE);
        drawerOverlay.setVisibility(View.GONE);
        drawerOpen = false;
        if (party == null) {
            party = new PartyView(this, this);
            root.addView(party, new FrameLayout.LayoutParams(-1, -1));
        }
        party.setVisibility(View.VISIBLE);
        ArcadeServer.setGameState("party", "");
    }

    @Override
    public void leaveParty() {
        if (party != null) { party.release(); root.removeView(party); party = null; }
        mode = "hub";
        hubLayer.setVisibility(View.VISIBLE);
        ArcadeServer.setGameState("hub", "");
        renderHub();
    }

    private void openDrawer() {
        drawerOpen = true; drawerIdx = 0; okSound();
        drawerOverlay.setVisibility(View.VISIBLE);
        renderHub();
    }

    private void closeDrawer() {
        drawerOpen = false; navSound();
        drawerOverlay.setVisibility(View.GONE);
        renderHub();
    }

    // ========== NATIVE TV REMOTE D-PAD NAVIGATION (100% DETERMINISTIC) ==========
    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event.getAction() == KeyEvent.ACTION_UP && "drift".equals(mode)) {
            int kc = event.getKeyCode();
            if (kc == KeyEvent.KEYCODE_DPAD_LEFT || kc == KeyEvent.KEYCODE_DPAD_RIGHT) fullGameView.onSteer(0f);
            else if (kc == KeyEvent.KEYCODE_DPAD_DOWN) fullGameView.onBrake(false);
        }
        if (event.getAction() != KeyEvent.ACTION_DOWN) return super.dispatchKeyEvent(event);
        int kc = event.getKeyCode();
        if ("party".equals(mode) && party != null) {
            String k = kc == KeyEvent.KEYCODE_BACK || kc == KeyEvent.KEYCODE_ESCAPE || kc == KeyEvent.KEYCODE_BUTTON_B ? "BACK"
                    : kc == KeyEvent.KEYCODE_DPAD_LEFT ? "LEFT" : kc == KeyEvent.KEYCODE_DPAD_RIGHT ? "RIGHT"
                    : kc == KeyEvent.KEYCODE_DPAD_UP ? "UP" : kc == KeyEvent.KEYCODE_DPAD_DOWN ? "DOWN"
                    : kc == KeyEvent.KEYCODE_DPAD_CENTER || kc == KeyEvent.KEYCODE_ENTER || kc == KeyEvent.KEYCODE_BUTTON_A ? "OK" : null;
            if (k == null) return super.dispatchKeyEvent(event);
            if (!party.onKey(k)) leaveParty();
            return true;
        }
        if (kc == KeyEvent.KEYCODE_BACK || kc == KeyEvent.KEYCODE_ESCAPE || kc == KeyEvent.KEYCODE_BUTTON_B) {
            if (!"hub".equals(mode)) { returnToHub(); return true; }
            if (drawerOpen) { closeDrawer(); return true; }
            finish();
            return true;
        }
        if (kc == KeyEvent.KEYCODE_DPAD_LEFT) { handleNav("LEFT"); return true; }
        if (kc == KeyEvent.KEYCODE_DPAD_RIGHT) { handleNav("RIGHT"); return true; }
        if (kc == KeyEvent.KEYCODE_DPAD_UP) { handleNav("UP"); return true; }
        if (kc == KeyEvent.KEYCODE_DPAD_DOWN) { handleNav("DOWN"); return true; }
        if (kc == KeyEvent.KEYCODE_DPAD_CENTER || kc == KeyEvent.KEYCODE_ENTER || kc == KeyEvent.KEYCODE_BUTTON_A) { handleNav("OK"); return true; }
        return super.dispatchKeyEvent(event);
    }

    private void handleNav(String key) {
        if (!"hub".equals(mode)) {
            if ("drift".equals(mode)) {
                if ("LEFT".equals(key)) fullGameView.onSteer(-1f);
                else if ("RIGHT".equals(key)) fullGameView.onSteer(1f);
                else if ("UP".equals(key) || "OK".equals(key)) fullGameView.onPrimaryAction();
                else if ("DOWN".equals(key)) fullGameView.onBrake(true);
            } else if ("claw".equals(mode)) {
                if ("LEFT".equals(key)) fullGameView.onSteer(-1f);
                else if ("RIGHT".equals(key)) fullGameView.onSteer(1f);
                else if ("OK".equals(key)) fullGameView.onPrimaryAction();
            } else if ("dance".equals(mode)) {
                fullGameView.onDanceMove();
            } else if ("reflex".equals(mode)) {
                if ("LEFT".equals(key)) fullGameView.onReflexPress(2);
                else if ("RIGHT".equals(key)) fullGameView.onReflexPress(1);
                else if ("UP".equals(key)) fullGameView.onReflexPress(3);
                else fullGameView.onReflexPress(0);
            }
            return;
        }

        if (drawerOpen) {
            if ("UP".equals(key)) { drawerIdx = Math.max(0, drawerIdx - 1); navSound(); renderHub(); }
            else if ("DOWN".equals(key)) { drawerIdx = Math.min(2, drawerIdx + 1); navSound(); renderHub(); }
            else if ("LEFT".equals(key)) closeDrawer();
            else if ("OK".equals(key)) {
                if (drawerIdx == 0) ArcadeBridge.openSettings(this, "ime");
                else if (drawerIdx == 1) ArcadeBridge.openSettings(this, "a11y");
                else closeDrawer();
            }
            return;
        }

        if (focusRow == 0) {
            if ("LEFT".equals(key)) { tabIdx = Math.max(0, tabIdx - 1); navSound(); renderHub(); }
            else if ("RIGHT".equals(key)) { tabIdx = Math.min(tabViews.size() - 1, tabIdx + 1); navSound(); renderHub(); }
            else if ("DOWN".equals(key)) { focusRow = 1; navSound(); renderHub(); }
            else if ("OK".equals(key)) clickTab(tabIdx);
        } else if (focusRow == 1) {
            if ("LEFT".equals(key)) { tileIdx = (tileIdx - 1 + filtered.size()) % filtered.size(); navSound(); renderHub(); }
            else if ("RIGHT".equals(key)) { tileIdx = (tileIdx + 1) % filtered.size(); navSound(); renderHub(); }
            else if ("UP".equals(key)) { focusRow = 0; navSound(); renderHub(); }
            else if ("DOWN".equals(key)) { focusRow = 2; ctaIdx = 0; navSound(); renderHub(); }
            else if ("OK".equals(key)) triggerPlay();
        } else if (focusRow == 2) {
            if ("LEFT".equals(key)) { ctaIdx = Math.max(0, ctaIdx - 1); navSound(); renderHub(); }
            else if ("RIGHT".equals(key)) { ctaIdx = Math.min(ctaViews.size() - 1, ctaIdx + 1); navSound(); renderHub(); }
            else if ("UP".equals(key)) { focusRow = 1; navSound(); renderHub(); }
            else if ("OK".equals(key)) triggerCta(ctaIdx);
        }
    }

    // ========== DIRECT <3ms PHONE CONTROLLER BRIDGE (HTML Tahoe Deck Pro -> Native TV) ==========
    private void wirePhoneInput() {
        ArcadeServer.setOnArcadeInput((obj) -> {
            main.post(() -> onPhoneEvent(obj));
            return Unit.INSTANCE;
        });
    }

    private void onPhoneEvent(JSONObject m) {
        refreshPlayersStatus();
        if ("party".equals(mode)) return; // party phones talk through the room, not the LAN controller
        String type = m.optString("type");
        if ("select_game".equals(type)) {
            String g = m.optString("game");
            if ("hub".equals(g)) returnToHub();
            else if ("drift".equals(g) || "claw".equals(g) || "dance".equals(g) || "reflex".equals(g)) enterGame(g);
            return;
        }
        if ("hub".equals(mode)) {
            if ("claw_move".equals(type)) {
                double d = m.optDouble("dx", m.optDouble("d", 0.0));
                if (d < -0.35) handleNav("LEFT");
                else if (d > 0.35) handleNav("RIGHT");
            } else if ("claw_grab".equals(type)) {
                handleNav("OK");
            } else if ("pad_key".equals(type) && !"up".equals(m.optString("action"))) {
                String k = m.optString("key").toUpperCase(Locale.US);
                if ("LEFT".equals(k) || "RIGHT".equals(k) || "UP".equals(k) || "DOWN".equals(k) || "OK".equals(k)) handleNav(k);
                else if ("A".equals(k) || "ENTER".equals(k)) handleNav("OK");
                else if ("B".equals(k) || "BACK".equals(k)) { if (drawerOpen) closeDrawer(); }
            }
            return;
        }
        if ("claw_move".equals(type)) fullGameView.onSteer((float) m.optDouble("dx", m.optDouble("d", 0.0)));
        else if ("drift_boost".equals(type) || "claw_grab".equals(type)) fullGameView.onPrimaryAction();
        else if ("drift_brake".equals(type)) fullGameView.onBrake(m.optBoolean("on", false));
        else if ("dance_move".equals(type)) fullGameView.onDanceMove();
        else if ("reflex_press".equals(type)) fullGameView.onReflexPress(m.optInt("idx", 0));
        else if ("pad_key".equals(type) && "back".equalsIgnoreCase(m.optString("key"))) returnToHub();
    }

    private void refreshPlayersStatus() {
        List<String> ps = ArcadeServer.connectedPlayers();
        hpStatusPill.setText(ps.size() + " HP TERHUBUNG");
        drPlayers.setText(ps.isEmpty() ? "Menunggu HP di Wi-Fi sama..." : ("Terhubung: " + android.text.TextUtils.join(", ", ps)));
    }

    private void startClockTick() {
        Runnable r = new Runnable() {
            @Override public void run() {
                clockView.setText(new SimpleDateFormat("HH:mm", Locale.getDefault()).format(new Date()));
                main.postDelayed(this, 15_000L);
            }
        };
        main.post(r);
    }

    private void navSound() { if (uiTones != null) try { uiTones.startTone(ToneGenerator.TONE_PROP_BEEP, 28); } catch (Exception ignored) {} }
    private void okSound() { if (uiTones != null) try { uiTones.startTone(ToneGenerator.TONE_PROP_ACK, 55); } catch (Exception ignored) {} }

    private TextView makeText(String txt, int sp, int color, boolean bold) {
        TextView tv = new TextView(this);
        tv.setText(txt);
        tv.setTextSize(sp);
        tv.setTextColor(color);
        if (bold) tv.setTypeface(Typeface.DEFAULT_BOLD);
        return tv;
    }

    private GradientDrawable pillBg(int fill, int stroke, int radiusPx) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill);
        d.setCornerRadius(radiusPx);
        d.setStroke(Math.max(1, dp(1)), stroke);
        return d;
    }

    private static int parseColorSafe(String hex, int fallback) {
        try { return Color.parseColor(hex); } catch (Exception e) { return fallback; }
    }

    private static int darken(int c, float f) {
        return Color.rgb((int) (Color.red(c) * f), (int) (Color.green(c) * f), (int) (Color.blue(c) * f));
    }

    /** Crisp custom vector Canvas icons (ZERO emojis anywhere in Native TV UI). */
    private static class VectorIconView extends View {
        private final String kind;
        private final Paint st = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path p = new Path();
        VectorIconView(Context ctx, String kind, int strokeColor, int bg1, int bg2) {
            super(ctx);
            this.kind = kind;
            st.setColor(strokeColor);
            st.setStyle(Paint.Style.STROKE);
            st.setStrokeCap(Paint.Cap.ROUND);
            st.setStrokeJoin(Paint.Join.ROUND);
        }
        @Override protected void onDraw(Canvas c) {
            float w = getWidth(), h = getHeight(), s = Math.min(w, h);
            st.setStrokeWidth(1.9f);
            c.save();
            c.scale(s / 24f, s / 24f);
            p.reset();
            if ("race".equals(kind)) {
                p.moveTo(5, 20); p.lineTo(5, 4);
                p.moveTo(5, 5); p.cubicTo(9, 3, 13, 8, 19, 6); p.lineTo(19, 14); p.cubicTo(13, 16, 9, 11, 5, 13);
                c.drawPath(p, st);
            } else if ("claw".equals(kind)) {
                c.drawLine(12, 2, 12, 8, st);
                c.drawRect(9, 8, 15, 12, st);
                p.moveTo(9, 12); p.lineTo(5, 17); p.lineTo(8, 21);
                p.moveTo(15, 12); p.lineTo(19, 17); p.lineTo(16, 21);
                c.drawPath(p, st);
                c.drawCircle(12, 18, 2.2f, st);
            } else if ("dance".equals(kind)) {
                p.moveTo(9, 18); p.lineTo(9, 5); p.lineTo(20, 3); p.lineTo(20, 16);
                c.drawPath(p, st);
                c.drawCircle(6.5f, 18, 2.6f, st); c.drawCircle(17.5f, 16, 2.6f, st);
            } else if ("reflex".equals(kind)) {
                p.moveTo(13, 2); p.lineTo(4, 14); p.lineTo(12, 14); p.lineTo(11, 22); p.lineTo(20, 10); p.lineTo(12, 10); p.close();
                c.drawPath(p, st);
            } else if ("runner".equals(kind)) {
                p.moveTo(13, 17); p.lineTo(18, 12); p.lineTo(13, 7);
                p.moveTo(6, 17); p.lineTo(11, 12); p.lineTo(6, 7);
                c.drawPath(p, st);
            } else if ("retro".equals(kind)) {
                c.drawRoundRect(new RectF(5, 5, 19, 19), 2, 2, st);
                c.drawRect(9, 9, 15, 15, st);
            } else {
                c.drawRoundRect(new RectF(2, 6, 22, 18), 4, 4, st);
                c.drawLine(6, 12, 10, 12, st); c.drawLine(8, 10, 8, 14, st);
                c.drawCircle(15.5f, 13, 0.8f, st); c.drawCircle(18, 11, 0.8f, st);
            }
            c.restore();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if ("hub".equals(mode)) renderHub();
    }

    @Override
    protected void onDestroy() {
        ArcadeServer.setOnArcadeInput(null);
        if (previewView != null) previewView.release();
        if (fullGameView != null) fullGameView.release();
        if (party != null) party.release();
        if (uiTones != null) { try { uiTones.release(); } catch (Exception ignored) {} uiTones = null; }
        super.onDestroy();
    }
}
