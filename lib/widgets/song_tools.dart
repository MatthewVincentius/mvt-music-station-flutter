import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'dart:io';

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

  bool _saving = false;
  Future<void> download({bool fromDevice=false}) async {
    if(_saving)return;
    final song=widget.song;
    setState(()=>_saving=true);
    try {
      if(fromDevice){
        final pick=await FilePicker.platform.pickFiles(
          type:FileType.custom,allowedExtensions:Offline.supportedAudioExtensions,
        );
        final path=pick?.files.single.path;
        if(path==null)return;
        await Offline.importAudio(song,File(path));
      }else{
        await widget.player.downloadTrack(song);
      }
      if (mounted && id == song.trackKey) {
        setState(() => saved = true);
        message(tr('Tersimpan di Offline.', 'Saved to Offline.'));
      }
    } catch (error) {
      if (mounted && id == song.trackKey) {
        final reason = error is OfflineFailure ? error.reason : '';
        final status = error is OfflineFailure ? error.status : null;
        final msg = switch (reason) {
          'busy' => tr('Penyimpanan sedang berjalan.', 'Save already in progress.'),
          'source' => tr('Sumber tidak menyediakan file audio lengkap untuk disimpan.',
              'The source has no complete downloadable audio file.'),
          'restricted' => tr('Akses ditolak. Tahan Unduh untuk memilih audio sendiri.', 'Access denied. Hold Download to select your audio file.'),
          'denied' => tr('Unduhan ditolak (HTTP $status). Tahan Unduh untuk memilih audio sendiri.',
              'Download denied (HTTP $status). Hold Download to select your audio file.'),
          'http' => tr('Unduhan gagal (HTTP $status).', 'Download failed (HTTP $status).'),
          'unsupported' => tr('Format audio unduhan tidak didukung.',
              'Unsupported download audio format.'),
          'incomplete' => tr('File audio tidak lengkap; tidak disimpan.',
              'Incomplete audio file; nothing saved.'),
          _ => error is TimeoutException
              ? tr('Waktu tunggu unduhan habis.', 'Download timed out.')
              : error is FileSystemException
                  ? tr('Gagal menyimpan file di perangkat.', 'Could not save the file on device.')
                  : tr('Audio gagal disimpan.', 'Could not save audio.'),
        };
        message(msg);
      }
    } finally {
      if(mounted)setState(()=>_saving=false);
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
      final localAudio =
          ai ? await widget.player.localAudioFor(widget.song) : null;
      if (!active()) return;
      if (ai && localAudio == null) {
        message(tr(
          'AI Sync membutuhkan audio lengkap yang sudah tersedia secara lokal.',
          'AI Sync needs a complete audio file available locally.',
        ));
        return;
      }
      final result = ai
          ? await analyze(widget.song, rows, active, localAudio: localAudio)
          : await lyricsFor(widget.song,
              durationSec: widget.player.duration.inSeconds > 0
                  ? widget.player.duration.inSeconds : widget.song.durationSec,
              isActive: active);
      if (!active()) return;
      if (!ai && result.isEmpty) {
        message(tr('Lirik yang cocok belum tersedia.', 'No matching lyrics are available.'));
        return;
      }
      if (ai) await storeLyrics(id, result);
      if (active())
        setState(() {
          rows = result;
          last = -1;
        });
    } catch (error) {
      if (active()) {
        if (!ai) {
          message(error is LyricsLookupException && error.reason == 'rate limit'
              ? tr('Layanan lirik sedang membatasi permintaan. Coba lagi nanti.',
                    'Lyrics service is rate limited. Try again later.')
              : tr('Pencarian lirik gagal. Lirik sebelumnya dipertahankan.',
                    'Lyrics lookup failed. Previous lyrics kept.'));
        } else {
          message(tr('Sinkronisasi belum berhasil. Lirik sebelumnya disimpan.',
              'Sync unavailable. Previous lyrics kept.'));
        }
      }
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
    final busy = _saving || Offline.busy.contains(id);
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
              onPressed: busy || saved ? null : () => download(),
              onLongPress: busy || saved ? null : () => download(fromDevice:true),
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
                onPressed: busy ? null : () => load(ai: true),
                child: const Text('AI Sync'),
              ),
            ],
          ],
        ),
        if (loading) LinearProgressIndicator(color: widget.accent),
        if (open && !loading && rows.isEmpty)
          Text(
            tr(
              'Gunakan Edit untuk menulis lirik atau AI Sync untuk menganalisis audio lokal.',
              'Use Edit to enter lyrics or AI Sync to analyze local audio.',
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
