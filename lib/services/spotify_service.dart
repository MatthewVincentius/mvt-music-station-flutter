import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/track.dart';
import 'cookie_service.dart';
import 'ytmusic_api.dart';

class SpotifyService {
  static const String _webHost = 'open.spotify.com';
  static const String _apiHost = 'api.spotify.com';
  static const String _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  static Map<String, String> _parseSpCookies(String raw) {
    final all = YtMusicApi.parseCookies(raw);
    return all;
  }

  static Future<String?> getWebAccessToken() async {
    final raw = await CookieService.getSpCookies();
    if (raw.trim().isEmpty) return null;
    final cookies = _parseSpCookies(raw);
    if (cookies.isEmpty || !cookies.containsKey('sp_dc')) return null;
    final cookieHeader = cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

    final origin = Uri.https(_webHost, '/').toString();

    // 1) Official web player token endpoint
    try {
      final tokenUri = Uri.https(_webHost, '/get_access_token', {
        'reason': 'transport',
        'productType': 'web_player',
      });
      final resp = await http.get(
        tokenUri,
        headers: {
          'Cookie': cookieHeader,
          'User-Agent': _webUa,
          'Accept': 'application/json',
          'Origin': origin.substring(0, origin.length - 1),
          'Referer': origin,
        },
      ).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final json = jsonDecode(resp.body);
        final tok = json['accessToken']?.toString() ?? '';
        if (tok.isNotEmpty) return tok;
      }
    } catch (_) {}

