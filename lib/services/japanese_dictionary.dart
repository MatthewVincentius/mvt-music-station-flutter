import 'package:kuroshiro/kuroshiro.dart';
import 'cues.dart';
import 'japanese_readings.dart';

// Same dictionary-backed entry point for app and standalone regression tests.
Future<List<Cue>> readings(List<Cue> lines, {
  bool migrateLegacy = false,
  Kuroshiro? initializedDictionary,
}) async {
  if (!usesJapanese(lines)) return lines;
  final k = initializedDictionary ?? await Kuroshiro().init();
  return readJapaneseCues(
    lines,
    (text) => k.convert(text, to: ConvertTo.romaji, mode: ConvertMode.spaced),
    migrateLegacy: migrateLegacy,
  );
}
