package tech.kousozo.tahoe.arcade;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.content.Intent;
import android.graphics.Path;
import android.os.Build;
import android.util.DisplayMetrics;
import android.view.KeyEvent;
import android.view.View;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;

/**
 * Accessibility bridge for Tahoe Arcade allowing Tahoe Deck Pro (phone gamepad)
 * to send D-Pad focus navigation and touch swipes (for games like Subway Surfers)
 * inside other native Android TV / Smartboard apps.
 */
public class ArcadeKeys extends AccessibilityService {
    static volatile ArcadeKeys inst;

    @Override protected void onServiceConnected() { inst = this; }
    @Override public boolean onUnbind(Intent i) { inst = null; return super.onUnbind(i); }

    void press(int code) {
        if (Build.VERSION.SDK_INT >= 33) {
            int a = code == KeyEvent.KEYCODE_DPAD_UP ? GLOBAL_ACTION_DPAD_UP : code == KeyEvent.KEYCODE_DPAD_DOWN ? GLOBAL_ACTION_DPAD_DOWN
                    : code == KeyEvent.KEYCODE_DPAD_LEFT ? GLOBAL_ACTION_DPAD_LEFT : code == KeyEvent.KEYCODE_DPAD_RIGHT ? GLOBAL_ACTION_DPAD_RIGHT
                    : code == KeyEvent.KEYCODE_DPAD_CENTER ? GLOBAL_ACTION_DPAD_CENTER : 0;
            if (a != 0 && performGlobalAction(a)) return;
        }
        AccessibilityNodeInfo root = getRootInActiveWindow();
        AccessibilityNodeInfo f = root == null ? null : root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
        if (f == null) return;
        if (code == KeyEvent.KEYCODE_DPAD_CENTER) { f.performAction(AccessibilityNodeInfo.ACTION_CLICK); return; }
        int dir = code == KeyEvent.KEYCODE_DPAD_UP ? View.FOCUS_UP : code == KeyEvent.KEYCODE_DPAD_DOWN ? View.FOCUS_DOWN
                : code == KeyEvent.KEYCODE_DPAD_LEFT ? View.FOCUS_LEFT : code == KeyEvent.KEYCODE_DPAD_RIGHT ? View.FOCUS_RIGHT : 0;
        AccessibilityNodeInfo n = dir == 0 ? null : f.focusSearch(dir);
        if (n != null) n.performAction(AccessibilityNodeInfo.ACTION_FOCUS);
    }

    void swipe(String dir) {
        if (Build.VERSION.SDK_INT < 24 || dir == null) return;
        DisplayMetrics dm = getResources().getDisplayMetrics();
        float cx = dm.widthPixels * 0.5f, cy = dm.heightPixels * 0.55f;
        float dx = dm.widthPixels * 0.22f, dy = dm.heightPixels * 0.24f;
        Path p = new Path();
        if ("tap".equals(dir)) { p.moveTo(cx, cy); p.lineTo(cx + 2f, cy + 2f); }
        else if ("left".equals(dir)) { p.moveTo(cx + dx * 0.5f, cy); p.lineTo(cx - dx * 0.5f, cy); }
        else if ("right".equals(dir)) { p.moveTo(cx - dx * 0.5f, cy); p.lineTo(cx + dx * 0.5f, cy); }
        else if ("up".equals(dir)) { p.moveTo(cx, cy + dy * 0.5f); p.lineTo(cx, cy - dy * 0.5f); }
        else if ("down".equals(dir)) { p.moveTo(cx, cy - dy * 0.5f); p.lineTo(cx, cy + dy * 0.5f); }
        else return;
        GestureDescription.Builder gb = new GestureDescription.Builder();
        gb.addStroke(new GestureDescription.StrokeDescription(p, 0, "tap".equals(dir) ? 40 : 110));
        dispatchGesture(gb.build(), null, null);
    }

    @Override public void onAccessibilityEvent(AccessibilityEvent e) {}
    @Override public void onInterrupt() {}
}
