# MVT Music Station Mobile (Flutter — Android & iOS)

Versi mobile **MVT Music Station** berbasis Flutter yang bisa di-build menjadi **Android `.apk`** dan **iOS `.ipa` (unsigned)** lewat **GitHub Actions** tanpa perlu menginstal Android Studio maupun Xcode di PC Windows.

## Fitur Utama
- **20 Tema Dinamis** (10 kombinasi gradasi + 10 warna solid) sama persis dengan versi desktop Rust.
- **Visualizer LED Gradasi** yang otomatis mengikuti tema aktif dan berhenti saat musik di-pause.
- **Pencarian & Pemutaran Audio YouTube** (`youtube_explode_dart` + `just_audio`).
- **Playlist Lokal, Lagu Disukai & Riwayat** (`sqflite`), lengkap dengan tombol **hapus playlist**, **hapus lagu dari playlist**, serta **`+ Playlist`** & **`♥ Like`** di antrean **Now Playing**.
- **Bahasa Indonesia & English** di menu Pengaturan.
- **Cookies Tanpa Ribet**:
  - **Login WebView** langsung di dalam aplikasi (YouTube Music / Spotify).
  - **Import `cookies.txt`** opsional dari penyimpanan HP.

## Cara Build APK & IPA Lewat GitHub (Tanpa Android Studio)

1. Buat repository baru di GitHub (mis. `mvt-music-station-flutter`).
2. Jalankan perintah berikut di PowerShell dari dalam folder ini:

```powershell
cd "D:\MVT Music Station Rust\mvt-music-station-flutter"
git init
git add .
git commit -m "Initial Flutter mobile app"
git branch -M main
git remote add origin <URL_REPO_GITHUB_KAMU>
git push -u origin main
```

3. Buka tab **Actions** di repository GitHub kamu.
4. Workflow **Build MVT Music Station (Android APK & iOS IPA)** akan otomatis berjalan.
5. Setelah selesai (tanda centang hijau), unduh hasilnya di bagian **Artifacts**:
   - `MVT-Music-Station-Android-APK` → file `app-release.apk` (langsung instal di HP Android).
   - `MVT-Music-Station-iOS-IPA` → file `MVT-Music-Station-iOS-unsigned.ipa` (bisa di-*sideload* lewat AltStore/Sideloadly).
