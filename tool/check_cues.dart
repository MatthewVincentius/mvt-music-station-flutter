import '../lib/services/cues.dart';
import '../lib/services/lyrics_match.dart';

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
  final signature = LyricsSignature.fromMetadata(
    'Example Singer - Sample Song (Official MV)', 'Example Singer - Topic', 180,
  );
  check(signature.titles.first == 'Sample Song' &&
      signature.artists.first == 'Example Singer', 'clean video metadata');
  final firstTake = LyricsSignature.fromMetadata(
    'Example Singer - Sample Song / THE FIRST TAKE', 'THE FIRST TAKE', 180,
  );
  check(firstTake.alternate && firstTake.titles.first == 'Sample Song' &&
      firstTake.artists.first == 'Example Singer', 'extract live performer');
  final anime = LyricsSignature.fromMetadata(
    'Example Anime ED [Sample Song] Full', 'Uploader', 180,
  );
  check(anime.titles.contains('Sample Song'), 'anime metadata title hint');
  final entries = [
    {'trackName': 'Different song', 'artistName': 'Example Singer',
      'duration': 180, 'plainLyrics': 'Wrong line'},
    {'trackName': 'Sample Song', 'artistName': 'Example Singer',
      'duration': 180, 'syncedLyrics': '',
      'plainLyrics': 'Sample line one\nSample line two'},
  ];
  final match = chooseLyrics(signature, entries);
  check(match != null && match.lines.length == 2 &&
      match.lines.first.text == 'Sample line one', 'empty synced uses plain');
  final timed = [
    {'trackName': 'Sample Song', 'artistName': 'Example Singer',
      'duration': 180, 'syncedLyrics': '[00:01]Synthetic one\n[00:03]Synthetic two\n[00:05]Synthetic three'}
  ];
  check(chooseLyrics(signature, timed)?.timed == true, 'safe timed match');
  check(chooseLyrics(firstTake, timed)?.lines.every((c) => c.ms == null) == true,
      'do not reuse studio clock for alternate performance');
  check(chooseLyrics(signature, [
    {'trackName': 'Sample Song', 'artistName': 'Unrelated artist',
      'duration': 210, 'plainLyrics': 'Wrong'}
  ]) == null, 'reject mismatched duration and artist');
  final episode = LyricsSignature.fromMetadata(
    'Sakurasou no Pet na Kanojo ED \u300cDAYS of DASH\u300d Full',
    'Future Episodes', 249,
  );
  final episodeChoice = chooseLyrics(episode, [
    {'trackName': 'DAYS of DASH', 'artistName': 'Suzuki Konomi',
      'duration': 251, 'plainLyrics': 'Synthetic test text'},
  ]);
  check(episodeChoice != null && !episodeChoice.timed,
      'anime video uploader differs from performer');
  final theme = {
    'trackName': 'DAYS of DASH', 'artistName': 'Konomi Suzuki',
    'duration': 251,
    'syncedLyrics': List.generate(13, (i) =>
        '[0${i ~/ 3}:${(i % 3 * 20).toString().padLeft(2, '0')}.25]line $i').join('\n'),
  };
  check(chooseLyrics(episode, [theme])?.lines.last.ms == 240250,
      'full ending retains timing with a different uploader');
  check(chooseLyrics(episode, [{...theme, 'duration': 230}]) == null,
      'reject a different length with an unknown uploader');
  check(chooseLyrics(LyricsSignature.fromMetadata(
      'Anime ED \u300cDAYS of DASH\u300d Full Live', 'Uploader', 249),
      [theme])?.timed == false, 'live ending does not use studio timestamps');
  final other = LyricsSignature.fromMetadata('Night Train', 'Another channel', 250);
  final train = {...theme, 'trackName': 'Night Train', 'artistName': 'Example'};
  check(chooseLyrics(other, [train])?.timed == true, 'ordinary upload');
  check(chooseLyrics(other, [{...train, 'syncedLyrics':
      '[00:00]a\n[00:01]b\n[00:02]c\n[00:03]d\n[00:04]e\n[00:05]f'}])
      ?.timed == false, 'reject truncated timestamps');
  final liveSignature = LyricsSignature.fromMetadata(
    'LiSA - \u7d05\u84ee\u83ef / THE FIRST TAKE', 'THE FIRST TAKE', 330,
  );
  check(liveSignature.titles.first == '\u7d05\u84ee\u83ef' && liveSignature.artists.first == 'LiSA',
      'first take title and original performer');
  final liveResult = chooseLyrics(liveSignature, [
    {'trackName': '\u7d05\u84ee\u83ef', 'artistName': 'LiSA',
      'duration': 238, 'syncedLyrics': '[00:01]Synthetic live test'},
  ]);
  check(liveResult != null && !liveResult.timed && liveResult.lines.first.ms == null,
      'live version shows untimed text, never uses shorter studio timing');
  print('21 lyric checks passed');
}
