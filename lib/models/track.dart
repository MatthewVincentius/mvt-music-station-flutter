class TrackItem {
  final String trackKey;
  final String source;
  final String youtubeId;
  final String spotifyId;
  final String title;
  final String artist;
  final String album;
  final int durationSec;
  final String thumbnail;

  const TrackItem({
    required this.trackKey,
    this.source = 'youtube',
    this.youtubeId = '',
    this.spotifyId = '',
    required this.title,
    required this.artist,
    this.album = '',
    this.durationSec = 0,
    this.thumbnail = '',
  });

  factory TrackItem.fromMap(Map<String, Object?> map) => TrackItem(
        trackKey: (map['track_key'] ?? '') as String,
        source: (map['source'] ?? 'youtube') as String,
        youtubeId: (map['youtube_id'] ?? '') as String,
        spotifyId: (map['spotify_id'] ?? '') as String,
        title: (map['title'] ?? '') as String,
        artist: (map['artist'] ?? '') as String,
        album: (map['album'] ?? '') as String,
        durationSec: (map['duration_sec'] ?? 0) as int,
        thumbnail: (map['thumbnail'] ?? '') as String,
      );

  Map<String, Object?> toMap() => {
        'track_key': trackKey,
        'source': source,
        'youtube_id': youtubeId,
        'spotify_id': spotifyId,
        'title': title,
        'artist': artist,
        'album': album,
        'duration_sec': durationSec,
        'thumbnail': thumbnail,
      };
}

class PlaylistItem {
  final int id;
  final String name;
  final String coverUrl;
  final int trackCount;

  const PlaylistItem({
    required this.id,
    required this.name,
    this.coverUrl = '',
    this.trackCount = 0,
  });

  factory PlaylistItem.fromMap(Map<String, Object?> map) => PlaylistItem(
        id: (map['id'] ?? 0) as int,
        name: (map['name'] ?? '') as String,
        coverUrl: (map['cover_url'] ?? '') as String,
        trackCount: (map['track_count'] ?? 0) as int,
      );
}
