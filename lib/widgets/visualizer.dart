import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../theme/palettes.dart';

class GradientVisualizer extends StatefulWidget {
  final ThemePalette palette;
  final bool isPlaying;
  final Duration position;

  const GradientVisualizer({
    super.key,
    required this.palette,
    required this.isPlaying,
    this.position = Duration.zero,
  });

  @override
  State<GradientVisualizer> createState() => _GradientVisualizerState();
}

class _GradientVisualizerState extends State<GradientVisualizer>
    with SingleTickerProviderStateMixin {
  static const int _barCount = 32;
  late final Ticker _ticker;
  final List<double> _levels = List<double>.filled(_barCount, 0.08);
  final List<double> _peaks = List<double>.filled(_barCount, 0.08);
  double _elapsed = 0.0;
  Duration _lastTick = Duration.zero;
  final math.Random _rng = math.Random();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
      _lastTick = elapsed;
      _elapsed += dt;
      _stepPhysics(dt);
      if (mounted) setState(() {});
    })..start();
  }

  void _stepPhysics(double dt) {
    final posSec = widget.position.inMilliseconds / 1000.0;
    final beatPhase = (posSec * 2.1) % 1.0;
    final kick = math.pow((1.0 - beatPhase).clamp(0.0, 1.0), 3.2).toDouble();
    final snarePhase = ((posSec + 0.24) * 1.05) % 1.0;
    final snare = math.pow((1.0 - snarePhase).clamp(0.0, 1.0), 4.0).toDouble();

    for (var i = 0; i < _barCount; i++) {
      final norm = i / (_barCount - 1);
      final centerBias = 1.0 - (norm - 0.5).abs() * 1.25;
      double target;
      if (widget.isPlaying) {
        final wave1 = 0.5 + 0.5 * math.sin(_elapsed * 7.2 + i * 0.45 + posSec * 1.6);
        final wave2 = 0.5 + 0.5 * math.cos(_elapsed * 11.5 - i * 0.72);
        final isBass = norm < 0.30 || norm > 0.70;
        final pulse = isBass ? kick * 0.58 : snare * 0.48;
        final sparkle = (_rng.nextDouble() - 0.42) * 0.14;
        target = (0.14 + (wave1 * 0.32 + wave2 * 0.20 + pulse) * (0.45 + centerBias * 0.75) + sparkle)
            .clamp(0.08, 1.0);
      } else {
        target = 0.07 + 0.025 * (0.5 + 0.5 * math.sin(_elapsed * 2.0 + i * 0.35));
      }

      final rate = target > _levels[i] ? 18.0 : 6.5;
      _levels[i] += (target - _levels[i]) * (dt * rate).clamp(0.0, 1.0);

      if (_levels[i] >= _peaks[i]) {
        _peaks[i] = _levels[i];
      } else {
        _peaks[i] = (_peaks[i] - dt * 0.55).clamp(_levels[i], 1.0);
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Container(
      height: 168,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: p.bgSurface,
        border: Border.all(color: p.borderStrong),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.c1.withOpacity(0.18), p.bgRoot, p.c3.withOpacity(0.14)],
        ),
      ),
      child: CustomPaint(
        painter: _VizPainter(levels: _levels, peaks: _peaks, palette: p),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _VizPainter extends CustomPainter {
  final List<double> levels;
  final List<double> peaks;
  final ThemePalette palette;

  _VizPainter({required this.levels, required this.peaks, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    final n = levels.length;
    final slotW = size.width / n;
    final barW = (slotW * 0.62).clamp(2.5, 8.0);
    final midY = size.height * 0.64;
    final maxUp = midY - 6;
    final maxDown = size.height - midY - 4;

    for (var i = 0; i < n; i++) {
      final t = i / (n - 1);
      final color = t < 0.5
          ? Color.lerp(palette.c1, palette.c2, t * 2)!
          : Color.lerp(palette.c2, palette.c3, (t - 0.5) * 2)!;
      final x = i * slotW + (slotW - barW) / 2;
      final hUp = levels[i] * maxUp;
      final hDown = levels[i] * maxDown * 0.48;

      final paint = Paint()..color = color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, midY - hUp, barW, hUp),
          const Radius.circular(3),
        ),
        paint,
      );

      final reflPaint = Paint()..color = color.withOpacity(0.28);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, midY + 2, barW, hDown),
          const Radius.circular(3),
        ),
        reflPaint,
      );

      final peakY = (midY - peaks[i] * maxUp - 3).clamp(0.0, midY - 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, peakY, barW, 2.2),
          const Radius.circular(2),
        ),
        Paint()..color = Colors.white.withOpacity(0.85),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VizPainter oldDelegate) => true;
}