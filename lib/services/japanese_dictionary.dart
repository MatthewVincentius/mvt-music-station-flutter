import 'package:kuroshiro/kuroshiro.dart';
import 'cues.dart';
import 'japanese_readings.dart';

// Kuromoji 1.0.5 can run out of memory on an ideographic comma at the end
// of a line. Send Japanese lexical spans only; preserve punctuation and Latin
// outside the tokenizer. Context preprocessing still sees the whole line.
final _lexicalSpan = RegExp(
    r'[\u3005\u303b\u3041-\u3096\u3099-\u309f\u30a1-\u30fa\u30fc-\u30ff\u3400-\u9fff]+');
final _displayUnit = RegExp(
  r'一度|誕生日|時計台|[晴生離忘疲流壊倒揺]れた|生まれた|[引咲泣歩書聞届続吹]い[てた]|(?<=て)きた',
);

Future<String> safeJapaneseDictionaryConvert(
  Kuroshiro dictionary,
  String text, {
  bool joinDisplayTokens = false,
}) async {
  Future<String> convert(String s, ConvertMode mode) => s.isEmpty
      ? Future.value('')
      : dictionary.convert(s, to: ConvertTo.romaji, mode: mode);
  final result = StringBuffer();
  var cursor = 0;
  for (final match in _lexicalSpan.allMatches(text)) {
    result.write(text.substring(cursor, match.start));
    final lexical = match[0]!;
    if (!joinDisplayTokens) {
      result.write(await convert(lexical, ConvertMode.spaced));
    } else {
      var part = 0;
      for (final unit in _displayUnit.allMatches(lexical)) {
        result.write(await convert(
            lexical.substring(part, unit.start), ConvertMode.spaced));
        result.write(' ' + await convert(unit[0]!, ConvertMode.normal) + ' ');
        part = unit.end;
      }
      result.write(await convert(lexical.substring(part), ConvertMode.spaced));
    }
    cursor = match.end;
  }
  result.write(text.substring(cursor));
  return result.toString();
}

// Same dictionary-backed entry point for app and standalone regression tests.
Future<List<Cue>> readings(
  List<Cue> lines, {
  bool migrateLegacy = false,
  Kuroshiro? initializedDictionary,
}) async {
  if (!usesJapanese(lines)) return lines;
  final k = initializedDictionary ?? await Kuroshiro().init();
  return readJapaneseCues(
    lines,
    (text) => safeJapaneseDictionaryConvert(k, text, joinDisplayTokens: true),
    migrateLegacy: migrateLegacy,
    legacyConvert: (text) => safeJapaneseDictionaryConvert(k, text),
    romanizeGloss: kanaToRomaji,
  );
}
