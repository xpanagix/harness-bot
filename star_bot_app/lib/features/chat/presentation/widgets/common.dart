import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../design/widgets/bot_visuals.dart';
import '../../../../theme/app_theme.dart';

import 'package:star_bot_app/core/haptics.dart';

/// Opens a panel that drops down from under the chat header instead of a
/// bottom sheet, so the composer and the conversation stay visible.
Future<T?> showTopPanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double gap = 60,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭',
    barrierColor: Colors.black.withValues(alpha: 0.18),
    transitionDuration: kAppDuration,
    pageBuilder: (dialogContext, _, _) {
      final media = MediaQuery.of(dialogContext);
      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, media.padding.top + gap, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: media.size.height * 0.7),
            child: builder(dialogContext),
          ),
        ),
      );
    },
    transitionBuilder: (dialogContext, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: kAppCurve,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -0.06),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class StarCard extends StatelessWidget {
  const StarCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = kRadiusLg,
    this.color,
    this.borderColor,
    this.shadow = true,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final bool shadow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final content = AnimatedContainer(
      duration: kAppDuration,
      curve: kAppCurve,
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        gradient: color == null
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [palette.cardTop, palette.surface],
              )
            : null,
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? palette.border),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: palette.cardShadow,
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: child,
    );
    if (onTap == null) return content;
    return TapScale(onTap: onTap, scale: 0.985, child: content);
  }
}

class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    this.size = 36,
    this.iconSize,
    this.color,
  });

  final IconData icon;
  final double size;
  final double? iconSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = color ?? palette.lime;
    final soft = color == null
        ? palette.limeSoft
        : palette.tones
              .firstWhere(
                (tone) => tone.color == color,
                orElse: () => AccentTone(tint, tint.withValues(alpha: 0.12)),
              )
              .soft;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: tint.withValues(alpha: 0.14)),
      ),
      child: Icon(icon, size: iconSize ?? size * 0.48, color: tint),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        Text(
          text,
          style: context.textTheme.labelSmall?.copyWith(
            color: palette.muted,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    );
  }
}

class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: 34,
      height: 4,
      decoration: BoxDecoration(
        color: palette.faint.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

class StarMark extends StatelessWidget {
  const StarMark({
    super.key,
    this.size = 40,
    this.radius = 12,
    this.glow = false,
  });

  final double size;
  final double radius;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final light = Theme.of(context).brightness == Brightness.light;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: light ? palette.surface : palette.surfaceHigh,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: light ? palette.text.withValues(alpha: 0.08) : palette.border,
        ),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: glow ? 0.10 : 0.06),
            blurRadius: size * (glow ? 0.5 : 0.28),
            offset: Offset(0, size * 0.08),
          ),
          if (glow)
            BoxShadow(
              color: palette.lime.withValues(alpha: 0.18),
              blurRadius: size * 0.7,
              spreadRadius: size * 0.04,
            ),
        ],
      ),
      child: StarGlyph(
        size: size * 0.64,
        color: light ? palette.text : palette.lime,
        secondary: light ? palette.lime : palette.shimmer,
      ),
    );
  }
}

class PaperclipGlyph extends StatelessWidget {
  const PaperclipGlyph({
    super.key,
    required this.color,
    this.size = 22,
    this.strokeWidth,
  });

  final Color color;
  final double size;
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _PaperclipPainter(
          color: color,
          strokeWidth: strokeWidth ?? size * 0.105,
        ),
      ),
    );
  }
}

class _PaperclipPainter extends CustomPainter {
  const _PaperclipPainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth / scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final path = Path()
      ..moveTo(21.44, 11.05)
      ..relativeLineTo(-9.19, 9.19)
      ..arcToPoint(
        const Offset(3.76, 11.75),
        radius: const Radius.circular(6),
        clockwise: true,
      )
      ..relativeLineTo(9.19, -9.19)
      ..arcToPoint(
        const Offset(18.61, 8.22),
        radius: const Radius.circular(4),
        clockwise: true,
      )
      ..relativeLineTo(-9.2, 9.19)
      ..arcToPoint(
        const Offset(6.58, 14.58),
        radius: const Radius.circular(2),
        clockwise: true,
      )
      ..relativeLineTo(8.49, -8.48);
    canvas.save();
    canvas.scale(scale);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PaperclipPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}

