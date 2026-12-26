import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Soft drifting colour fields. Used behind the empty state and launch scene.
class AuroraField extends StatefulWidget {
  const AuroraField({
    super.key,
    this.opacity = 1,
    this.speed = const Duration(seconds: 26),
  });

  final double opacity;
  final Duration speed;

  @override
  State<AuroraField> createState() => _AuroraFieldState();
}

class _AuroraFieldState extends State<AuroraField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.speed,
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = dark
        ? const [
            Color(0xFF2C5B51),
            Color(0xFF4C3A27),
            Color(0xFF2F4F46),
            Color(0xFF4C332E),
          ]
        : const [
            Color(0xFFB2E8DD),
            Color(0xFFE6D2AE),
            Color(0xFFCEDFD4),
            Color(0xFFF0D8CB),
          ];
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _AuroraFieldPainter(
              progress: _controller.value,
              colors: colors,
              opacity: widget.opacity,
            ),
          ),
        ),
      ),
    );
  }
}

class _AuroraFieldPainter extends CustomPainter {
  const _AuroraFieldPainter({
    required this.progress,
    required this.colors,
    required this.opacity,
  });

  final double progress;
  final List<Color> colors;
  final double opacity;

  static const _blobs = [
    (0.18, 0.20, 0.62, 0.0, 0.52),
    (0.88, 0.30, 0.55, 1.7, 0.38),
    (0.72, 0.82, 0.62, 3.1, 0.34),
    (0.12, 0.86, 0.48, 4.4, 0.28),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0) return;
    final t = progress * math.pi * 2;
    for (var index = 0; index < _blobs.length; index += 1) {
      final blob = _blobs[index];
      final center = Offset(
        size.width * (blob.$1 + 0.05 * math.sin(t + blob.$4)),
        size.height * (blob.$2 + 0.045 * math.cos(t * 0.8 + blob.$4)),
      );
      final radius = size.shortestSide * blob.$3;
      final color = colors[index];
      final shader = RadialGradient(
        colors: [
          color.withValues(alpha: blob.$5 * opacity),
          color.withValues(alpha: 0),
        ],
        stops: const [0, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(_AuroraFieldPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.opacity != opacity ||
      oldDelegate.colors != colors;
}

/// Gemini-style thinking indicator: a comet ring orbiting a breathing sparkle.
class AuroraPulse extends StatefulWidget {
  const AuroraPulse({super.key, this.size = 20, this.color, this.accent});

  final double size;
  final Color? color;
  final Color? accent;

  @override
  State<AuroraPulse> createState() => _AuroraPulseState();
}

class _AuroraPulseState extends State<AuroraPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = widget.color ?? palette.lime;
    final accent = widget.accent ?? palette.shimmer;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _AuroraPulsePainter(
            progress: _controller.value,
            color: color,
            accent: accent,
          ),
        ),
      ),
    );
  }
}

class _AuroraPulsePainter extends CustomPainter {
  const _AuroraPulsePainter({
    required this.progress,
    required this.color,
    required this.accent,
  });

  final double progress;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = size.center(Offset.zero);
    final t = progress * math.pi * 2;

