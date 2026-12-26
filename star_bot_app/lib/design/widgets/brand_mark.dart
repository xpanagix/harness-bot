import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';

const Color _kMarkTop = Color(0xFF3A3A3C);
const Color _kMarkBottom = Color(0xFF141415);
const Color _kMarkInk = Color(0xFFF5F5F7);
const Color _kMarkAccent = Color(0xFFBDBDC2);

class BrandMark extends StatelessWidget {
  const BrandMark({
    super.key,
    this.size = 44,
    this.glow = false,
    this.accentScale = 1,
  });

  final double size;
  final bool glow;
  final double accentScale;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_kMarkTop, Color(0xFF232325), _kMarkBottom],
          stops: [0, 0.55, 1],
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: size * 0.22,
            offset: Offset(0, size * 0.08),
          ),
          if (glow)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: size * 0.66,
              spreadRadius: size * 0.04,
            ),
        ],
      ),
      child: CustomPaint(
        painter: _BrandGlyphPainter(
          ink: _kMarkInk,
          accent: _kMarkAccent,
          accentScale: accentScale,
        ),
      ),
    );
  }
}

class _BrandGlyphPainter extends CustomPainter {
  const _BrandGlyphPainter({
    required this.ink,
    required this.accent,
    required this.accentScale,
  });

  final Color ink;
  final Color accent;
  final double accentScale;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = Offset(s * 0.5, s * 0.52);

