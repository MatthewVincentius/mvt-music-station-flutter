import 'widgets/music_scroll.dart';
import 'widgets/song_tools.dart';
import 'screens/search_screen.dart';
import 'widgets/hidden_yt_player.dart';
import 'package:flutter/material.dart';
import 'models/track.dart';
import 'screens/settings_screen.dart';
import 'package:audio_service/audio_service.dart';
import 'services/audio_service.dart';
import 'services/media_handler.dart';
import 'services/playback_diagnostics.dart';
import 'services/playback_diagnostic_ring.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'services/db_service.dart';
import 'services/ytmusic_api.dart';
import 'theme/palettes.dart';
import 'widgets/splash_screen.dart';
import 'widgets/visualizer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PlaybackDiagnostics.instance.initialize();
  try {
    final handler = await AudioService.init(
      builder: () => MvtAudioHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.mvt.musicstation.audio',
        androidNotificationChannelName: 'MVT Music Station Playback',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        androidNotificationIcon: 'mipmap/ic_launcher',
      ),
    );
    MvtAudioController.mediaHandler = handler;
    PlaybackDiagnostics.instance.record(PlaybackDiagEvent.serviceInit,
      {'serviceStatus':'initialized','serviceInitialized':true});
  } catch (_) {
    // The UI can remain usable in the foreground, but do not silently promise
    // background playback without an initialized media service.
    MvtAudioController.mediaServiceInitFailed = true;
    PlaybackDiagnostics.instance.record(PlaybackDiagEvent.serviceInit,
      {'serviceStatus':'failed','serviceInitialized':false});
  }
  ErrorWidget.builder = (FlutterErrorDetails details) => Material(
        color: const Color(0xFF130C21),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SingleChildScrollView(
              child: Text(
                'Error:\n${details.exceptionAsString()}',
                style: const TextStyle(color: Colors.pinkAccent, fontSize: 12),
              ),
            ),
          ),
        ),
      );
  runApp(const MvtMobileApp());
}

class MvtMobileApp extends StatefulWidget {
  const MvtMobileApp({super.key});

  @override
  State<MvtMobileApp> createState() => _MvtMobileAppState();
}

