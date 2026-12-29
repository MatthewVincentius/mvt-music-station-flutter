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
  static const String _ytManualLogoutKey = 'YT_MANUAL_LOGOUT';
  static const String _spManualLogoutKey = 'SP_MANUAL_LOGOUT';
  static const MethodChannel _cookieChannel = MethodChannel('com.mvt.musicstation/cookies');

  static const List<String> ytDomains = [
    'https://www.youtube.com',
    'https://music.youtube.com',
  ];

  static const List<String> spDomains = [
    'https://www.spotify.com',
    'https://accounts.spotify.com',
    'https://open.spotify.com',
  ];

  static bool _hasYtTokens(String c) {
    final hasSapisid = c.contains('SAPISID') ||
        c.contains('__Secure-1PAPISID') ||
        c.contains('__Secure-3PAPISID');
    final hasSid = c.contains('__Secure-1PSID') ||
        c.contains('__Secure-3PSID') ||
        c.contains('SID=');
    return hasSapisid && hasSid;
  }

  static Future<String> syncFromNativeWebViewIfNeeded({required bool isSpotify}) async {
    final key = isSpotify ? _spKey : _ytKey;
    final logoutKey = isSpotify ? _spManualLogoutKey : _ytManualLogoutKey;
    final existing = await DbService.getSetting(key);
    final validExisting = isSpotify ? existing.contains('sp_dc') : _hasYtTokens(existing);
    if (validExisting) return existing;

    final manualLogout = await DbService.getSetting(logoutKey, '0');
    if (manualLogout == '1' || !Platform.isAndroid) return existing;

    final nativeHeader = await getNativeWebViewCookies(isSpotify: isSpotify);
    if (nativeHeader.isNotEmpty && hasAuthCookieHeader(nativeHeader, isSpotify: isSpotify)) {
      await DbService.setSetting(key, nativeHeader);
      return nativeHeader;
    }
    return existing;
  }

  static Future<String> getYtCookies() => syncFromNativeWebViewIfNeeded(isSpotify: false);
  static Future<String> getSpCookies() => syncFromNativeWebViewIfNeeded(isSpotify: true);

  static Future<bool> hasYtCookies() async {
    final c = await getYtCookies();
    return _hasYtTokens(c);
  }

  static Future<bool> hasSpCookies() async {
    final c = await getSpCookies();
    return c.contains('sp_dc');
  }

  static Map<String, String> _parseHeaderMap(String cookieHeader) {
    final map = <String, String>{};
    if (cookieHeader.isEmpty) return map;
    for (final part in cookieHeader.split(';')) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final name = part.substring(0, eq).trim();
      final val = part.substring(eq + 1).trim();
      if (name.isNotEmpty && val.isNotEmpty) {
        map[name] = val;
      }
    }
    return map;
  }

  static bool hasAuthCookieHeader(String cookieHeader, {required bool isSpotify}) {
    final map = _parseHeaderMap(cookieHeader);
    if (isSpotify) {
      return map.containsKey('sp_dc');
    }
    final hasSapisid = map.containsKey('SAPISID') ||
        map.containsKey('__Secure-3PAPISID') ||
        map.containsKey('__Secure-1PAPISID');
    final hasSid = map.containsKey('__Secure-1PSID') ||
        map.containsKey('__Secure-3PSID') ||
        map.containsKey('SID');
    final hasLoginInfo = map.containsKey('LOGIN_INFO');
    return hasSapisid && hasSid && hasLoginInfo;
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

  static Future<void> flushNativeWebViewCookies() async {
    if (!Platform.isAndroid) return;
    try {
      await _cookieChannel.invokeMethod<void>('flushCookies');
    } catch (_) {}
  }

  static Future<String?> importCookiesFile({required bool isSpotify}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (result == null || result.files.single.path == null) return null;
    final content = await File(result.files.single.path!).readAsString();
    await DbService.setSetting(isSpotify ? _spKey : _ytKey, content);
    await DbService.setSetting(isSpotify ? _spManualLogoutKey : _ytManualLogoutKey, '0');
    return result.files.single.name;
  }

  static Future<void> saveWebViewCookies({required bool isSpotify, required String cookieHeader}) async {
    await DbService.setSetting(isSpotify ? _spKey : _ytKey, cookieHeader);
    await DbService.setSetting(isSpotify ? _spManualLogoutKey : _ytManualLogoutKey, '0');
    await flushNativeWebViewCookies();
  }

  static Future<void> clearCookies({required bool isSpotify}) async {
    await DbService.setSetting(isSpotify ? _spKey : _ytKey, '');
    await DbService.setSetting(isSpotify ? _spManualLogoutKey : _ytManualLogoutKey, '1');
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
  String _currentUrl = '';

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.targetUrl;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onUrlChange: (change) {
            if (change.url != null) _currentUrl = change.url!;
            _checkAutoLogin();
          },
          onPageFinished: (url) {
            _currentUrl = url;
            _checkAutoLogin();
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.targetUrl));

    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => _checkAutoLogin(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  bool _isReadyUrl() {
    final u = _currentUrl.toLowerCase();
    if (widget.isSpotify) {
      return !u.contains('/login') && !u.contains('/authorize');
    }
    // Never auto-close while still on Google sign-in / redirect pages;
    // wait until WebView lands back on music.youtube.com so LOGIN_INFO & SIDCC are flushed.
    return u.contains('music.youtube.com') &&
        !u.contains('accounts.google.com') &&
        !u.contains('accounts.youtube.com');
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
    if (!_isReadyUrl()) return;

    final header = await _readCookies(allowJsFallback: !Platform.isAndroid);
    if (!CookieService.hasAuthCookieHeader(header, isSpotify: widget.isSpotify)) {
      return;
    }
    // Wait briefly so trailing Set-Cookie headers (e.g. SIDCC / __Secure-1PSIDCC) flush.
    _autoClosed = true;
    _pollTimer?.cancel();
    if (mounted) setState(() => _saving = true);
    await Future.delayed(const Duration(milliseconds: 900));
    final freshHeader = await _readCookies(allowJsFallback: !Platform.isAndroid);
    final finalHeader = freshHeader.isNotEmpty ? freshHeader : header;
    try {
      await CookieService.saveWebViewCookies(
        isSpotify: widget.isSpotify,
        cookieHeader: finalHeader,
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
