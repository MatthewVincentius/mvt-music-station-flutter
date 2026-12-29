# MVT Music Station Mobile v2.0.2+33 — Flutter (Android & iOS)

Aplikasi pemutar musik mobile berbasis Flutter dengan tampilan OLED Bento, dukungan background playback, dan build otomatis via GitHub Actions.

## Fitur Utama

- **Bebas iklan dan tidak berbayar**
- **Audio & Background Playback (`just_audio` + `audio_service` + `audio_session`)**: tetap berputar saat layar mati atau aplikasi diminimize, lengkap dengan kontrol notifikasi dan dukungan `youtube_explode_dart`.
- **Adaptive OLED Bento UI (Dark & Light Mode)**: pilihan mode **Dark (`#000000`)** dan **Light (Classic Tinted Glass)** yang konsisten di seluruh halaman Settings, Home, Now Playing, dan Library.
- **Floating Mini-Player & Bottom Navigation**: konten mengalir mulus di belakang sudut membulat floating Mini-Player, plus **swipe kiri/kanan** untuk menghentikan lagu dan mengosongkan antrean seketika.
- **Sync Akun YouTube Music & Spotify (`sqflite` + `webview_flutter`)**: otomatis membaca cookies dan menyimpan playlist, lagu disukai, serta riwayat pemutaran secara lokal.
- **Fitur Tambahan:**
  - **20 Tema Dinamis & Visualizer LED Gradasi** (10 gradasi + 10 warna solid).
  - **Seamless One-Way Marquee** & indikator **Loading Audio** (`MEMUAT AUDIO...` / `LOADING...`).
  - **Manajemen Playlist Lengkap**: buat, **Ubah Nama (Rename)**, hapus playlist, serta tombol `+ Playlist` dan `♥ Like` langsung dari Mini-Player & Now Playing.
  - Pilihan bahasa **ID / EN** dan ikon aplikasi terbaru (emblem M/T/V).

## CARA INSTALASI

### Cara 1 (Paling Cepat — Login Langsung)

1. Unduh file `app-release.apk` terbaru dari tab **Actions** (artifact `MVT-Music-Station-Android-APK`) atau **Releases**.
2. Install `.apk` di HP Android (izinkan *Install from unknown sources* bila diminta).
3. Buka aplikasi, masuk ke **Pengaturan / Settings**, lalu tekan **WebView Login** pada **YouTube Music Cookies** (dan opsional **Spotify Cookies**).

### Cara 2 (Import `cookies.txt`)

1. Unduh & install `app-release.apk` terbaru.
2. Pasang ekstensi browser: [Get cookies.txt LOCALLY](https://chromewebstore.google.com/detail/get-cookiestxt-locally/cclelndahbckbenkjhflpdbgdldlbecc?pli=1)
3. Buka **YouTube Music** di browser lalu login ke akun kamu.
4. Setelah berada di beranda, klik ekstensi tersebut dan **export cookies** (`cookies.txt`), lalu pindahkan file ke HP.
5. Buka aplikasi **MVT Music Station** dan masuk ke **Pengaturan / Settings**.
6. Pilih **Import cookies.txt**, lalu arahkan ke file `cookies.txt` yang sudah disimpan di HP.

## Tips Background Playback (Android)

Agar musik tetap jalan saat layar mati atau aplikasi di-minimize (Xiaomi/Redmi, Infinix, Oppo/Realme, Vivo, dll.):
- Izinkan **Notifikasi**.
- Atur **Battery Saver / Penghemat Baterai** ke **Unrestricted / Tidak dibatasi**.
- Aktifkan **Autostart** bila tersedia di pengaturan sistem.

## Build Otomatis (GitHub Actions)

Setiap `push` ke branch `main` otomatis membangun APK Android dan IPA iOS (unsigned) melalui `.github/workflows/build.yml` (termasuk generate ikon lewat `flutter_launcher_icons`).

Setelah centang hijau di tab **Actions**, unduh dari bagian **Artifacts**:
- `MVT-Music-Station-Android-APK` → `app-release.apk`
- `MVT-Music-Station-iOS-IPA` → `MVT-Music-Station-iOS-unsigned.ipa`
