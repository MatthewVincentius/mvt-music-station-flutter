import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../models/track.dart';
import 'cookie_service.dart';

class HomeShelf {
  final String title;
  final List<TrackItem> tracks;
  const HomeShelf(this.title, this.tracks);
}

class ResolvedStream {
  final Uri url;
  final Map<String, String> headers;
  const ResolvedStream(this.url, this.headers);
}

class StreamResolveResult {
  final ResolvedStream? stream;
  final String diagnostic;
  const StreamResolveResult(this.stream, this.diagnostic);
}

class YtMusicApi {
  static const String _origin = 'https://music.youtube.com';
  static const String _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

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
      'X-YouTube-Client-Version': '1.20260115.01.00',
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
          'clientVersion': '1.20260115.01.00',
          'hl': 'id',
          'gl': 'ID',
        },
      };

  static Future<List<HomeShelf>> fetchHomeShelves() async {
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
    final shelves = <HomeShelf>[];
    _collectShelves(data, shelves);
    if (shelves.isEmpty) {
      final flat = <TrackItem>[];
      _collectTracks(data, <String>{}, flat);
      if (flat.isNotEmpty) {
        shelves.add(HomeShelf('Rekomendasi untuk Anda', flat));
      }
    }
    return shelves;
  }

  static void _collectShelves(dynamic node, List<HomeShelf> out) {
    if (out.length >= 10 || node == null) return;
    if (node is Map) {
      final shelf = node['musicCarouselShelfRenderer'];
      if (shelf is Map) {
        final title = _extractRunsText(
          shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['title'],
        );
        final tracks = <TrackItem>[];
        _collectTracks(shelf['contents'], <String>{}, tracks);
        if (tracks.isNotEmpty) {
          out.add(HomeShelf(title.isNotEmpty ? title : 'Rekomendasi', tracks));
        }
        return;
      }
      for (final v in node.values) {
        _collectShelves(v, out);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectShelves(item, out);
      }
    }
  }

  static Future<List<TrackItem>> fetchHomeFeed() async {
    final shelves = await fetchHomeShelves();
    final seen = <String>{};
    final out = <TrackItem>[];
    for (final s in shelves) {
      for (final t in s.tracks) {
        if (seen.add(t.youtubeId)) out.add(t);
      }
    }
    return out;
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

  static int _parseDurationText(String text) {
    final parts = text.trim().split(':');
    if (parts.isEmpty) return 0;
    int total = 0;
    for (final part in parts) {
      final n = int.tryParse(part.trim());
      if (n == null) return 0;
      total = total * 60 + n;
    }
    return total;
  }

  static void _collectPanelVideos(dynamic node, List<TrackItem> out, Set<String> seen) {
    if (out.length >= 25 || node == null) return;
    if (node is Map) {
      final r = node['playlistPanelVideoRenderer'];
      if (r is Map) {
        final vid = r['videoId']?.toString() ?? '';
        if (vid.isNotEmpty && seen.add(vid)) {
          final title = _extractRunsText(r['title']);
          if (title.isNotEmpty) {
            final rawArtist = _extractRunsText(r['longBylineText']).split('•').first.trim();
            final durStr = _extractRunsText(r['lengthText']);
            final durationSec = _parseDurationText(durStr);
            String thumb = '';
            final thumbs = r['thumbnail']?['thumbnails'];
            if (thumbs is List && thumbs.isNotEmpty) {
              final last = thumbs.last;
              if (last is Map && last['url'] != null) {
                thumb = last['url'].toString();
              }
            }
            out.add(TrackItem(
              trackKey: 'yt:$vid',
              source: 'youtube',
              youtubeId: vid,
              title: title,
              artist: rawArtist.isNotEmpty ? rawArtist : 'YouTube Music',
              durationSec: durationSec,
              thumbnail: thumb.isNotEmpty ? thumb : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
            ));
          }
        }
        return;
      }
      for (final v in node.values) {
        _collectPanelVideos(v, out, seen);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectPanelVideos(item, out, seen);
      }
    }
  }

  static Future<List<TrackItem>> fetchRadioTracks(String videoId) async {
    final vid = videoId.trim();
    if (vid.isEmpty) return [];

    final headers = await _buildAuthHeaders();
    headers['X-Origin'] = _origin;
    if (headers.containsKey('Authorization')) {
      headers['X-Goog-AuthUser'] = '0';
    }

    final res = await http.post(
      Uri.parse('$_origin/youtubei/v1/next?prettyPrint=false'),
      headers: headers,
      body: jsonEncode({
        'videoId': vid,
        'playlistId': 'RDAMVM$vid',
        'isAudioOnly': true,
        'context': _webRemixContext(),
      }),
    );
    if (res.statusCode != 200) {
      throw Exception('YT Music radio API error (${res.statusCode})');
    }
    final data = jsonDecode(res.body);
    final tracks = <TrackItem>[];
    final seen = <String>{vid};
    _collectPanelVideos(data, tracks, seen);
    return tracks;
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
      final thumbs = renderer['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
          renderer['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'];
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
      final thumb = _extractThumb(resp);
      return TrackItem(
        trackKey: 'yt:$vid',
        source: 'youtube',
        youtubeId: vid,
        title: title,
        artist: artist,
        durationSec: 0,
        thumbnail: thumb.isNotEmpty ? thumb : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
      );
    } catch (_) {
      return null;
    }
  }

  static TrackItem? _parseTwoRowItem(Map item) {
    try {
      final vid = item['navigationEndpoint']?['watchEndpoint']?['videoId']?.toString() ??
          item['thumbnailOverlay']?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint']?['videoId']?.toString();
      if (vid == null || vid.isEmpty) return null;
      final title = _extractRunsText(item['title']);
      if (title.isEmpty) return null;
      final sub = _extractRunsText(item['subtitle']);
      final artist = sub.isNotEmpty ? sub.split('•').first.trim() : 'YouTube Music';
      final thumb = _extractThumb(item);
      return TrackItem(
        trackKey: 'yt:$vid',
        source: 'youtube',
        youtubeId: vid,
        title: title,
        artist: artist,
        durationSec: 0,
        thumbnail: thumb.isNotEmpty ? thumb : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg',
      );
    } catch (_) {
      return null;
    }
  }

  static String _randomCpn() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
    final rng = Random();
    return List.generate(16, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  static Future<StreamResolveResult> resolveAudioStream(String videoId) async {
    final raw = await CookieService.getYtCookies();
    final cookies = parseCookies(raw);
    final cookieHeader = cookies.isNotEmpty
        ? cookies.entries.map((e) => '${e.key}=${e.value}').join('; ')
        : null;
    final diag = <String>[];

    final clients = <Map<String, dynamic>>[
      {
        'label': 'VISIONOS',
        'url': 'https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false',
        'clientNameId': '101',
        'ua': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
        'client': {
          'clientName': 'VISIONOS',
          'clientVersion': '1.02',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice14,1',
          'osName': 'visionOS',
          'osVersion': '2.0',
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': false,
      },
      {
        'label': 'IOS21',
        'url': 'https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false',
        'clientNameId': '5',
        'ua': 'com.google.ios.youtube/21.03.2 (iPhone16,2; U; CPU iOS 18_7_2 like Mac OS X;)',
        'client': {
          'clientName': 'IOS',
          'clientVersion': '21.03.2',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.7.2.22H124',
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': false,
      },
      {
        'label': 'IOS20',
        'url': 'https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false',
        'clientNameId': '5',
        'ua': 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        'client': {
          'clientName': 'IOS',
          'clientVersion': '20.10.4',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': false,
      },
      {
        'label': 'VR165',
        'url': 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        'clientNameId': '28',
        'ua': 'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
        'client': {
          'clientName': 'ANDROID_VR',
          'clientVersion': '1.65.10',
          'androidSdkVersion': 32,
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': false,
      },
      {
        'label': 'AND20',
        'url': 'https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false',
        'clientNameId': '3',
        'ua': 'com.google.android.youtube/20.10.38 (Linux; U; Android 14; en_US) gzip',
        'client': {
          'clientName': 'ANDROID',
          'clientVersion': '20.10.38',
          'androidSdkVersion': 34,
          'hl': 'en',
          'gl': 'US',
        },
        'useCookie': true,
      },
    ];

    for (final c in clients) {
      final label = c['label'] as String;
      try {
        final ua = c['ua'] as String;
        final cClient = c['client'] as Map<String, dynamic>;
        final headers = <String, String>{
          'Content-Type': 'application/json',
          'User-Agent': ua,
          'X-YouTube-Client-Name': c['clientNameId'] as String,
          'X-YouTube-Client-Version': cClient['clientVersion'] as String,
        };
        if (c['useCookie'] == true && cookieHeader != null) {
          headers['Cookie'] = cookieHeader;
        }
        final res = await http
            .post(
              Uri.parse(c['url'] as String),
              headers: headers,
              body: jsonEncode({
                'videoId': videoId,
                'cpn': _randomCpn(),
                'context': {'client': cClient},
                'contentCheckOk': true,
                'racyCheckOk': true,
              }),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) {
          diag.add('$label:HTTP${res.statusCode}');
          continue;
        }
        final data = jsonDecode(res.body);
        final status = data['playabilityStatus']?['status']?.toString() ?? 'unknown';
        final sd = data['streamingData'];
        if (sd is! Map) {
          diag.add('$label:no-sd($status)');
          continue;
        }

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

        if (candidates.isEmpty && sd['formats'] is List) {
          for (final f in sd['formats'] as List) {
            if (f is Map && f['url'] != null) candidates.add(f);
          }
        }
        if (candidates.isEmpty) {
          diag.add('$label:cipher-only');
          continue;
        }

        int lastProbe = 0;
        for (final f in candidates.take(4)) {
          final uri = Uri.tryParse(f['url'].toString());
          if (uri == null || !uri.hasScheme || uri.host.isEmpty) continue;
          final playHeaders = <String, String>{'User-Agent': ua};
          if (c['useCookie'] == true && cookieHeader != null) {
            playHeaders['Cookie'] = cookieHeader;
          }
          try {
            final probe = await http
                .get(uri, headers: {...playHeaders, 'Range': 'bytes=1048576-1114111'})
                .timeout(const Duration(seconds: 5));
            lastProbe = probe.statusCode;
            if (probe.statusCode == 200 || probe.statusCode == 206) {
              return StreamResolveResult(ResolvedStream(uri, playHeaders), '$label:OK');
            }
          } catch (e) {
            diag.add('$label:probeErr');
          }
        }
        diag.add('$label:probe$lastProbe');
      } catch (e) {
        diag.add('$label:err');
      }
    }
    return StreamResolveResult(null, diag.join(', '));
  }
}