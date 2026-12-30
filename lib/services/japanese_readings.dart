import 'cues.dart';

const japaneseReadingVersion = 1;
final _kana = RegExp(r'[\u3040-\u30ff]');
final _han = RegExp(r'[\u3400-\u9fff]');
final _alnum = RegExp(r'[\p{Letter}\p{Number}]', unicode: true);
final _number = RegExp(r'\p{Number}', unicode: true);

bool usesJapanese(List<Cue> lines) => lines.any((c) => _kana.hasMatch(c.text));
bool needsJapaneseMigration(List<Cue> lines) =>
    usesJapanese(lines) &&
    lines.any((c) =>
        c.readingVersion == null &&
        (_kana.hasMatch(c.text) || _han.hasMatch(c.text)));
bool _starts(String s, Iterable<String> xs) => xs.any(s.startsWith);
bool _ends(String s, Iterable<String> xs) => xs.any(s.endsWith);
String _first(String s) => s.isEmpty ? '' : s.substring(0, 1);
String _last(String s) => s.isEmpty ? '' : s.substring(s.length - 1);

bool _standalone(String left, String c, String right) {
  final previous = _last(left);
  if (_starts(right, ['（', '(', '々']) ||
      _number.hasMatch(previous) ||
      (previous.isNotEmpty && '一二三四五六七八九十百千何毎'.contains(previous))) {
    return false;
  }
  if (c == '時') {
    return !_starts(right, [
          '間',
          '計',
          '代',
          '刻',
          '期',
          '差',
          '限',
          '速',
          '空',
          '点',
          '給',
          '雨',
          '折',
          '々',
          'にゃ',
        ]) &&
        !_ends(left, [
          '同',
          '当',
          '一',
          '臨',
          '定',
          '時',
          '常',
          '正',
          '随',
          '瞬',
          '午前',
          '午後',
          '日',
        ]);
  }
  return !_starts(right, [
        '曜',
        '本',
        '記',
        '常',
        '付',
        '程',
        '中',
        '光',
        '差',
        '暮',
        '帰',
        '出',
        '焼',
        '々',
        '向',
        '陰',
        '比',
        '替',
        '和',
        '没',
        '月',
        '数',
        '間',
        '夜',
        '時',
        '課',
        '刊',
        '誌',
        '米',
        '当',
        '用品',
      ]) &&
      !_ends(left, [
        '今',
        '明',
        '昨',
        '平',
        '休',
        '記念',
        '誕生',
        '終',
        '連',
        '初',
        '翌',
        '朝',
        '夕',
        '先',
        '春',
        '夏',
        '秋',
        '冬',
      ]);
}

String _heads(String text, String previous, String next) {
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c != '時' && c != '日') {
      out.write(c);
      continue;
    }
    final left = text.substring(0, i), right = text.substring(i + 1);
    if (!_standalone(left, c, right) ||
        (left.isEmpty && _han.hasMatch(_first(right)))) {
      out.write(c);
      continue;
    }
    final l = left.isEmpty ? previous : left;
    final r = right.isEmpty ? next : right;
    final modifier = _ends(l, [
      '同じ',
      'あの',
      'その',
      'この',
      'どの',
      'ある',
      'くる',
      'いた',
      'った',
      'した',
      'ない',
      'しい',
      'かった',
      'たい',
      'な',
      'の',
      'る',
      'た',
      'い',
      'う',
      'す',
      'く',
      'む',
      'ぶ',
      'ぐ',
      'つ',
      'ぬ',
      'ら',
      'と',
    ]);
    final particle = _starts(r, [
      'が',
      'は',
      'も',
      'を',
      'へ',
      'に',
      'で',
      'と',
      'だ',
      'の',
      'から',
      'まで',
      'こそ',
      'さえ',
      'だけ',
      'なら',
      '、',
      '。',
      '！',
      '？',
    ]);
    if (modifier ||
        ((left.isEmpty || !_alnum.hasMatch(_last(left))) && particle)) {
      out.write(c == '時' ? ' toki ' : ' hi ');
    } else {
      out.write(c);
    }
  }
  return out.toString();
}

final _gloss = RegExp(r'[\u3400-\u9fff]+[（(]([\u3040-\u30ff]{1,20})[）)]');
final _units = RegExp(
  r'こんにちは|日時|日の出|'
  r'一日に[一二三四五六七八九十何数]+[回度食錠枚]|'
  r'生の(?:声|音|魚|肉|野菜)|[扉窓戸]が開く|[風雨雪]が止む|彼の|な人',
);
// Counter-specific readings. Longest number boundary protects existing
// compounds (e.g. 時間, 日記) and names such as 四日市.
final _clockCounter =
    RegExp(r'(?<![一二三四五六七八九十百千0-9])(?:十二|十一|十|[一二三四五六七八九])時間?');
final _dayCounter =
    RegExp(r'(?<![一二三四五六七八九十百千0-9])(?:[二三]?十[一二三四五六七八九]?|[一二三四五六七八九])日');
