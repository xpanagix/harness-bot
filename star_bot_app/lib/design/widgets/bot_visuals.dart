import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'pet_face.dart';

AccentTone accentForBot(String avatar, String emoji, StarPalette palette) {
  if (avatar.isEmpty) return palette.limeTone;
  final color = resolvePet(avatar, emoji: emoji).headColor;
  return AccentTone(color, color.withValues(alpha: 0.14));
}

const List<String> kRoomIcons = [
  '👥',
  '💬',
  '🧠',
  '🎯',
  '⚡',
  '📊',
  '🚀',
  '🛰️',
];

IconData roomIconFor(String emoji) {
  return switch (emoji) {
    '💬' => AppIcons.forum,
    '🧠' => AppIcons.psychology,
    '🎯' => AppIcons.gpsFixed,
    '⚡' => AppIcons.bolt,
    '📊' => AppIcons.barChart,
    '🚀' => AppIcons.rocket,
    '🛰️' || '🛰' => AppIcons.satellite,
    _ => AppIcons.groups,
  };
}

class AgentBadge extends StatelessWidget {
  const AgentBadge({
    super.key,
    required this.avatar,
    this.emoji = '',
    this.name = '',
    this.size = 42,
    this.selected = false,
    this.tint,
    this.motion = PetMotion.idle,
    this.animate = true,
    this.showStatus = false,
  });

  final String avatar;
  final String emoji;
  final String name;
  final double size;
  final bool selected;
  final Color? tint;
  final PetMotion motion;
  final bool animate;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final visual = resolvePet(avatar, emoji: emoji, name: name);
    final tone = tint ?? visual.headColor;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (selected)
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: tone.withValues(alpha: 0.5),
                  width: 1.4,
                ),
              ),
            ),
          PetFace(
            visual: visual,
            size: size * 0.94,
            motion: motion,
            animate: animate,
            semanticLabel: name.isEmpty ? null : '$name 的宠物头像',
          ),
          if (showStatus)
            Positioned(
              right: size * 0.02,
              bottom: size * 0.04,
              child: PetStatusDot(motion: motion, size: size * 0.24),
            ),
        ],
      ),
    );
  }
}

class StarGlyph extends StatelessWidget {
  const StarGlyph({
    super.key,
    this.size = 16,
    required this.color,
    this.secondary,
  });

  final double size;
  final Color color;
  final Color? secondary;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _StarGlyphPainter(color: color, secondary: secondary),
      ),
    );
  }
}

class _StarGlyphPainter extends CustomPainter {
  const _StarGlyphPainter({required this.color, this.secondary});

  final Color color;
  final Color? secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final primary = Paint()..color = color;
    final s = size.shortestSide;
    _star(canvas, primary, Offset(s * 0.44, s * 0.56), s * 0.4);
    final accent = secondary;
    if (accent != null) {
      _star(
        canvas,
        Paint()..color = accent,
        Offset(s * 0.76, s * 0.22),
        s * 0.16,
      );
    }
  }

  void _star(Canvas canvas, Paint paint, Offset center, double radius) {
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
  bool shouldRepaint(_StarGlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.secondary != secondary;
}

class ChatPlusGlyph extends StatelessWidget {
  const ChatPlusGlyph({super.key, this.size = 21, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _ChatPlusPainter(color: color)),
    );
  }
}

class _ChatPlusPainter extends CustomPainter {
  const _ChatPlusPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.082
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final rect = RRect.fromLTRBR(
      s * 0.14,
      s * 0.16,
      s * 0.86,
      s * 0.72,
      Radius.circular(s * 0.24),
    );
    final bubble = Path()..addRRect(rect);
    final tail = Path()
      ..moveTo(s * 0.32, s * 0.7)
      ..lineTo(s * 0.27, s * 0.88)
      ..lineTo(s * 0.5, s * 0.72)
      ..close();
    canvas.drawPath(Path.combine(PathOperation.union, bubble, tail), stroke);
    final center = Offset(s * 0.5, s * 0.44);
    final arm = s * 0.13;
    canvas.drawLine(
      center.translate(-arm, 0),
      center.translate(arm, 0),
      stroke,
    );
    canvas.drawLine(
      center.translate(0, -arm),
      center.translate(0, arm),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_ChatPlusPainter oldDelegate) =>
      oldDelegate.color != color;
}
