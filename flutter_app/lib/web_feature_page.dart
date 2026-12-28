import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

class WebFeaturePage extends StatefulWidget {
  const WebFeaturePage({
    required this.title,
    required this.pageUri,
    required this.serverUri,
    required this.sessionCookie,
    this.embedded = false,
    super.key,
  });

  final String title;
  final Uri pageUri;
  final Uri serverUri;
  final String sessionCookie;
  final bool embedded;

  @override
  State<WebFeaturePage> createState() => _WebFeaturePageState();
}

class _WebFeaturePageState extends State<WebFeaturePage> {
  final _cookieManager = WebViewCookieManager();
  late final WebViewController _controller;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController(
      onPermissionRequest: (request) {
        if (request.types.length == 1 &&
            request.types.contains(WebViewPermissionResourceType.camera)) {
          unawaited(request.grant());
        } else {
          unawaited(request.deny());
        }
      },
    );
    unawaited(_loadPage());
  }

  Future<void> _loadPage() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
          onNavigationRequest: (request) {
            final destination = Uri.tryParse(request.url);
            return destination != null &&
                    destination.origin == widget.serverUri.origin
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
        ),
      );

      for (final rawCookie in widget.sessionCookie.split(';')) {
        final separator = rawCookie.indexOf('=');
        if (separator <= 0) continue;
        final name = rawCookie.substring(0, separator).trim();
        final value = rawCookie.substring(separator + 1).trim();
        if (name.isEmpty || value.isEmpty) continue;
        await _cookieManager.setCookie(
          WebViewCookie(
            name: name,
            value: value,
            domain: widget.serverUri.host,
          ),
        );
      }
      await _controller.loadRequest(widget.pageUri);
    } on PlatformException {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Halaman web tidak dapat dibuka. Periksa koneksi server.';
        });
      }
    }
  }

  Widget _buildContent() {
    return Column(
      children: [
        if (widget.serverUri.scheme != 'https')
          MaterialBanner(
            content: const Text(
              'Kamera wajah memerlukan URL HTTPS. Cek produk dengan nomor seri tetap dapat digunakan melalui HTTP.',
            ),
            leading: const Icon(Icons.warning_amber_rounded),
            actions: const [SizedBox.shrink()],
          ),
        if (_error != null)
          MaterialBanner(
            content: Text(_error!),
            leading: const Icon(Icons.error_outline_rounded),
            actions: [
              TextButton(onPressed: _loadPage, child: const Text('Coba lagi')),
            ],
          ),
        Expanded(
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (_isLoading)
                const Align(
                  alignment: Alignment.topCenter,
                  child: LinearProgressIndicator(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildContent();
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _buildContent(),
    );
  }
}