    // 2) Fallback: extract accessToken from logged-in web player HTML
    try {
      final resp = await http.get(
        Uri.https(_webHost, '/'),
        headers: {
          'Cookie': cookieHeader,
          'User-Agent': _webUa,
          'Accept': 'text/html,application/xhtml+xml',
        },
      ).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final match = RegExp(r'"accessToken"\s*:\s*"([^"]{20,})"').firstMatch(resp.body);
        if (match != null) {
          final tok = match.group(1) ?? '';
          if (tok.isNotEmpty) return tok;
        }
      }
    } catch (_) {}

    return null;
  }

  /// Collects artist names from the user's Spotify listening history & top artists.
  static Future<List<String>> fetchUserTasteArtists(String token) async {
    final headers = {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    };
    final artists = <String>[];
    final seen = <String>{};

    void addArtist(String? raw) {
      final name = (raw ?? '').trim();
      if (name.isEmpty) return;
      final key = name.toLowerCase();
      if (seen.add(key)) artists.add(name);
    }

    // Run Spotify taste endpoints in parallel for speed
    await Future.wait([
      () async {
        try {
          final resp = await http
              .get(
                Uri.https(_apiHost, '/v1/me/top/artists', {'limit': '15', 'time_range': 'short_term'}),
                headers: headers,
              )
              .timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200) {
            final items = jsonDecode(resp.body)['items'];
            if (items is List) {
              for (final a in items) {
                if (a is Map) addArtist(a['name']?.toString());
              }
            }
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final resp = await http
              .get(
                Uri.https(_apiHost, '/v1/me/player/recently-played', {'limit': '20'}),
                headers: headers,
              )
              .timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200) {
            final items = jsonDecode(resp.body)['items'];
            if (items is List) {
              for (final item in items) {
                final track = item is Map ? item['track'] : null;
                final aList = track is Map ? track['artists'] : null;
                if (aList is List && aList.isNotEmpty) {
                  addArtist(aList.first['name']?.toString());
                }
              }
            }
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final resp = await http
              .get(
                Uri.https(_apiHost, '/v1/me/tracks', {'limit': '20'}),
                headers: headers,
              )
              .timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200) {
            final items = jsonDecode(resp.body)['items'];
            if (items is List) {
              for (final item in items) {
                final track = item is Map ? item['track'] : null;
                final aList = track is Map ? track['artists'] : null;
                if (aList is List && aList.isNotEmpty) {
                  addArtist(aList.first['name']?.toString());
                }
              }
            }
          }
        } catch (_) {}
      }(),
    ]);

    return artists;
  }

  /// Fetches Spotify new releases and prioritizes albums/singles matching the user's taste artists.
  static Future<List<TrackItem>> fetchRelatedNewReleases({
    required String token,
    required List<String> tasteArtists,
    int limit = 18,
  }) async {
    final headers = {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    };
    final tasteSet = tasteArtists
        .map((a) => a.trim().toLowerCase())
        .where((a) => a.isNotEmpty)
        .toSet();

    final matched = <TrackItem>[];
    final general = <TrackItem>[];
    final seenIds = <String>{};

    try {
      final resp = await http
          .get(
            Uri.https(_apiHost, '/v1/browse/new-releases', {'country': 'ID', 'limit': '30'}),
            headers: headers,
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final albums = jsonDecode(resp.body)['albums']?['items'];
        if (albums is List) {
          for (final alb in albums) {
            if (alb is! Map) continue;
            final id = alb['id']?.toString() ?? '';
            final title = alb['name']?.toString() ?? '';
            if (id.isEmpty || title.isEmpty || !seenIds.add(id)) continue;
            final aList = alb['artists'];
            final artistNames = <String>[];
            if (aList is List) {
              for (final a in aList) {
                final n = a is Map ? (a['name']?.toString() ?? '') : '';
                if (n.isNotEmpty) artistNames.add(n);
              }
            }
            final artistDisplay = artistNames.isNotEmpty ? artistNames.join(', ') : 'Spotify Artist';
            final images = alb['images'];
            String thumb = '';
            if (images is List && images.isNotEmpty) {
              final first = images.first;
              if (first is Map && first['url'] != null) {
                thumb = first['url'].toString();
              }
            }
            final releaseDate = alb['release_date']?.toString() ?? '';
            final item = TrackItem(
              trackKey: 'sp_rel:$id',
              source: 'spotify',
              spotifyId: id,
              title: title,
              artist: releaseDate.isNotEmpty ? '$artistDisplay • $releaseDate' : artistDisplay,
              album: 'Spotify New Release',
              thumbnail: thumb,
            );
            final isMatch = artistNames.any((n) {
              final low = n.toLowerCase();
              return tasteSet.contains(low) ||
                  tasteSet.any((t) => t.length >= 3 && (low.contains(t) || t.contains(low)));
            });
            if (isMatch) {
              matched.add(item);
            } else {
              general.add(item);
            }
          }
        }
      }
    } catch (_) {}

    // If few global browse matches, search Spotify directly for recent tracks from top taste artists
    if (matched.length < 6 && tasteArtists.isNotEmpty) {
      final year = DateTime.now().year;
      final queries = tasteArtists.take(4).toList();
      await Future.wait(queries.map((artist) async {
        try {
          final resp = await http
              .get(
                Uri.https(_apiHost, '/v1/search', {
                  'q': 'artist:$artist year:$year',
                  'type': 'track',
                  'limit': '5',
                }),
                headers: headers,
              )
              .timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200) {
            final items = jsonDecode(resp.body)['tracks']?['items'];
            if (items is List) {
              for (final t in items) {
                if (t is! Map) continue;
                final id = t['id']?.toString() ?? '';
                final name = t['name']?.toString() ?? '';
                if (id.isEmpty || name.isEmpty || !seenIds.add(id)) continue;
                final aList = t['artists'];
                final artistDisplay = (aList is List)
                    ? aList
                        .map((a) => a is Map ? (a['name']?.toString() ?? '') : '')
                        .where((s) => s.isNotEmpty)
                        .join(', ')
                    : artist;
                final images = t['album']?['images'];
                final thumb = (images is List && images.isNotEmpty && images.first is Map)
                    ? (images.first['url']?.toString() ?? '')
                    : '';
                final relDate = t['album']?['release_date']?.toString() ?? '';
                matched.add(TrackItem(
                  trackKey: 'sp:$id',
                  source: 'spotify',
                  spotifyId: id,
                  title: name,
                  artist: relDate.isNotEmpty ? '$artistDisplay • $relDate' : artistDisplay,
                  album: t['album']?['name']?.toString() ?? 'Spotify',
                  durationSec: ((t['duration_ms'] as num?)?.toDouble() ?? 0) ~/ 1000,
                  thumbnail: thumb,
                ));
              }
            }
          }
        } catch (_) {}
      }));
    }

    // Prioritize taste-matched new releases first; fill remaining slots only if matched is empty
    if (matched.isNotEmpty) {
      return matched.take(limit).toList();
    }
    return general.take(limit).toList();
  }
}
