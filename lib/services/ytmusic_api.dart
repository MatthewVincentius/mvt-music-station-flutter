import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../models/track.dart';
import 'cookie_service.dart';

class ResolvedStream {
  final Uri url;
  final Map<String, String> headers;
  const ResolvedStream(this.url, this.headers);
}

class YtMusicApi {
  static const String _origin = 'https://music.youtube.com';
  static const String _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

  static Map<String, String> parseCookies(String raw) {
    final map = <String, String>{};
    if (raw.trim().isEmpty) return map;
    final lines = raw.split(RegExp(r'\r?\n'));
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (t.contains('\t')) {
        if (t.startsWith('#') && !t.startsWith('#HttpOnly_')) continue;
        final parts = t.split('\t');
        if (parts.length >= 7) {
          final name = parts[5].trim();
          final val = parts[6].trim();
          if (name.isNotEmpty) map[name] = val;
        }
      } else {
        for (final pair in t.split(';')) {
          final idx = pair.indexOf('=');
          if (idx > 0) {
            final name = pair.substring(0, idx).trim();
            final val = pair.substring(idx + 1).trim();
            if (name.isNotEmpty) map[name] = val;
          }
        }
      }
    }
    return map;
  }

  static Future<Map<String, String>> _buildAuthHeaders() async {
    final raw = await CookieService.getYtCookies();
    final cookies = parseCookies(raw);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': _webUa,
      'Origin': _origin,
      'Referer': '$_origin/',
      'X-YouTube-Client-Name': '67',
      'X-YouTube-Client-Version': '1.20250115.01.00',
    };
    if (cookies.isNotEmpty) {
      headers['Cookie'] = cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
      final sapisid = cookies['SAPISID'] ?? cookies['__Secure-3PAPISID'] ?? cookies['__Secure-1PAPISID'];
      if (sapisid != null && sapisid.isNotEmpty) {
        final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final hash = sha1.convert(utf8.encode('$ts $sapisid $_origin')).toString();
        headers['Authorization'] = 'SAPISIDHASH ${ts}_$hash';
        headers['X-Origin'] = _origin;
      }
    }
    return headers;
  }

  static Map<String, dynamic> _webRemixContext() => {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.20250115.01.00',
          'hl': 'id',
          'gl': 'ID',
        },
      };

  static Future<List<TrackItem>> fetchHomeFeed() async {
    final headers = await _buildAuthHeaders();
    final res = await http.post(
      Uri.parse('$_origin/youtubei/v1/browse?prettyPrint=false'),
      headers: headers,
      body: jsonEncode({
        'context': _webRemixContext(),
        'browseId': 'FEmusic_home',
      }),
    );
    if (res.statusCode != 200) {
      throw Exception('YTMusic home HTTP ${res.statusCode}');
    }
    final data = jsonDecode(res.body);
    final seen = <String>{};
    final out = <TrackItem>[];
    _collectTracks(data, seen, out);
    return out.take(30).toList();
  }

  static Future<List<TrackItem>> searchMusic(String query) async {
    final headers = await _buildAuthHeaders();
    final res = await http.post(
      Uri.parse('$_origin/youtubei/v1/search?prettyPrint=false'),
      headers: headers,
      body: jsonEncode({
        'context': _webRemixContext(),
        'query': query,
      }),
    );
    if (res.statusCode != 200) {
      throw Exception('YTMusic search HTTP ${res.statusCode}');
    }
    final data = jsonDecode(res.body);
    final seen = <String>{};
    final out = <TrackItem>[];
    _collectTracks(data, seen, out);
    return out.take(24).toList();
  }

  static void _collectTracks(dynamic node, Set<String> seen, List<TrackItem> out) {
    if (out.length >= 40 || node == null) return;
    if (node is Map) {
      final resp = node['musicResponsiveListItemRenderer'];
      if (resp is Map) {
        final t = _parseResponsiveItem(resp);
        if (t != null && seen.add(t.youtubeId)) out.add(t);
      }
      final twoRow = node['musicTwoRowItemRenderer'];
      if (twoRow is Map) {
        final t = _parseTwoRowItem(twoRow);
        if (t != null && seen.add(t.youtubeId)) out.add(t);
      }
      for (final v in node.values) {
        _collectTracks(v, seen, out);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectTracks(item, seen, out);
      }
    }
  }

  static String _extractRunsText(dynamic obj) {
    if (obj is Map) {
      final runs = obj['runs'];
      if (runs is List) {
        return runs.map((r) => r is Map ? (r['text']?.toString() ?? '') : '').join('').trim();
      }
      if (obj['simpleText'] != null) return obj['simpleText'].toString().trim();
    }
    return '';
  }

  static String _extractThumb(dynamic renderer) {
    try {
      final thumbs = renderer['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'];
      if (thumbs is List && thumbs.isNotEmpty) {
        final last = thumbs.last;
        if (last is Map && last['url'] != null) return last['url'].toString();
      }
    } catch (_) {}
    return '';
  }

  static TrackItem? _parseResponsiveItem(Map resp) {
    try {
      final vid = resp['playlistItemData']?['videoId']?.toString() ??
          resp['navigationEndpoint']?['watchEndpoint']?['videoId']?.toString() ??
          resp['overlay']?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint']?['videoId']?.toString();
      if (vid == null || vid.isEmpty) return null;
      final cols = resp['flexColumns'];
      String title = '';
      String artist = 'YouTube Music';
      if (cols is List && cols.isNotEmpty) {
        title = _extractRunsText(cols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']);
        if (cols.length > 1) {
          final sub = _extractRunsText(cols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']);
          if (sub.isNotEmpty) artist = sub.split('•').first.trim();
        }
      }
      if (title.isEmpty) return null;
      return TrackItem(
        trackKey: 'yt:$vid',
        source: 'youtube',
        youtubeId: vid,
        title: title,
        artist: artist,
        durationSec: 0,
        thumbnail: _extractThumb(resp).isNotEmpty
            ? _extractThumb(resp)
            : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
      );
    } catch (_) {
      return null;
    }
  }

  static TrackItem? _parseTwoRowItem(Map item) {
    try {
      final vid = item['navigationEndpoint']?['watchEndpoint']?['videoId']?.toString();
      if (vid == null || vid.isEmpty) return null;
      final title = _extractRunsText(item['title']);
      if (title.isEmpty) return null;
      final sub = _extractRunsText(item['subtitle']);
      final artist = sub.isNotEmpty ? sub.split('•').first.trim() : 'YouTube Music';
      return TrackItem(
        trackKey: 'yt:$vid',
        source: 'youtube',
        youtubeId: vid,
        title: title,
        artist: artist,
        durationSec: 0,
        thumbnail: _extractThumb(item).isNotEmpty
            ? _extractThumb(item)
            : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<ResolvedStream?> resolveAudioStream(String videoId) async {
    final raw = await CookieService.getYtCookies();
    final cookies = parseCookies(raw);
    final cookieHeader = cookies.isNotEmpty
        ? cookies.entries.map((e) => '${e.key}=${e.value}').join('; ')
        : null;

    final clients = <Map<String, dynamic>>[
      {
        'url': 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        'ua': 'com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; eureka-user Build/SQ3A.220605.009.A1) gzip',
        'client': {
          'clientName': 'ANDROID_VR',
          'clientVersion': '1.61.48',
          'androidSdkVersion': 32,
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': false,
      },
      {
        'url': 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        'ua': 'com.google.ios.youtube/19.29.1 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)',
        'client': {
          'clientName': 'IOS',
          'clientVersion': '19.29.1',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '17.5.1.21F90',
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': false,
      },
      {
        'url': 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        'ua': 'com.google.android.youtube/19.35.36 (Linux; U; Android 14; en_US) gzip',
        'client': {
          'clientName': 'ANDROID',
          'clientVersion': '19.35.36',
          'androidSdkVersion': 34,
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': true,
      },
    ];

    for (final c in clients) {
      try {
        final ua = c['ua'] as String;
        final headers = <String, String>{
          'Content-Type': 'application/json',
          'User-Agent': ua,
        };
        if (c['useCookie'] == true && cookieHeader != null) {
          headers['Cookie'] = cookieHeader;
        }
        final res = await http.post(
          Uri.parse(c['url'] as String),
          headers: headers,
          body: jsonEncode({
            'videoId': videoId,
            'context': {'client': c['client']},
            'contentCheckOk': true,
            'racyCheckOk': true,
          }),
        );
        if (res.statusCode != 200) continue;
        final data = jsonDecode(res.body);
        final sd = data['streamingData'];
        if (sd is! Map) continue;

        final candidates = [];
        if (sd['adaptiveFormats'] is List) {
          for (final f in sd['adaptiveFormats'] as List) {
            if (f is Map && f['url'] != null) {
              final mime = (f['mimeType'] ?? '').toString();
              if (mime.startsWith('audio/')) candidates.add(f);
            }
          }
        }
        candidates.sort((a, b) {
          final am = (a['mimeType'] ?? '').toString().contains('mp4') ? 1 : 0;
          final bm = (b['mimeType'] ?? '').toString().contains('mp4') ? 1 : 0;
          if (am != bm) return bm.compareTo(am);
          final ab = (a['bitrate'] is num) ? (a['bitrate'] as num).toInt() : 0;
          final bb = (b['bitrate'] is num) ? (b['bitrate'] as num).toInt() : 0;
          return bb.compareTo(ab);
        });

        // Also allow muxed mp4 fallback if no adaptive audio
        if (candidates.isEmpty && sd['formats'] is List) {
          for (final f in sd['formats'] as List) {
            if (f is Map && f['url'] != null) candidates.add(f);
          }
        }

        for (final f in candidates.take(4)) {
          final uri = Uri.tryParse(f['url'].toString());
          if (uri == null) continue;
          final playHeaders = <String, String>{'User-Agent': ua};
          if (c['useCookie'] == true && cookieHeader != null) {
            playHeaders['Cookie'] = cookieHeader;
          }
          try {
            final probe = await http
                .get(uri, headers: {...playHeaders, 'Range': 'bytes=0-1'})
                .timeout(const Duration(seconds: 5));
            if (probe.statusCode == 200 || probe.statusCode == 206) {
              return ResolvedStream(uri, playHeaders);
            }
          } catch (_) {}
        }
      } catch (_) {}
    }
    return null;
  }
}