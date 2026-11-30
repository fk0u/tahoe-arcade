package tech.kousozo.tahoe.arcade;

import android.accessibilityservice.AccessibilityService;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.view.KeyEvent;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import kotlin.Unit;
import org.json.JSONArray;
import org.json.JSONObject;
import tech.kousozo.tahoetv.core.ArcadeServer;

/**
 * Bridges Tahoe Arcade's embedded HTTP/SSE server to native Android TV games and
 * the Virtual Phone Gamepad (TahoeGamepadIme + Keys AccessibilityService).
 */
public final class ArcadeBridge {
    private static final Object[][] FEATURED = new Object[][]{
        {"com.vectorunit.purple.googleplay", "Beach Buggy Racing", "Kart Racing", "Gamepad / D-Pad", "#f97316", "Balapan kart off-road 60 FPS native TV dengan kontrol stik HP."},
        {"com.gameloft.android.ANMP.GloftA8HM", "Asphalt 8: Airborne", "Arcade Racing", "Gamepad / D-Pad", "#2563eb", "Balapan supercar arcade dengan nitro & stunt di layar TV."},
        {"com.gameloft.android.ANMP.GloftA9HM", "Asphalt Legends Unite", "Arcade Racing", "Gamepad / D-Pad", "#e11d48", "Generasi terbaru Asphalt dengan grafis konsol native TV."},
        {"com.yodo1.crossyroad", "Crossy Road", "Endless Arcade", "D-Pad / Tombol A", "#16a34a", "Lompat lintas jalan klasik — super responsif pakai D-Pad HP."},
        {"com.kiloo.subwaysurf", "Subway Surfers", "Endless Runner", "Swipe / Analog", "#eab308", "Lari & hindari kereta dengan gestur swipe dari analog HP."},
        {"com.ubisoft.dance.justdance2015companion", "Just Dance Now", "Motion Dance", "HP Sensor Gerak", "#ec4899", "Joget bareng lagu resmi menggunakan sensor gerak HP."},
        {"com.retroarch.aarch64", "RetroArch", "Retro Console", "Full Gamepad", "#6366f1", "Mainkan game konsol klasik (NES/SNES/PS1/GBA) pakai stik HP."},
        {"com.frogmind.badland", "BADLAND", "Action Adventure", "One-Button / A", "#14b8a6", "Petualangan atmosferik pemenang penghargaan — 1 tombol aksi."},
        {"com.vectorunit.silver.googleplay", "Riptide GP: Renegade", "Hydrojet Racing", "Gamepad / D-Pad", "#0ea5e9", "Balapan jet-ski futuristik native 60 FPS untuk Android TV."}
    };

    private ArcadeBridge() {}

    public static void attach(Context ctx) {
        final Context app = ctx.getApplicationContext();
        ArcadeServer.setNativeGamesProvider(() -> buildCatalog(app));
        ArcadeServer.setOnNativeLaunch((pkg) -> launchPackage(app, pkg));
        ArcadeServer.setOnOpenGamepadSettings((target) -> {
            openSettings(app, target);
            return Unit.INSTANCE;
        });
        ArcadeServer.setOnOpenPlayGames(() -> openPlayGames(app));
        ArcadeServer.setOnNativeInput((obj) -> dispatchNativeInput(obj));
    }

    public static JSONObject getCatalog(Context ctx) {
        return buildCatalog(ctx.getApplicationContext());
    }

