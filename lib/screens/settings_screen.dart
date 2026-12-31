import '../widgets/music_scroll.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/playback_diagnostics.dart';
import '../services/playback_diagnostic_ring.dart';
import '../services/audio_service.dart';
import '../services/cookie_service.dart';
import '../services/db_service.dart';
import '../theme/palettes.dart';

class SettingsScreen extends StatefulWidget {
  final ThemePalette palette;
  final String lang;
  final bool darkMode;
  final bool lite;
  final int speed;
  final ValueChanged<bool> onLite;
  final ValueChanged<int> onSpeed;
  final ValueChanged<String> onThemeChanged;
  final ValueChanged<String> onLanguageChanged;
  final ValueChanged<bool> onDarkModeChanged;
  final VoidCallback? onCookiesChanged;

  const SettingsScreen({
    super.key,
    required this.palette,
    required this.lang,
    required this.darkMode,
    required this.lite,
    required this.speed,
    required this.onLite,
    required this.onSpeed,
    required this.onThemeChanged,
    required this.onLanguageChanged,
    required this.onDarkModeChanged,
    this.onCookiesChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _ytConnected = false;
  bool _spConnected = false;
  bool _ytHistorySync = true;

  String tr(String id, String en) => widget.lang == 'en' ? en : id;

  @override
  void initState() {
    super.initState();
    _refreshCookieStatus();
  }

  Future<void> _refreshCookieStatus() async {
    final yt = await CookieService.hasYtCookies();
    final sp = await CookieService.hasSpCookies();
    final hs = await DbService.getSetting('YTM_HISTORY_SYNC', '1');
    if (mounted) {
      setState(() {
        _ytConnected = yt;
        _spConnected = sp;
        _ytHistorySync = hs != '0';
      });
    }
  }

  Future<void> _openLogin({required bool isSpotify}) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CookieLoginWebView(
          title: isSpotify ? 'Login Spotify' : 'Login YouTube Music',
          targetUrl: isSpotify
              ? 'https://accounts.spotify.com/login'
              : 'https://music.youtube.com',
          isSpotify: isSpotify,
        ),
      ),
    );
    if (ok == true) {
      await _refreshCookieStatus();
      widget.onCookiesChanged?.call();
    }
  }

  Future<void> _importFile({required bool isSpotify}) async {
    final name = await CookieService.importCookiesFile(isSpotify: isSpotify);
    if (name != null) {
      await _refreshCookieStatus();
      widget.onCookiesChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${tr('Imported', 'Imported')}: $name')),
        );
      }
    }
  }

  Widget _paletteGrid(List<ThemePalette> list) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: list.map((p) {
        final selected = p.id == widget.palette.id;
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => widget.onThemeChanged(p.id),
          child: Container(
            width: 102,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: Colors.white.withOpacity(selected ? 0.12 : 0.05),
              border: Border.all(
                color: selected ? p.c1 : Colors.white.withOpacity(0.12),
                width: selected ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: p.isGradient ? null : p.c1,
                    gradient: p.isGradient
                        ? LinearGradient(colors: [p.c1, p.c2, p.c3])
                        : null,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _cookieCard({
    required String title,
    required bool connected,
    required bool isSpotify,
  }) {
    final p = widget.palette;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.bgSurfaceFor(widget.darkMode),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.neonBorder(isSpotify ? p.c3 : p.c1, widget.darkMode)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: connected ? p.softSecondary : Colors.white.withOpacity(0.06),
                  border: Border.all(color: connected ? p.c3 : Colors.white24),
                ),
                child: Text(
                  connected ? tr('Terhubung', 'Connected') : tr('Belum login', 'Not signed in'),
                  style: TextStyle(
                    fontSize: 11,
                    color: connected ? p.c3 : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () => _openLogin(isSpotify: isSpotify),
                icon: const Icon(Icons.login, size: 16),
                label: Text(tr('Login WebView', 'WebView Login')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: p.c1,
                  foregroundColor: Colors.white,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _importFile(isSpotify: isSpotify),
                icon: const Icon(Icons.upload_file, size: 16),
                label: Text(tr('Import cookies.txt', 'Import cookies.txt')),
              ),
              if (connected)
                TextButton(
                  onPressed: () async {
                    await CookieService.clearCookies(isSpotify: isSpotify);
                    await _refreshCookieStatus();
                    widget.onCookiesChanged?.call();
                  },
                  child: Text(tr('Hapus', 'Clear')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ListView(
      key: ValueKey(widget.speed),
      physics: MusicScrollPhysics(widget.speed),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 190),
      children: [
        Text(
          tr('Pengaturan MVT Music Station', 'MVT Music Station Settings'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.bgSurfaceFor(widget.darkMode),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.neonBorder(p.c1, widget.darkMode)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Bahasa / Language', 'Language / Bahasa'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr('Pilih bahasa tampilan aplikasi.', 'Choose the display language.'),
                      style: const TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                  ],
                ),
              ),
              ChoiceChip(
                label: const Text('ID'),
                labelStyle: TextStyle(
                  color: widget.lang != 'en' ? Colors.white : Colors.white70,
                  fontWeight: widget.lang != 'en' ? FontWeight.bold : FontWeight.normal,
                ),
                selected: widget.lang != 'en',
                onSelected: (_) => widget.onLanguageChanged('id'),
                selectedColor: p.softPrimary,
                side: BorderSide(color: widget.lang != 'en' ? p.c1 : Colors.white24),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('EN'),
                labelStyle: TextStyle(
                  color: widget.lang == 'en' ? Colors.white : Colors.white70,
                  fontWeight: widget.lang == 'en' ? FontWeight.bold : FontWeight.normal,
                ),
                selected: widget.lang == 'en',
                onSelected: (_) => widget.onLanguageChanged('en'),
                selectedColor: p.softPrimary,
                side: BorderSide(color: widget.lang == 'en' ? p.c1 : Colors.white24),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.bgSurfaceFor(widget.darkMode),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.neonBorder(p.c3, widget.darkMode)),
            boxShadow: [
              BoxShadow(
                color: p.c3.withOpacity(widget.darkMode ? 0.14 : 0.10),
                blurRadius: 18,
                spreadRadius: -4,
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Mode Tampilan', 'Display Mode'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(
                        'Dark memakai latar hitam OLED #000000; Light mengembalikan nuansa kaca berwarna.',
                        'Dark uses pure black OLED #000000; Light restores the tinted glass look.',
                      ),
                      style: const TextStyle(fontSize: 11.5, color: Colors.white60),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Dark', style: TextStyle(fontSize: 11.5)),
                labelStyle: TextStyle(
                  color: widget.darkMode ? Colors.white : Colors.white70,
                  fontWeight: widget.darkMode ? FontWeight.bold : FontWeight.normal,
                ),
                selected: widget.darkMode,
                onSelected: (_) => widget.onDarkModeChanged(true),
                selectedColor: p.softPrimary,
                side: BorderSide(color: widget.darkMode ? p.c1 : Colors.white24),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Light', style: TextStyle(fontSize: 11.5)),
                labelStyle: TextStyle(
                  color: !widget.darkMode ? Colors.white : Colors.white70,
                  fontWeight: !widget.darkMode ? FontWeight.bold : FontWeight.normal,
                ),
                selected: !widget.darkMode,
                onSelected: (_) => widget.onDarkModeChanged(false),
                selectedColor: p.softSecondary,
                side: BorderSide(color: !widget.darkMode ? p.c3 : Colors.white24),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.bgSurfaceFor(widget.darkMode),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.neonBorder(p.c2, widget.darkMode)),
            boxShadow: [
              BoxShadow(
                color: p.c2.withOpacity(widget.darkMode ? 0.14 : 0.10),
                blurRadius: 18,
                spreadRadius: -4,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: widget.lite, onChanged: widget.onLite,
                title: Text(tr('Mode Lite', 'Lite mode')),
                subtitle: Text(tr('Matikan animasi visualizer', 'Disable visualizer animations')),
              ),
              Text(tr('Kecepatan Gulir', 'Scroll Speed')),
              Wrap(spacing: 6, children: [
                for (final speed in [50, 75, 100, 150, 200])
                  ChoiceChip(label: Text('$speed%'), selected: widget.speed == speed,
                    selectedColor: p.c1.withOpacity(.28),
                    onSelected: (_) => widget.onSpeed(speed)),
              ]),
              const SizedBox(height: 16),
              Text(
                tr('Kustomisasi Tema & Warna Visualizer', 'Theme & Visualizer Colors'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 12),
              Text(
                tr('16 Kombinasi Gradasi', '16 Gradient Palettes'),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              _paletteGrid(gradientPalettes),
              const SizedBox(height: 16),
              Text(
                tr('16 Warna Dasar (Non-Gradasi)', '16 Solid Colors'),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              _paletteGrid(solidPalettes),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _cookieCard(
          title: 'YouTube Music Cookies',
          connected: _ytConnected,
          isSpotify: false,
        ),
        const SizedBox(height: 12),
        _cookieCard(
          title: 'Spotify Cookies',
          connected: _spConnected,
          isSpotify: true,
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.bgSurfaceFor(widget.darkMode),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.neonBorder(p.c1, widget.darkMode)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('YouTube Music History Sync', 'YouTube Music History Sync'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Kirim ping pemutaran setelah 15 detik (via cookies SAPISID) agar lagu baru masuk ke riwayat & rekomendasi FYP YT Music.',
                        'Send playback & watchtime pings after 15 seconds (via SAPISID cookies) so new tracks feed into YT Music history & FYP.',
                      ),
                      style: const TextStyle(fontSize: 11.5, color: Colors.white60, height: 1.35),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: _ytHistorySync,
                activeColor: p.c1,
                onChanged: (val) async {
                  setState(() => _ytHistorySync = val);
                  await MvtAudioController.instance?.setHistorySyncEnabled(val);
                  if (MvtAudioController.instance == null) {
                    await DbService.setSetting('YTM_HISTORY_SYNC', val ? '1' : '0');
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.bgSurfaceFor(widget.darkMode),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.neonBorder(p.c3, widget.darkMode)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Spotify History Sync',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Cookies Spotify dipakai untuk membaca selera & mencocokkan rilisan terbaru di Beranda/FYP. Penulisan Recently Played ke akun Spotify dibatasi (hanya player DRM resmi).',
                        'Spotify cookies are used to read taste & match new releases on Home/FYP. Writing Recently Played back to Spotify is restricted to official DRM players.',
                      ),
                      style: const TextStyle(fontSize: 11.5, color: Colors.white60, height: 1.35),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: Colors.white.withOpacity(0.06),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  tr('Read-Only', 'Read-Only'),
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ValueListenableBuilder<bool>(
          valueListenable: PlaybackDiagnostics.instance.enabled,
          builder: (context, recording, _) {
            final controller = MvtAudioController.instance;
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.bgSurfaceFor(widget.darkMode),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color:p.neonBorder(p.c2, widget.darkMode)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Diagnostik pemutaran (lokal)', 'Local playback diagnostics'),
                    style: const TextStyle(fontWeight: FontWeight.bold,fontSize:13)),
                  const SizedBox(height:6),
                  Text(tr(
                    'Aktifkan, ulangi masalah buffering/Home/layar terkunci, lalu salin laporan. Maksimal 120 kejadian teknis disimpan di HP. Tidak ada judul lagu, URL, akun, cookie, atau lirik. Tidak dikirim otomatis.',
                    'Enable, reproduce buffering/Home/screen lock, then copy the report. Up to 120 technical events stored on device, no song title, URL, account, cookie or lyrics. Nothing sent automatically.',
                  ),style:const TextStyle(fontSize:11.5,color:Colors.white70,height:1.4)),
                  const SizedBox(height:8),
                  Text(
                    'Engine: ${controller?.engineLabel ?? "IDLE"} / ${controller?.diagnosticRoute.name ?? "idle"}',
                    style:const TextStyle(fontSize:12)),
                  Text(MvtAudioController.mediaHandler != null
                      ? tr('Layanan media: terinisialisasi','Media service: initialized')
                      : tr('Layanan media: tidak tersedia','Media service: unavailable'),
                    style:const TextStyle(fontSize:12)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Rekam diagnostik','Record diagnostics')),
                    value: recording, activeColor:p.c1,
                    onChanged: (value) async {
                      await PlaybackDiagnostics.instance.setEnabled(value);
                    },
                  ),
                  OutlinedButton.icon(
                    icon:const Icon(Icons.copy_outlined),
                    label:Text(tr('Salin laporan diagnostik','Copy diagnostic report')),
                    onPressed:() async {
                      final diag=PlaybackDiagnostics.instance;
                      controller?.recordDiagnosticState(PlaybackDiagEvent.state,force:true);
                      await diag.snapshotPlatform();
                      await Clipboard.setData(ClipboardData(text:diag.report()));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content:Text(tr('Laporan disalin. Anda dapat membagikannya sendiri.','Report copied. You can share it yourself.')),
                        ));
                      }
                    },
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.bgSurfaceFor(widget.darkMode),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.neonBorder(p.c2, widget.darkMode)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'Tips Background Playback (Semua HP Android)',
                  'Background Playback Tips (All Android Phones)',
                ),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'Agar musik tetap jalan saat layar mati atau aplikasi diminimize di Redmi/Xiaomi, Infinix, Oppo/Realme, atau Vivo: izinkan Notifikasi, lalu atur Penghemat Baterai aplikasi ke "Tidak ada pembatasan" (dan aktifkan Autostart bila tersedia).',
                  'To keep music playing with the screen off or minimized on Redmi/Xiaomi, Infinix, Oppo/Realme, or Vivo: allow Notifications, set Battery Saver to "Unrestricted", and enable Autostart if available.',
                ),
                style: const TextStyle(fontSize: 11.5, color: Colors.white70, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: Text(
            'MVT Music Station Mobile v2.1.2 WEB CTRL TEST\nMade by Matthew Vincentius',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Colors.white54),
          ),
        ),
      ],
    );
  }
}






