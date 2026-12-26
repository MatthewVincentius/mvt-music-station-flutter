import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'db_service.dart';

class CookieService {
  static const String _ytKey = 'YT_COOKIES_RAW';
  static const String _spKey = 'SP_COOKIES_RAW';

  static Future<String> getYtCookies() => DbService.getSetting(_ytKey);
  static Future<String> getSpCookies() => DbService.getSetting(_spKey);

  static Future<bool> hasYtCookies() async {
    final c = await getYtCookies();
    return c.contains('SAPISID') || c.contains('SID=') || c.contains('__Secure-1PSID');
  }

  static Future<bool> hasSpCookies() async {
    final c = await getSpCookies();
    return c.contains('sp_dc') || c.isNotEmpty;
  }

  static Future<String?> importCookiesFile({required bool isSpotify}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (result == null || result.files.single.path == null) return null;
    final content = await File(result.files.single.path!).readAsString();
    await DbService.setSetting(isSpotify ? _spKey : _ytKey, content);
    return result.files.single.name;
  }

  static Future<void> saveWebViewCookies({required bool isSpotify, required String cookieHeader}) async {
    await DbService.setSetting(isSpotify ? _spKey : _ytKey, cookieHeader);
  }

  static Future<void> clearCookies({required bool isSpotify}) async {
    await DbService.setSetting(isSpotify ? _spKey : _ytKey, '');
  }
}

class CookieLoginWebView extends StatefulWidget {
  final String title;
  final String targetUrl;
  final bool isSpotify;

  const CookieLoginWebView({
    super.key,
    required this.title,
    required this.targetUrl,
    required this.isSpotify,
  });

  @override
  State<CookieLoginWebView> createState() => _CookieLoginWebViewState();
}

class _CookieLoginWebViewState extends State<CookieLoginWebView> {
  late final WebViewController _controller;
  bool _saving = false;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.targetUrl));
  }

  Future<void> _captureCookies() async {
    setState(() => _saving = true);
    try {
      final raw = await _controller.runJavaScriptReturningResult('document.cookie');
      final cleaned = raw.toString().replaceAll('"', '');
      await CookieService.saveWebViewCookies(
        isSpotify: widget.isSpotify,
        cookieHeader: cleaned,
      );
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: () => _controller.reload(),
          ),
          TextButton.icon(
            onPressed: _saving ? null : _captureCookies,
            icon: const Icon(Icons.check_circle_outline),
            label: Text(_saving ? '...' : 'Simpan'),
          ),
        ],
        bottom: _progress < 100
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress / 100.0),
              )
            : null,
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}