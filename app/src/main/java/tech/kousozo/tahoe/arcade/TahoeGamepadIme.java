package tech.kousozo.tahoe.arcade;

import android.inputmethodservice.InputMethodService;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.InputConnection;

/**
 * Lightweight invisible InputMethodService that turns a phone on the same Wi-Fi
 * (via Tahoe Deck Pro -> ArcadeServer) into a real Android TV virtual gamepad/keyboard
 * for native Android games (Beach Buggy Racing, Asphalt, Crossy Road, RetroArch, etc.).
 */
public class TahoeGamepadIme extends InputMethodService {
    static volatile TahoeGamepadIme inst;
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override
    public void onCreate() {
        super.onCreate();
        inst = this;
    }

    @Override
    public void onDestroy() {
        if (inst == this) inst = null;
        super.onDestroy();
    }

    @Override
    public View onCreateInputView() {
        View v = new View(this);
        v.setVisibility(View.GONE);
        return v;
    }

    @Override
    public boolean onEvaluateInputViewShown() {
        return false;
    }

    /** Sends a key press (ACTION_DOWN, ACTION_UP, or tap both) to the active game window. */
    public void sendGameKey(final int keyCode, final String action) {
        main.post(() -> {
            InputConnection ic = getCurrentInputConnection();
            long now = SystemClock.uptimeMillis();
            if ("down".equals(action)) {
                KeyEvent ev = new KeyEvent(now, now, KeyEvent.ACTION_DOWN, keyCode, 0, 0,
                        -1, 0, KeyEvent.FLAG_SOFT_KEYBOARD | KeyEvent.FLAG_KEEP_TOUCH_MODE,
                        InputDevice.SOURCE_GAMEPAD | InputDevice.SOURCE_KEYBOARD);
                if (ic != null) ic.sendKeyEvent(ev);
                else sendDownUpKeyEvents(keyCode);
            } else if ("up".equals(action)) {
                KeyEvent ev = new KeyEvent(now, now, KeyEvent.ACTION_UP, keyCode, 0, 0,
                        -1, 0, KeyEvent.FLAG_SOFT_KEYBOARD | KeyEvent.FLAG_KEEP_TOUCH_MODE,
                        InputDevice.SOURCE_GAMEPAD | InputDevice.SOURCE_KEYBOARD);
                if (ic != null) ic.sendKeyEvent(ev);
            } else {
                if (ic != null) {
                    ic.sendKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_DOWN, keyCode, 0));
                    ic.sendKeyEvent(new KeyEvent(now, now + 35, KeyEvent.ACTION_UP, keyCode, 0));
                } else {
                    sendDownUpKeyEvents(keyCode);
                }
            }
        });
    }
}
