import 'package:flutter/material.dart';
import 'models/track.dart';
import 'screens/settings_screen.dart';
import 'services/audio_service.dart';
import 'services/db_service.dart';
import 'theme/palettes.dart';
import 'widgets/splash_screen.dart';
import 'widgets/visualizer.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MvtMobileApp());
}

class MvtMobileApp extends StatefulWidget {
  const MvtMobileApp({super.key});

  @override
  State<MvtMobileApp> createState() => _MvtMobileAppState();
}

class _MvtMobileAppState extends State<MvtMobileApp> {
  final MvtAudioController _audio = MvtAudioController();
  String _themeId = 'grad_neon_mvt';
  String _lang = 'id';
  int _tab = 0;
  bool _showSplash = true;

  List<TrackItem> _searchResults = [];
  List<TrackItem> _recommendations = [];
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
    _audio.addListener(() {
      if (mounted) setState(() {});
    });
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final splashMin = Future.delayed(const Duration(milliseconds: 2500));
    final theme = await DbService.getSetting('THEME_ID', 'grad_neon_mvt');
    final lang = await DbService.getSetting('LANGUAGE', 'id');
    final likes = await DbService.listLikes();
    final history = await DbService.listHistory();
    final playlists = await DbService.listPlaylists();
    if (!mounted) return;
    setState(() {
      _themeId = theme;
      _lang = lang == 'en' ? 'en' : 'id';
      _likes = likes;
      _likedKeys = likes.map((e) => e.trackKey).toSet();
      _history = history;
      _playlists = playlists;
    });
    await Future.wait([
      splashMin,
      _loadRecommendations(),
    ]);
    if (mounted) {
      setState(() => _showSplash = false);
    }
  }

  Future<void> _loadRecommendations() async {
    if (_loadingRecs) return;
    setState(() {
      _loadingRecs = true;
      _feedError = null;
    });
    try {
      final recs = await _audio.loadRecommendations(history: _history);
      if (mounted) setState(() => _recommendations = recs);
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
      await _loadRecommendations();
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

  Future<void> _toggleLike(TrackItem track) async {
    await DbService.toggleLike(track);
    await _refreshLibrary();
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

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Widget _trackTile(BuildContext ctx, TrackItem t, List<TrackItem> list, {bool inQueue = false, int? playlistId}) {
    final active = _audio.currentTrack?.trackKey == t.trackKey;
    final liked = _likedKeys.contains(t.trackKey);
    return ListTile(
      onTap: () async {
        await _audio.playTrack(t, contextQueue: inQueue ? null : list);
        await _refreshLibrary();
      },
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

  Widget _buildSearch(BuildContext ctx) {
    final showingSearch = _searchCtrl.text.trim().isNotEmpty;
    final list = showingSearch ? _searchResults : _recommendations;
    final busy = _searching || _loadingRecs;

    return RefreshIndicator(
      color: _palette.c1,
      backgroundColor: _palette.bgSurface,
      onRefresh: () async {
        await _refreshLibrary();
        if (_searchCtrl.text.trim().isNotEmpty) {
          await _doSearch(_searchCtrl.text);
        } else {
          await _loadRecommendations();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, left: 16, right: 16, bottom: 2),
            child: Center(
              child: Image.asset(
                'assets/images/mvt_logo.png',
                height: 62,
                fit: BoxFit.contain,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              controller: _searchCtrl,
              onSubmitted: _doSearch,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: tr('Cari lagu atau artis YouTube...', 'Search YouTube songs or artists...'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchResults = []);
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white.withOpacity(0.08),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          if (_feedError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                '${tr('Gagal memuat', 'Failed to load')}: $_feedError',
                style: TextStyle(color: _palette.c1, fontSize: 12),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              showingSearch
                  ? tr('HASIL PENCARIAN', 'SEARCH RESULTS')
                  : tr('REKOMENDASI UNTUK ANDA', 'RECOMMENDED FOR YOU'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70),
            ),
          ),
          if (!busy && list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  tr('Tarik ke bawah untuk memuat rekomendasi', 'Pull down to load recommendations'),
                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                ),
              ),
            ),
          ...list.map((t) => _trackTile(ctx, t, list)),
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
        await _loadRecommendations();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        children: [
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
              trailing: IconButton(
                icon: Icon(Icons.delete_outline, color: _palette.c1),
                onPressed: () async {
                  await DbService.deletePlaylist(pl.id);
                  await _refreshLibrary();
                },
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
    final durMs = _audio.duration.inMilliseconds.clamp(1, 1 << 31).toDouble();
    final posMs = _audio.position.inMilliseconds.clamp(0, durMs.toInt()).toDouble();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(tr('SEDANG DIPUTAR', 'NOW PLAYING'), style: const TextStyle(fontSize: 12, color: Colors.white60)),
        const SizedBox(height: 10),
        GradientVisualizer(palette: _palette, isPlaying: _audio.isPlaying),
        const SizedBox(height: 16),
        Text(
          cur?.title ?? tr('Belum ada lagu diputar', 'No track playing'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        Text(cur?.artist ?? '', style: const TextStyle(color: Colors.white60)),
        const SizedBox(height: 10),
        Slider(
          value: posMs,
          max: durMs,
          activeColor: _palette.c1,
          onChanged: (v) => _audio.seek(Duration(milliseconds: v.round())),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Text(_fmt(_audio.position)), Text(_fmt(_audio.duration))],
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
            CircleAvatar(
              radius: 28,
              backgroundColor: _palette.c1,
              child: IconButton(
                icon: Icon(_audio.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 30),
                onPressed: _audio.togglePlay,
              ),
            ),
            IconButton(icon: const Icon(Icons.skip_next, size: 30), onPressed: _audio.playNext),
            IconButton(
              icon: Icon(Icons.repeat, color: _audio.repeat ? _palette.c3 : Colors.white60),
              onPressed: () => setState(() => _audio.repeat = !_audio.repeat),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text('${tr('BERIKUTNYA', 'UP NEXT')} (${_audio.queue.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._audio.queue.map((t) => _trackTile(ctx, t, _audio.queue, inQueue: true)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MVT Music Station',
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: p.bgRoot,
        colorScheme: ColorScheme.dark(primary: p.c1, secondary: p.c3, surface: p.bgSurface),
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
                    color: p.bgRoot,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [p.c1.withOpacity(0.14), p.bgRoot, p.c3.withOpacity(0.12)],
                    ),
                  ),
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    appBar: AppBar(
                      backgroundColor: p.bgBar,
                      title: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: Image.asset(
                              'assets/images/mvt_icon.png',
                              width: 26,
                              height: 26,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'MVT Music Station',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                    body: IndexedStack(
                      index: _tab,
                      children: [
                        _buildSearch(ctx),
                        _buildNowPlaying(ctx),
                        _buildLibrary(ctx),
                        SettingsScreen(
                          palette: p,
                          lang: _lang,
                          onThemeChanged: _setTheme,
                          onLanguageChanged: _setLang,
                        ),
                      ],
                    ),
                    bottomNavigationBar: NavigationBar(
                      backgroundColor: p.bgBar,
                      selectedIndex: _tab,
                      onDestinationSelected: (i) => setState(() => _tab = i),
                      destinations: [
                        NavigationDestination(icon: const Icon(Icons.search), label: tr('Cari', 'Search')),
                        NavigationDestination(icon: const Icon(Icons.graphic_eq), label: tr('Putar', 'Playing')),
                        NavigationDestination(icon: const Icon(Icons.library_music), label: tr('Pustaka', 'Library')),
                        NavigationDestination(icon: const Icon(Icons.settings), label: tr('Pengaturan', 'Settings')),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}