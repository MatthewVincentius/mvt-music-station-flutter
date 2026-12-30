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