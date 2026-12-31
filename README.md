<img src="assets/images/mvt_logo.png" width="230" alt="MVT Music Station">

# MVT Music Station Mobile

Pemutar musik untuk Android dan iOS dengan antrean, kontrol media layar kunci, koleksi offline, dan lirik yang dapat disunting.

[Unduh Android 2.1.2](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.2/MVT-Music-Station-Android-v2.1.2.apk) · [Semua versi](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases) · [Catatan versi](CHANGELOG.md) · [Desktop](https://github.com/MatthewVincentius/mvt-music-station-desktop)

## Unduhan & instalasi

| Pengguna | Paket | Keterangan |
| --- | --- | --- |
| **Android — pengguna baru** | [MVT Music Station 2.1.2 (APK)](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.2/MVT-Music-Station-Android-v2.1.2.apk) | **Direkomendasikan.** Android 7 atau lebih baru, ditandatangani dengan sertifikat rilis permanen. |
| Android — versi sebelumnya 2.1.1 | [APK 2.1.1](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.1/MVT-Music-Station-Android-v2.1.1.apk) | Arsip; pengguna 2.1.1 bertanda tangan permanen dapat memasang pembaruan 2.1.2 tanpa mencopot aplikasi. |
| Android — instalasi lama 2.1.0 | [APK lama 2.1.0](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.0/MVT-Music-Station.apk) | Arsip untuk pengguna lama. Baca peringatan migrasi di bawah sebelum menukar aplikasi. |
| iOS — sideload | [IPA 2.1.0 (unsigned)](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.0/MVT-Music-Station-iOS-unsigned.ipa) | iOS 15 atau lebih baru; harus ditandatangani dengan identitas Apple dan profil provisioning yang sesuai. Belum ada IPA versi 2.1.1 atau 2.1.2. |

> **Penting untuk pengguna Android 2.1.0:** APK lama menggunakan sertifikat debug yang berbeda. Android tidak mengizinkan APK 2.1.1/2.1.2 dipasang menimpa instalasi 2.1.0 tersebut. Jangan hapus aplikasi lama atau data aplikasi apabila ingin mempertahankan pustaka, riwayat, playlist, favorit, lirik manual, pengaturan, atau unduhan offline.
>
> Aplikasi 2.1.0 belum memiliki fitur ekspor/impor cadangan penuh yang terverifikasi. Simpan file audio asli yang masih Anda miliki di luar aplikasi dan catat/salin informasi penting terlebih dahulu. Jika data lama penting, tetap gunakan instalasi lama sampai Anda mempunyai cadangan yang benar-benar dapat dipulihkan. Instalasi bersih hanya untuk pengguna yang siap kehilangan data lokal lama. Tidak ada jaminan data lama dipulihkan oleh Android.
>
> **English:** 2.1.1 started a permanent release-signing chain continued by 2.1.2. Neither can replace the older debug-signed 2.1.0 installation in place. Keep the old installation if you need its local data; uninstalling may delete app data and offline downloads. No verified full backup/import feature exists in 2.1.0.

APK 2.1.1 dan 2.1.2 menggunakan package ID yang sama (com.mvt.musicstation.mvt_music_station). Rilis setelah 2.1.1 diharuskan memakai sertifikat rilis yang sama agar pembaruan selanjutnya dapat dipasang tanpa penghapusan data, selama Android mendukung versi dan instalasi tersebut.

- [Checksum SHA-256 unduhan Android 2.1.2](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.2/SHA256SUMS.txt)
- SHA-256 sertifikat rilis Android permanen: b1030e81eaf1f2289458c438fbe65db30f85737a3e59ac5189531581d73c7d92.

## Mendengarkan musik

Cari lagu melalui **Cari**, lalu buka **Putar** untuk melihat antrean dan mengatur pengulangan. Pemutaran native yang didukung sumbernya dan file audio lokal dapat tetap berjalan saat aplikasi diminimalkan atau layar dikunci. Next/Previous saat sedang Pause mengganti pilihan tanpa memulai audio sampai Anda menekan Putar. Menutup aplikasi dari Recents menghentikan sesi.

Jika sumber memakai pemutar video **WEB**, video resmi harus terlihat di halaman Putar. Pemutaran WEB tidak tersedia di latar belakang; buka halaman Putar dan tekan tombol Play pada video untuk melanjutkan. Jika sumber menolak pemutaran, pembatasan tersebut tetap berlaku. Waktu pemuatan dan buffering bergantung pada sumber, koneksi, dan perangkat.

Pilih **Unduh** hanya untuk rekaman yang tersedia dan boleh Anda simpan. Di **Pustaka → Offline**, ketuk lagu untuk memutar koleksi lokal atau gunakan ikon hapus untuk mengosongkan ruang.

Untuk melaporkan masalah, buka **Pengaturan → Diagnostik pemutaran (lokal)**. Perekaman bersifat opsional dan disimpan di perangkat; salin laporan hanya jika Anda ingin membagikannya. Judul lagu, URL, akun, cookie, token, dan lirik tidak dimasukkan.

## Tampilan

Di **Pengaturan**, pilih dari 16 tema gradasi dan 16 warna solid. Atur jarak geser antara 50% dan 200%. Mode Lite mematikan visualizer dan mengurangi frekuensi pembaruan antarmuka.

## Lirik

Pilih **Lirik** untuk mencari teks dan penanda waktu melalui LRCLIB. Tampilan Latin menggunakan pemisahan kata Jepang. Ketuk baris yang memiliki waktu untuk berpindah ke bagian tersebut. Gunakan **Edit** untuk menambahkan teks sendiri. Pertahankan jumlah baris saat memperbaiki ejaan agar waktunya tetap sama.

**AI Sync** bersifat eksperimental. Unduh lagu terlebih dahulu. Aplikasi mengunduh model Whisper Tiny saat pertama digunakan dan memproses suara di perangkat dalam potongan 30 detik. Biarkan halaman Putar terbuka. Menyembunyikan panel menghentikan proses setelah potongan yang berjalan selesai. Jika kecocokan tidak cukup, waktu sebelumnya dipertahankan. Hasil transkripsi dapat keliru, terutama pada rekaman live.

## Pengembangan

Gunakan Flutter stable dan Java 17 untuk Android. Build iOS memerlukan macOS dan Xcode. Push menjalankan pengujian; [workflow build](.github/workflows/build.yml) hanya menghasilkan APK distribusi bertanda tangan permanen melalui **Actions → Build MVT Music Station → Run workflow → android_release**. Workflow memverifikasi sertifikat, package, versi, dan checksum; tidak otomatis menimpa atau menerbitkan GitHub Release. Pemilik repository menerbitkan hanya APK terverifikasi pada tag baru. IPA unsigned dapat diminta secara terpisah dengan ios_unsigned.

Jangan commit keystore atau password. Pemilik harus menyimpan backup terenkripsi dari kunci rilis yang sama; mengganti kunci akan memutus kompatibilitas update Android.

SQLite menyimpan pustaka dan teks lirik. File audio berada di direktori data aplikasi. Menghapus data aplikasi dapat menghapus unduhan. Jangan sertakan cookie atau token akun dalam laporan masalah.
## Pengujian dan atribusi

Jalankan `dart tool/check_cues.dart` untuk menguji penanda waktu, koreksi pelafalan, pembuka versi live, lirik manual, dan penolakan hasil yang tidak cocok.

Tampilan Jepang menggunakan Kuroshiro dan Kuromoji. Aksara lain menggunakan tabel [AnyAscii 0.3.3](https://github.com/anyascii/anyascii) dengan [lisensi ISC](assets/transliteration/LICENSE). Transliterasi membantu pembacaan dan tidak menerjemahkan makna teks. Pengujian konteks, preservasi lirik manual, dan korpus 200 contoh sintetis dapat dijalankan dengan dart tool/check_japanese_context.dart dan dart tool/check_japanese_readings.dart. Hasil pelafalan semua rekaman tidak dijamin; Android tidak mengubah pembacaan ambigu berdasarkan transkripsi tanpa bukti fonetik independen.
