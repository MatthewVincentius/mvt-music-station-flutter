import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/palettes.dart';

class MvtSplashScreen extends StatefulWidget {
  final ThemePalette palette;
  final String statusText;

  const MvtSplashScreen({
    super.key,
    required this.palette,
    required this.statusText,
  });

  @override
  State<MvtSplashScreen> createState() => _MvtSplashScreenState();
}

class _MvtSplashScreenState extends State<MvtSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            color: p.bgRoot,
            gradient: RadialGradient(
              center: const Alignment(0, -0.15),
              radius: 1.15,
              colors: [
                p.c1.withOpacity(0.28),
                p.c2.withOpacity(0.14),
                p.bgRoot,
              ],
            ),
          ),
          child: SafeArea(
            child: Stack(
              children: [
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedBuilder(
                        animation: _ctrl,
                        builder: (_, child) {
                          final scale = 0.98 + 0.03 * math.sin(_ctrl.value * 2 * math.pi);
                          return Transform.scale(scale: scale, child: child);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: p.c1.withOpacity(0.28),
                                blurRadius: 36,
                                spreadRadius: 2,
                              ),
                              BoxShadow(
                                color: p.c3.withOpacity(0.18),
                                blurRadius: 48,
                                spreadRadius: 4,
                              ),
                            ],
                          ),
                          child: Image.asset(
                            'assets/images/mvt_logo.png',
                            height: 86,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      AnimatedBuilder(
                        animation: _ctrl,
                        builder: (_, __) {
                          const barCount = 9;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: List.generate(barCount, (i) {
                              final t = i / (barCount - 1);
                              final phase = _ctrl.value * 2 * math.pi + i * 0.65;
                              final h = 10.0 + 24.0 * (0.5 + 0.5 * math.sin(phase));
                              final color = t < 0.5
                                  ? Color.lerp(p.c1, p.c2, t * 2)!
                                  : Color.lerp(p.c2, p.c3, (t - 0.5) * 2)!;
                              return Container(
                                width: 5,
                                height: h,
                                margin: const EdgeInsets.symmetric(horizontal: 3),
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(99),
                                  boxShadow: [
                                    BoxShadow(
                                      color: color.withOpacity(0.55),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                              );
                            }),
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      Text(
                        widget.statusText,
                        style: const TextStyle(
                          fontSize: 12,
                          letterSpacing: 1.1,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 24,
                  child: Column(
                    children: [
                      Text(
                        'Made by Matthew Vincentius',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withOpacity(0.55),
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'v1.0.0 Mobile',
                        style: TextStyle(
                          fontSize: 10,
                          color: p.c3.withOpacity(0.75),
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}