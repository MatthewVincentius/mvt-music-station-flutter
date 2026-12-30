import 'dart:io';
import 'package:kuroshiro/kuroshiro.dart';
import '../lib/services/cues.dart';
import '../lib/services/japanese_readings.dart';

String compact(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main() async {
  check(contextualJapaneseInput('あの時に').contains(' toki '), 'standalone time');
  check(contextualJapaneseInput('あの日に').contains(' hi '), 'standalone day');
  for (final word in ['時間', '時代', '時計', '時雨', '時点', '日記',
    '日常', '日曜日', '毎日', '誕生日', '日本語', '日付', '日数']) {
    check(contextualJapaneseInput('あの' + word + 'に').contains(word), 'compound: ' + word);
  }
  check(contextualJapaneseInput('時間（とき）を').contains('とき'), 'furigana toki');
  check(contextualJapaneseInput('時間（じかん）が').contains('じかん'), 'furigana jikan');
  check(contextualJapaneseInput('一日に一度').contains(' ichinichi '), 'duration');
  check(contextualJapaneseInput('五月一日').contains('一日'), 'calendar date');
  check(contextualJapaneseInput('一日中').contains(' ichinichijuu '), 'full day');
  check(contextualJapaneseInput('六時間だけ').contains('rokujikan'), 'hours');
  check(contextualJapaneseInput('十日に').contains('tooka'), 'tenth day');
  check(contextualJapaneseInput('時', previous: 'あの').contains(' toki '), 'neighbor time');
  check(contextualJapaneseInput('日', previous: 'ある').contains(' hi '), 'neighbor day');
  check(contextualJapaneseInput('田中君は').contains('田中君'), 'name');
  check(normalizeJapaneseOutput(contextualJapaneseInput('君は')).contains('kimi wa'), 'pronoun');
  check(contextualJapaneseInput('夢 (yeah)').contains('(yeah)'), 'backing vocal');
  check(contextualJapaneseInput('あの日常を').contains('日常'), 'daily life compound');
  check(normalizeJapaneseOutput('  sō  !  ') == 'sou!', 'punctuation');
  print('Context, compounds, annotation and punctuation checks passed.');

  final rows = [
    Cue.fromJson(['あの時に', 1500, 'ano ji ni']),
    Cue.fromJson(['あの日に', 4500, 'my custom pronunciation']),
    Cue('その時は', 6500, 'explicit', -1),
    Cue('hello', 7500),
  ];
  final result = await readJapaneseCues(rows, (s) async {
    if (s == 'あの時に') return 'ano ji ni';
    if (s == 'あの日に') return 'ano nichi ni';
    if (s.contains(' toki ')) return 'ano toki ni';
    throw StateError('unexpected conversion ' + s);
  }, migrateLegacy: true);
  check(result[0].latin == 'ano toki ni' &&
      result[0].readingVersion == japaneseReadingVersion, 'legacy migration');
  check(result[1].latin == 'my custom pronunciation' &&
      result[1].readingVersion == -1, 'legacy manual');
  check(result[2].latin == 'explicit', 'explicit manual');
  check(result.map((c) => c.ms).join(',') == '1500,4500,6500,7500', 'preserved times');
  check(result.map((c) => c.text).join('|') == 'あの時に|あの日に|その時は|hello', 'source text');
  check(!needsJapaneseMigration(result), 'versioned cache not repeated');
  final roundtrip = result.map((c) => Cue.fromJson(c.json())).toList();
  final edit = edited(roundtrip, 'manual replacement\nmy custom pronunciation\nexplicit\nhello', false);
  check(edit[0].readingVersion == -1, 'manual edit tagged');
  final reread = await readJapaneseCues(edit, (_) async => 'wrong', migrateLegacy: true);
  check(reread[0].latin == 'manual replacement', 'manual reading preserved');

  final close = [Cue('あの', 1000), Cue('時', 4000)];
  final far = [Cue('あの', 1000), Cue('時', 10000)];
  final saw = <String>[];
  Future<String> convert(String s) async { saw.add(s); return 'reading'; }
  await readJapaneseCues(close, convert);
  check(saw.last.contains(' toki '), 'near context');
  saw.clear();
  await readJapaneseCues(far, convert);
  check(saw.last == '時', 'distant context ignored');
  final old = [Cue('あの時に', 1500, 'ano ji ni')];
  await readJapaneseCues(old, (_) async => throw StateError('offline'), migrateLegacy: true);
  check(old.single.latin == 'ano ji ni' && old.single.readingVersion == null, 'failed conversion preserves cache');
  print('Cache, timing, manual edit and context-range checks passed.');

  final cases = File('tool/japanese_readings_cases.txt').readAsLinesSync()
      .where((s) => s.isNotEmpty).map((s) => s.split('|')).toList();
  check(cases.length == 200, 'shared corpus size');
  final cues = [
    for (var i = 0; i < cases.length; i++) Cue(cases[i][1], i*10000),
    Cue('うた', cases.length*10000),
  ];
  // Use one initialized dictionary to avoid holding two large Kuromoji copies.
  print('Initializing embedded Kuroshiro dictionary once.');
  final dictionary = await Kuroshiro().init();
  print('Dictionary initialized.');
  var before = 0, after = 0, exact = 0;
  final expected = cases.map((v) => compact(v[2])).toList();
  final oldReadings = <String>[];
  for (var i = 0; i < cases.length; i++) {
    final old = expandVowels(await dictionary.convert(cues[i].text,
        to: ConvertTo.romaji, mode: ConvertMode.spaced));
    oldReadings.add(old);
    if (compact(old) == expected[i]) before++;
  }
  final converted = await readings(cues, initializedDictionary: dictionary);
  for (var i = 0; i < cases.length; i++) {
    if (compact(converted[i].latin) == expected[i]) after++;
    else print('Mismatch: ' + cases[i][1] + ' expected=' + cases[i][2] +
        ' old=' + oldReadings[i] + ' actual=' + converted[i].latin);
    if (converted[i].latin == cases[i][2]) exact++;
    check(converted[i].text == cases[i][1] && converted[i].ms == i*10000, 'source/timing preserved');
  }
  print('Android Japanese corpus: before=$before after=$after/200 exact=$exact/200');
  check(after >= before, 'corpus accuracy must not regress');
  final byText = {for (final c in converted) c.text: compact(c.latin)};
  check(byText['あの時に'] == 'anotokini', 'actual toki reading');
  check(byText['あの日に'] == 'anohini', 'actual hi reading');
  check(byText['時間がない']!.contains('jikan'), 'actual time compound');
  check(byText['日曜日に']!.contains('nichiyoubi'), 'actual weekday');
  check(byText['時間(とき)の中']!.contains('toki'), 'actual explicit toki');
  check(byText['時間（じかん）が']!.contains('jikan'), 'actual explicit jikan');
  print('Real contextual Japanese entry-point checks passed.');
}
