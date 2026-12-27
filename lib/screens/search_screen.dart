import 'package:flutter/material.dart';
import '../models/track.dart';
import '../services/audio_service.dart';

class MvtSearchScreen extends StatefulWidget {
  final MvtAudioController audio;
  final Color bgRoot;
  final Color bgBar;
  final Color accent;
  final Set<String> likedKeys;
  final Future<void> Function(TrackItem track) onPlayTrack;
  final Future<void> Function(TrackItem track) onToggleLike;
  final Future<void> Function(BuildContext ctx, TrackItem track) onAddToPlaylist;
  final String Function(String id, String en) tr;

  const MvtSearchScreen({
    super.key,
    required this.audio,
    required this.bgRoot,
    required this.bgBar,
    required this.accent,
    required this.likedKeys,
    required this.onPlayTrack,
    required this.onToggleLike,
    required this.onAddToPlaylist,
    required this.tr,
  });

  @override
  State<MvtSearchScreen> createState() => _MvtSearchScreenState();
}

class _MvtSearchScreenState extends State<MvtSearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  List<TrackItem> _results = [];
  bool _loading = false;
  String? _error;

  Future<void> _doSearch() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.audio.searchYouTube(q);
      if (mounted) {
        setState(() {
          _results = res;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: widget.bgRoot,
      appBar: AppBar(
        backgroundColor: widget.bgBar,
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _doSearch(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: widget.tr(
                'Cari lagu atau artis YouTube Music...',
                'Search YouTube Music songs or artists...',
              ),
              border: InputBorder.none,
              suffixIcon: _ctrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _ctrl.clear();
                        setState(() {
                          _results = [];
                          _error = null;
                        });
                      },
                    )
                  : IconButton(
                      icon: const Icon(Icons.search_rounded),
                      onPressed: _doSearch,
                    ),
            ),
          ),
        ),
      ),
      body: AnimatedBuilder(
        animation: widget.audio,
        builder: (ctx, _) {
          if (_loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            );
          }
          if (_results.isEmpty) {
            return Center(
              child: Text(
                widget.tr('Ketik judul lagu atau nama artis', 'Type a song title or artist name'),
                style: const TextStyle(color: Colors.white54),
              ),
            );
          }
          return ListView.builder(
            itemCount: _results.length,
            itemBuilder: (_, i) {
              final t = _results[i];
              final inQueue = widget.audio.isInQueue(t.trackKey);
              final liked = widget.likedKeys.contains(t.trackKey);
              final isCurrent = widget.audio.currentTrack?.trackKey == t.trackKey;
              return ListTile(
                onTap: () => widget.onPlayTrack(t),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: t.thumbnail.isNotEmpty
                      ? Image.network(
                          t.thumbnail,
                          width: 46,
                          height: 46,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(Icons.music_note),
                        )
                      : const Icon(Icons.music_note),
                ),
                title: Text(
                  t.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
                    color: isCurrent ? widget.accent : null,
                  ),
                ),
                subtitle: Text(
                  t.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: inQueue
                          ? widget.tr('Hapus dari antrean', 'Remove from queue')
                          : widget.tr('Tambah ke antrean', 'Add to queue'),
                      icon: Icon(
                        inQueue ? Icons.playlist_remove_rounded : Icons.playlist_add_rounded,
                        color: inQueue ? widget.accent : Colors.white70,
                        size: 21,
                      ),
                      onPressed: () {
                        if (inQueue) {
                          widget.audio.removeFromQueue(t.trackKey);
                        } else {
                          widget.audio.addToQueue(t);
                        }
                      },
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add, size: 20),
                      onPressed: () => widget.onAddToPlaylist(ctx, t),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        liked ? Icons.favorite : Icons.favorite_border,
                        color: liked ? widget.accent : Colors.white70,
                        size: 19,
                      ),
                      onPressed: () async {
                        await widget.onToggleLike(t);
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