const _hours = {
  '一': 'ichi',
  '二': 'ni',
  '三': 'san',
  '四': 'yo',
  '五': 'go',
  '六': 'roku',
  '七': 'shichi',
  '八': 'hachi',
  '九': 'ku',
  '十': 'juu',
  '十一': 'juuichi',
  '十二': 'juuni',
};
const _dates = {
  '二': 'futsuka',
  '三': 'mikka',
  '四': 'yokka',
  '五': 'itsuka',
  '六': 'muika',
  '七': 'nanoka',
  '八': 'youka',
  '九': 'kokonoka',
  '十': 'tooka',
  '十四': 'juuyokka',
  '二十': 'hatsuka',
  '二十四': 'nijuuyokka',
  '三十': 'sanjuunichi',
};

String _counters(String input) {
  var text = input.replaceAllMapped(_clockCounter, (m) {
    final word = m[0]!;
    final duration = word.endsWith('間');
    final number = word.substring(0, word.length - (duration ? 2 : 1));
    final value = _hours[number];
    if (value == null) return word;
    return ' ' + value + (duration ? 'jikan' : 'ji') + ' ';
  });
  final source = text;
  text = source.replaceAllMapped(_dayCounter, (m) {
    final word = m[0]!, number = word.substring(0, word.length - 1);
    final left = source.substring(0, m.start), right = source.substring(m.end);
    if (_starts(right, ['市', '町', '月', '刊', '版', '本', '中'])) return word;
    if (number == '一') {
      // Keep ambiguous duration readings to the surrounding clause/dictionary.
      // Month + first day is an unambiguous calendar date.
      return left.endsWith('月') ? ' tsuitachi ' : word;
    }
    final irregular = _dates[number];
    if (irregular != null) return ' ' + irregular + ' ';
    return word;
  });
  final people = text;
  return people.replaceAllMapped(RegExp(r'(?<![一二三四五六七八九十百千0-9])[一二]人'), (m) {
    if (_starts(people.substring(m.end), ['称', '前', '三脚'])) return m[0]!;
    return m[0] == '一人' ? ' hitori ' : ' futari ';
  });
}

final _pronouns =
    RegExp(r'(僕|私|俺|君|彼|彼女|僕ら|私たち|みんな|これ|それ|あれ|きみ|ぼく|わたし|toki|hi) *は');
final _nounMarkers = RegExp(
    r'([\u3400-\u9fff]+さん|[\u3400-\u9fff]+|[\u3040-\u30ff]+ |[A-Za-z]+ )([はへ])');

String _lexical(String text) => text.replaceAllMapped(_units, (m) {
      final word = m[0]!,
          left = text.substring(0, m.start),
          right = text.substring(m.end);
      if (word == 'こんにちは') return ' konnichiwa ';
      if (word == '日時' && !_ends(left, ['今', '明', '昨', '先', '毎']))
        return ' nichiji ';
      if (word == '日の出' &&
          !_starts(right, ['会', '来', '発']) &&
          !_ends(left, ['今', '明', '昨', '先', '毎', 'あの', 'この', 'どの']))
        return ' hinode ';
      if (word == '彼の' && !_han.hasMatch(_last(left))) return ' kare no ';
      if (word == 'な人' && !_han.hasMatch(_first(right))) return 'な hito ';
      if (word.endsWith('が止む')) return word[0] + 'が yamu ';
      if (word.startsWith('一日に') && !left.endsWith('月'))
        return ' ichinichi に' + word.substring(3);
      if (word.startsWith('生の') && !_han.hasMatch(_last(left)))
        return ' nama の' + word.substring(2);
      if (word.endsWith('が開く')) return word[0] + 'が aku ';
      return word;
    });

String _pronoun(String text) {
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    final previous = i == 0 ? '' : text[i - 1];
    final next = i + 1 == text.length ? '' : text[i + 1];
    if (c == '君' &&
        (!_alnum.hasMatch(previous) || 'ともがをのには'.contains(previous)) &&
        (next.isEmpty || 'がはをのにとへも'.contains(next))) {
      out.write(' kimi ');
    } else {
      out.write(c);
    }
  }
  return out.toString();
}

