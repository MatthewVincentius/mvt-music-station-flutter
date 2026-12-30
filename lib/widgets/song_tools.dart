import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/audio_service.dart';
import '../services/offline.dart';
import '../services/lyrics.dart';
import '../models/track.dart';

class OfflineLibrary extends StatefulWidget {
  final MvtAudioController player;
  final bool en;
  final Color accent;
  const OfflineLibrary(this.player, this.en, this.accent, {super.key});
  @override
  State<OfflineLibrary> createState() => _Library();
}

class _Library extends State<OfflineLibrary> {
  List<TrackItem> items = [];
  @override
  void initState() {
    super.initState();
    Offline.changes.addListener(refresh);
    refresh();
  }

  @override
  void dispose() {
    Offline.changes.removeListener(refresh);
    super.dispose();
  }

  Future<void> refresh() async {
    final rows = await Offline.list();
    if (mounted) setState(() => items = rows);
  }

  Future<void> remove(TrackItem t) async {
    final en = widget.en;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(en ? 'Delete offline copy?' : 'Hapus salinan offline?'),
        content: Text(t.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(en ? 'Cancel' : 'Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(en ? 'Delete' : 'Hapus'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      try {
        await Offline.remove(t.trackKey);
      } catch (_) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(en ? 'Delete failed' : 'Gagal menghapus')),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: Icon(Icons.offline_pin_outlined, color: widget.accent),
    title: Text('Offline (${items.length})'),
    children: [
      if (items.isEmpty)
        Text(
          widget.en
              ? 'Download a song in Now Playing.'
              : 'Unduh lagu dari halaman Putar.',
        ),
      for (final t in items)
        ListTile(
          title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(t.artist),
          onTap: () => widget.player.playTrack(t, contextQueue: items),
          trailing: IconButton(
            onPressed: () => remove(t),
            icon: const Icon(Icons.delete_outline),
          ),
        ),
    ],
  );
}

class SongTools extends StatefulWidget {
  final MvtAudioController player;
  final TrackItem song;
  final Color accent;
  final bool en, active;
  const SongTools(
    this.player,
    this.song,
    this.accent,
    this.en,
    this.active, {
    super.key,
  });
  @override
  State<SongTools> createState() => _Tools();
}

