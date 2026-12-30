import 'dart:math';

class Cue {
  final String text;
  String latin;
  int? ms;
  // null = legacy/unknown; -1 = user override or protected legacy reading.
  int? readingVersion;
  Cue(this.text, this.ms, [String? reading, this.readingVersion])
      : latin = reading ?? text;
  factory Cue.fromJson(List<dynamic> row) => Cue(
    row[0] as String, row[1] as int?, row[2] as String?,
    row.length > 3 ? row[3] as int? : null,
  );
  List<Object?> json() => [text, ms, latin, readingVersion];
}

List<Cue> parseLyrics(String input) {
  final stamp = RegExp(r'\[(\d+):(\d{2}(?:[.:]\d+)?)\]');
  final result = <Cue>[];
  for (final row in input.split('\n')) {
    final text = row.replaceAll(stamp, '').trim();
    final matches = stamp.allMatches(row);
    if (matches.isEmpty && text.isNotEmpty) result.add(Cue(text, null));
    for (final m in matches) {
      result.add(
        Cue(
          text,
          (60000 * int.parse(m[1]!)) +
              (1000 * double.parse(m[2]!.replaceAll(':', '.'))).round(),
        ),
      );
    }
  }
  if (result.every((c) => c.ms != null))
    result.sort((a, b) => a.ms!.compareTo(b.ms!));
  return result;
}

List<Cue> edited(List<Cue> old, String input, bool original) {
  final rows = input.split('\n');
  if (rows.length != old.length) return parseLyrics(input);
  return List.generate(rows.length, (i) {
    final c = old[i];
    if (original) {
      return rows[i] == c.text
          ? Cue(c.text, c.ms, c.latin, c.readingVersion)
          : Cue(rows[i], c.ms);
    }
    return Cue(c.text, c.ms, rows[i],
        rows[i] == c.latin ? c.readingVersion : -1);
  });
}

String _key(String s) => s.toLowerCase().replaceAll(
  RegExp(r'[^\p{Letter}\p{Number}]', unicode: true),
  '',
);
double overlap(String a, String b) {
  Set<String> grams(String v) => {
    for (int i = 1; i < v.length; i++) v.substring(i - 1, i + 1),
  };
  final x = grams(_key(a)), y = grams(_key(b));
  if (min(x.length, y.length) < 3) return 0;
  return 2 * x.intersection(y).length / (x.length + y.length);
}

// Use ordered vocal matches. Only transfer a global offset with corroboration.
List<Cue> alignCues(List<Cue> base, List<Cue> heard) {
  if (base.isEmpty) return heard;
  final hits = <int, int>{};
  int cursor = 0;
  for (final seg in heard) {
    double score = .53;
    int best = -1;
    for (int i = cursor; i < min(base.length, cursor + 12); i++) {
      final v = max(
        overlap(base[i].text, seg.text),
        overlap(base[i].latin, seg.latin),
      );
      if (v > score) {
        best = i;
        score = v;
      }
    }
    if (best >= 0 && seg.ms != null) {
      hits[best] = seg.ms!;
      cursor = best + 1;
    }
  }
  if (hits.length < 2) throw StateError('no match');
  final shifts = [
    for (final e in hits.entries)
      if (base[e.key].ms != null) e.value - base[e.key].ms!,
  ]..sort();
  final median = shifts.isEmpty ? 0 : shifts[shifts.length ~/ 2];
  final reliable = shifts.where((v) => (v - median).abs() < 1800).length >= 2;
  if (!reliable && base.any((c) => c.ms != null))
    throw StateError('inconsistent');
  return List.generate(base.length, (i) {
    final c = base[i];
    return Cue(
      c.text,
      c.ms == null ? hits[i] : max(0, c.ms! + median),
      c.latin,
      c.readingVersion,
    );
  });
}

// Match the ASCII long-vowel notation used by the desktop lyric editor.
String expandVowels(String text) => text
    .replaceAll('\u014d', 'ou')
    .replaceAll('\u016b', 'uu')
    .replaceAll('\u0101', 'aa')
    .replaceAll('\u012b', 'ii')
    .replaceAll('\u0113', 'ee');
