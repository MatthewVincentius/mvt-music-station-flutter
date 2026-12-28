import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'db_service.dart';

class CookieService {
  static const String _ytKey = 'YT_COOKIES_RAW';
  static const String _spKey = 'SP_COOKIES_RAW';
  static const MethodChannel _cookieChannel = MethodChannel('com.mvt.musicstation/cookies');

  static const List<String> ytDomains = [
    'https://accounts.google.com',
    'https://www.youtube.com',
    'https://music.youtube.com',
  ];

  static const List<String> spDomains = [
    'https://www.spotify.com',
    'https://accounts.spotify.com',
    'https://open.spotify.com',
  ];

  static Future<String> getYtCookies() => DbService.getSetting(_ytKey);
  static Future<String> getSpCookies() => DbService.getSetting(_spKey);

  static Future<bool> hasYtCookies() async {
    final c = await getYtCookies();
    return c.contains('SAPISID') || c.contains('SID=') || c.contains('__Secure-1PSID');
  }

  static Future<bool> hasSpCookies() async {
    final c = await getSpCookies();
    return c.contains('sp_dc');
  }

  static bool hasAuthCookieHeader(String cookieHeader, {required bool isSpotify}) {
    if (cookieHeader.isEmpty) return false;
    final parts = cookieHeader.split(';');
    for (final part in parts) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final name = part.substring(0, eq).trim();
      final val = part.substring(eq + 1).trim();
      if (val.isEmpty) continue;
      if (isSpotify) {
        if (name == 'sp_dc') return true;
      } else {
        if (name == 'SAPISID') return true;
      }
    }
    return false;
  }

  static Future<String> getNativeWebViewCookies({required bool isSpotify}) async {
    if (!Platform.isAndroid) return '';
    try {
      final urls = isSpotify ? spDomains : ytDomains;
      final res = await _cookieChannel.invokeMethod<String>(
        'getCookies',
        {'urls': urls},
      );
      return (res ?? '').trim();
    } catch (_) {
      return '';
    }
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
  Timer? _pollTimer;
  bool _saving = false;
  bool _autoClosed = false;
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
          onUrlChange: (_) => _checkAutoLogin(),
          onPageFinished: (_) => _checkAutoLogin(),
        ),
      )
      ..loadRequest(Uri.parse(widget.targetUrl));

    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 1200),
      (_) => _checkAutoLogin(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  String _cleanJsCookieResult(Object? raw) {
    var s = (raw ?? '').toString().trim();
    if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
      s = s.substring(1, s.length - 1);
    }
    return s.replaceAll(r'\"', '"').replaceAll('"', '').trim();
  }

  Future<String> _readCookies({bool allowJsFallback = true}) async {
    if (Platform.isAndroid) {
      final nativeHeader = await CookieService.getNativeWebViewCookies(
        isSpotify: widget.isSpotify,
      );
      if (nativeHeader.isNotEmpty) return nativeHeader;
    }
    if (!allowJsFallback) return '';
    try {
      final raw = await _controller.runJavaScriptReturningResult('document.cookie');
      return _cleanJsCookieResult(raw);
    } catch (_) {
      return '';
    }
  }

  Future<void> _checkAutoLogin() async {
    if (_saving || _autoClosed || !mounted) return;
    // On Android, poll native CookieManager (includes HttpOnly) without running JS every second.
    // On iOS, fall back to document.cookie.
    final header = await _readCookies(allowJsFallback: !Platform.isAndroid);
    if (!CookieService.hasAuthCookieHeader(header, isSpotify: widget.isSpotify)) {
      return;
    }
    await _saveAndClose(header);
  }

  Future<void> _saveAndClose(String cookieHeader) async {
    if (_saving || _autoClosed) return;
    _autoClosed = true;
    _pollTimer?.cancel();
    if (mounted) setState(() => _saving = true);
    try {
      await CookieService.saveWebViewCookies(
        isSpotify: widget.isSpotify,
        cookieHeader: cookieHeader,
      );
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _captureCookies() async {
    if (_saving || _autoClosed) return;
    setState(() => _saving = true);
    try {
      final header = await _readCookies(allowJsFallback: true);
      await CookieService.saveWebViewCookies(
        isSpotify: widget.isSpotify,
        cookieHeader: header,
      );
      if (mounted) {
        _autoClosed = true;
        _pollTimer?.cancel();
        Navigator.of(context).pop(true);
      }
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