    public static boolean launchPackage(Context ctx, String pkg) {
        Context app = ctx.getApplicationContext();
        if (pkg == null || pkg.isEmpty()) return false;
        PackageManager pm = app.getPackageManager();
        Intent launch = pm.getLeanbackLaunchIntentForPackage(pkg);
        if (launch == null) launch = pm.getLaunchIntentForPackage(pkg);
        if (launch != null) {
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try { app.startActivity(launch); return true; } catch (Exception ignored) {}
        }
        try {
            Intent market = new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + pkg));
            market.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            app.startActivity(market);
            return true;
        } catch (Exception ignored) {
            try {
                Intent web = new Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=" + pkg));
                web.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                app.startActivity(web);
                return true;
            } catch (Exception ignored2) { return false; }
        }
    }

    public static void openSettings(Context ctx, String target) {
        Context app = ctx.getApplicationContext();
        try {
            String action = "a11y".equals(target)
                    ? Settings.ACTION_ACCESSIBILITY_SETTINGS
                    : Settings.ACTION_INPUT_METHOD_SETTINGS;
            Intent i = new Intent(action);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            app.startActivity(i);
        } catch (Exception ignored) {}
    }

    public static boolean openPlayGames(Context ctx) {
        Context app = ctx.getApplicationContext();
        PackageManager pm = app.getPackageManager();
        String pgPkg = "com.google.android.play.games";
        Intent launch = pm.getLeanbackLaunchIntentForPackage(pgPkg);
        if (launch == null) launch = pm.getLaunchIntentForPackage(pgPkg);
        if (launch != null) {
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try { app.startActivity(launch); return true; } catch (Exception ignored) {}
        }
        try {
            Intent market = new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + pgPkg));
            market.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            app.startActivity(market);
            return true;
        } catch (Exception ignored) { return false; }
    }

    private static JSONObject buildCatalog(Context app) {
        JSONObject out = new JSONObject();
        JSONArray list = new JSONArray();
        PackageManager pm = app.getPackageManager();
        Set<String> seen = new HashSet<>();

        try {
            // 1. Auto-detect installed Android TV games on this device first
            Intent leanback = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LEANBACK_LAUNCHER);
            List<ResolveInfo> apps = pm.queryIntentActivities(leanback, 0);
            for (ResolveInfo ri : apps) {
                if (ri.activityInfo == null) continue;
                ApplicationInfo ai = ri.activityInfo.applicationInfo;
                if (ai == null) continue;
                String pkg = ai.packageName;
                if (pkg.equals(app.getPackageName()) || seen.contains(pkg)) continue;
                boolean isGame = (ai.flags & ApplicationInfo.FLAG_IS_GAME) != 0
                        || (Build.VERSION.SDK_INT >= 26 && ai.category == ApplicationInfo.CATEGORY_GAME);
                if (!isGame) continue;
                seen.add(pkg);
                JSONObject item = new JSONObject();
                item.put("package", pkg);
                item.put("name", ri.loadLabel(pm).toString());
                item.put("category", "Installed TV Game");
                item.put("controlMode", "HP Gamepad / D-Pad");
                item.put("accent", "#22c55e");
                item.put("tagline", "Terpasang di TV ini — jalan native 60 FPS tanpa lag.");
                item.put("installed", true);
                list.put(item);
            }

            // 2. Curated Apple TV Games-style store catalog
            for (Object[] row : FEATURED) {
                String pkg = (String) row[0];
                if (seen.contains(pkg)) continue;
                boolean installed = isInstalled(pm, pkg);
                seen.add(pkg);
                JSONObject item = new JSONObject();
                item.put("package", pkg);
                item.put("name", row[1]);
                item.put("category", row[2]);
                item.put("controlMode", row[3]);
                item.put("accent", row[4]);
                item.put("tagline", row[5]);
                item.put("installed", installed);
                list.put(item);
            }

            out.put("supported", true);
            out.put("imeActive", TahoeGamepadIme.inst != null);
            out.put("a11yActive", ArcadeKeys.inst != null);
            out.put("playGamesInstalled", isInstalled(pm, "com.google.android.play.games"));
            out.put("games", list);
        } catch (Exception ignored) {}
        return out;
    }

    private static boolean isInstalled(PackageManager pm, String pkg) {
        try {
            pm.getPackageInfo(pkg, 0);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private static boolean dispatchNativeInput(JSONObject obj) {
        String type = obj.optString("type");
        if ("pad_swipe".equals(type)) {
            String dir = obj.optString("dir");
            if (ArcadeKeys.inst != null) {
                ArcadeKeys.inst.swipe(dir);
                return true;
            }
            // Fallback to D-pad key via IME if Accessibility is off
            int code = mapKey(dir);
            if (code != 0 && TahoeGamepadIme.inst != null) {
                TahoeGamepadIme.inst.sendGameKey(code, "tap");
                return true;
            }
            return false;
        }

        if ("pad_action".equals(type)) {
            String act = obj.optString("action");
            if (ArcadeKeys.inst != null) {
                if ("home".equals(act)) { ArcadeKeys.inst.performGlobalAction(AccessibilityService.GLOBAL_ACTION_HOME); return true; }
                if ("back".equals(act)) { ArcadeKeys.inst.performGlobalAction(AccessibilityService.GLOBAL_ACTION_BACK); return true; }
            }
            if ("back".equals(act) && TahoeGamepadIme.inst != null) {
                TahoeGamepadIme.inst.sendGameKey(KeyEvent.KEYCODE_BACK, "tap");
                return true;
            }
            return false;
        }

        if ("pad_key".equals(type)) {
            String key = obj.optString("key");
            String action = obj.optString("action", "tap");
            int code = mapKey(key);
            if (code == 0) return false;
            if (TahoeGamepadIme.inst != null) {
                TahoeGamepadIme.inst.sendGameKey(code, action);
                return true;
            }
            if (ArcadeKeys.inst != null && !"up".equals(action)) {
                if (code == KeyEvent.KEYCODE_BACK) {
                    ArcadeKeys.inst.performGlobalAction(AccessibilityService.GLOBAL_ACTION_BACK);
                } else {
                    ArcadeKeys.inst.press(code);
                }
                return true;
            }
        }
        return false;
    }

    private static int mapKey(String key) {
        if (key == null) return 0;
        switch (key.toLowerCase()) {
            case "up": return KeyEvent.KEYCODE_DPAD_UP;
            case "down": return KeyEvent.KEYCODE_DPAD_DOWN;
            case "left": return KeyEvent.KEYCODE_DPAD_LEFT;
            case "right": return KeyEvent.KEYCODE_DPAD_RIGHT;
            case "ok":
            case "center": return KeyEvent.KEYCODE_DPAD_CENTER;
            case "a": return KeyEvent.KEYCODE_BUTTON_A;
            case "b": return KeyEvent.KEYCODE_BUTTON_B;
            case "x": return KeyEvent.KEYCODE_BUTTON_X;
            case "y": return KeyEvent.KEYCODE_BUTTON_Y;
            case "l1":
            case "lb": return KeyEvent.KEYCODE_BUTTON_L1;
            case "r1":
            case "rb": return KeyEvent.KEYCODE_BUTTON_R1;
            case "l2":
            case "lt": return KeyEvent.KEYCODE_BUTTON_L2;
            case "r2":
            case "rt": return KeyEvent.KEYCODE_BUTTON_R2;
            case "l3": return KeyEvent.KEYCODE_BUTTON_THUMBL;
            case "r3": return KeyEvent.KEYCODE_BUTTON_THUMBR;
            case "select":
            case "view": return KeyEvent.KEYCODE_BUTTON_SELECT;
            case "start":
            case "menu": return KeyEvent.KEYCODE_BUTTON_START;
            case "back": return KeyEvent.KEYCODE_BACK;
            case "space": return KeyEvent.KEYCODE_SPACE;
            case "enter": return KeyEvent.KEYCODE_ENTER;
            default: return 0;
        }
    }
}
