import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../models/track.dart';
import 'cookie_service.dart';

class HomeShelf {
  final String title;
  final List<TrackItem> tracks;
  final bool isCompact;
  const HomeShelf(this.title, this.tracks, {this.isCompact = false});
}

class ResolvedStream {
  final Uri url;
  final Map<String, String> headers;
  const ResolvedStream(this.url, this.headers);
}

class StreamResolveResult {
  final ResolvedStream? stream;
  final String diagnostic;
  final int? deniedStatus;
  const StreamResolveResult(this.stream, this.diagnostic, [this.deniedStatus]);
}

class YtMusicApi {
  static const String _origin = 'https://music.youtube.com';
  static const String _clientVersion = '1.20261213.16.00';
  static const String _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  /// Populated when cookies are present but YouTube Music responds with logged_in=0.
  static String? lastHomeAuthError;

  static Map<String, String> parseCookies(String raw) {
    final map = <String, String>{};
    if (raw.trim().isEmpty) return map;
    final lines = raw.split(RegExp(r'\r?\n'));
    for (final line in lines) {
      var t = line.trim();
      if (t.isEmpty) continue;
      if (t.contains('\t')) {
        if (t.startsWith('#HttpOnly_')) {
          t = t.substring('#HttpOnly_'.length).trim();
        } else if (t.startsWith('#')) {
          continue;
        }
        final parts = t.split('\t');
        if (parts.length >= 7) {
          final domain = parts[0].toLowerCase();
          if (!domain.contains('youtube.com') && !domain.contains('google.com')) {
            continue;
          }
          final name = parts[5].trim();
          final val = parts[6].trim();
          if (name.isNotEmpty) {
            if (domain.contains('youtube.com') || !map.containsKey(name)) {
              map[name] = val;
            }
          }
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
      'X-YouTube-Client-Version': _clientVersion,
    };
    if (cookies.isNotEmpty) {
      headers['Cookie'] = cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
      final sapisid = cookies['SAPISID'];
      final p1 = cookies['__Secure-1PAPISID'] ?? sapisid;
      final p3 = cookies['__Secure-3PAPISID'] ?? sapisid;
      final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final authParts = <String>[];
      final primary = sapisid ?? p3 ?? p1;
      if (primary != null && primary.isNotEmpty) {
        final h = sha1.convert(utf8.encode('$ts $primary $_origin')).toString();
        authParts.add('SAPISIDHASH ${ts}_$h');
      }
      if (p1 != null && p1.isNotEmpty) {
        final h1 = sha1.convert(utf8.encode('$ts $p1 $_origin')).toString();
        authParts.add('SAPISID1PHASH ${ts}_$h1');
      }
      if (p3 != null && p3.isNotEmpty) {
        final h3 = sha1.convert(utf8.encode('$ts $p3 $_origin')).toString();
        authParts.add('SAPISID3PHASH ${ts}_$h3');
      }
      if (authParts.isNotEmpty) {
        headers['Authorization'] = authParts.join(' ');
        headers['X-Origin'] = _origin;
        headers['X-Goog-AuthUser'] = '0';
      }
    }
    return headers;
  }

  static Map<String, dynamic> _webRemixContext() => {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': _clientVersion,
          'hl': 'id',
          'gl': 'ID',
        },
      };

  static bool _isLoggedInResponse(dynamic data) {
    try {
      final params = data['responseContext']?['serviceTrackingParams'];
      if (params is List) {
        for (final service in params) {
          if (service is Map && service['service'] == 'GFEEDBACK') {
            final pList = service['params'];
            if (pList is List) {
              for (final p in pList) {
                if (p is Map && p['key'] == 'logged_in') {
                  return p['value']?.toString() == '1';
                }
              }
            }
          }
        }
      }
    } catch (_) {}
    return false;
  }

  static String? _extractNextContinuation(dynamic conts) {
    if (conts is! List) return null;
    for (final c in conts) {
      dynamic tokVal;
      if (c is Map) {
        tokVal = c['nextContinuationData']?['continuation'];
      }
      final tok = tokVal?.toString();
      if (tok != null && tok.isNotEmpty) return tok;
    }
    return null;
  }

  static Future<dynamic> _browseInnerTube(Map<String, String> headers, String browseId) async {
    final res = await http
        .post(
          Uri.parse('$_origin/youtubei/v1/browse?prettyPrint=false'),
          headers: headers,
          body: jsonEncode({
            'context': _webRemixContext(),
            'browseId': browseId,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('YTMusic browse HTTP ${res.statusCode}');
    }
    return jsonDecode(res.body);
  }

  static Future<dynamic> _browseContinuation(Map<String, String> headers, String token) async {
    final res = await http
        .post(
          Uri.parse('$_origin/youtubei/v1/browse?prettyPrint=false&ctoken=${Uri.encodeQueryComponent(token)}&continuation=${Uri.encodeQueryComponent(token)}'),
          headers: headers,
          body: jsonEncode({
            'context': _webRemixContext(),
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('YTMusic continuation HTTP ${res.statusCode}');
    }
    return jsonDecode(res.body);
  }

  static bool _isCompactTitle(String title) {
    final key = title.trim().toLowerCase();
    return key.contains('mix lagu') ||
        key.contains('song mix') ||
        key.contains('pilihan cepat') ||
        key.contains('quick picks') ||
        key.contains('cover dan remix') ||
        key.contains('covers and remixes');
  }

  static void _mergeUniqueTracks(List<TrackItem> target, List<TrackItem> extras, int maxCount) {
    final seen = target.map((t) => t.youtubeId.isNotEmpty ? t.youtubeId : t.trackKey).toSet();
    for (final t in extras) {
      if (target.length >= maxCount) break;
      final key = t.youtubeId.isNotEmpty ? t.youtubeId : t.trackKey;
      if (key.isNotEmpty && seen.add(key)) {
        target.add(t);
      }
    }
  }

  static Future<List<HomeShelf>> fetchHomeShelves() async {
    const int maxPerShelf = 24;
    final rawCookies = await CookieService.getYtCookies();
    final cookieMap = parseCookies(rawCookies);
    final headers = await _buildAuthHeaders();
    final data = await _browseInnerTube(headers, 'FEmusic_home');
    if (headers.containsKey('Authorization') && !_isLoggedInResponse(data)) {
      String flag(String key) =>
          (cookieMap[key] ?? '').isNotEmpty ? 'ok' : 'no';
      lastHomeAuthError =
          'Sesi YouTube Music ditolak Google (logged_in=0) '
          '[SAPISID:${flag("SAPISID")}, 1PSID:${flag("__Secure-1PSID")}, '
          '3PSID:${flag("__Secure-3PSID")}, LOGIN_INFO:${flag("LOGIN_INFO")}, '
          'SID:${flag("SID")}, n:${cookieMap.length}].';
    } else {
      lastHomeAuthError = null;
    }

    final shelves = <HomeShelf>[];
    final moreBrowseIds = <String, String>{};
    _collectShelves(data, shelves, moreBrowseIds);

    // 1. Follow max 1 continuation page for richer FYP while staying fast
    try {
      final tabs = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
      dynamic sl;
      if (tabs is List && tabs.isNotEmpty) {
        final tab = tabs.first;
        if (tab is Map) {
          sl = tab['tabRenderer']?['content']?['sectionListRenderer'];
        }
      }
      final contToken = _extractNextContinuation(sl?['continuations']);
      if (contToken != null) {
        final contData = await _browseContinuation(headers, contToken);
        final contSl = contData['continuationContents']?['sectionListContinuation'];
        if (contSl != null) {
          _collectShelves(contSl, shelves, moreBrowseIds);
        }
      }
    } catch (_) {}

    if (shelves.isEmpty) {
      final flat = <TrackItem>[];
      _collectTracks(data, <String>{}, flat);
      if (flat.isNotEmpty) {
        shelves.add(HomeShelf('Rekomendasi untuk Anda', flat));
      }
      return shelves;
    }

    // 2. Parallel enrichment for first 6 shelves (parity with desktop v3.10.19)
    final mutableTracks = shelves.map((s) => List<TrackItem>.of(s.tracks)).toList();
    final enrichTasks = <Future<void>>[];

    for (var i = 0; i < shelves.length && i < 6; i++) {
      if (mutableTracks[i].length >= maxPerShelf) continue;
      final key = shelves[i].title.trim().toLowerCase();
      final moreBid = moreBrowseIds[key];
      final seedVid = mutableTracks[i]
          .map((t) => t.youtubeId)
          .firstWhere((id) => id.isNotEmpty, orElse: () => '');
      final needRadio = mutableTracks[i].length < 18 && seedVid.isNotEmpty;
      if (moreBid == null && !needRadio) continue;

      final idx = i;
      enrichTasks.add(() async {
        final extras = <TrackItem>[];
        if (moreBid != null && moreBid.isNotEmpty) {
          try {
            final moreData = await _browseInnerTube(headers, moreBid);
            _collectTracks(moreData, <String>{}, extras);
          } catch (_) {}
        }
        if (extras.length < 8 && needRadio) {
          try {
            final radio = await fetchRadioTracks(seedVid);
            extras.addAll(radio);
          } catch (_) {}
        }
        _mergeUniqueTracks(mutableTracks[idx], extras, maxPerShelf);
      }());
    }
    if (enrichTasks.isNotEmpty) {
      await Future.wait(enrichTasks);
    }

    final enriched = <HomeShelf>[
      for (var i = 0; i < shelves.length; i++)
        HomeShelf(
          shelves[i].title,
          mutableTracks[i],
          isCompact: shelves[i].isCompact || _isCompactTitle(shelves[i].title),
        ),
    ];

    // 3. Guarantee at least one compact "Mix lagu" shelf (parity with desktop v3.10.18)
    if (!enriched.any((s) => s.isCompact)) {
      String seedVid = '';
      for (final s in enriched) {
        for (final t in s.tracks) {
          if (t.youtubeId.isNotEmpty) {
            seedVid = t.youtubeId;
            break;
          }
        }
        if (seedVid.isNotEmpty) break;
      }
      if (seedVid.isNotEmpty) {
        try {
          final radio = await fetchRadioTracks(seedVid);
          if (radio.length > 6) {
            final insertAt = enriched.length.clamp(0, 1);
            enriched.insert(
              insertAt,
              HomeShelf('Mix lagu', radio.take(maxPerShelf).toList(), isCompact: true),
            );
          }
        } catch (_) {}
      }
    }

    return enriched;
  }

  static void _collectShelves(
    dynamic node,
    List<HomeShelf> out,
    Map<String, String> moreBrowseIds,
  ) {
    if (out.length >= 12 || node == null) return;
    if (node is Map) {
      final shelf = node['musicCarouselShelfRenderer'];
      if (shelf is Map) {
        final header = shelf['header']?['musicCarouselShelfBasicHeaderRenderer'];
        final title = _extractRunsText(header?['title']);
        final moreBid = header?['moreContentButton']?['buttonRenderer']?['navigationEndpoint']
                ?['browseEndpoint']?['browseId']
            ?.toString();
        if (title.isNotEmpty && moreBid != null && moreBid.isNotEmpty) {
          moreBrowseIds[title.trim().toLowerCase()] = moreBid;
        }
        final tracks = <TrackItem>[];
        _collectTracks(shelf['contents'], <String>{}, tracks);
        if (tracks.isNotEmpty) {
          final finalTitle = title.isNotEmpty ? title : 'Rekomendasi';
          final exists = out.any((s) => s.title.toLowerCase() == finalTitle.toLowerCase());
          if (!exists) {
            out.add(HomeShelf(finalTitle, tracks, isCompact: _isCompactTitle(finalTitle)));
          }
        }
        return;
      }
      for (final v in node.values) {
        _collectShelves(v, out, moreBrowseIds);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectShelves(item, out, moreBrowseIds);
      }
    }
  }

  /// Fetches recent/new releases from YouTube Music related to the user's taste artists.
  static Future<List<TrackItem>> fetchRelatedNewReleases(List<String> tasteArtists) async {
    if (tasteArtists.isEmpty) return [];
    final year = DateTime.now().year;
    final out = <TrackItem>[];
    final seen = <String>{};
    final topArtists = tasteArtists.take(4).toList();

    final results = await Future.wait(topArtists.map((artist) async {
      try {
        final tracks = await searchMusic('$artist new release $year');
        return tracks.take(4).toList();
      } catch (_) {
        return <TrackItem>[];
      }
    }));

    for (final batch in results) {
      for (final t in batch) {
        if (out.length >= 18) break;
        final key = t.youtubeId.isNotEmpty ? t.youtubeId : t.trackKey;
        if (key.isNotEmpty && seen.add(key)) {
          out.add(t);
        }
      }
    }
    return out;
  }

  /// Reports playback & watchtime pings to YouTube Music using SAPISID cookies
  /// so tracks played on mobile sync into YT Music History & FYP recommendations.
  static Future<bool> reportPlaybackHistory(
    String videoId, {
    required double playedSec,
    required double durationSec,
  }) async {
    final vid = videoId.trim();
    if (vid.isEmpty) return false;
    final headers = await _buildAuthHeaders();
    if (!headers.containsKey('Authorization')) return false;

    try {
      final resp = await http
          .post(
            Uri.parse('$_origin/youtubei/v1/player?prettyPrint=false'),
            headers: headers,
            body: jsonEncode({
              'videoId': vid,
              'contentCheckOk': true,
              'racyCheckOk': true,
              'context': _webRemixContext(),
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return false;
      final data = jsonDecode(resp.body);
      if (!_isLoggedInResponse(data)) return false;

      final cpn = _randomCpn();
      final played = playedSec < 1.0 ? 1.0 : playedSec;
      final dur = durationSec < played ? played : durationSec;
      final cmt = played.toStringAsFixed(3);
      final lenStr = dur.toStringAsFixed(3);

      final pingHeaders = <String, String>{
        'Authorization': headers['Authorization']!,
        'Cookie': headers['Cookie'] ?? '',
        'Origin': _origin,
        'Referer': '$_origin/',
        'User-Agent': _webUa,
        'X-Goog-AuthUser': '0',
      };

      final pbBase = data['playbackTracking']?['videostatsPlaybackUrl']?['baseUrl']?.toString();
      if (pbBase != null && pbBase.isNotEmpty) {
        final pbUri = Uri.parse(pbBase);
        final pbFull = pbUri.replace(queryParameters: {
          ...pbUri.queryParameters,
          'cpn': cpn,
          'ver': '2',
          'c': 'WEB_REMIX',
          'cver': _clientVersion,
        });
        await http.get(pbFull, headers: pingHeaders).timeout(const Duration(seconds: 6));
      }

      final wtBase = data['playbackTracking']?['videostatsWatchtimeUrl']?['baseUrl']?.toString();
      if (wtBase != null && wtBase.isNotEmpty) {
        final wtUri = Uri.parse(wtBase);
        final wtFull = wtUri.replace(queryParameters: {
          ...wtUri.queryParameters,
          'cpn': cpn,
          'ver': '2',
          'c': 'WEB_REMIX',
          'cver': _clientVersion,
          'cmt': cmt,
          'st': '0',
          'et': cmt,
          'len': lenStr,
          'state': 'playing',
        });
        await http.get(wtFull, headers: pingHeaders).timeout(const Duration(seconds: 6));
      }
      return true;
    } catch (_) {
      return false;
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

  static Future<StreamResolveResult> resolveAudioStream(String videoId, {
    http.Client? client,
    bool Function()? isActive,
  }) async {
    final api = client ?? http.Client();
    try {
      return await _resolveStream(videoId, api, isActive);
    } finally {
      if (client == null) api.close();
    }
  }

  static Future<StreamResolveResult> _resolveStream(
    String videoId, http.Client api, bool Function()? isActive,
  ) async {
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
      if (isActive?.call() == false) break;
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
        final res = await api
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
        if (res.statusCode == 401 || res.statusCode == 403) {
          return StreamResolveResult(null,'denied',res.statusCode);
        }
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
          if (isActive?.call() == false) break;
          final uri = Uri.tryParse(f['url'].toString());
          if (uri == null || !uri.hasScheme || uri.host.isEmpty) continue;
          final playHeaders = <String, String>{'User-Agent': ua};
          if (c['useCookie'] == true && cookieHeader != null) {
            playHeaders['Cookie'] = cookieHeader;
          }
          try {
            // Check the beginning, including short tracks. Never buffer a full
            // response in memory if a server ignores the range.
            final request = http.Request('GET', uri)
              ..headers.addAll({...playHeaders, 'Range': 'bytes=0-1'});
            final probe = await api.send(request).timeout(const Duration(seconds: 3));
            await probe.stream.listen(null).cancel();
            lastProbe = probe.statusCode;
            if (lastProbe == 401 || lastProbe == 403) {
              return StreamResolveResult(null,'denied',lastProbe);
            }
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