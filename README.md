# Tahoe Arcade

**Tahoe Arcade** adalah pusat game konsol bergaya **PS5 / Apple Arcade** yang dirancang sebagai modul terpisah namun tersinkronisasi penuh dengan **[Tahoe TV](https://github.com/fk0u/tahoe-tv)**.

## Pilihan Penggunaan

1. **Native App — Disarankan (`TahoeArcade-Android-TV.apk`)**
   - 100% Native Android UI & 60 FPS Hardware-Accelerated Canvas Engine (nol WebView, nol lag di Mi TV / Android TV hemat RAM).
   - Mendukung peluncuran game Android TV native (*Beach Buggy Racing*, *Asphalt*, *Subway Surfers*, *Crossy Road*, *Google Play Games*) + **Tahoe Virtual Gamepad IME & Swipe Bridge**.
   - **Tahoe Deck Pro MK-II** (HTML Landscape-Only controller) berjalan lokal di `http://<IP-TV>:8769/c` sehingga HP langsung jadi stik konsol lengkap (`LT/LB/RB/RT`, Dual Analog `LS/RS`, Rear Paddles, 8-Way D-Pad, ABXY, Turbo, Gyro, Clicky SFX).
   - Jika terpasang bersama **Tahoe TV**, tombol **Arcade** di Tahoe TV otomatis membuka aplikasi native ini.

2. **Web Client — Tanpa Install**
   - Akses langsung lewat browser TV, Smartboard, Desktop, atau LG webOS di: **https://fk0u.github.io/tahoe-arcade/**
   - Otomatis tersedia juga sebagai opsi cadangan di Tahoe TV jika aplikasi native belum terpasang.

3. **Paket Bundle (`Tahoe-TV-Suite-Bundle.zip`)**
   - Tersedia di halaman Releases **[fk0u/tahoe-tv](https://github.com/fk0u/tahoe-tv/releases)** — berisi **Tahoe TV** + **Tahoe Arcade Native** + **Tahoe Companion** dalam satu unduhan terpadu.

## Game Orisinil & Godot 4
- **Tahoe Drift Turbo** (60 FPS Original Synthwave Racer)
- **Lucky Grab Pro** (60 FPS Studio Claw Machine)
- **Tahoe Dance Pro** (Motion & Rhythm)
- **Reflex Party** (Multiplayer ABXY Party)
- Starter **Godot 4.3+ (`GL Compatibility`)** tersedia di folder `arcade-godot/lucky-grab/`.

## Kredit

Kode pihak ketiga dan lisensinya: lihat [CREDITS.md](CREDITS.md).
