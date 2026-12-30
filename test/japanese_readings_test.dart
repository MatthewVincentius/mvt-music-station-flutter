import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuroshiro/kuroshiro.dart';
import '../lib/services/cues.dart';
import '../lib/services/japanese_readings.dart';
import '../lib/services/lyrics.dart' show readings;

String compact(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('context is restricted to standalone day and time heads', () {
    expect(contextualJapaneseInput('あの時に'), contains(' toki '));
    expect(contextualJapaneseInput('あの日に'), contains(' hi '));
    for (final word in ['時間', '時代', '時計', '時雨', '時点', '日記',
      '日常', '日曜日', '毎日', '誕生日', '日本語', '日付', '日数']) {
      expect(contextualJapaneseInput('あの' + word + 'に'), contains(word), reason: word);
    }
    expect(contextualJapaneseInput('時間（とき）を'), contains('とき'));
    expect(contextualJapaneseInput('時間（じかん）が'), contains('じかん'));
    expect(contextualJapaneseInput('一日に一度'), contains(' ichinichi '));
    expect(contextualJapaneseInput('五月一日'), contains('一日'));
    expect(contextualJapaneseInput('一日中'), contains(' ichinichijuu '));
    expect(contextualJapaneseInput('六時間だけ'), contains('rokujikan'));
    expect(contextualJapaneseInput('十日に'), contains('tooka'));
    expect(contextualJapaneseInput('時', previous: 'あの'), contains(' toki '));
    expect(contextualJapaneseInput('日', previous: 'ある'), contains(' hi '));
    expect(contextualJapaneseInput('田中君は'), contains('田中君'));
    expect(contextualJapaneseInput('君は'), contains('kimi wa'));
    expect(contextualJapaneseInput('夢 (yeah)'), contains('(yeah)'));
    expect(contextualJapaneseInput('あの日常を'), contains('日常'));
    expect(normalizeJapaneseOutput('  sō  !  '), 'sou!');
  });

  test('versioned cache migration preserves manual and unknown readings, cue times', () async {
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
    expect(result[0].latin, 'ano toki ni');
    expect(result[0].readingVersion, japaneseReadingVersion);
    expect(result[1].latin, 'my custom pronunciation');
    expect(result[1].readingVersion, -1);
    expect(result[2].latin, 'explicit');
    expect(result.map((c) => c.ms), [1500, 4500, 6500, 7500]);
    expect(result.map((c) => c.text), ['あの時に', 'あの日に', 'その時は', 'hello']);
    expect(needsJapaneseMigration(result), isFalse);
    final roundtrip = result.map((c) => Cue.fromJson(c.json())).toList();
    final edit = edited(roundtrip, 'manual replacement\nmy custom pronunciation\nexplicit\nhello', false);
    expect(edit[0].readingVersion, -1);
    final reread = await readJapaneseCues(edit, (_) async => 'wrong', migrateLegacy: true);
    expect(reread[0].latin, 'manual replacement');
  });

  test('neighbor context only inside eight seconds; converter failure keeps reading', () async {
    final close = [Cue('あの', 1000), Cue('時', 4000)];
    final far = [Cue('あの', 1000), Cue('時', 10000)];
    final saw = <String>[];
    Future<String> convert(String s) async { saw.add(s); return 'reading'; }
    await readJapaneseCues(close, convert);
    expect(saw.last, contains(' toki '));
    saw.clear();
    await readJapaneseCues(far, convert);
    expect(saw.last, '時');
    final old = [Cue('あの時に', 1500, 'ano ji ni')];
    await readJapaneseCues(old, (_) async => throw StateError('offline'), migrateLegacy: true);
    expect(old.single.latin, 'ano ji ni');
    expect(old.single.readingVersion, isNull);
  });

  test('real Android Kuroshiro entry point; shared 200-case independent corpus', () async {
    final cases = File('test/japanese_readings_cases.txt').readAsLinesSync()
        .where((s) => s.isNotEmpty).map((s) => s.split('|')).toList();
    expect(cases.length, 200);
    final rows = [
      for (var i = 0; i < cases.length; i++) Cue(cases[i][1], i*10000),
      Cue('うた', cases.length*10000),
    ];
    final legacy = Kuroshiro();
    await legacy.init();
    var before = 0, after = 0, exact = 0;
    final expected = cases.map((v) => compact(v[2])).toList();
    for (var i = 0; i < cases.length; i++) {
      final result = expandVowels(await legacy.convert(rows[i].text,
          to: ConvertTo.romaji, mode: ConvertMode.spaced));
      if (compact(result) == expected[i]) before++;
    }
    final result = await readings(rows);
    for (var i = 0; i < cases.length; i++) {
      if (compact(result[i].latin) == expected[i]) after++;
      if (result[i].latin == cases[i][2]) exact++;
      expect(result[i].text, cases[i][1]);
      expect(result[i].ms, i*10000);
    }
    // Shared corpus is scored, never represented as perfect unless it really is.
    print('Android Japanese corpus: before=$before after=$after/200 exact=$exact/200');
    expect(after, greaterThanOrEqualTo(before));
    final byText = {for (final c in result) c.text: compact(c.latin)};
    expect(byText['あの時に'], 'anotokini');
    expect(byText['あの日に'], 'anohini');
    expect(byText['時間がない'], contains('jikan'));
    expect(byText['日曜日に'], contains('nichiyoubi'));
    expect(byText['時間(とき)の中'], contains('toki'));
    expect(byText['時間（じかん）が'], contains('jikan'));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
