import '../lib/services/cues.dart';

void check(bool value, String name) {
  if (!value) throw StateError(name);
}

void main() {
  final base = parseLyrics('[00:01.25]watashi ha\n[00:04.5]clear ocean');
  final fixed = edited(base, 'watashi wa\nclear  ocean', false);
  check(
    fixed.first.text == 'watashi ha' && fixed.first.latin == 'watashi wa',
    'original preserved',
  );
  check(fixed.first.ms == 1250 && fixed.last.ms == 4500, 'timing preserved');
  final heard = [
    Cue('intro speech', 0),
    Cue('watashi wa', 11250),
    Cue('clear ocean', 14500),
  ];
  final live = alignCues(fixed, heard);
  check(live.first.ms == 11250 && live.last.ms == 14500, 'live intro');
  final manual = alignCues(parseLyrics('watashi wa\nclear ocean'), heard);
  check(manual.last.ms == 14500, 'manual sync');
  var refused = false;
  try {
    alignCues(base, [Cue('unrelated', 0)]);
  } on StateError {
    refused = true;
  }
  check(refused && base.first.ms == 1250, 'no false match');
  check(
    expandVowels('minna mo s\u014d nara ii na') == 'minna mo sou nara ii na',
    'long vowels',
  );
  print('6 lyric checks passed');
}
