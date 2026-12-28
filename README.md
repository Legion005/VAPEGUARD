# VapeGuard

Aplikasi vapestore untuk absensi karyawan dengan pengenalan wajah dan validasi keaslian produk.

## Fitur
- Validasi nomor seri produk
- Pendaftaran ID, nama, dan template wajah karyawan dari panel admin
- Absensi masuk dan pulang dengan pencocokan wajah terhadap karyawan terdaftar
- Panel admin untuk melihat riwayat absensi, karyawan, dan data produk
- Database SQLite lokal

## Absensi wajah
1. Masuk ke panel admin dan daftarkan ID serta nama karyawan.
2. Pastikan karyawan mengetahui dan menyetujui penggunaan template biometrik untuk absensi.
3. Ambil template wajah melalui kamera. Foto mentah tidak dikirim atau disimpan; browser mengirim vektor fitur untuk disimpan dan dicocokkan oleh server.
4. Di halaman utama, buka kamera dan posisikan satu wajah di dalam bingkai sampai kotak hijau terkunci. Deteksi pertama otomatis mencatat absensi masuk. Untuk absensi pulang, keluar dari jangkauan kamera sampai wajah tidak terdeteksi, lalu kembali menghadap kamera hingga terkunci lagi.

Pengenalan wajah menggunakan model face-api.js dari CDN sehingga koneksi internet diperlukan saat model pertama kali dimuat. Kamera hanya berfungsi melalui HTTPS atau localhost. Sistem ini tidak memiliki pemeriksaan liveness dan sebaiknya tidak menjadi satu-satunya kontrol keamanan untuk lingkungan berisiko tinggi.

## Jalankan lokal
1. Masuk ke folder project
2. Install dependensi:
   pip install -r requirements.txt
3. Jalankan aplikasi:
   python app.py
4. Buka:
   http://127.0.0.1:5000

## Deploy ke Vercel
1. Buat repository GitHub baru
2. Push project ke GitHub
3. Masuk ke Vercel
4. Import project
5. Deploy

## Aplikasi Flutter Android
Source aplikasi login Flutter tersedia di folder `flutter_app/`. Aplikasi ini terhubung ke backend VapeGuard yang sama; backend harus dapat diakses melalui HTTPS dari perangkat.

1. Install Flutter SDK dan Android SDK.
2. Dari folder `flutter_app/`, jalankan `flutter pub get`.
3. Jalankan aplikasi dengan `flutter run --dart-define=API_BASE_URL=https://vapeguard.vercel.app`.
4. Untuk membuat APK rilis, jalankan `flutter build apk --release --dart-define=API_BASE_URL=https://vapeguard.vercel.app`.
5. APK tersedia di `flutter_app/build/app/outputs/flutter-apk/app-release.apk`.

Vercel menyediakan HTTPS untuk domain proyek. Aplikasi mengisi `https://vapeguard.vercel.app` sebagai alamat server awal; alamat lain tetap dapat dimasukkan di layar login. Deploy versi terbaru backend ke Vercel agar fitur kamera, karyawan, dan absensi tersedia di domain tersebut.

Catatan:
- Fitur kamera hanya berjalan di HTTPS atau localhost

## Struktur utama
- app.py = aplikasi Flask
- api/index.py = entrypoint untuk serverless Vercel
- templates/ = halaman frontend
- static/ = CSS dan JavaScript
- vape_guard.db = database SQLite yang dibuat otomatis
