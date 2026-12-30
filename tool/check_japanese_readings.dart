import 'dart:io';
import 'package:kuroshiro/kuroshiro.dart';
import '../lib/services/cues.dart';
import '../lib/services/japanese_dictionary.dart';

String compact(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main() async {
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
