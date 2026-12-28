# VapeGuard Android

Unduh dan pasang aplikasi Android: [VapeGuard.apk](https://raw.githubusercontent.com/Legion005/VAPEGUARD/main/flutter_app/VapeGuard.apk).

Alamat server HTTPS `https://vapeguard.vercel.app` terisi otomatis pada layar login. Akun awal: `admin` / `admin123`.

Setelah login, aplikasi menampilkan ringkasan, pengelolaan produk, riwayat absensi, dan daftar karyawan. Halaman kamera absensi, pemeriksaan produk dengan nomor seri, dan pendaftaran wajah menggunakan halaman web yang sama agar template wajah tetap kompatibel.

Kamera browser hanya berfungsi jika URL server menggunakan HTTPS dengan sertifikat yang valid. HTTP lokal tetap dapat dipakai untuk fitur selain kamera.

Pastikan versi backend terbaru sudah di-deploy ke proyek Vercel tersebut sebelum menggunakan fitur dashboard dan kamera.

APK ini ditandatangani dengan debug key dan ditujukan untuk pemasangan langsung, bukan publikasi di Play Store.