    _sparkle(canvas, center, s * 0.29, Paint()..color = ink);
    if (accentScale > 0) {
      _sparkle(
        canvas,
        Offset(s * 0.7, s * 0.29),
        s * 0.075 * accentScale,
        Paint()..color = accent,
      );
    }
  }

  void _sparkle(Canvas canvas, Offset center, double radius, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..cubicTo(
        center.dx + radius * 0.1,
        center.dy - radius * 0.24,
        center.dx + radius * 0.24,
        center.dy - radius * 0.1,
        center.dx + radius,
        center.dy,
      )
      ..cubicTo(
        center.dx + radius * 0.24,
        center.dy + radius * 0.1,
        center.dx + radius * 0.1,
        center.dy + radius * 0.24,
        center.dx,
        center.dy + radius,
      )
      ..cubicTo(
        center.dx - radius * 0.1,
        center.dy + radius * 0.24,
        center.dx - radius * 0.24,
        center.dy + radius * 0.1,
        center.dx - radius,
        center.dy,
      )
      ..cubicTo(
        center.dx - radius * 0.24,
        center.dy - radius * 0.1,
        center.dx - radius * 0.1,
        center.dy - radius * 0.24,
        center.dx,
        center.dy - radius,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BrandGlyphPainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.accent != accent ||
      oldDelegate.accentScale != accentScale;
}

class BrandLaunch extends StatefulWidget {
  const BrandLaunch({
    super.key,
    required this.child,
    this.reduceMotion = false,
  });

  final Widget child;
  final bool reduceMotion;

  @override
  State<BrandLaunch> createState() => _BrandLaunchState();
}

class _BrandLaunchState extends State<BrandLaunch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );
  bool _done = false;
  Timer? _startTimer;

  @override
  void initState() {
    super.initState();
    if (widget.reduceMotion) {
      _done = true;
      return;
    }
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
      }
    });
    // The Android splash window fades in over the first frames; holding the
    // static mark until that ends keeps the handoff seamless.
    _startTimer = Timer(const Duration(milliseconds: 260), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  double _span(double begin, double end, double t) =>
      ((t - begin) / (end - begin)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        widget.child,
        if (!_done)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = _controller.value;
                  final shift =
                      36 *
                      (1 - Curves.easeOutCubic.transform(_span(0.1, 0.52, t)));
                  final accent = Curves.easeOutBack.transform(
                    _span(0.16, 0.38, t),
                  ).clamp(0.0, 1.0);
                  final exit = Curves.easeInCubic.transform(
                    _span(0.86, 1, t),
                  );
                  return Opacity(
                    opacity: 1 - exit,
                    child: Transform.scale(
                      scale: 1 + 0.012 * exit,
                      child: AnnotatedRegion<SystemUiOverlayStyle>(
                        value: dark
                            ? SystemUiOverlayStyle.light
                            : SystemUiOverlayStyle.dark,
                        child: Material(
                          color: palette.bg,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final size = constraints.biggest;
                              return Stack(
                                children: [
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _LaunchBloomPainter(
                                        progress: t,
                                        ringCenter: Offset(
                                          size.width / 2,
                                          size.height / 2 + shift - 36,
                                        ),
                                        ink: palette.text,
                                        dark: dark,
                                      ),
                                    ),
                                  ),
                                  Center(
                                    child: Transform.translate(
                                      offset: Offset(0, shift),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: 140,
                                            height: 140,
                                            child: Center(
                                              child: BrandMark(
                                                size: 140,
                                                accentScale: accent,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 26),
                                          _ArtWordmark(
                                            t: t,
                                            ink: palette.text,
                                            glint: palette.faint,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _ArtWordmark extends StatelessWidget {
  const _ArtWordmark({required this.t, required this.ink, required this.glint});

  final double t;
  final Color ink;
  final Color glint;

  @override
  Widget build(BuildContext context) {
    final rise = Curves.easeOutCubic.transform(
      ((t - 0.28) / 0.3).clamp(0.0, 1.0),
    );
    final sweep = Curves.easeInOutCubic.transform(
      ((t - 0.42) / 0.34).clamp(0.0, 1.0),
    );
    return Opacity(
      opacity: rise,
      child: Transform.translate(
        offset: Offset(0, 10 * (1 - rise)),
        child: Transform.scale(
          scale: 0.96 + 0.04 * rise,
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (rect) {
              final band = rect.width * 0.6;
              final center =
                  rect.left - band +
                  (rect.width + band * 2) * sweep;
              return LinearGradient(
                colors: [ink, glint, ink],
              ).createShader(
                Rect.fromLTWH(center - band / 2, rect.top, band, rect.height),
              );
            },
            child: const Text(
              'Star Bot',
              style: TextStyle(
                fontFamily: 'InstrumentSerif',
                fontStyle: FontStyle.italic,
                fontSize: 46,
                height: 1.0,
                letterSpacing: 0.4,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LaunchBloomPainter extends CustomPainter {
  const _LaunchBloomPainter({
    required this.progress,
    required this.ringCenter,
    required this.ink,
    required this.dark,
  });

  final double progress;
  final Offset ringCenter;
  final Color ink;
  final bool dark;

  static double _span(double begin, double end, double t) =>
      ((t - begin) / (end - begin)).clamp(0.0, 1.0);

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress;
    final maxDim = size.longestSide;

    final veilIn = Curves.easeOutCubic.transform(_span(0.1, 0.55, t));
    final veilOut = Curves.easeInCubic.transform(_span(0.8, 0.98, t));
    final veilAlpha = (dark ? 0.05 : 0.045) * veilIn * (1 - veilOut);
    if (veilAlpha > 0.0005) {
      final radius = _lerp(70, maxDim * 0.95, veilIn);
      final shader = RadialGradient(
        colors: [
          ink.withValues(alpha: veilAlpha),
          ink.withValues(alpha: veilAlpha * 0.82),
          ink.withValues(alpha: 0),
        ],
        stops: const [0, 0.82, 1],
      ).createShader(Rect.fromCircle(center: ringCenter, radius: radius));
      canvas.drawCircle(ringCenter, radius, Paint()..shader = shader);
    }

    _ring(
      canvas,
      begin: 0.1,
      end: 0.66,
      maxRadius: maxDim * 0.62,
      width: 1.6,
      alpha: 0.14,
    );
    _ring(
      canvas,
      begin: 0.18,
      end: 0.74,
      maxRadius: maxDim * 0.5,
      width: 1.1,
      alpha: 0.09,
    );
    _ring(
      canvas,
      begin: 0.26,
      end: 0.84,
      maxRadius: maxDim * 0.4,
      width: 0.8,
      alpha: 0.055,
    );
  }

  void _ring(
    Canvas canvas, {
    required double begin,
    required double end,
    required double maxRadius,
    required double width,
    required double alpha,
  }) {
    if (progress <= begin) return;
    final grow = Curves.easeOutCubic.transform(_span(begin, end, progress));
    final fade = 1 -
        Curves.easeInCubic.transform(
          _span(begin + (end - begin) * 0.5, end, progress),
        );
    final radius = _lerp(70, maxRadius, grow);
    canvas.drawCircle(
      ringCenter,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _lerp(width, 0.5, grow)
        ..color = ink.withValues(alpha: alpha * fade),
    );
  }

  @override
  bool shouldRepaint(_LaunchBloomPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.ringCenter != ringCenter ||
      oldDelegate.ink != ink ||
      oldDelegate.dark != dark;
}
