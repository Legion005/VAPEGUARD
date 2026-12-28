import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'web_feature_page.dart';

const _dashboardPanel = Color(0xFF0F1F2E);
const _dashboardMuted = Color(0xFF9BB4C7);
const _dashboardCyan = Color(0xFF67E8F9);

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({
    required this.serverUri,
    required this.sessionCookie,
    required this.username,
    required this.onLogout,
    super.key,
  });

  final Uri serverUri;
  final String sessionCookie;
  final String username;
  final VoidCallback onLogout;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  late final _AdminApi _api = _AdminApi(widget.serverUri, widget.sessionCookie);
  List<_Product> _products = const [];
  List<_Employee> _employees = const [];
  List<_AttendanceLog> _logs = const [];
  int _selectedIndex = 0;
  bool _isLoading = true;
  String? _error;
  bool _exitDialogOpen = false;

  static const _pageTitles = [
    'Ringkasan',
    'Cek Produk & Absensi',
    'Kelola Produk',
    'Riwayat Absensi',
    'Data Karyawan',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final productsFuture = _api.getProducts();
      final employeesFuture = _api.getEmployees();
      final logsFuture = _api.getAttendanceLogs();
      final products = await productsFuture;
      final employees = await employeesFuture;
      final logs = await logsFuture;
      if (!mounted) return;
      setState(() {
        _products = products;
        _employees = employees;
        _logs = logs;
      });
    } on AdminApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on TimeoutException {
      if (mounted) setState(() => _error = 'Koneksi ke server terlalu lama.');
    } on SocketException {
      if (mounted) setState(() => _error = 'Tidak dapat terhubung ke server.');
    } on HttpException {
      if (mounted) {
        setState(
          () => _error = 'Terjadi masalah saat memuat data dari server.',
        );
      }
    } on FormatException {
      if (mounted) {
        setState(
          () => _error = 'Server mengirim format data yang tidak valid.',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _OverviewPage(
        username: widget.username,
        products: _products,
        employees: _employees,
        logs: _logs,
        onOpenPage: (index) => setState(() => _selectedIndex = index),
        onOpenFaceEnrollment: _openFaceEnrollment,
      ),
      _CameraAndProductPage(
        serverUri: widget.serverUri,
        sessionCookie: widget.sessionCookie,
      ),
      _ProductsPage(api: _api, products: _products, onRefresh: _refresh),
      _AttendancePage(logs: _logs),
      _EmployeesPage(employees: _employees, onEnrollFace: _openFaceEnrollment),
    ];

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmExit());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_pageTitles[_selectedIndex]),
          actions: [
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: _isLoading ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Keluar',
              onPressed: _logout,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        body:
            _isLoading &&
                _products.isEmpty &&
                _employees.isEmpty &&
                _logs.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? _LoadError(message: _error!, onRetry: _refresh)
            : IndexedStack(index: _selectedIndex, children: pages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: (index) =>
              setState(() => _selectedIndex = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded),
              label: 'Ringkasan',
            ),
            NavigationDestination(
              icon: Icon(Icons.camera_alt_outlined),
              selectedIcon: Icon(Icons.camera_alt_rounded),
              label: 'Kamera',
            ),
            NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: 'Produk',
            ),
            NavigationDestination(
              icon: Icon(Icons.fact_check_outlined),
              selectedIcon: Icon(Icons.fact_check_rounded),
              label: 'Absensi',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline_rounded),
              selectedIcon: Icon(Icons.people_rounded),
              label: 'Karyawan',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFaceEnrollment() =>
      _openWebFeature(title: 'Pendaftaran Wajah', path: '/admin');

  Future<void> _openWebFeature({required String title, required String path}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebFeaturePage(
          title: title,
          pageUri: widget.serverUri.resolve(path),
          serverUri: widget.serverUri,
          sessionCookie: widget.sessionCookie,
        ),
      ),
    );
  }

  Future<void> _confirmExit() async {
    if (_exitDialogOpen) return;
    _exitDialogOpen = true;
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari aplikasi?'),
        content: const Text(
          'Aplikasi akan ditutup, bukan kembali ke halaman login.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Tetap di sini'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    _exitDialogOpen = false;
    if (shouldExit == true) await SystemNavigator.pop();
  }

  Future<void> _logout() async {
    await WebViewCookieManager().clearCookies();
    if (mounted) widget.onLogout();
  }
}