class GradientTitle extends StatelessWidget {
  const GradientTitle(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final latin = text.runes.every((rune) => rune < 0x80);
    final textStyle = (style ?? context.textTheme.titleMedium)?.copyWith(
      color: palette.text,
      fontStyle: latin ? FontStyle.normal : FontStyle.normal,
      fontWeight: FontWeight.w700,
      letterSpacing: latin ? 1.4 : 0.4,
    );
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: textStyle,
    );
  }
}

class ConnectionDot extends StatefulWidget {
  const ConnectionDot({super.key, required this.connected, this.size = 9});

  final bool connected;
  final double size;

  @override
  State<ConnectionDot> createState() => _ConnectionDotState();
}

class _ConnectionDotState extends State<ConnectionDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = widget.connected ? palette.lime : palette.muted;
    return SizedBox(
      width: widget.size * 3.4,
      height: widget.size * 3.4,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final value = _controller.value;
          final ping = widget.connected ? value : 0.0;
          final breath = widget.connected
              ? 0.5 + 0.5 * math.sin(value * math.pi * 2)
              : 0.0;
          return Stack(
            alignment: Alignment.center,
            children: [
              if (widget.connected)
                Transform.scale(
                  scale: 1 + ping * 1.9,
                  child: Opacity(
                    opacity: 0.4 * (1 - ping),
                    child: Container(
                      width: widget.size,
                      height: widget.size,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: widget.connected
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.25 + 0.5 * breath),
                            blurRadius: 6 + 10 * breath,
                          ),
                        ]
                      : null,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class TypingDots extends StatefulWidget {
  const TypingDots({super.key, this.color});

  final Color? color;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.palette.muted;
    return SizedBox(
      height: 18,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < 3; index += 1)
                Padding(
                  padding: EdgeInsets.only(right: index == 2 ? 0 : 4),
                  child: _dot(index, color),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _dot(int index, Color color) {
    final phase = (_controller.value - index * 0.16) % 1.0;
    final wave = math.sin(phase * math.pi * 2).clamp(-1.0, 1.0);
    final lift = (phase < 0.5 ? wave : 0.0).clamp(0.0, 1.0);
    return Transform.translate(
      offset: Offset(0, -2.4 * lift),
      child: Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.35 + 0.65 * lift),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class TapScale extends StatefulWidget {
  const TapScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.94,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;

  @override
  State<TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<TapScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null && widget.onLongPress == null
          ? null
          : (_) => _setPressed(true),
      onTapUp: widget.onTap == null && widget.onLongPress == null
          ? null
          : (_) => _setPressed(false),
      onTapCancel: widget.onTap == null && widget.onLongPress == null
          ? null
          : () => _setPressed(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) AppHaptics.light();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              if (widget.haptic) AppHaptics.medium();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: const Duration(milliseconds: 130),
        curve: kAppCurve,
        child: widget.child,
      ),
    );
  }
}

class SoftChip extends StatelessWidget {
  const SoftChip({
    super.key,
    required this.label,
    this.icon,
    this.avatar,
    this.color,
    this.onTap,
    this.selected = false,
  });

  final String label;
  final IconData? icon;
  final Widget? avatar;
  final Color? color;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = color ?? palette.muted;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? palette.limeSoft : palette.surfaceHigh,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected
              ? palette.lime.withValues(alpha: 0.4)
              : palette.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (avatar != null) ...[
            avatar!,
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 12.5, color: selected ? palette.lime : tint),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: context.textTheme.labelSmall?.copyWith(
              color: selected ? palette.lime : tint,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return TapScale(onTap: onTap, scale: 0.95, child: content);
  }
}

class ThinkingOrb extends StatefulWidget {
  const ThinkingOrb({super.key, this.size = 22, this.color, this.accent});

  final double size;
  final Color? color;
  final Color? accent;

  @override
  State<ThinkingOrb> createState() => _ThinkingOrbState();
}

class _ThinkingOrbState extends State<ThinkingOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => CustomPaint(
          size: Size.square(widget.size),
          painter: _ThinkingOrbPainter(
            progress: _controller.value,
            color: widget.color ?? palette.lime,
            accent: widget.accent ?? palette.lilac,
          ),
        ),
      ),
    );
  }
}

