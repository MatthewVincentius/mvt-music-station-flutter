import 'package:flutter/material.dart';
import '../services/cookie_service.dart';
import '../theme/palettes.dart';

class SettingsScreen extends StatefulWidget {
  final ThemePalette palette;
  final String lang;
  final ValueChanged<String> onThemeChanged;
  final ValueChanged<String> onLanguageChanged;

  const SettingsScreen({
    super.key,
    required this.palette,
    required this.lang,
    required this.onThemeChanged,
    required this.onLanguageChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _ytConnected = false;
  bool _spConnected = false;

  String tr(String id, String en) => widget.lang == 'en' ? en : id;

  @override
  void initState() {
    super.initState();
    _refreshCookieStatus();
  }

  Future<void> _refreshCookieStatus() async {
    final yt = await CookieService.hasYtCookies();
    final sp = await CookieService.hasSpCookies();
    if (mounted) {
      setState(() {
        _ytConnected = yt;
        _spConnected = sp;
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
    }
  }

  Future<void> _importFile({required bool isSpotify}) async {
    final name = await CookieService.importCookiesFile(isSpotify: isSpotify);
    if (name != null) {
      await _refreshCookieStatus();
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
        color: p.bgSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.borderStrong),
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
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr('Pengaturan MVT Music Station', 'MVT Music Station Settings'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.bgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.borderStrong),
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
                selected: widget.lang != 'en',
                onSelected: (_) => widget.onLanguageChanged('id'),
                selectedColor: p.softPrimary,
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('EN'),
                selected: widget.lang == 'en',
                onSelected: (_) => widget.onLanguageChanged('en'),
                selectedColor: p.softPrimary,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.bgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.borderStrong),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Kustomisasi Tema & Warna Visualizer', 'Theme & Visualizer Colors'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 12),
              Text(
                tr('10 Kombinasi Gradasi', '10 Gradient Palettes'),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              _paletteGrid(gradientPalettes),
              const SizedBox(height: 16),
              Text(
                tr('10 Warna Dasar (Non-Gradasi)', '10 Solid Colors'),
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
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.bgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.borderStrong),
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
            'MVT Music Station Mobile v1.7.5\nMade by Matthew Vincentius',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Colors.white54),
          ),
        ),
      ],
    );
  }
}






