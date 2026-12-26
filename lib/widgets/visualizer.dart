import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/palettes.dart';

class GradientVisualizer extends StatefulWidget {
  final ThemePalette palette;
  final bool isPlaying;
  final int barCount;
  final double height;

  const GradientVisualizer({
    super.key,
    required this.palette,
    required this.isPlaying,
    this.barCount = 28,
    this.height = 180,
  });

  @override
  State<GradientVisualizer> createState() => _GradientVisualizerState();
}

class _GradientVisualizerState extends State<GradientVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant GradientVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: widget.height,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: widget.palette.c2.withOpacity(0.24)),
        color: widget.palette.tintDark(widget.palette.c2, const Color(0xFF090814), 0.16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            widget.palette.c1.withOpacity(0.20),
            const Color(0xFF090814).withOpacity(0.0),
            widget.palette.c3.withOpacity(0.18),
          ],
        ),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _LedBarPainter(
              palette: widget.palette,
              phase: _controller.value * 2 * pi,
              barCount: widget.barCount,
              active: widget.isPlaying,
            ),
          );
        },
      ),
    );
  }
}

class _LedBarPainter extends CustomPainter {
  final ThemePalette palette;
  final double phase;
  final int barCount;
  final bool active;

  _LedBarPainter({
    required this.palette,
    required this.phase,
    required this.barCount,
    required this.active,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 16.0;
    final innerW = (size.width - padX * 2).clamp(20.0, double.infinity);
    final slot = innerW / barCount;
    final gap = (slot * 0.30).clamp(2.0, 4.5);
    final barW = (slot - gap).clamp(3.0, 12.0);
    final cy = size.height * 0.56;

    final horizonPaint = Paint()..color = Colors.white.withOpacity(0.08);
    canvas.drawRect(Rect.fromLTWH(0, cy, size.width, 1), horizonPaint);

    const segH = 4.0;
    const segGap = 2.0;
    const pitch = segH + segGap;
    final maxUp = ((cy - 14.0) / pitch).floor().clamp(4, 24);
    final maxDn = ((size.height - cy - 10.0) / pitch).floor().clamp(3, 12);

    for (int i = 0; i < barCount; i++) {
      final tNorm = i / max(1, barCount - 1);
      final x = padX + i * slot + gap * 0.5;

      final wave = active
          ? (0.28 +
                  0.38 * sin(phase + i * 0.45) +
                  0.22 * sin(phase * 1.7 - i * 0.27) +
                  0.18 * sin(phase * 0.8 + i * 0.82))
              .clamp(0.10, 1.0)
          : 0.14;
      final centerBias = 1.0 - (tNorm - 0.5).abs() * 0.65;
      final upSegs = (wave * centerBias * maxUp).round().clamp(1, maxUp);

      for (int s = 0; s < upSegs; s++) {
        final vFrac = maxUp > 1 ? s / (maxUp - 1) : 0.0;
        final color = palette.sample((tNorm * 0.60 + vFrac * 0.40).clamp(0.0, 1.0));
        final sy = cy - 2.0 - (s + 1) * pitch + segGap;
        final paint = Paint()..color = color.withOpacity(0.86 + vFrac * 0.14);
        canvas.drawRect(Rect.fromLTWH(x, sy, barW, segH), paint);
      }

      final reflSegs = (upSegs * 0.72).round().clamp(1, maxDn);
      for (int s = 0; s < reflSegs; s++) {
        final fade = 1.0 - (s / max(1, reflSegs));
        final color = palette.sample((tNorm * 0.60 + (s / max(1, maxDn)) * 0.25).clamp(0.0, 1.0));
        final ry = cy + 3.0 + s * pitch;
        final paint = Paint()..color = color.withOpacity(fade * fade * 0.42);
        canvas.drawRect(Rect.fromLTWH(x, ry, barW, segH), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LedBarPainter old) =>
      old.phase != phase || old.palette.id != palette.id || old.active != active;
}
