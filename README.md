# MVT Music Station Mobile v2.0.2+33 (Flutter — Android & iOS)

Versi mobile **MVT Music Station** berbasis Flutter yang dibangun otomatis menjadi **Android `.apk`** dan **iOS `.ipa` (unsigned)** melalui **GitHub Actions** tanpa perlu Android Studio atau Xcode di PC Windows.

## Fitur Utama (Terbaru v2.0.2+33)
- **OLED Bento UI & Dark / Light Mode:** Tampilan kartu Bento modern dengan pilihan **Dark (`#000000`)** dan **Light (Classic Tinted Glass)** yang konsisten di seluruh kartu Settings, Home, Now Playing, dan Library.
- **Floating Mini-Player & Bottom Nav (`extendBody: true`):** Area konten mengalir mulus di belakang sudut membulat floating Mini-Player dan Navigation Bar tanpa potongan kotak.
- **Swipe-to-Dismiss Mini-Player:** Geser Mini-Player ke **kiri atau kanan** untuk menghentikan lagu dan mengosongkan seluruh antrean seketika.
- **Seamless One-Way Marquee (`_MarqueeText`):** Mengukur lebar teks asli dengan `TextPainter` — berjalan terus satu arah bila judul kepanjangan, tetap diam bila muat.
- **Indikator Loading Audio:** Badge `MEMUAT AUDIO...` / `LOADING...` dan spinner di tombol Play Now Playing maupun Mini-Player saat audio disiapkan.
- **Manajemen Playlist Lengkap:** Buat playlist baru, **Ubah Nama (Rename)**, hapus playlist, hapus lagu dari playlist, plus tombol **`+ Playlist`** dan **`♥ Like`** di Mini-Player & Now Playing.
- **20 Tema Dinamis & Visualizer LED Gradasi:** 10 gradasi + 10 warna solid yang tersinkron dengan tema aktif.
- **Ikon Aplikasi Baru:** Menggunakan emblem M/T/V play dari logo resmi (`assets/images/mvt_icon.png`), otomatis digenerate oleh `flutter_launcher_icons` saat build GitHub Actions.
- **Login WebView & Import `cookies.txt`:** Dukungan YouTube Music & Spotify, **History Sync**, background playback (`audio_service` + `just_audio`), serta pilihan bahasa **ID / EN**.

## Cara Build APK & IPA Lewat GitHub Actions
Setiap `push` ke branch `main` otomatis menjalankan workflow **Build MVT Music Station (Android APK & iOS IPA)** (`.github/workflows/build.yml`).

```powershell
cd "D:\MVT Music Station Rust\mvt-music-station-flutter"
git add .
git commit -m "feat(mobile): v2.0.2+33"
git push origin main
```

Setelah selesai (centang hijau di tab **Actions**), unduh hasil build di bagian **Artifacts**:
- `MVT-Music-Station-Android-APK` → `app-release.apk`
- `MVT-Music-Station-iOS-IPA` → `MVT-Music-Station-iOS-unsigned.ipa`
