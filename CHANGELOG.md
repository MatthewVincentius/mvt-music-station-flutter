## MVT Music Station Mobile 2.1.2 - Android (build 50)

- Kontrol media layar kunci membedakan niat Putar/Pause, pemuatan, buffering, dan audio yang benar-benar berjalan. Perpindahan lagu otomatis maupun Next/Previous menjaga niat pemutaran, mencegah pekerjaan lama memulai ulang lagu, dan mengurangi pembaruan kontrol yang berulang.
- Next ketika sengaja dijeda hanya memilih lagu berikutnya; audio tidak dimulai sampai pengguna menekan Putar. Pause membatalkan pemuatan yang masih menunggu, dan menutup task dari Recents menghentikan sesi.
- Pemutaran latar belakang untuk media lokal atau sumber native yang mengizinkannya; sumber video WEB memakai pemutar resmi yang terlihat di halaman Putar. WEB dapat dijeda ketika aplikasi/halaman tidak terlihat. Buka kembali halaman Putar dan tekan tombol Play pada video; pembatasan sumber tetap dihormati.
- Waktu tunggu terbatas untuk sumber lokal yang sah lebih toleran; pemutar menghindari panggilan Stop/Volume dan pekerjaan metadata yang tidak diperlukan. Kualitas sumber audio tidak diubah; waktu mulai dan kesinambungan tetap bergantung pada sumber, jaringan, dan perangkat.
- Diagnostik lokal opsional di Pengaturan mencatat fase pemuatan, status pemutaran, dan perintah media. Tidak dikirim otomatis dan mengecualikan judul, URL, cookie, token, dan lirik.
- Romaji Jepang berbasis konteks, lirik manual, penanda waktu, cache, pustaka offline, dan pengaturan dari 2.1.1 dipertahankan. Korpus 200 contoh sintetis tetap lulus; pelafalan semua rekaman tidak dijamin.
- APK memakai package ID dan sertifikat rilis permanen yang sama dengan 2.1.1. Pengguna 2.1.1 dapat memperbarui tanpa mencopot aplikasi. Peringatan migrasi dari 2.1.0 di bawah tetap berlaku.

## MVT Music Station Mobile 2.1.1 — Android (build 43)

- Perbaikan romaji Jepang berdasarkan konteks: 日/時, kata majemuk, tanggal, jam, penghitung orang, partikel, dan furigana eksplisit. Korpus 200 contoh sintetis lulus dengan bacaan dan format yang cocok.
- Mencegah lonjakan RAM tokenizer pada tanda baca terminal dengan memisahkan tanda baca dari proses kamus. Teks asli, penanda waktu, dan lirik yang disunting dilindungi. Tidak menjamin pelafalan semua rekaman.
- APK Android menggunakan sertifikat rilis permanen (SHA-256 b1030e81eaf1f2289458c438fbe65db30f85737a3e59ac5189531581d73c7d92). Versi berikutnya harus menggunakan sertifikat yang sama.

**Peringatan migrasi sekali dari Android 2.1.0:** versi lama memakai sertifikat debug berbeda dan tidak dapat ditimpa dengan paket baru. Jangan uninstall atau menghapus data lama jika koleksi, pengaturan, lirik manual atau unduhan penting. Belum ada ekspor/impor penuh yang terverifikasi pada 2.1.0. Simpan file asli dan catat informasi penting; jika tidak siap kehilangan data lokal, pertahankan instalasi lama. Rilis lama tetap tersedia. IPA iOS 2.1.0 unsigned tetap tersedia terpisah.

---

## MVT Music Station Mobile 2.1.0

### Pembaruan pemutaran (build 35)

- Pemutar memeriksa koleksi Offline dan cache audio sebelum mencari sumber baru. Cache sementara dibatasi hingga 96 MiB dan dikelola terpisah dari unduhan.
- Jika sumber utama lambat, pemutar mencari alternatif. Hasil permintaan lama diabaikan saat Anda berpindah lagu.
- Jika pemutaran belum dimulai setelah 20 detik, gunakan **Coba lagi** tanpa perlu berganti lagu.
- Visualizer berhenti selama pemuatan dan buffering.

### Fitur 2.1.0


- **Tampilan** ? Pilih 32 tema desktop, lima tingkat kecepatan gulir, atau mode Lite untuk mematikan visualizer.
- **Offline** — Unduh rekaman yang tersedia dari halaman Putar. Kelola dan hapus salinan lokal di Pustaka.
- **Lirik** — Ikuti baris aktif, ketuk baris untuk berpindah waktu, atau perbaiki pelafalan Latin lintas bahasa tanpa mengubah penanda waktu jika jumlah baris tetap sama.
- **AI Sync (eksperimental)** — Analisis rekaman offline dengan Whisper Tiny di perangkat. Model diunduh saat pertama digunakan. Kecocokan vokal bergantung pada kualitas rekaman.
- **Pemutaran** — Riwayat dan antrean dapat diperbarui sejak pemutaran dimulai.

Android menggunakan APK. IPA untuk iOS 15 ke atas belum ditandatangani dan memerlukan penandatanganan Apple sebelum pemasangan.