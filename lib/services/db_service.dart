import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/track.dart';

class DbService {
  static Database? _db;
  static Future<void> _mediaTables(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS downloads (id TEXT PRIMARY KEY, track TEXT NOT NULL, file TEXT NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS lyrics (id TEXT PRIMARY KEY, body TEXT NOT NULL)');
  }

  static Future<Database> get db async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    final dbPath = p.join(dir, 'mvt-music-station.sqlite');
    _db = await openDatabase(
      dbPath,
      version: 2,
      onUpgrade: (db, old, next) async {
        if (old < 2) await _mediaTables(db);
      },
      onCreate: (database, version) async {
        await _mediaTables(database);
        await database.execute('''
          CREATE TABLE IF NOT EXISTS settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          );
        ''');
        await database.execute('''
          CREATE TABLE IF NOT EXISTS playlists (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            cover_url TEXT DEFAULT '',
            created_at INTEGER DEFAULT (strftime('%s','now'))
          );
        ''');
        await database.execute('''
          CREATE TABLE IF NOT EXISTS playlist_tracks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            playlist_id INTEGER NOT NULL,
            track_key TEXT NOT NULL,
            source TEXT NOT NULL,
            youtube_id TEXT DEFAULT '',
            spotify_id TEXT DEFAULT '',
            title TEXT NOT NULL,
            artist TEXT DEFAULT '',
            album TEXT DEFAULT '',
            duration_sec INTEGER DEFAULT 0,
            thumbnail TEXT DEFAULT '',
            position INTEGER DEFAULT 0,
            FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE,
            UNIQUE(playlist_id, track_key)
          );
        ''');
        await database.execute('''
          CREATE TABLE IF NOT EXISTS liked_tracks (
            track_key TEXT PRIMARY KEY,
            source TEXT NOT NULL,
            youtube_id TEXT DEFAULT '',
            spotify_id TEXT DEFAULT '',
            title TEXT NOT NULL,
            artist TEXT DEFAULT '',
            album TEXT DEFAULT '',
            duration_sec INTEGER DEFAULT 0,
            thumbnail TEXT DEFAULT '',
            liked_at INTEGER DEFAULT (strftime('%s','now'))
          );
        ''');
        await database.execute('''
          CREATE TABLE IF NOT EXISTS play_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            track_key TEXT NOT NULL,
            source TEXT NOT NULL,
            youtube_id TEXT DEFAULT '',
            spotify_id TEXT DEFAULT '',
            title TEXT NOT NULL,
            artist TEXT DEFAULT '',
            album TEXT DEFAULT '',
            duration_sec INTEGER DEFAULT 0,
            thumbnail TEXT DEFAULT '',
            played_at INTEGER DEFAULT (strftime('%s','now'))
          );
        ''');
      },
    );
    return _db!;
  }

  static Future<String> getSetting(String key, [String fallback = '']) async {
    final d = await db;
    final rows = await d.query('settings', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return fallback;
    return (rows.first['value'] as String?) ?? fallback;
  }

  static Future<void> setSetting(String key, String value) async {
    final d = await db;
    await d.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<List<PlaylistItem>> listPlaylists() async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT p.id, p.name, p.cover_url,
             (SELECT COUNT(*) FROM playlist_tracks pt WHERE pt.playlist_id = p.id) AS track_count
      FROM playlists p
      ORDER BY p.id DESC
    ''');
    return rows.map(PlaylistItem.fromMap).toList();
  }

  static Future<int> createPlaylist(String name) async {
    final d = await db;
    return d.insert('playlists', {'name': name.trim()});
  }

  static Future<void> renamePlaylist(int playlistId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final d = await db;
    await d.update(
      'playlists',
      {'name': trimmed},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  static Future<void> deletePlaylist(int playlistId) async {
    final d = await db;
    await d.delete('playlist_tracks', where: 'playlist_id = ?', whereArgs: [playlistId]);
    await d.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
  }

  static Future<List<TrackItem>> listPlaylistTracks(int playlistId) async {
    final d = await db;
    final rows = await d.query(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'position ASC, id ASC',
    );
    return rows.map(TrackItem.fromMap).toList();
  }

  static Future<bool> addTrackToPlaylist(int playlistId, TrackItem track) async {
    final d = await db;
    final count = Sqflite.firstIntValue(await d.rawQuery(
      'SELECT COUNT(*) FROM playlist_tracks WHERE playlist_id = ?',
      [playlistId],
    )) ?? 0;
    final id = await d.insert(
      'playlist_tracks',
      {
        'playlist_id': playlistId,
        ...track.toMap(),
        'position': count,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return id > 0;
  }

  static Future<void> removeTrackFromPlaylist(int playlistId, String trackKey) async {
    final d = await db;
    await d.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND track_key = ?',
      whereArgs: [playlistId, trackKey],
    );
  }

  static Future<List<TrackItem>> listLikes() async {
    final d = await db;
    final rows = await d.query('liked_tracks', orderBy: 'liked_at DESC');
    return rows.map(TrackItem.fromMap).toList();
  }

  static Future<bool> toggleLike(TrackItem track) async {
    final d = await db;
    final existing = await d.query('liked_tracks', where: 'track_key = ?', whereArgs: [track.trackKey]);
    if (existing.isNotEmpty) {
      await d.delete('liked_tracks', where: 'track_key = ?', whereArgs: [track.trackKey]);
      return false;
    }
    await d.insert('liked_tracks', track.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  }

  static Future<List<TrackItem>> listHistory({int limit = 50}) async {
    final d = await db;
    final rows = await d.query('play_history', orderBy: 'id DESC', limit: limit);
    return rows.map(TrackItem.fromMap).toList();
  }

  static Future<void> addHistory(TrackItem track) async {
    final d = await db;
    await d.insert('play_history', track.toMap());
  }
}