class _Tools extends State<SongTools>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool open = false,
      original = false,
      loading = false,
      saved = false,
      foreground = true;
  int generation = 0, last = -1;
  List<Cue> rows = [];
  final scroll = ScrollController();
  String tr(String id, String en) => widget.en ? en : id;
  String get id => widget.song.trackKey;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Offline.changes.addListener(refresh);
    refresh();
  }

  Future<void> refresh() async {
    final f = await Offline.find(id);
    if (mounted) setState(() => saved = f != null);
  }

  @override
  void dispose() {
    generation++;
    Offline.changes.removeListener(refresh);
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground && loading) setState(cancel);
  }

  void cancel() {
    generation++;
    loading = false;
    open = false;
    last = -1;
  }

  @override
  void didUpdateWidget(SongTools old) {
    super.didUpdateWidget(old);
    if (!widget.active && loading) cancel();
  }

  void message(String msg) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> importAudio({bool sync = false}) async {
    final song = widget.song;
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: tr('Pilih file audio yang kamu miliki untuk lagu ini',
            'Select your own audio file for this track'),
        type: FileType.custom,
        allowedExtensions: Offline.supportedAudioExtensions,
      );
      if (!mounted || picked == null || picked.files.isEmpty) return;
      final path = picked.files.single.path;
      if (path == null || !widget.active || id != song.trackKey) return;
      await Offline.importAudio(song, File(path));
      if (!mounted || id != song.trackKey) return;
      setState(() => saved = true);
      if (sync && widget.active && foreground && open &&
          widget.player.currentTrack?.trackKey == id) {
        await load(ai: true);
      } else {
        message(tr('Audio lokal tersimpan. AI Sync siap digunakan.',
            'Local audio saved. AI Sync is ready.'));
      }
    } catch (_) {
      if (mounted) message(tr('File audio lokal gagal diimpor.',
          'Unable to import the local audio file.'));
    }
  }

  Future<void> download() async {
    try {
      await Offline.save(widget.song);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Unduhan tidak tersedia untuk lagu ini.',
            'Download unavailable for this track.')),
        action: SnackBarAction(
          label: tr('Impor audio', 'Import audio'),
          onPressed: () => importAudio(),
        ),
      ));
    }
  }

  Future<void> load({bool ai = false}) async {
    final request = ++generation;
    bool active() =>
        mounted &&
        open &&
        foreground &&
        widget.active &&
        request == generation &&
        widget.player.currentTrack?.trackKey == id;
    setState(() {
      loading = true;
      open = true;
    });
    try {
      final result = ai
          ? await analyze(widget.song, rows, active)
          : await lyricsFor(widget.song);
      if (!active()) return;
      if (ai) await storeLyrics(id, result);
      if (active())
        setState(() {
          rows = result;
          last = -1;
        });
    } catch (_) {
      if (active())
        message(
          tr(
            'Sinkronisasi belum berhasil. Lirik sebelumnya disimpan.',
            'Sync unavailable. Previous lyrics kept.',
          ),
        );
    } finally {
      if (mounted && request == generation) setState(() => loading = false);
    }
  }

  Future<void> edit() async {
    final input = TextEditingController(
      text: rows.map((c) => original ? c.text : c.latin).join('\n'),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Edit lirik', 'Edit lyrics')),
        content: TextField(controller: input, minLines: 5, maxLines: 12),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Batal', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, input.text),
            child: Text(tr('Simpan', 'Save')),
          ),
        ],
      ),
    );
    if (!mounted || result == null || result.trim().isEmpty) return;
    final draft = edited(rows, result, original);
    final updated = original || rows.isEmpty
        ? await convertLyrics(draft)
        : draft;
    if (!mounted) return;
    await storeLyrics(id, updated);
    if (mounted)
      setState(() {
        rows = updated;
        last = -1;
      });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final busy = Offline.busy.contains(id);
    final now = widget.player.position.inMilliseconds;
    final index = open && widget.active
        ? rows.lastIndexWhere((c) => c.ms != null && c.ms! <= now)
        : -1;
    if (index != last && index >= 0) {
      last = index;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients)
          scroll.animateTo(
            (index * 72.0 - 72)
                .clamp(0.0, scroll.position.maxScrollExtent)
                .toDouble(),
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          children: [
            TextButton.icon(
              onPressed: busy || saved ? null : download,
              icon: Icon(saved ? Icons.offline_pin : Icons.download_outlined),
              label: Text(
                saved
                    ? 'Offline'
                    : busy
                    ? '...'
                    : tr('Unduh', 'Download'),
              ),
            ),
            TextButton(
              onPressed: () => open ? setState(cancel) : load(),
              child: Text(
                open ? tr('Sembunyikan', 'Hide') : tr('Lirik', 'Lyrics'),
              ),
            ),
            if (open && !loading) ...[
              TextButton(onPressed: edit, child: const Text('Edit')),
              TextButton(
                onPressed: () => setState(() => original = !original),
                child: Text(original ? 'Latin' : 'Original'),
              ),
              TextButton(
                onPressed: busy ? null : () => saved
                    ? load(ai: true)
                    : importAudio(sync: true),
                child: const Text('AI Sync'),
              ),
            ],
          ],
        ),
        if (loading) LinearProgressIndicator(color: widget.accent),
        if (open && !loading && rows.isEmpty)
          Text(
            tr(
              'Gunakan Edit untuk menulis lirik atau AI Sync untuk menganalisis unduhan.',
              'Use Edit to enter lyrics or AI Sync to analyze a download.',
            ),
          ),
        if (open && rows.isNotEmpty)
          SizedBox(
            height: 216,
            child: ListView.builder(
              controller: scroll,
              itemCount: rows.length,
              itemExtent: 72,
              itemBuilder: (context, i) {
                final cue = rows[i];
                return InkWell(
                  onTap: cue.ms == null
                      ? null
                      : () =>
                            widget.player.seek(Duration(milliseconds: cue.ms!)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 230),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: i == index
                          ? widget.accent.withOpacity(.18)
                          : Colors.transparent,
                    ),
                    child: Text(
                      original ? cue.text : cue.latin,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: i == index
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: i == index ? widget.accent : null,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