class _OverviewPage extends StatelessWidget {
  const _OverviewPage({
    required this.username,
    required this.products,
    required this.employees,
    required this.logs,
    required this.onOpenPage,
    required this.onOpenFaceEnrollment,
  });

  final String username;
  final List<_Product> products;
  final List<_Employee> employees;
  final List<_AttendanceLog> logs;
  final ValueChanged<int> onOpenPage;
  final VoidCallback onOpenFaceEnrollment;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Halo, $username',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          'Berikut ringkasan aktivitas VapeGuard.',
          style: TextStyle(color: _dashboardMuted),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _SummaryCard(
              label: 'Produk terdaftar',
              value: '${products.length}',
              icon: Icons.inventory_2_outlined,
              onTap: () => onOpenPage(2),
            ),
            _SummaryCard(
              label: 'Karyawan',
              value: '${employees.length}',
              icon: Icons.people_outline_rounded,
              onTap: () => onOpenPage(4),
            ),
            _SummaryCard(
              label: 'Catatan absensi',
              value: '${logs.length}',
              icon: Icons.fact_check_outlined,
              onTap: () => onOpenPage(3),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          color: _dashboardPanel,
          child: ListTile(
            leading: const Icon(
              Icons.camera_alt_rounded,
              color: _dashboardCyan,
            ),
            title: const Text('Cek produk dan absensi wajah'),
            subtitle: const Text(
              'Buka kamera untuk absensi atau periksa nomor seri produk.',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => onOpenPage(1),
          ),
        ),
        Card(
          color: _dashboardPanel,
          child: ListTile(
            leading: const Icon(
              Icons.face_retouching_natural_rounded,
              color: _dashboardCyan,
            ),
            title: const Text('Daftarkan wajah karyawan'),
            subtitle: const Text('Buka kamera pendaftaran wajah.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: onOpenFaceEnrollment,
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                'Absensi terbaru',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: () => onOpenPage(2),
              child: const Text('Lihat semua'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (logs.isEmpty)
          const _EmptyState(message: 'Belum ada catatan absensi.')
        else
          ...logs.take(5).map((log) => _AttendanceTile(log: log)),
      ],
    );
  }
}

class _CameraAndProductPage extends StatelessWidget {
  const _CameraAndProductPage({
    required this.serverUri,
    required this.sessionCookie,
  });

  final Uri serverUri;
  final String sessionCookie;

  @override
  Widget build(BuildContext context) {
    return WebFeaturePage(
      title: 'Cek Produk & Absensi',
      pageUri: serverUri.resolve('/'),
      serverUri: serverUri,
      sessionCookie: sessionCookie,
      embedded: true,
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: (MediaQuery.sizeOf(context).width - 44) / 2,
      child: Card(
        color: _dashboardPanel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: _dashboardCyan),
                const SizedBox(height: 14),
                Text(
                  value,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(label, style: const TextStyle(color: _dashboardMuted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductsPage extends StatefulWidget {
  const _ProductsPage({
    required this.api,
    required this.products,
    required this.onRefresh,
  });

  final _AdminApi api;
  final List<_Product> products;
  final Future<void> Function() onRefresh;

  @override
  State<_ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<_ProductsPage> {
  final _formKey = GlobalKey<FormState>();
  final _serialController = TextEditingController();
  final _nameController = TextEditingController();
  final _batchController = TextEditingController();
  final _manufacturerController = TextEditingController();
  bool _isSaving = false;

  @override
  void dispose() {
    _serialController.dispose();
    _nameController.dispose();
    _batchController.dispose();
    _manufacturerController.dispose();
    super.dispose();
  }

  Future<void> _saveProduct() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    try {
      final message = await widget.api.addProduct(
        serial: _serialController.text,
        name: _nameController.text,
        batch: _batchController.text,
        manufacturer: _manufacturerController.text,
      );
      _serialController.clear();
      _nameController.clear();
      _batchController.clear();
      _manufacturerController.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await widget.onRefresh();
    } on AdminApiException catch (error) {
      _showError(error.message);
    } on TimeoutException {
      _showError('Koneksi ke server terlalu lama.');
    } on SocketException {
      _showError('Tidak dapat terhubung ke server.');
    } on HttpException {
      _showError('Terjadi masalah saat menyimpan produk.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  String? _requiredField(String? value) =>
      value == null || value.trim().isEmpty ? 'Wajib diisi.' : null;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: _dashboardPanel,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Tambah Produk Baru',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _serialController,
                    decoration: const InputDecoration(labelText: 'Nomor seri'),
                    validator: _requiredField,
                    textCapitalization: TextCapitalization.characters,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: 'Nama produk'),
                    validator: _requiredField,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _batchController,
                    decoration: const InputDecoration(labelText: 'Batch'),
                    validator: _requiredField,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _manufacturerController,
                    decoration: const InputDecoration(labelText: 'Produsen'),
                    validator: _requiredField,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _isSaving ? null : _saveProduct,
                    icon: _isSaving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_rounded),
                    label: const Text('Simpan Produk'),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Semua Produk (${widget.products.length})',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        if (widget.products.isEmpty)
          const _EmptyState(message: 'Belum ada produk terdaftar.')
        else
          ...widget.products.map(
            (product) => Card(
              color: _dashboardPanel,
              child: ListTile(
                leading: const Icon(
                  Icons.inventory_2_outlined,
                  color: _dashboardCyan,
                ),
                title: Text(product.name),
                subtitle: Text(
                  '${product.serial}\nBatch ${product.batch} · ${product.manufacturer}',
                ),
                isThreeLine: true,
              ),
            ),
          ),
      ],
    );
  }
}

class _AttendancePage extends StatelessWidget {
  const _AttendancePage({required this.logs});

  final List<_AttendanceLog> logs;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Riwayat Absensi (${logs.length})',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        if (logs.isEmpty)
          const _EmptyState(message: 'Belum ada catatan absensi.')
        else
          ...logs.map((log) => _AttendanceTile(log: log)),
      ],
    );
  }
}

class _AttendanceTile extends StatelessWidget {
  const _AttendanceTile({required this.log});

  final _AttendanceLog log;

  @override
  Widget build(BuildContext context) {
    final isCheckIn = log.action == 'check_in';
    final color = isCheckIn ? const Color(0xFF34D399) : _dashboardCyan;
    return Card(
      color: _dashboardPanel,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.14),
          child: Icon(
            isCheckIn ? Icons.login_rounded : Icons.logout_rounded,
            color: color,
          ),
        ),
        title: Text(log.employeeName),
        subtitle: Text('${log.employeeId} · ${_formatDate(log.createdAt)}'),
        trailing: Text(
          isCheckIn ? 'Masuk' : 'Pulang',
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _EmployeesPage extends StatelessWidget {
  const _EmployeesPage({required this.employees, required this.onEnrollFace});

  final List<_Employee> employees;
  final VoidCallback onEnrollFace;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: _dashboardPanel,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, color: _dashboardCyan),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Pendaftaran wajah menggunakan kamera dan model yang sama dengan panel web.',
                        style: TextStyle(color: _dashboardMuted, height: 1.4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onEnrollFace,
                    icon: const Icon(Icons.camera_alt_rounded),
                    label: const Text('Buka Kamera Pendaftaran'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Karyawan Terdaftar (${employees.length})',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        if (employees.isEmpty)
          const _EmptyState(message: 'Belum ada karyawan terdaftar.')
        else
          ...employees.map(
            (employee) => Card(
              color: _dashboardPanel,
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.person_outline_rounded),
                ),
                title: Text(employee.name),
                subtitle: Text('ID: ${employee.id}'),
              ),
            ),
          ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: _dashboardPanel,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _dashboardMuted),
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 42),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Coba lagi'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Product {
  const _Product({
    required this.serial,
    required this.name,
    required this.batch,
    required this.manufacturer,
  });

  final String serial;
  final String name;
  final String batch;
  final String manufacturer;

  factory _Product.fromJson(Map<String, dynamic> json) => _Product(
    serial: _requiredString(json, 'serial'),
    name: _requiredString(json, 'name'),
    batch: _requiredString(json, 'batch'),
    manufacturer: _requiredString(json, 'manufacturer'),
  );
}

class _Employee {
  const _Employee({required this.id, required this.name});

  final String id;
  final String name;

  factory _Employee.fromJson(Map<String, dynamic> json) => _Employee(
    id: _requiredString(json, 'employee_id'),
    name: _requiredString(json, 'employee_name'),
  );
}

class _AttendanceLog {
  const _AttendanceLog({
    required this.employeeId,
    required this.employeeName,
    required this.action,
    required this.createdAt,
  });

  final String employeeId;
  final String employeeName;
  final String action;
  final String createdAt;

  factory _AttendanceLog.fromJson(Map<String, dynamic> json) => _AttendanceLog(
    employeeId: _requiredString(json, 'employee_id'),
    employeeName: _requiredString(json, 'employee_name'),
    action: _requiredString(json, 'action'),
    createdAt: _requiredString(json, 'created_at'),
  );
}

class _AdminApi {
  const _AdminApi(this.serverUri, this.sessionCookie);

  final Uri serverUri;
  final String sessionCookie;

  Future<List<_Product>> getProducts() async {
    final response = await _request('GET', '/api/products');
    return _parseList(response, 'products', _Product.fromJson);
  }

  Future<List<_Employee>> getEmployees() async {
    final response = await _request('GET', '/api/admin/employees');
    return _parseList(response, 'employees', _Employee.fromJson);
  }

  Future<List<_AttendanceLog>> getAttendanceLogs() async {
    final response = await _request('GET', '/api/admin/logs');
    return _parseList(response, 'logs', _AttendanceLog.fromJson);
  }

  Future<String> addProduct({
    required String serial,
    required String name,
    required String batch,
    required String manufacturer,
  }) async {
    final response = await _request(
      'POST',
      '/api/admin/products',
      payload: {
        'serial': serial.trim(),
        'name': name.trim(),
        'batch': batch.trim(),
        'manufacturer': manufacturer.trim(),
      },
    );
    final message = response['message'];
    if (message is! String) {
      throw const FormatException('Respons server tidak berisi pesan.');
    }
    return message;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? payload,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = method == 'POST'
          ? await client.postUrl(serverUri.resolve(path))
          : await client.getUrl(serverUri.resolve(path));
      request.headers.set(HttpHeaders.cookieHeader, sessionCookie);
      if (payload != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(payload));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await utf8.decoder.bind(response).join();
      Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException {
        throw const FormatException(
          'Server mengirim respons yang tidak valid.',
        );
      }
      if (decoded is! Map) {
        throw const FormatException(
          'Server mengirim format data yang tidak valid.',
        );
      }
      final data = Map<String, dynamic>.from(decoded);
      if (response.statusCode < HttpStatus.ok ||
          response.statusCode >= HttpStatus.multipleChoices) {
        final message = data['message'];
        throw AdminApiException(
          message is String ? message : 'Server menolak permintaan.',
        );
      }
      return data;
    } finally {
      client.close(force: true);
    }
  }
}

List<T> _parseList<T>(
  Map<String, dynamic> response,
  String key,
  T Function(Map<String, dynamic>) parse,
) {
  final records = response[key];
  if (records is! List) {
    throw FormatException('Data $key dari server tidak valid.');
  }
  return records
      .map((record) {
        if (record is! Map) {
          throw FormatException('Data $key dari server tidak valid.');
        }
        return parse(Map<String, dynamic>.from(record));
      })
      .toList(growable: false);
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Kolom $key dari server tidak valid.');
  }
  return value;
}

String _formatDate(String value) {
  final date = DateTime.tryParse(value)?.toLocal();
  if (date == null) return value;
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '$day/$month/${date.year} $hour:$minute';
}

class AdminApiException implements Exception {
  const AdminApiException(this.message);

  final String message;
}
