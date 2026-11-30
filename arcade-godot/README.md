# Tahoe Arcade — Godot 4 Games (`arcade-godot/`)

Proyek starter **Godot 4.3+ (GL Compatibility)** untuk membuat game buatan sendiri yang super ringan **60 FPS** di:
- **Android TV & Smartboard** (Export Native APK / AAR)
- **LG webOS, Desktop, & Tahoe Arcade Hub** (Export HTML5 Single-Threaded)

## Cara Export ke Tahoe Arcade (Android TV + Desktop + webOS)
1. Buka folder `arcade-godot/lucky-grab` di **Godot 4.3+**.
2. Pilih **Project → Export → Web**:
   - Matikan **Thread Support** (`variant/thread_support = false`) agar tidak membutuhkan `SharedArrayBuffer` / COOP header di WebView Android TV maupun LG webOS.
   - Export ke: `core/src/main/resources/arcade/godot/lucky-grab/index.html`
3. `ArcadeServer.kt` otomatis menyajikan seluruh file `/godot/<nama-game>/*` (`.html`, `.js`, `.wasm`, `.pck`) dengan MIME type yang benar!
4. Untuk **Android TV Native 60 FPS**, cukup pilih **Export → Android** (GL Compatibility) untuk menghasilkan APK native yang otomatis muncul di tab **Game TV** Tahoe Arcade.