// The dictionary still handles compounds, counters, names and unknown words.
// Only grammatical heads are rewritten, never all occurrences of a kanji.
String contextualJapaneseInput(
  String input, {
  String previous = '',
  String next = '',
  String Function(String)? romanizeGloss,
}) {
  var text = input.trim().replaceAllMapped(
      _gloss, (m) => ' ' + (romanizeGloss?.call(m[1]!) ?? m[1]!) + ' ');
  text = _lexical(text);
  text = _pronoun(text);
  text = text
      .replaceAllMapped(
        RegExp(r'(な|しい|良い|いい|長い|短い|この|その|あの|丸|また|あと|もう|今日も)一日'),
        (m) => m[1]! + ' ichinichi ',
      )
      .replaceAll('一日中', ' ichinichijuu ')
      .replaceAll('一日一日', ' ichinichi ichinichi ');
  text = _counters(text);
  text = _heads(text, previous, next);
  text = text
      .replaceAllMapped(_pronouns, (m) => m[1]! + ' wa ')
      .replaceAll('とでは', ' to de wa ');
  final source = text;
  text = text.replaceAllMapped(_nounMarkers, (m) {
    final noun = m[1]!, right = source.substring(m.end);
    final boundary =
        !_alnum.hasMatch(_first(right)) || _han.hasMatch(_first(right));
    if (boundary && ((noun != '時' && noun != '日') || m[2] == 'へ')) {
      return noun + ' ' + (m[2] == 'は' ? 'wa' : 'e') + ' ';
    }
    return m[0]!;
  });
  final travelSource = text;
  text = text.replaceAllMapped(RegExp(r'通った(?=道|通路|門|道路)'), (m) {
    // A destination before 通った can imply commuting (kayotta).
    return _ends(travelSource.substring(0, m.start),
            ['学校に', '大学に', '会社に', '塾に', '病院に'])
        ? m[0]!
        : ' tootta ';
  });
  // Orthographic lyric convention uses 'wo' for を, not other 'o' sounds.
  // Long vowels below are lexical exceptions rather than global oo/ou swaps.
  return text
      .replaceAll('を', ' wo ')
      .replaceAll('大阪', ' oosaka ')
      .replaceAll('大きな', ' ooki na ')
      .replaceAllMapped(RegExp(r'遠(かった|く|い)'),
          (m) => ' too' + ({'かった': 'katta', 'く': 'ku', 'い': 'i'}[m[1]]!) + ' ')
      .replaceAll('生きている', ' ikite iru ')
      .replaceAllMapped(RegExp(r'(同時|一緒)に'), (m) => m[1]! + ' に ')
      .replaceAll('時点で', ' 時点 で ')
      .replaceAll('さよなら', ' sayonara ')
      .replaceAll('って言葉', ' tte 言葉')
      .replaceAll('裂いて', ' saite ')
      .replaceAllMapped(RegExp(r'(この|その|あの)まま'), (m) => m[1]! + ' mama ');
}

String normalizeJapaneseOutput(String s) => expandVowels(s)
    .replaceAll('　', ' ')
    .replaceAll('、', ', ')
    .replaceAll('。', '.')
    .replaceAll('！', '!')
    .replaceAll('？', '?')
    .replaceAll('’', "'")
    .replaceAll('（', ' (')
    .replaceAll('）', ') ')
    .replaceAllMapped(RegExp(r'\s+([,.!?])'), (m) => m[1]!)
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _neighbour(List<Cue> cues, int i, int n) {
  if (n < 0 || n >= cues.length) return '';
  final a = cues[i].ms, b = cues[n].ms;
  if (a != null && b != null && (a - b).abs() >= 8000) return '';
  return cues[n].text.trim();
}

// Backwards-compatible cache migration: a legacy Latin row is auto-recomputed
// only if the OLD converter returns exactly that value. A differing or explicit
// user reading is protected, and the source text/timestamp always stays intact.
// A failed conversion keeps the previous reading instead of invalidating it.
Future<List<Cue>> readJapaneseCues(
  List<Cue> cues,
  Future<String> Function(String) convert, {
  bool migrateLegacy = false,
  Future<String> Function(String)? legacyConvert,
  String Function(String)? romanizeGloss,
}) async {
  if (!usesJapanese(cues)) return cues;
  for (var i = 0; i < cues.length; i++) {
    final c = cues[i];
    if (c.text.isEmpty ||
        c.readingVersion == -1 ||
        c.readingVersion == japaneseReadingVersion) continue;
    if (!_kana.hasMatch(c.text) && !_han.hasMatch(c.text)) continue;
    try {
      if (c.readingVersion == null && (migrateLegacy || c.latin != c.text)) {
        if (!migrateLegacy) continue;
        final old = expandVowels(await (legacyConvert ?? convert)(c.text));
        if (old != c.latin) {
          c.readingVersion = -1;
          continue;
        }
      }
      final input = contextualJapaneseInput(c.text,
          previous: _neighbour(cues, i, i - 1),
          next: _neighbour(cues, i, i + 1),
          romanizeGloss: romanizeGloss);
      String value;
      try {
        value = normalizeJapaneseOutput(await convert(input));
      } catch (_) {
        value = '';
      }
      bool usable(String s) =>
          s.isNotEmpty && !_han.hasMatch(s) && !_kana.hasMatch(s);
      if (!usable(value) && c.latin == c.text) {
        value =
            normalizeJapaneseOutput(await (legacyConvert ?? convert)(c.text));
      }
      if (usable(value)) {
        c.latin = value;
        c.readingVersion = japaneseReadingVersion;
      }
    } catch (_) {
      // Keep source and any prior reading. Another lookup may retry.
    }
  }
  return cues;
}
