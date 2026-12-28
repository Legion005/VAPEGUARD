import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'admin_dashboard.dart';

const _background = Color(0xFF07111F);
const _panel = Color(0xFF0F1F2E);
const _cyan = Color(0xFF67E8F9);
const _muted = Color(0xFF9BB4C7);
const _permanentRedirectStatusCode = 308;

void main() {
  runApp(const VapeGuardApp());
}

class VapeGuardApp extends StatelessWidget {
  const VapeGuardApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _cyan,
      brightness: Brightness.dark,
    );

    return MaterialApp(
      title: 'VapeGuard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme.copyWith(
          primary: _cyan,
          surface: _panel,
          error: const Color(0xFFF87171),
        ),
        scaffoldBackgroundColor: _background,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xCC09111C),
          labelStyle: const TextStyle(color: _muted),
          hintStyle: TextStyle(color: _muted.withValues(alpha: 0.65)),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0x3367E8F9)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0x3367E8F9)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _cyan, width: 1.5),
          ),
        ),
      ),
      home: const LoginPage(),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _serverController = TextEditingController(
    text: const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'https://vapeguard.vercel.app',
    ),
  );
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _feedback;
  bool _isSuccess = false;

  @override
  void dispose() {
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    final serverUri = Uri.tryParse(_serverController.text.trim());
    if (serverUri == null ||
        !serverUri.hasScheme ||
        !const ['http', 'https'].contains(serverUri.scheme) ||
        serverUri.host.isEmpty ||
        serverUri.userInfo.isNotEmpty) {
      setState(() {
        _feedback = 'Masukkan URL server HTTP atau HTTPS yang valid.';
        _isSuccess = false;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _feedback = null;
    });

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final loginUri = serverUri.resolve('/login');
      final request = await client.postUrl(loginUri);
      request.followRedirects = false;
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'utf-8',
      );
      request.write(
        Uri(
          queryParameters: {
            'username': _usernameController.text.trim(),
            'password': _passwordController.text,
          },
        ).query,
      );

      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final location = response.headers.value(HttpHeaders.locationHeader);
      final cookies = response.cookies;
      await response.drain<void>();

      final isLoginRedirect =
          response.statusCode == HttpStatus.found ||
          response.statusCode == _permanentRedirectStatusCode;
      if (!isLoginRedirect || location == null) {
        _showFeedback(
          response.statusCode == HttpStatus.ok
              ? 'Username atau password salah.'
              : 'Server menolak login (HTTP ${response.statusCode}).',
          success: false,
        );
        return;
      }

      final adminUri = loginUri.resolve(location);
      if (adminUri.origin != loginUri.origin || adminUri.path != '/admin') {
        _showFeedback('Server mengembalikan tujuan login yang tidak valid.');
        return;
      }

      if (cookies.isEmpty) {
        _showFeedback(
          'Server tidak mengirim sesi login. Periksa konfigurasi server.',
        );
        return;
      }

      final adminRequest = await client.getUrl(adminUri);
      adminRequest.headers.set(
        HttpHeaders.cookieHeader,
        cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; '),
      );
      final adminResponse = await adminRequest.close().timeout(
        const Duration(seconds: 20),
      );
      final adminStatus = adminResponse.statusCode;
      await adminResponse.drain<void>();

      if (adminStatus != HttpStatus.ok) {
        _showFeedback('Login belum terverifikasi. Silakan coba lagi.');
        return;
      }

      final sessionCookie = cookies
          .map((cookie) => '${cookie.name}=${cookie.value}')
          .join('; ');
      if (!mounted) return;
      _passwordController.clear();
      _feedback = null;
      final navigator = Navigator.of(context);
      await navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => AdminDashboard(
            serverUri: serverUri,
            sessionCookie: sessionCookie,
            username: _usernameController.text.trim(),
            onLogout: () {
              navigator.pushAndRemoveUntil(
                MaterialPageRoute<void>(builder: (_) => const LoginPage()),
                (_) => false,
              );
            },
          ),
        ),
      );
    } on TimeoutException {
      _showFeedback(
        'Koneksi ke server terlalu lama. Periksa URL dan koneksi Anda.',
      );
    } on SocketException {
      _showFeedback(
        'Tidak dapat terhubung ke server. Periksa URL dan koneksi Anda.',
      );
    } on HandshakeException {
      _showFeedback('Koneksi HTTPS gagal. Periksa sertifikat keamanan server.');
    } on HttpException {
      _showFeedback('Terjadi masalah saat berkomunikasi dengan server.');
    } finally {
      client.close(force: true);
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showFeedback(String message, {bool success = false}) {
    if (!mounted) return;
    setState(() {
      _feedback = message;
      _isSuccess = success;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned(
            top: -100,
            left: -100,
            child: _Glow(color: _cyan.withValues(alpha: 0.12)),
          ),
          Positioned(
            right: -120,
            bottom: -120,
            child: _Glow(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: _buildCard(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: _panel.withValues(alpha: 0.96),
        border: Border.all(color: _cyan.withValues(alpha: 0.14)),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 40,
            offset: const Offset(0, 20),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [_cyan, Color(0xFF8B5CF6)],
                    ),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Text(
                    'V',
                    style: TextStyle(
                      color: Color(0xFF041018),
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ADMIN ACCESS',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 11,
                        letterSpacing: 1.6,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'VapeGuard',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 28),
            const Text(
              'Login Admin',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            const Text(
              'Masuk untuk mengelola produk, mendaftarkan wajah karyawan, dan melihat riwayat absensi.',
              style: TextStyle(color: _muted, height: 1.5),
            ),
            const SizedBox(height: 22),
            if (_feedback != null) ...[
              _FeedbackBanner(message: _feedback!, success: _isSuccess),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: _serverController,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'URL server',
                hintText: 'https://alamat-server-anda',
                prefixIcon: Icon(Icons.link_rounded),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'URL server wajib diisi.'
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _usernameController,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Username',
                hintText: 'admin',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Username wajib diisi.'
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) {
                if (!_isLoading) unawaited(_login());
              },
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: '••••••••',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword
                      ? 'Tampilkan password'
                      : 'Sembunyikan password',
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              validator: (value) => value == null || value.isEmpty
                  ? 'Password wajib diisi.'
                  : null,
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _isLoading ? null : _login,
                style: FilledButton.styleFrom(
                  backgroundColor: _cyan,
                  foregroundColor: const Color(0xFF041018),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: _isLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Color(0xFF041018),
                        ),
                      )
                    : const Text('Masuk'),
              ),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF091522),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _cyan.withValues(alpha: 0.12)),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Default:', style: TextStyle(color: _muted)),
                  Text(
                    'admin / admin123',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Gunakan alamat server HTTPS agar kredensial terlindungi.',
              style: TextStyle(
                color: _muted.withValues(alpha: 0.8),
                fontSize: 12,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({required this.message, required this.success});

  final String message;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final color = success
        ? const Color(0xFF34D399)
        : Theme.of(context).colorScheme.error;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        border: Border.all(color: color.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            success ? Icons.check_circle_outline : Icons.error_outline,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: TextStyle(color: color, height: 1.4)),
          ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 280,
        height: 280,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      ),
    );
  }
}
