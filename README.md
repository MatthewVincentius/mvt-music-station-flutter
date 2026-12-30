<img src="assets/images/mvt_logo.png" width="230" alt="MVT Music Station">

# MVT Music Station Mobile

Pemutar musik untuk Android dan iOS dengan antrean, kontrol media layar kunci, koleksi offline, dan lirik yang dapat disunting.

[Unduhan](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/latest) · [Catatan versi](CHANGELOG.md) · [Desktop](https://github.com/MatthewVincentius/mvt-music-station-desktop)

## Instalasi

| Platform | Paket | Persyaratan |
| --- | --- | --- |
| Android | [MVT-Music-Station.apk](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.0/MVT-Music-Station.apk) | Android 7 atau lebih baru. Buka APK dari halaman Releases. |
| iOS | [MVT-Music-Station-iOS-unsigned.ipa](https://github.com/MatthewVincentius/mvt-music-station-flutter/releases/download/v2.1.0/MVT-Music-Station-iOS-unsigned.ipa) | iOS 15 atau lebih baru. Tanda tangani dengan identitas Apple dan profil provisioning yang sesuai sebelum memasang. |

## Mendengarkan musik

Cari lagu melalui **Cari**, lalu buka **Putar** untuk melihat antrean dan mengatur pengulangan. Pilih **Unduh** untuk menyimpan lagu yang tersedia dan boleh Anda simpan. Di **Pustaka → Offline**, ketuk lagu untuk memutar koleksi lokal atau gunakan ikon hapus untuk mengosongkan ruang.

## Tampilan

Di **Pengaturan**, pilih dari 16 tema gradasi dan 16 warna solid. Atur jarak geser antara 50% dan 200%. Mode Lite mematikan visualizer dan mengurangi frekuensi pembaruan antarmuka.

## Lirik

Pilih **Lirik** untuk mencari teks dan penanda waktu melalui LRCLIB. Tampilan Latin menggunakan pemisahan kata Jepang. Ketuk baris yang memiliki waktu untuk berpindah ke bagian tersebut. Gunakan **Edit** untuk menambahkan teks sendiri. Pertahankan jumlah baris saat memperbaiki ejaan agar waktunya tetap sama.

**AI Sync** bersifat eksperimental. Unduh lagu terlebih dahulu. Aplikasi mengunduh model Whisper Tiny saat pertama digunakan dan memproses suara di perangkat dalam potongan 30 detik. Biarkan halaman Putar terbuka. Menyembunyikan panel menghentikan proses setelah potongan yang berjalan selesai. Jika kecocokan tidak cukup, waktu sebelumnya dipertahankan. Hasil transkripsi dapat keliru, terutama pada rekaman live.

## Pengembangan

Gunakan Flutter stable dan Java 17 untuk Android. Build iOS memerlukan macOS dan Xcode. [Workflow build](.github/workflows/build.yml) membangkitkan proyek platform, memasang dependensi, menyiapkan layanan audio dan integrasi Android, lalu membuat APK serta IPA tanpa tanda tangan. Gunakan **Actions → Build MVT Music Station → Run workflow** untuk mengulang build dari branch yang dipilih.

SQLite menyimpan pustaka dan teks lirik. File audio berada di direktori data aplikasi. Menghapus data aplikasi dapat menghapus unduhan. Jangan sertakan cookie atau token akun dalam laporan masalah.
## Pengujian dan atribusi

Jalankan `dart tool/check_cues.dart` untuk menguji penanda waktu, koreksi pelafalan, pembuka versi live, lirik manual, dan penolakan hasil yang tidak cocok.

Tampilan Jepang menggunakan Kuroshiro dan Kuromoji. Aksara lain menggunakan tabel [AnyAscii 0.3.3](https://github.com/anyascii/anyascii) dengan [lisensi ISC](assets/transliteration/LICENSE). Transliterasi membantu pembacaan dan tidak menerjemahkan makna teks.