class _ThinkingOrbPainter extends CustomPainter {
  const _ThinkingOrbPainter({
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
    final center = Offset(s / 2, s / 2);
    final orbit = s * 0.33;

    canvas.drawCircle(
      center,
      orbit,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, s * 0.035)
        ..color = color.withValues(alpha: 0.16),
    );

    final breath = 0.92 + 0.08 * math.sin(progress * math.pi * 2);
    _star(canvas, center, s * 0.19 * breath, Paint()..color = color);

    final angle = progress * math.pi * 2 - math.pi / 2;
    for (var index = 0; index < 3; index += 1) {
      final trail = angle - index * 0.24;
      final position =
          center + Offset(math.cos(trail) * orbit, math.sin(trail) * orbit);
      final opacity = index == 0 ? 1.0 : (0.34 - index * 0.09).clamp(0.1, 1.0);
      _star(
        canvas,
        position,
        s * (index == 0 ? 0.085 : 0.055),
        Paint()..color = accent.withValues(alpha: opacity),
      );
    }
  }

  void _star(Canvas canvas, Offset center, double radius, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..quadraticBezierTo(
        center.dx + radius * 0.18,
        center.dy - radius * 0.18,
        center.dx + radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + radius * 0.18,
        center.dy + radius * 0.18,
        center.dx,
        center.dy + radius,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.18,
        center.dy + radius * 0.18,
        center.dx - radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.18,
        center.dy - radius * 0.18,
        center.dx,
        center.dy - radius,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ThinkingOrbPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent;
}

class StarOrbitLoader extends StatefulWidget {
  const StarOrbitLoader({super.key, this.size = 64, this.glow = true});

  final double size;
  final bool glow;

  @override
  State<StarOrbitLoader> createState() => _StarOrbitLoaderState();
}

class _StarOrbitLoaderState extends State<StarOrbitLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final core = dark ? palette.lime : palette.text;
    final accent = dark ? palette.shimmer : palette.lime;
    final size = widget.size;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final breath = 0.94 + 0.06 * math.sin(t * math.pi * 2);
            return Stack(
              alignment: Alignment.center,
              children: [
                if (widget.glow)
                  Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          accent.withValues(alpha: 0.16),
                          accent.withValues(alpha: 0),
                        ],
                        stops: const [0.18, 0.9],
                      ),
                    ),
                  ),
                CustomPaint(
                  size: Size.square(size),
                  painter: _StarOrbitPainter(
                    progress: t,
                    accent: accent,
                    trail: palette.lilac,
                    ring: palette.faint,
                  ),
                ),
                Transform.scale(
                  scale: breath,
                  child: StarGlyph(
                    size: size * 0.3,
                    color: core,
                    secondary: accent,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StarOrbitPainter extends CustomPainter {
  const _StarOrbitPainter({
    required this.progress,
    required this.accent,
    required this.trail,
    required this.ring,
  });

  final double progress;
  final Color accent;
  final Color trail;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = Offset(s / 2, s / 2);
    final radius = s * 0.36;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, s * 0.016)
        ..color = ring.withValues(alpha: 0.16),
    );

    final head = progress * math.pi * 2 - math.pi / 2;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.2, s * 0.03);
    for (var index = 0; index < 6; index += 1) {
      arcPaint.color = accent.withValues(alpha: 0.62 - index * 0.09);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        head - (index + 1) * 0.17,
        0.15,
        false,
        arcPaint,
      );
    }

    canvas.drawCircle(
      center + Offset(math.cos(head) * radius, math.sin(head) * radius),
      s * 0.05,
      Paint()..color = accent,
    );

    final trailing = head - 2.35;
    canvas.drawCircle(
      center + Offset(math.cos(trailing) * radius, math.sin(trailing) * radius),
      s * 0.032,
      Paint()..color = trail.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_StarOrbitPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.accent != accent ||
      oldDelegate.trail != trail ||
      oldDelegate.ring != ring;
}