class _MvtMobileAppState extends State<MvtMobileApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  bool _showingError = false;
  bool _warnedMediaService = false;
  bool _visible = true;
  bool _wasWebRoute = false;
  final _webRouteObserver = RouteObserver<ModalRoute<dynamic>>();

  void _selectTab(int tab) {
    if (tab != 2) _audio.setWebSurfaceVisible(false);
    if (mounted) setState(() => _tab = tab);
  }
  int _lastFrame = 0;
  final _clock = Stopwatch()..start();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _audio.setPlaybackForeground(state == AppLifecycleState.resumed);
    PlaybackDiagnostics.instance.record(PlaybackDiagEvent.lifecycle,
      {'lifecycle':state.name});
    _audio.recordDiagnosticState(PlaybackDiagEvent.state, force:true);
    if (state == AppLifecycleState.paused || state == AppLifecycleState.resumed) {
      unawaited(PlaybackDiagnostics.instance.snapshotPlatform());
    }
    if (_visible && mounted) setState(() {});
  }

  void _refreshPlayer() {
    if (!mounted || !_visible) return;
    final newWebRoute = _audio.isWebRoute && !_wasWebRoute;
    _wasWebRoute = _audio.isWebRoute;
    if (newWebRoute && _tab != 2) _tab = 2;
    if (!_warnedMediaService && _audio.wantsPlayback &&
        MvtAudioController.mediaServiceInitFailed &&
        defaultTargetPlatform == TargetPlatform.android) {
      _warnedMediaService = true;
      _messenger.currentState?.showSnackBar(SnackBar(content: Text(tr(
        'Layanan media Android gagal dimulai. Pemutaran di latar belakang mungkin terhenti.',
        'Android media service failed to initialize. Background playback may stop.',
      ))));
    }
    if (_audio.errorMessage != null && !_showingError) {
      _showingError = true;
      _messenger.currentState?.showSnackBar(
        SnackBar(
          content: Text(_audio.issue.message(_lang=='en')),
          action: SnackBarAction(label: tr('Coba lagi', 'Retry'), onPressed: _audio.retry),
          duration: const Duration(seconds: 8),
        ),
      );
    } else if (_audio.errorMessage == null && _showingError) {
      _showingError = false;
      _messenger.currentState?.hideCurrentSnackBar();
    }
    final now = _clock.elapsedMilliseconds;
    if (_audio.isPlaying && !_audio.isLoading && now - _lastFrame < (_lite ? 240 : 75)) return;
    _lastFrame = now;
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _audio.removeListener(_refreshPlayer);
    _searchCtrl.dispose();
    super.dispose();
  }

  final MvtAudioController _audio =
      MvtAudioController.instance ?? MvtAudioController();
  String _themeId = 'grad_neon_mvt';
  String _lang = 'id';
  bool _darkMode = true;
  bool _lite = false;
  int _speed = 100;
  ScrollPhysics get _scroll => MusicScrollPhysics(_speed, parent: const AlwaysScrollableScrollPhysics());
  int _tab = 0;
  bool _showSplash = true;
  double? _seekPreviewMs;
  String? _seekPreviewKey;

  static const List<String> _moods = ['Semua', 'Relax', 'Feel good', 'Energize', 'Chill', 'J-Pop', 'Pop'];
  String _selectedMood = 'Semua';

  List<TrackItem> _searchResults = [];
  List<HomeShelf> _shelves = [];
  final Set<int> _expandedShelves = <int>{};
  bool _searching = false;
  bool _loadingRecs = false;
  String? _feedError;
  final TextEditingController _searchCtrl = TextEditingController();

  List<TrackItem> _likes = [];
  Set<String> _likedKeys = {};
  List<TrackItem> _history = [];
  List<PlaylistItem> _playlists = [];

  ThemePalette get _palette => paletteById(_themeId);
  String tr(String id, String en) => _lang == 'en' ? en : id;

  @override
  void initState() {
    super.initState();
    MvtAudioController.mediaHandler?.attach(_audio);
    WidgetsBinding.instance.addObserver(this);
    _audio.addListener(_refreshPlayer);
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final splashMin = Future.delayed(const Duration(milliseconds: 2400));
    final theme = await DbService.getSetting('THEME_ID', 'grad_neon_mvt');
    final lang = await DbService.getSetting('LANGUAGE', 'id');
    final dark = await DbService.getSetting('DARK_MODE', '1');
    final lite = await DbService.getSetting('LITE_MODE', '0');
    final speed = int.tryParse(await DbService.getSetting('SCROLL_SPEED', '100'));
    final likes = await DbService.listLikes();
    final history = await DbService.listHistory();
    final playlists = await DbService.listPlaylists();
    if (!mounted) return;
    setState(() {
      _themeId = theme;
      _lang = lang == 'en' ? 'en' : 'id';
      _darkMode = dark != '0';
      _lite = lite == '1';
      if (speed != null && [50,75,100,150,200].contains(speed)) _speed = speed;
      _likes = likes;
      _likedKeys = likes.map((e) => e.trackKey).toSet();
      _history = history;
      _playlists = playlists;
    });
    _loadHomeShelves();
    await splashMin;
    if (mounted) setState(() => _showSplash = false);
  }

  Future<void> _loadHomeShelves() async {
    if (_loadingRecs) return;
    setState(() {
      _loadingRecs = true;
      _feedError = null;
    });
    try {
      if (_selectedMood != 'Semua') {
        final moodTracks = await _audio.searchYouTube('$_selectedMood music');
        if (mounted) {
          setState(() {
            _expandedShelves.clear();
            _shelves = [
              HomeShelf('$_selectedMood mixes', moodTracks, isCompact: true),
              HomeShelf('Music videos for you', moodTracks.reversed.toList()),
            ];
          });
        }
      } else {
        final shelves = await _audio.loadHomeShelves(history: _history, likes: _likes);
        if (mounted) {
          setState(() {
            _expandedShelves.clear();
            _shelves = shelves;
            _feedError = YtMusicApi.lastHomeAuthError;
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _feedError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingRecs = false);
    }
  }

  Future<void> _setTheme(String id) async {
    setState(() => _themeId = id);
    await DbService.setSetting('THEME_ID', id);
  }

  Future<void> _setLang(String code) async {
    setState(() => _lang = code);
    await DbService.setSetting('LANGUAGE', code);
  }

  Future<void> _setDarkMode(bool dark) async {
    setState(() => _darkMode = dark);
    await DbService.setSetting('DARK_MODE', dark ? '1' : '0');
  }

  Widget _bentoCard({
    required Widget child,
    Color? accent,
    EdgeInsetsGeometry margin = const EdgeInsets.fromLTRB(12, 6, 12, 8),
    EdgeInsetsGeometry padding = const EdgeInsets.only(bottom: 10),
    double radius = 24,
  }) {
    final c = accent ?? _palette.c2;
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: _palette.bgSurfaceFor(_darkMode),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: _palette.neonBorder(c, _darkMode), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: c.withOpacity(_darkMode ? 0.14 : 0.10),
            blurRadius: 20,
            spreadRadius: -4,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }

  Future<void> _refreshLibrary() async {
    final likes = await DbService.listLikes();
    final history = await DbService.listHistory();
    final playlists = await DbService.listPlaylists();
    if (!mounted) return;
    setState(() {
      _likes = likes;
      _likedKeys = likes.map((e) => e.trackKey).toSet();
      _history = history;
      _playlists = playlists;
    });
  }

  Future<void> _doSearch(String q) async {
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      setState(() => _searchResults = []);
      await _loadHomeShelves();
      return;
    }
    setState(() {
      _searching = true;
      _feedError = null;
    });
    try {
      final res = await _audio.searchYouTube(trimmed);
      if (mounted) setState(() => _searchResults = res);
    } catch (e) {
      if (mounted) setState(() => _feedError = e.toString());
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _playFromCard(BuildContext ctx, TrackItem t, {List<TrackItem>? contextQueue}) async {
    await _audio.playTrack(t, contextQueue: contextQueue);
    await _refreshLibrary();
  }

  Future<void> _toggleLike(TrackItem track) async {
    await DbService.toggleLike(track);
    await _refreshLibrary();
  }

  Future<void> _showVolumeDialog(BuildContext ctx, BuildContext anchorCtx) async {
    double leftPos = MediaQuery.of(ctx).size.width - 96;
    double topPos = MediaQuery.of(ctx).size.height - 300;
    final box = anchorCtx.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      final pos = box.localToGlobal(Offset.zero);
      final centerX = pos.dx + box.size.width / 2;
      leftPos = centerX - 19;
      topPos = pos.dy - 154;
    }
    await showGeneralDialog(
      context: ctx,
      barrierDismissible: true,
      barrierLabel: 'Close volume',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (_, __, ___) => StatefulBuilder(
        builder: (_, setDlg) => Stack(
          children: [
            Positioned(left: leftPos, top: topPos, width: 38,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(_audio.volume * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        shadows: [Shadow(color: Colors.black87, blurRadius: 6)],
                      ),
                    ),
                    const SizedBox(height: 2),
                    SizedBox(
                      height: 130,
                      width: 34,
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: SliderTheme(
                          data: SliderTheme.of(ctx).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                            activeTrackColor: _palette.c1,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: _palette.c1,
                          ),
                          child: Slider(
                            value: _audio.volume,
                            onChanged: (v) {
                              _audio.setVolume(v);
                              setDlg(() {});
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddToPlaylistDialog(BuildContext ctx, TrackItem track) async {
    await showModalBottomSheet(
      context: ctx,
      backgroundColor: _palette.bgSurface,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                tr('Tambahkan ke Playlist', 'Add to Playlist'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.add),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _createPlaylistDialog(ctx);
                },
              ),
            ),
            ..._playlists.map(
              (pl) => ListTile(
                leading: Icon(Icons.queue_music, color: _palette.c3),
                title: Text(pl.name),
                subtitle: Text('${pl.trackCount} ${tr('lagu', 'songs')}'),
                onTap: () async {
                  await DbService.addTrackToPlaylist(pl.id, track);
                  await _refreshLibrary();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createPlaylistDialog(BuildContext ctx) async {
    final ctrl = TextEditingController();
    await showDialog(
      context: ctx,
      builder: (_) => AlertDialog(
        backgroundColor: _palette.bgSurface,
        title: Text(tr('Playlist Baru', 'New Playlist')),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            hintText: tr('Nama playlist...', 'Playlist name...'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Batal', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () async {
              if (ctrl.text.trim().isNotEmpty) {
                await DbService.createPlaylist(ctrl.text.trim());
                await _refreshLibrary();
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(tr('Buat', 'Create')),
          ),
        ],
      ),
    );
  }

  Future<void> _renamePlaylistDialog(BuildContext ctx, PlaylistItem pl) async {
    final ctrl = TextEditingController(text: pl.name);
    await showDialog(
      context: ctx,
      builder: (_) => AlertDialog(
        backgroundColor: _palette.bgSurfaceFor(_darkMode),
        title: Text(tr('Ubah Nama Playlist', 'Rename Playlist')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: tr('Nama playlist baru...', 'New playlist name...'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Batal', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () async {
              final next = ctrl.text.trim();
              if (next.isNotEmpty) {
                await DbService.renamePlaylist(pl.id, next);
                await _refreshLibrary();
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(tr('Simpan', 'Save')),
          ),
        ],
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Widget _shelfHeader(BuildContext ctx, int shelfIdx, String title, List<TrackItem> tracks) {
    final canExpand = tracks.length > 6;
    final expanded = _expandedShelves.contains(shelfIdx);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ),
          if (canExpand) ...[
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () {
                setState(() {
                  if (expanded) {
                    _expandedShelves.remove(shelfIdx);
                  } else {
                    _expandedShelves.add(shelfIdx);
                  }
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: expanded ? _palette.softPrimary : Colors.white.withOpacity(0.06),
                  border: Border.all(color: expanded ? _palette.c1 : Colors.white24),
                ),
                child: Text(
                  expanded
                      ? tr('Lebih sedikit', 'Show less')
                      : tr('Selengkapnya', 'Show more'),
                  style: TextStyle(
                    fontSize: 11,
                    color: expanded ? _palette.c1 : Colors.white70,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: tracks.isNotEmpty
                ? () => _playFromCard(ctx, tracks.first, contextQueue: tracks)
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Colors.white24),
              ),
              child: Text(
                tr('Putar semua', 'Play all'),
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListShelf(BuildContext ctx, int shelfIdx, HomeShelf shelf) {
    final expanded = _expandedShelves.contains(shelfIdx);
    final items = expanded ? shelf.tracks : shelf.tracks.take(6).toList();
    final colCount = (items.length / 4).ceil();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _shelfHeader(ctx, shelfIdx, shelf.title, shelf.tracks),
        SizedBox(
          height: 256,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            itemCount: colCount,
            itemBuilder: (_, col) {
              final start = col * 4;
              final chunk = items.skip(start).take(4).toList();
              return SizedBox(
                width: 318,
                child: Column(
                  children: chunk.map((t) {
                    final active = _audio.currentTrack?.trackKey == t.trackKey;
                    final liked = _likedKeys.contains(t.trackKey);
                    final inQueue = _audio.isInQueue(t.trackKey);
                    return InkWell(
                      onTap: () => _playFromCard(ctx, t, contextQueue: null),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                t.thumbnail,
                                width: 52,
                                height: 52,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  width: 52,
                                  height: 52,
                                  color: Colors.white12,
                                  child: const Icon(Icons.music_note),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: active ? _palette.c1 : Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    t.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11.5, color: Colors.white60),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                inQueue ? Icons.playlist_remove_rounded : Icons.playlist_add_rounded,
                                size: 19,
                                color: inQueue ? _palette.c1 : Colors.white70,
                              ),
                              onPressed: () {
                                if (inQueue) {
                                  _audio.removeFromQueue(t.trackKey);
                                } else {
                                  _audio.addToQueue(t);
                                }
                              },
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.add, size: 18, color: Colors.white70),
                              onPressed: () => _showAddToPlaylistDialog(ctx, t),
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                liked ? Icons.favorite : Icons.favorite_border,
                                size: 17,
                                color: liked ? _palette.c1 : Colors.white70,
                              ),
                              onPressed: () => _toggleLike(t),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSpeedDialShelf(BuildContext ctx, int shelfIdx, HomeShelf shelf) {
    final expanded = _expandedShelves.contains(shelfIdx);
    final items = expanded ? shelf.tracks : shelf.tracks.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _shelfHeader(ctx, shelfIdx, shelf.title, shelf.tracks),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.0,
            ),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final t = items[i];
              final active = _audio.currentTrack?.trackKey == t.trackKey;
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _playFromCard(ctx, t, contextQueue: null),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        t.thumbnail,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: Colors.white12,
                          child: const Icon(Icons.music_note),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          border: active ? Border.all(color: _palette.c1, width: 2) : null,
                          borderRadius: BorderRadius.circular(10),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black87],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom: 6,
                        child: Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBannerShelf(BuildContext ctx, int shelfIdx, HomeShelf shelf) {
    final expanded = _expandedShelves.contains(shelfIdx);
    final items = expanded ? shelf.tracks : shelf.tracks.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _shelfHeader(ctx, shelfIdx, shelf.title, shelf.tracks),
        SizedBox(
          height: 222,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final t = items[i];
              final active = _audio.currentTrack?.trackKey == t.trackKey;
              final liked = _likedKeys.contains(t.trackKey);
              return Container(
                width: 276,
                margin: const EdgeInsets.only(right: 12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _playFromCard(ctx, t, contextQueue: null),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          decoration: active
                              ? BoxDecoration(
                                  border: Border.all(color: _palette.c1, width: 2),
                                  borderRadius: BorderRadius.circular(14),
                                )
                              : null,
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Image.network(
                              t.thumbnail,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: Colors.white12,
                                child: const Icon(Icons.music_note, size: 36),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: active ? _palette.c1 : Colors.white,
                                  ),
                                ),
                                Text(
                                  t.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, color: Colors.white60),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.add, size: 19, color: Colors.white70),
                            onPressed: () => _showAddToPlaylistDialog(ctx, t),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              liked ? Icons.favorite : Icons.favorite_border,
                              size: 18,
                              color: liked ? _palette.c1 : Colors.white70,
                            ),
                            onPressed: () => _toggleLike(t),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _trackTile(BuildContext ctx, TrackItem t, List<TrackItem> list, {bool inQueue = false, int? playlistId}) {
    final active = _audio.currentTrack?.trackKey == t.trackKey;
    final liked = _likedKeys.contains(t.trackKey);
    return ListTile(
      onTap: () => _playFromCard(ctx, t, contextQueue: (inQueue || playlistId == null) ? null : list),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: t.thumbnail.isNotEmpty
            ? Image.network(
                t.thumbnail,
                width: 46,
                height: 46,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 46,
                  height: 46,
                  color: Colors.white12,
                  child: const Icon(Icons.music_note),
                ),
              )
            : Container(width: 46, height: 46, color: Colors.white12, child: const Icon(Icons.music_note)),
      ),
      title: Text(
        t.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: active ? _palette.c1 : Colors.white, fontSize: 13),
      ),
      subtitle: Text(
        t.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white60, fontSize: 11),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              _audio.isInQueue(t.trackKey) ? Icons.playlist_remove_rounded : Icons.playlist_add_rounded,
              color: _audio.isInQueue(t.trackKey) ? _palette.c1 : Colors.white70,
              size: 20,
            ),
            onPressed: () {
              if (_audio.isInQueue(t.trackKey)) {
                _audio.removeFromQueue(t.trackKey);
              } else {
                _audio.addToQueue(t);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.add, size: 19),
            onPressed: () => _showAddToPlaylistDialog(ctx, t),
          ),
          IconButton(
            icon: Icon(liked ? Icons.favorite : Icons.favorite_border, size: 19, color: liked ? _palette.c1 : Colors.white60),
            onPressed: () => _toggleLike(t),
          ),
          if (playlistId != null)
            IconButton(
              icon: Icon(Icons.close, size: 18, color: _palette.c1),
              onPressed: () async {
                await DbService.removeTrackFromPlaylist(playlistId, t.trackKey);
                await _refreshLibrary();
              },
            ),
        ],
      ),
    );
  }

  Widget _buildHome(BuildContext ctx) {
    final showingSearch = _searchCtrl.text.trim().isNotEmpty;
    final busy = _searching || _loadingRecs;
    final accents = [_palette.c1, _palette.c3, _palette.c2];

    return RefreshIndicator(
      color: _palette.c1,
      backgroundColor: _palette.bgSurfaceFor(_darkMode),
      onRefresh: () async {
        await _refreshLibrary();
        if (_searchCtrl.text.trim().isNotEmpty) {
          await _doSearch(_searchCtrl.text);
        } else {
          await _loadHomeShelves();
        }
      },
      child: ListView(
        physics: _scroll, key: ValueKey(_speed),
        padding: EdgeInsets.only(top: 4, bottom: _audio.currentTrack != null ? 172 : 100),
        children: [
          if (!showingSearch)
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: _moods.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final m = _moods[i];
                  final sel = m == _selectedMood;
                  return ChoiceChip(
                    label: Text(m, style: TextStyle(fontSize: 12, color: sel ? Colors.white : Colors.white70)),
                    selected: sel,
                    selectedColor: _palette.c1.withOpacity(0.45),
                    backgroundColor: _palette.bgCardFor(_darkMode),
                    side: BorderSide(color: sel ? _palette.c1 : _palette.borderStrongFor(_darkMode)),
                    shape: const StadiumBorder(),
                    onSelected: (_) {
                      setState(() => _selectedMood = m);
                      _loadHomeShelves();
                    },
                  );
                },
              ),
            ),
          if (busy) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator()),
          if (_feedError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                '${tr('Gagal memuat', 'Failed to load')}: $_feedError',
                style: TextStyle(color: _palette.c1, fontSize: 12),
              ),
            ),
          if (showingSearch) ...[
            _bentoCard(
              accent: _palette.c1,
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                    child: Text(
                      tr('HASIL PENCARIAN', 'SEARCH RESULTS'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70),
                    ),
                  ),
                  ..._searchResults.map((t) => _trackTile(ctx, t, [t], inQueue: true)),
                ],
              ),
            ),
          ] else if (_shelves.isNotEmpty) ...[
            for (var i = 0; i < _shelves.length; i++)
              _bentoCard(
                accent: accents[i % accents.length],
                padding: const EdgeInsets.only(bottom: 12),
                child: (_shelves[i].isCompact || i % 3 == 0)
                    ? _buildListShelf(ctx, i, _shelves[i])
                    : (i % 3 == 1)
                        ? _buildSpeedDialShelf(ctx, i, _shelves[i])
                        : _buildBannerShelf(ctx, i, _shelves[i]),
              ),
          ] else if (!busy)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  tr('Tarik ke bawah untuk memuat rekomendasi', 'Pull down to load recommendations'),
                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLibrary(BuildContext ctx) {
    return RefreshIndicator(
      color: _palette.c1,
      backgroundColor: _palette.bgSurface,
      onRefresh: () async {
        await _refreshLibrary();
        await _loadHomeShelves();
      },
      child: ListView(
        physics: _scroll, key: ValueKey(_speed),
        padding: EdgeInsets.fromLTRB(14, 14, 14, _audio.currentTrack != null ? 172 : 100),
        children: [
          OfflineLibrary(_audio, _lang == 'en', _palette.c1),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(tr('PLAYLIST ANDA', 'YOUR PLAYLISTS'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => _createPlaylistDialog(ctx)),
            ],
          ),
          ..._playlists.map(
            (pl) => ListTile(
              leading: Icon(Icons.queue_music, color: _palette.c3),
              title: Text(pl.name),
              subtitle: Text('${pl.trackCount} ${tr('lagu', 'songs')}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.edit_outlined, color: _palette.c3, size: 20),
                    tooltip: tr('Ubah nama playlist', 'Rename playlist'),
                    onPressed: () => _renamePlaylistDialog(ctx, pl),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline, color: _palette.c1),
                    onPressed: () async {
                      await DbService.deletePlaylist(pl.id);
                      await _refreshLibrary();
                    },
                  ),
                ],
              ),
              onTap: () async {
                final tracks = await DbService.listPlaylistTracks(pl.id);
                if (!ctx.mounted) return;
                Navigator.of(ctx).push(
                  MaterialPageRoute(
                    builder: (pageCtx) => Scaffold(
                      backgroundColor: _palette.bgRoot,
                      appBar: AppBar(title: Text(pl.name), backgroundColor: _palette.bgBar),
                      body: ListView.builder(
                        itemCount: tracks.length,
                        itemBuilder: (_, i) => _trackTile(pageCtx, tracks[i], tracks, playlistId: pl.id),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          Text(tr('Lagu Disukai', 'Liked Songs'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ..._likes.map((t) => _trackTile(ctx, t, _likes)),
          const SizedBox(height: 16),
          Text(tr('Riwayat', 'History'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ..._history.take(20).map((t) => _trackTile(ctx, t, _history)),
        ],
      ),
    );
  }

  Widget _buildNowPlaying(BuildContext ctx) {
    final cur = _audio.currentTrack;
    final liked = cur != null && _likedKeys.contains(cur.trackKey);
    final durMs = _audio.duration.inMilliseconds.clamp(1, 1 << 31).toDouble();
    final preview = _seekPreviewKey == cur?.trackKey ? _seekPreviewMs : null;
    final posMs = (preview ?? _audio.position.inMilliseconds.toDouble())
        .clamp(0.0, durMs).toDouble();
    final canSeek = cur != null && !_audio.isLoading && _audio.duration > Duration.zero;

    final controls = ListView(
      physics: _scroll, key: ValueKey(_speed),
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        _bentoCard(
          accent: _palette.c1,
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _audio.isLoading
                          ? _palette.c2
                          : (_audio.isPlaying ? _palette.c1 : _palette.c3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _audio.isLoading
                        ? tr('MEMUAT AUDIO...', 'LOADING...')
                        : tr('SPATIAL NOW PLAYING', 'SPATIAL NOW PLAYING'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.6),
                  ),
                  const Spacer(),
                  if (cur != null) ...[
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add, size: 20, color: Colors.white70),
                      onPressed: () => _showAddToPlaylistDialog(ctx, cur),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        liked ? Icons.favorite : Icons.favorite_border,
                        size: 19,
                        color: liked ? _palette.c1 : Colors.white70,
                      ),
                      onPressed: () => _toggleLike(cur),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              if (!_audio.isWebRoute && cur != null && cur.thumbnail.isNotEmpty)
                Container(
                  height: 236,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _palette.neonBorder(_palette.c3, _darkMode)),
                    boxShadow: [
                      BoxShadow(
                        color: _palette.c3.withOpacity(_darkMode ? 0.22 : 0.16),
                        blurRadius: 24,
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(19),
                    child: Image.network(
                      cur.thumbnail,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: Colors.white12,
                        child: const Icon(Icons.music_note, size: 48),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              _MarqueeText(
                text: cur?.title ?? tr('Belum ada lagu diputar', 'No track playing'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
                gap: 44,
                speed: 36,
              ),
              const SizedBox(height: 4),
              Text(
                cur?.artist ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const SizedBox(height: 12),
              if (!_audio.isWebRoute && !_lite && _tab == 2)
                TickerMode(
                  enabled: _audio.isPlaying && !_audio.isLoading && _audio.position > Duration.zero,
                  child: GradientVisualizer(
                    palette: _palette,
                    isPlaying: _audio.isPlaying && !_audio.isLoading,
                    position: _audio.position,
                  ),
                ),
              if (_audio.isWebRoute) ...[
                const SizedBox(height: 8),
                Text(tr('WEB: Video harus terlihat; pemutaran latar belakang tidak tersedia.',
                  'WEB: Video must be visible; background playback unavailable.'),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                if (_audio.webResumeNotice)
                  TextButton.icon(
                    onPressed: _audio.play,
                    icon: const Icon(Icons.play_arrow),
                    label: Text(tr('Lanjutkan di aplikasi', 'Resume in app')),
                  ),
              ],
              if (_audio.isLoading) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(),
              ],
              if (_audio.errorMessage != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _audio.retry,
                  icon: const Icon(Icons.refresh),
                  label: Text(_audio.issue.message(_lang=='en')+' '+tr('Coba lagi','Retry')),
                ),
              ],
              const SizedBox(height: 10),
              Slider(
                key: ValueKey(cur?.trackKey),
                value: posMs,
                max: durMs,
                activeColor: _palette.c1,
                onChangeStart: canSeek ? (v) => setState(() {
                  _seekPreviewKey = cur?.trackKey;
                  _seekPreviewMs = v;
                }) : null,
                onChanged: canSeek ? (v) => setState(() {
                  _seekPreviewKey = cur?.trackKey;
                  _seekPreviewMs = v;
                }) : null,
                onChangeEnd: canSeek ? (v) {
                  final sameTrack = _seekPreviewKey == _audio.currentTrack?.trackKey;
                  setState(() {
                    _seekPreviewKey = null;
                    _seekPreviewMs = null;
                  });
                  if (sameTrack) _audio.seek(Duration(milliseconds: v.round()));
                } : null,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_fmt(Duration(milliseconds: posMs.round())), style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                  Text(_fmt(_audio.duration), style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: Icon(Icons.shuffle, color: _audio.shuffle ? _palette.c3 : Colors.white60),
                    onPressed: () => setState(() => _audio.shuffle = !_audio.shuffle),
                  ),
                  IconButton(icon: const Icon(Icons.skip_previous, size: 30), onPressed: _audio.playPrevious),
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: [_palette.c1, _palette.c2]),
                      boxShadow: [
                        BoxShadow(color: _palette.c1.withOpacity(0.35), blurRadius: 16, spreadRadius: -2),
                      ],
                    ),
                    child: IconButton(
                      icon: _audio.isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                            )
                          : Icon(_audio.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 30),
                      onPressed: _audio.isLoading ? null : _audio.togglePlay,
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.skip_next, size: 30), onPressed: _audio.playNext),
                  IconButton(
                    icon: Icon(Icons.repeat, color: _audio.repeat ? _palette.c3 : Colors.white60),
                    onPressed: () => setState(() => _audio.repeat = !_audio.repeat),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (cur != null) _bentoCard(
          accent: _palette.c1,
          padding: const EdgeInsets.all(12),
          child: SongTools(_audio, cur, _palette.c1, _lang == 'en', _tab == 2, key: ValueKey(cur.trackKey)),
        ),
        _bentoCard(
          accent: _palette.c3,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${tr('BERIKUTNYA', 'UP NEXT')} (${_audio.queue.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (_audio.queue.isNotEmpty)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: _palette.c1,
                      ),
                      onPressed: () => _audio.clearQueue(),
                      icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                      label: Text(tr('Hapus semua', 'Clear all'), style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              ..._audio.queue.map((t) => _trackTile(ctx, t, _audio.queue, inQueue: true)),
            ],
          ),
        ),
      ],
    );
    if (!_audio.isWebRoute) return controls;
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxHeight < 245 || constraints.maxWidth < 200) {
        return Center(child: Text(tr('Putar perangkat agar video terlihat.',
            'Rotate device to make the video visible.')));
      }
      return Column(children: [
        MvtWebPlayerPanel(
          controller: _audio, visible: _tab == 2 && _visible,
          routeObserver: _webRouteObserver, english: _lang == 'en'),
        Expanded(child: controls),
      ]);
    });
  }

  Widget _buildSearchTab(BuildContext ctx) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: TextField(
            controller: _searchCtrl,
            onSubmitted: _doSearch,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('Cari lagu atau artis YouTube Music...', 'Search YouTube Music songs or artists...'),
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: Colors.white.withOpacity(0.08),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchResults = []);
                      },
                    )
                  : null,
            ),
          ),
        ),
        Expanded(
          child: _searching
              ? const Center(child: CircularProgressIndicator())
              : _searchResults.isEmpty
                  ? Center(
                      child: Text(
                        tr('Ketik judul lagu atau nama artis', 'Type a song title or artist name'),
                        style: const TextStyle(color: Colors.white54),
                      ),
                    )
                  : ListView.builder(
                      physics: _scroll, key: ValueKey(_speed),
                      itemCount: _searchResults.length,
                      itemBuilder: (_, i) => _trackTile(ctx, _searchResults[i], _searchResults),
                    ),
        ),
      ],
    );
  }

  Widget _buildMiniPlayer(BuildContext ctx) {
    final cur = _audio.currentTrack;
    if (cur == null) return const SizedBox.shrink();
    final liked = _likedKeys.contains(cur.trackKey);
    return Dismissible(
      key: ValueKey('mini-player-${cur.trackKey}'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => _audio.stopAndClearAll(),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        decoration: BoxDecoration(
          color: _palette.bgBarFor(_darkMode).withOpacity(0.95),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _palette.neonBorder(_palette.c1, _darkMode), width: 1.1),
          boxShadow: [
            BoxShadow(
              color: _palette.c1.withOpacity(_darkMode ? 0.24 : 0.16),
              blurRadius: 22,
              spreadRadius: -4,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _selectTab(2),
          child: Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    cur.thumbnail,
                    width: 42,
                    height: 42,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 42,
                      height: 42,
                      color: Colors.white12,
                      child: const Icon(Icons.music_note, size: 20),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _MarqueeText(
                        text: cur.title,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                        gap: 36,
                        speed: 30,
                      ),
                      Text(
                        cur.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10.5, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: () => _showAddToPlaylistDialog(ctx, cur),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 19,
                    color: liked ? _palette.c1 : Colors.white70,
                  ),
                  onPressed: () => _toggleLike(cur),
                ),
                Builder(
                  builder: (btnCtx) => IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.volume_up_rounded, size: 19),
                    onPressed: () => _showVolumeDialog(ctx, btnCtx),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: _audio.isLoading
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: _palette.c1),
                        )
                      : Icon(
                          _audio.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
                          size: 30,
                          color: _palette.c1,
                        ),
                  onPressed: _audio.isLoading ? null : _audio.togglePlay,
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette;
    final bgRoot = p.bgRootFor(_darkMode);
    final bgSurface = p.bgSurfaceFor(_darkMode);
    return MaterialApp(
      scaffoldMessengerKey: _messenger,
      navigatorObservers: [_webRouteObserver],
      debugShowCheckedModeBanner: false,
      title: 'MVT Music Station',
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: bgRoot,
        colorScheme: ColorScheme.dark(primary: p.c1, secondary: p.c3, surface: bgSurface),
      ),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: _showSplash
            ? MvtSplashScreen(
                key: const ValueKey('splash'),
                palette: p,
                statusText: tr('Memuat stasiun musik...', 'Loading music station...'),
              )
            : Builder(
                key: const ValueKey('home'),
                builder: (ctx) => Container(
                  decoration: BoxDecoration(
                    color: bgRoot,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _darkMode
                          ? [p.c1.withOpacity(0.11), bgRoot, p.c3.withOpacity(0.10)]
                          : [p.c1.withOpacity(0.24), bgRoot, p.c3.withOpacity(0.22)],
                    ),
                  ),
                  child: Scaffold(
                    extendBody: true,
                    backgroundColor: Colors.transparent,
                    appBar: AppBar(
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      scrolledUnderElevation: 0,
                      title: Row(
                        children: [
                          Image.asset(
                            'assets/images/mvt_logo.png',
                            height: 36,
                            fit: BoxFit.contain,
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              color: p.bgCardFor(_darkMode),
                              border: Border.all(color: p.neonBorder(p.c3, _darkMode)),
                            ),
                            child: Text(
                              'v2.1.2 WEB CTRL TEST',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.c3),
                            ),
                          ),
                        ],
                      ),
                    ),
                    body: IndexedStack(
                      index: _tab,
                      children: [
                        _buildHome(ctx),
                        _buildSearchTab(ctx),
                        _buildNowPlaying(ctx),
                        _buildLibrary(ctx),
                        SettingsScreen(
                          palette: p,
                          lang: _lang,
                          darkMode: _darkMode,
                          lite: _lite,
                          speed: _speed,
                          onLite: (v) {
                            setState(() => _lite = v);
                            DbService.setSetting('LITE_MODE', v ? '1' : '0');
                          },
                          onSpeed: (v) {
                            setState(() => _speed = v);
                            DbService.setSetting('SCROLL_SPEED', v.toString());
                          },
                          onThemeChanged: _setTheme,
                          onLanguageChanged: _setLang,
                          onDarkModeChanged: _setDarkMode,
                          onCookiesChanged: _loadHomeShelves,
                        ),
                      ],
                    ),
                    bottomNavigationBar: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_tab != 2) _buildMiniPlayer(ctx),
                          Container(
                            margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                            decoration: BoxDecoration(
                              color: p.bgBarFor(_darkMode),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: p.borderStrongFor(_darkMode)),
                              boxShadow: [
                                BoxShadow(
                                  color: p.c2.withOpacity(_darkMode ? 0.16 : 0.12),
                                  blurRadius: 18,
                                  spreadRadius: -4,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: NavigationBar(
                                height: 64,
                                backgroundColor: Colors.transparent,
                                indicatorColor: p.softPrimary,
                                selectedIndex: _tab,
                                onDestinationSelected: _selectTab,
                                destinations: [
                                  NavigationDestination(icon: const Icon(Icons.home_rounded), label: tr('Beranda', 'Home')),
                                  NavigationDestination(icon: const Icon(Icons.search_rounded), label: tr('Cari', 'Search')),
                                  NavigationDestination(icon: const Icon(Icons.graphic_eq), label: tr('Putar', 'Playing')),
                                  NavigationDestination(icon: const Icon(Icons.library_music), label: tr('Pustaka', 'Library')),
                                  NavigationDestination(icon: const Icon(Icons.settings), label: tr('Pengaturan', 'Settings')),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Seamless one-way continuous ticker marquee measuring real text width via TextPainter.
/// Stays completely static when the title fits within the available width.
class _MarqueeText extends StatefulWidget {
  const _MarqueeText({
    required this.text,
    required this.style,
    this.gap = 40.0,
    this.speed = 34.0,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final TextStyle style;
  final double gap;
  final double speed;
  final TextAlign textAlign;

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  double _textWidth = 0;
  double _maxWidth = 0;
  bool _overflowing = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 10));
  }

  @override
  void didUpdateWidget(covariant _MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.speed != widget.speed ||
        oldWidget.gap != widget.gap) {
      _syncAnimation(_textWidth, _maxWidth);
    }
  }

  void _syncAnimation(double textW, double maxW) {
    final shouldScroll = textW > maxW + 2.0;
    if (!shouldScroll) {
      if (_ctrl.isAnimating) {
        _ctrl.stop();
        _ctrl.value = 0;
      }
      _overflowing = false;
      return;
    }
    _overflowing = true;
    final period = (textW + widget.gap).clamp(80.0, 10000.0);
    final ms = ((period / widget.speed) * 1000).round().clamp(1500, 120000);
    final target = Duration(milliseconds: ms);
    if (_ctrl.duration != target) {
      _ctrl.duration = target;
    }
    if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tp = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: Directionality.of(context),
        )..layout();
        final textW = tp.width;
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : textW;
        if ((textW - _textWidth).abs() > 0.5 || (maxW - _maxWidth).abs() > 0.5) {
          _textWidth = textW;
          _maxWidth = maxW;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _syncAnimation(textW, maxW));
            }
          });
        }
        final period = textW + widget.gap;
        final shouldScroll = _overflowing && textW > maxW + 2.0;
        if (!shouldScroll) {
          return SizedBox(
            width: double.infinity,
            child: Text(
              widget.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: widget.textAlign,
              style: widget.style,
            ),
          );
        }
        return ClipRect(
          child: SizedBox(
            width: maxW,
            height: tp.height,
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) {
                final dx = -_ctrl.value * period;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: dx,
                      top: 0,
                      child: Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
                    ),
                    Positioned(
                      left: dx + period,
                      top: 0,
                      child: Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
