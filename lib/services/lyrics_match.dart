import 'cues.dart';

String _norm(String s) => s.toLowerCase().replaceAll(
  RegExp(r'[^\p{Letter}\p{Number}]', unicode: true), '',
);

String _space(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

final _noise = RegExp(
  r'\b(official|music video|lyric video|lyrics?|mv|pv|audio|cover|live|acoustic|remix|full|hd|4k|first take|creditless|subtitle|romaji|karaoke|version|ver\.?)\b',
  caseSensitive: false,
);
final _alternate = RegExp(
  r'\b(first take|live|cover|concert|acoustic|remix|slowed|sped up|short|tv size)\b',
  caseSensitive: false,
);
String _cleanTitle(String s) => _space(s
    .replaceAllMapped(
      RegExp(r'[\[(\uFF08\u3010]([^\]\)\uFF09\u3011]{1,100})[\]\)\uFF09\u3011]'),
      (m) => _noise.hasMatch(m[1]!) ? ' ' : m[0]!,
    )
    .replaceAll(
      RegExp(r'\s+(?:[-/|]\s*)?(?:from\s+)?(?:the\s+)?first take\b.*$',
          caseSensitive: false), '',
    )
    .replaceAll(
      RegExp(r'\s+-\s+(?:official|music video|lyric video|lyrics|mv|audio)\b.*$',
          caseSensitive: false), '',
    ));

String _cleanArtist(String s) => _space(s
    .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
    .replaceAll(RegExp(r'\b(VEVO|official|channel)\b', caseSensitive: false), ''));

bool _artistIsGeneric(String s) => const {
  '', 'song', 'lagu', 'music', 'unknown', 'youtube', 'youtube music',
  'video', 'the first take',
}.contains(s.toLowerCase());

class LyricsSignature {
  final List<String> titles;
  final List<String> artists;
  final int duration;
  final bool alternate;
  const LyricsSignature(this.titles, this.artists, this.duration, this.alternate);

  factory LyricsSignature.fromMetadata(String title, String artist, int duration) {
    final titles = <String>[];
    final artists = <String>[];
    void add(List<String> list, String value) {
      final clean = _space(value);
      if (_norm(clean).length >= 2 &&
          !list.any((x) => _norm(x) == _norm(clean))) {
        list.add(clean);
      }
    }
    for (final piece in artist.split(RegExp(r'[\u0007\u2022]'))) {
      final clean = _cleanArtist(piece);
      if (!_artistIsGeneric(clean) &&
          !RegExp(r'\b(views?|ditonton|subscribers?)\b', caseSensitive: false)
              .hasMatch(clean)) {
        add(artists, clean);
      }
    }
    final cleaned = _cleanTitle(title);
    final parts = cleaned.split(RegExp(r'\s+[-\u2013\u2014]\s+'));
    if (parts.length == 2 &&
        (artists.isEmpty || _alternate.hasMatch(title) ||
         artists.any((a) => _norm(a) == _norm(parts.first)))) {
      final performer = _cleanArtist(parts.first);
      if (!_artistIsGeneric(performer)) {
        artists.removeWhere((a) => _norm(a) == _norm(performer));
        artists.insert(0, performer);
      }
      add(titles, parts.last);
    }
    // Japanese title quotes, often used for anime/official-video titles.
    for (final m in RegExp(
      r'[\u300C\u300E]([^\u300D\u300F]{1,100})[\u300D\u300F]',
    ).allMatches(title)) {
      if (!_noise.hasMatch(m[1]!)) add(titles, m[1]!);
    }
    if (RegExp(r'\b(OP|ED|OST|opening|ending)\b', caseSensitive: false)
        .hasMatch(title)) {
      for (final m in RegExp(r'[\[(]([^\]\)]{2,80})[\]\)]').allMatches(title)) {
        if (!_noise.hasMatch(m[1]!)) add(titles, m[1]!);
      }
    }
    add(titles, cleaned);
    add(titles, title);
    return LyricsSignature(titles, artists, duration,
        _alternate.hasMatch('$title $artist'));
  }

  Iterable<String> get queries sync* {
    final seen = <String>{};
    for (final title in titles.take(3)) {
      final q = _space('$title ${artists.isEmpty ? '' : artists.first}');
      if (seen.add(_norm(q))) yield q;
      if (seen.add(_norm(title))) yield title;
    }
  }
}

class LyricsChoice {
  final List<Cue> lines;
  final int score;
  final bool timed;
  const LyricsChoice(this.lines, this.score, this.timed);
}

LyricsChoice? chooseLyrics(LyricsSignature sig, Iterable<Object?> records) {
  LyricsChoice? best;
  int? bestEndGap;
  for (final raw in records) {
    if (raw is! Map || raw['instrumental'] == true) continue;
    final name = _norm((raw['trackName'] ?? raw['name'] ?? '').toString());
    if (name.length < 2) continue;
    final exact = sig.titles.any((t) => _norm(t) == name);
    final partial = sig.titles.any((t) {
      final value = _norm(t);
      return value.length >= 4 && name.length >= 4 &&
          (value.contains(name) || name.contains(value));
    });
    if (!exact && !partial) continue;
    final singer = _norm(_cleanArtist((raw['artistName'] ?? '').toString()));
    final artistMatch = singer.isNotEmpty && sig.artists.any((artist) {
      final a = _norm(artist);
      return a == singer ||
          (a.length >= 4 && singer.length >= 4 &&
           (a.contains(singer) || singer.contains(a)));
    });
    final d = raw['duration'];
    final close = sig.duration > 0 && d is num &&
        (d - sig.duration).abs() <= 3;
    if (!artistMatch && !(exact && close)) continue;
    final timeline = parseLyrics((raw['syncedLyrics'] ?? '').toString());
    final synced = timeline.where((c) => c.text.trim().isNotEmpty).toList();
    final plain = parseLyrics((raw['plainLyrics'] ?? '').toString())
        .where((c) => c.text.trim().isNotEmpty).toList();
    // Channels often differ from performers. Require stronger duration
    // and timeline evidence when the performer cannot be verified.
    final ordered = synced.length >= 3 &&
        synced.every((c) => c.ms != null) &&
        Iterable.generate(synced.length - 1).every(
            (i) => synced[i].ms! < synced[i + 1].ms!);
    final uploaderMatch = exact && d is num &&
        (d - sig.duration).abs() <= 2 && ordered &&
        synced.length >= 6 && synced.first.ms! < sig.duration * 400 &&
        synced.last.ms! >= sig.duration * 750 &&
        synced.last.ms! <= sig.duration * 1000;
    final timed = !sig.alternate && close && ordered &&
        (artistMatch || uploaderMatch);
    final lines = timed
        ? synced
        : (plain.isNotEmpty ? plain : synced)
            .map((c) => Cue(c.text, null)).toList();
    if (lines.isEmpty) continue;
    final score = (exact ? 16 : 5) + (artistMatch ? 16 : 0) +
        (close ? 8 : 0) + (timed ? 12 : 0);
    // Prefer the closest end marker when equally strong timelines exist.
    final gap = timed && timeline.last.ms != null
        ? (timeline.last.ms! - sig.duration * 1000).abs() : null;
    if (best == null || score > best.score ||
        (score == best.score && gap != null &&
            (bestEndGap == null || gap < bestEndGap))) {
      bestEndGap = gap;
      best = LyricsChoice(lines, score, timed);
    }
  }
  return best;
}
