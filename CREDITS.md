# Kredit

## GTA Times Square (MIT)

Kota Tahoe (`godot3/scripts/games/city.gd` dan `godot3/scripts/games/city/`) memakai logika dari
[GTA Times Square](https://github.com/pattssun/GTA-Times-Square) karya Patrick Sun:

- model mengemudi (`src/vehicles/physics.js`): grip ban depan dan belakang, mesin terbatas daya, setir peka kecepatan,
  rem tangan, peredam putaran, tumbukan berimpuls; di-port ke GDScript di `godot3/scripts/games/city/car.gd`;
- aturan tingkat buronan (`src/game/wanted.js`): bintang bertahan selama polisi melihat, lalu turun satu per satu;
- setir miring HP (`phone/tilt.js`), di-port ke kontroler `/play` di repo Tahoe TV.

Yang dipakai hanya kode (lisensi MIT). Nama, gambar, karakter, dan aset proyek itu tidak dipakai: semua gambar Kota
Tahoe dibuat sendiri. Grand Theft Auto adalah merek dagang Take-Two Interactive; Kota Tahoe tidak berafiliasi dengan
mereka.

```
MIT License

Copyright (c) 2026 Patrick Sun

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