    final breath = 0.5 + 0.5 * math.sin(t);
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: 0.16 + 0.1 * breath),
          color.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: s * 0.5));
    canvas.drawCircle(center, s * 0.5, glow);

    final ringRadius = s * 0.35;
    final ringRect = Rect.fromCircle(center: center, radius: ringRadius);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, s * 0.055)
      ..color = color.withValues(alpha: 0.12);
    canvas.drawCircle(center, ringRadius, base);

    final sweep = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.3, s * 0.09)
      ..shader = SweepGradient(
        colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: 0),
          color.withValues(alpha: 0.75),
          accent,
          color.withValues(alpha: 0),
        ],
        stops: const [0, 0.34, 0.72, 0.9, 1],
        transform: GradientRotation(t - math.pi / 2),
      ).createShader(ringRect);
    canvas.drawArc(ringRect, 0, math.pi * 2, false, sweep);

    final pulse = 0.84 + 0.16 * breath;
    _sparkle(
      canvas,
      center,
      s * 0.15 * pulse,
      Paint()..color = color.withValues(alpha: 0.9),
    );
  }

  void _sparkle(Canvas canvas, Offset center, double radius, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..quadraticBezierTo(
        center.dx + radius * 0.16,
        center.dy - radius * 0.16,
        center.dx + radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + radius * 0.16,
        center.dy + radius * 0.16,
        center.dx,
        center.dy + radius,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.16,
        center.dy + radius * 0.16,
        center.dx - radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.16,
        center.dy - radius * 0.16,
        center.dx,
        center.dy - radius,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_AuroraPulsePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent;
}

/// An animated aurora hairline that wraps a focused input.
class GeminiFocusBorder extends StatefulWidget {
  const GeminiFocusBorder({
    super.key,
    required this.child,
    required this.active,
    this.radius = 24,
    this.strokeWidth = 1.5,
  });

  final Widget child;
  final bool active;
  final double radius;
  final double strokeWidth;

  @override
  State<GeminiFocusBorder> createState() => _GeminiFocusBorderState();
}

class _GeminiFocusBorderState extends State<GeminiFocusBorder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(GeminiFocusBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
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
    final palette = context.palette;
    final colors = [
      palette.lime.withValues(alpha: 0.34),
      palette.shimmer.withValues(alpha: 0.42),
      palette.apricot.withValues(alpha: 0.24),
      palette.lime.withValues(alpha: 0.34),
    ];
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: widget.active ? 1 : 0),
      duration: kAppDuration,
      curve: kAppCurve,
      child: widget.child,
      builder: (context, fade, child) {
        if (fade <= 0.001) return child!;
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            foregroundPainter: _FocusBorderPainter(
              progress: _controller.value,
              fade: fade,
              colors: colors,
              radius: widget.radius,
              strokeWidth: widget.strokeWidth,
            ),
            child: child,
          ),
        );
      },
    );
  }
}

class _FocusBorderPainter extends CustomPainter {
  const _FocusBorderPainter({
    required this.progress,
    required this.fade,
    required this.colors,
    required this.radius,
    required this.strokeWidth,
  });

  final double progress;
  final double fade;
  final List<Color> colors;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = SweepGradient(
        colors: colors
            .map((color) => color.withValues(alpha: color.a * fade))
            .toList(),
        transform: GradientRotation(progress * math.pi * 2),
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_FocusBorderPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.fade != fade ||
      oldDelegate.colors != colors;
}

/// Text painted with a slowly travelling light band.
class ShimmerText extends StatefulWidget {
  const ShimmerText(
    this.text, {
    super.key,
    this.style,
    this.colors,
    this.duration = const Duration(milliseconds: 5200),
  });

  final String text;
  final TextStyle? style;
  final List<Color>? colors;
  final Duration duration;

  @override
  State<ShimmerText> createState() => _ShimmerTextState();
}

class _ShimmerTextState extends State<ShimmerText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final base =
        widget.style ??
        const TextStyle(fontSize: 30, fontWeight: FontWeight.w600);
    final colors =
        widget.colors ??
        [base.color ?? palette.text, palette.lime, base.color ?? palette.text];
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) => LinearGradient(
          colors: colors,
          stops: const [0.18, 0.5, 0.82],
          transform: _SlideGradientTransform(_controller.value),
        ).createShader(bounds),
        child: child,
      ),
      child: Text(
        widget.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(color: Colors.white),
      ),
    );
  }
}

class _SlideGradientTransform extends GradientTransform {
  const _SlideGradientTransform(this.progress);

  final double progress;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final travel = bounds.width * 2.2;
    return Matrix4.translationValues(-bounds.width + travel * progress, 0, 0);
  }
}
