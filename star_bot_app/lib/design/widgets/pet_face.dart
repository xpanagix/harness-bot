import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:star_bot_app/core/haptics.dart';

/// Living agent faces ("Blobatars"): a small creature head, seeded by the
/// agent's name, that breathes, blinks, looks around and reacts to state.
///
/// The reference behaviour is Hermes Console's Blobatar faces: flat head,
/// two capsule eyes, a tiny mouth, and motion that is driven by a shared
/// low-frequency clock instead of one ticker per face.
enum PetKind {
  auto,
  organic,
  round,
  boxy,
  capsule,
  nub,
  cloud,
  droplet,
  hexagon,
  sun,
  triangle,
}

enum PetMotion {
  idle,
  listening,
  thinking,
  speaking,
  working,
  needsYou,
  done,
  error,
  offline,
}

const List<PetKind> kPetKinds = [
  PetKind.auto,
  PetKind.organic,
  PetKind.round,
  PetKind.boxy,
  PetKind.capsule,
  PetKind.nub,
  PetKind.cloud,
  PetKind.droplet,
  PetKind.hexagon,
  PetKind.sun,
  PetKind.triangle,
];

String petKindLabel(PetKind kind) => switch (kind) {
  PetKind.auto => '随机',
  PetKind.organic => '自然',
  PetKind.round => '圆形',
  PetKind.boxy => '圆角',
  PetKind.capsule => '胶囊',
  PetKind.nub => '天线',
  PetKind.cloud => '云朵',
  PetKind.droplet => '水滴',
  PetKind.hexagon => '六边',
  PetKind.sun => '太阳',
  PetKind.triangle => '三角',
};

/// Head palettes sampled from the reference: muted, flat, premium.
const List<Color> kPetColors = [
  Color(0xFF46C49F),
  Color(0xFF4C86F2),
  Color(0xFFE8932C),
  Color(0xFFE5594A),
  Color(0xFF8F5CF6),
  Color(0xFFF0788C),
  Color(0xFFD9B64E),
  Color(0xFF9FB4A6),
  Color(0xFFE9E7E1),
  Color(0xFF2A2B2E),
];

int petHash(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

class PetVisual {
  const PetVisual({required this.kind, required this.seed, this.color});

  /// Resolved silhouette — never [PetKind.auto].
  final PetKind kind;
  final int seed;

  /// Explicit head colour; null means seeded from [seed].
  final Color? color;

  Color get headColor {
    final explicit = color;
    if (explicit != null) return explicit;
    return kPetColors[seed % kPetColors.length];
  }

  PetVisual copyWith({
    PetKind? kind,
    int? seed,
    Color? color,
    bool clearColor = false,
  }) {
    return PetVisual(
      kind: kind ?? this.kind,
      seed: seed ?? this.seed,
      color: clearColor ? null : (color ?? this.color),
    );
  }
}

PetVisual resolvePet(String avatar, {String emoji = '', String name = ''}) {
  final raw = avatar.trim();
  if (raw.startsWith('pet:')) {
    final parts = raw.split(':');
    final kindName = parts.length > 1 ? parts[1] : '';
    final kind = PetKind.values.firstWhere(
      (item) => item.name == kindName,
      orElse: () => PetKind.auto,
    );
    final seed = parts.length > 2 ? int.tryParse(parts[2], radix: 36) : null;
    final color = parts.length > 3 ? _parseHex(parts[3]) : null;
    final resolvedSeed = seed ?? petHash('$raw|$name|$emoji');
    return PetVisual(
      kind: _resolveKind(kind, resolvedSeed),
      seed: resolvedSeed,
      color: color,
    );
  }
  final legacy = switch (raw) {
    'avatar-scout' => (PetKind.cloud, const Color(0xFFE9E7E1)),
    'avatar-runner' => (PetKind.capsule, const Color(0xFFE8932C)),
    'avatar-writer' => (PetKind.round, const Color(0xFF46C49F)),
    'avatar-code' => (PetKind.hexagon, const Color(0xFF4C86F2)),
    'avatar-heart' => (PetKind.organic, const Color(0xFFE5594A)),
    'avatar-star' => (PetKind.sun, const Color(0xFFD9B64E)),
    'avatar-bell' => (PetKind.nub, const Color(0xFF8F5CF6)),
    _ => (PetKind.auto, null),
  };
  final seed = petHash(
    [raw, emoji, name].where((item) => item.isNotEmpty).join('|'),
  );
  return PetVisual(
    kind: _resolveKind(legacy.$1, seed),
    seed: seed,
    color: legacy.$2,
  );
}

PetVisual starBotPet() =>
    const PetVisual(kind: PetKind.sun, seed: 0x5A12, color: Color(0xFF2A2B2E));

PetVisual petForName(String name, {PetKind kind = PetKind.auto}) {
  final seed = petHash(name.isEmpty ? 'star' : name);
  return PetVisual(kind: _resolveKind(kind, seed), seed: seed);
}

String encodePet(PetVisual visual) {
  final color = visual.color;
  final suffix = color == null ? '' : ':${_hex(color)}';
  return 'pet:${visual.kind.name}:${visual.seed.toRadixString(36)}$suffix';
}

PetKind _resolveKind(PetKind kind, int seed) {
  if (kind != PetKind.auto) return kind;
  const pool = [
    PetKind.organic,
    PetKind.round,
    PetKind.cloud,
    PetKind.droplet,
    PetKind.nub,
    PetKind.sun,
    PetKind.capsule,
    PetKind.hexagon,
    PetKind.boxy,
    PetKind.triangle,
  ];
  return pool[seed % pool.length];
}

String _hex(Color color) {
  final value = color.toARGB32() & 0xFFFFFF;
  return value.toRadixString(16).padLeft(6, '0');
}

Color? _parseHex(String value) {
  final text = value.trim().toLowerCase();
  if (!RegExp(r'^[0-9a-f]{6}$').hasMatch(text)) return null;
  return Color(0xFF000000 | int.parse(text, radix: 16));
}

PetMotion petMotionFor({
  required String status,
  bool toolRunning = false,
  bool streaming = false,
  bool offline = false,
}) {
  if (offline) return PetMotion.offline;
  return switch (status) {
    'running' =>
      toolRunning
          ? PetMotion.working
          : streaming
          ? PetMotion.speaking
          : PetMotion.thinking,
    'waiting_confirmation' || 'paused' => PetMotion.needsYou,
    'error' => PetMotion.error,
    _ => PetMotion.idle,
  };
}

/// One 80 ms clock for every face on screen. Faces attach while they can
/// animate and detach when hidden, so the timer never runs for nothing.
class PetClock {
  PetClock._();

  static final PetClock instance = PetClock._();

  final ValueNotifier<double> time = ValueNotifier<double>(0);

  Timer? _timer;
  int _users = 0;

  void acquire() {
    _users += 1;
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
      time.value += 0.08;
    });
  }

  void release() {
    _users -= 1;
    if (_users > 0) return;
    _users = 0;
    _timer?.cancel();
    _timer = null;
  }
}

class PetFace extends StatefulWidget {
  const PetFace({
    super.key,
    required this.visual,
    this.size = 42,
    this.motion = PetMotion.idle,
    this.animate = true,
    this.interactive = false,
    this.semanticLabel,
  });

  final PetVisual visual;
  final double size;
  final PetMotion motion;
  final bool animate;
  final bool interactive;
  final String? semanticLabel;

  @override
  State<PetFace> createState() => _PetFaceState();
}

class _PetFaceState extends State<PetFace> with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  bool _entrancePlayed = false;
  bool _clockHeld = false;
  double _cheerAt = -100;

  bool _canAnimate(BuildContext context) {
    if (!widget.animate) return false;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return false;
    return TickerMode.valuesOf(context).enabled;
  }

  void _syncClock(BuildContext context) {
    final canAnimate = _canAnimate(context);
    if (canAnimate && !_clockHeld) {
      PetClock.instance.acquire();
      _clockHeld = true;
    } else if (!canAnimate && _clockHeld) {
      PetClock.instance.release();
      _clockHeld = false;
    }
    if (canAnimate && !_entrancePlayed) {
      _entrancePlayed = true;
      _entrance.forward(from: 0);
    } else if (!canAnimate && _entrance.isAnimating) {
      _entrance
        ..stop()
        ..value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClock(context);
  }

  @override
  void didUpdateWidget(covariant PetFace oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncClock(context);
  }

  @override
  void dispose() {
    if (_clockHeld) PetClock.instance.release();
    _entrance.dispose();
    super.dispose();
  }

  void _cheer() {
    AppHaptics.selection();
    setState(() => _cheerAt = PetClock.instance.time.value);
  }

  @override
  Widget build(BuildContext context) {
    final animate = _clockHeld;
    Widget face = RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: _PetPainter(
            visual: widget.visual,
            motion: widget.motion,
            clock: animate ? PetClock.instance.time : null,
            cheerAt: _cheerAt,
          ),
        ),
      ),
    );
    face = AnimatedBuilder(
      animation: _entrance,
      child: face,
      builder: (context, child) {
        final eased = Curves.easeOutBack.transform(_entrance.value);
        return Opacity(
          opacity: _entrance.value.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.6 + 0.4 * eased, child: child),
        );
      },
    );
    if (widget.interactive) {
      face = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _cheer,
        child: face,
      );
    }
    final label = widget.semanticLabel;
    if (label == null) return ExcludeSemantics(child: face);
    return Semantics(image: true, label: label, child: face);
  }
}

class PetStatusDot extends StatelessWidget {
  const PetStatusDot({super.key, required this.motion, this.size = 9});

  final PetMotion motion;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = switch (motion) {
      PetMotion.working || PetMotion.speaking => const Color(0xFF46C49F),
      PetMotion.thinking => const Color(0xFF4C86F2),
      PetMotion.needsYou => const Color(0xFFE8932C),
      PetMotion.error => const Color(0xFFE5594A),
      PetMotion.offline => const Color(0xFFB9BBC2),
      _ => const Color(0xFF46C49F),
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: size * 0.18),
      ),
    );
  }
}

enum _EyeGlyph { open, happy, cross }

/// One sampled frame of a Blobatar face, in the same units as the reference
/// package: eye offsets are 100-space units, [bob] is 100-space units,
/// [hop] is a fraction of the face size.
class _PetPose {
  const _PetPose({
    this.breatheX = 1,
    this.breatheY = 1,
    this.bob = 0,
    this.blink = 1,
    this.eyeX = 0,
    this.eyeY = 0,
    this.eyeScaleX = 1,
    this.eyeScaleY = 1,
    this.tilt = 0,
    this.glyph = _EyeGlyph.open,
    this.brows = 0,
    this.hop = 0,
    this.mouthOpen = 0,
  });

  final double breatheX;
  final double breatheY;
  final double bob;
  final double blink;
  final double eyeX;
  final double eyeY;
  final double eyeScaleX;
  final double eyeScaleY;
  final double tilt;
  final _EyeGlyph glyph;

  /// 0 = none; > 0 raised ("needs you"); < 0 worried (failed).
  final double brows;
  final double hop;
  final double mouthOpen;
}

/// Seeded motion profile, ported from hermes-console's `_BlobatarMotionProfile`.
/// Every face gets its own breath/bob phase, blink and saccade rhythm, so a
/// roster never moves in lockstep.
class _PetMotionProfile {
  const _PetMotionProfile({
    required this.breathePhaseMs,
    required this.bobPhaseMs,
    required this.blinkDurationMs,
    required this.blinkPhaseMs,
    required this.saccadeDurationMs,
    required this.saccadePhaseMs,
    required this.lookX,
    required this.lookY,
  });

  factory _PetMotionProfile.fromSeed(int seed) {
    final blink = (3500 + _unit(seed, 'blink') * 3000).round();
    final saccade = (4200 + _unit(seed, 'saccade') * 3400).round();
    return _PetMotionProfile(
      breathePhaseMs: (_unit(seed, 'breath') * 2800).round(),
      bobPhaseMs: (_unit(seed, 'bob') * 3400).round(),
      blinkDurationMs: blink,
      blinkPhaseMs: (_unit(seed, 'blinkPhase') * blink).round(),
      saccadeDurationMs: saccade,
      saccadePhaseMs: (_unit(seed, 'saccadePhase') * saccade).round(),
      lookX:
          (1 + _unit(seed, 'lookX') * 1.2) *
          (_unit(seed, 'lookXFlip') < 0.5 ? -1 : 1),
      lookY:
          (0.8 + _unit(seed, 'lookY') * 0.9) *
          (_unit(seed, 'lookYFlip') < 0.5 ? -1 : 1),
    );
  }

  final int breathePhaseMs;
  final int bobPhaseMs;
  final int blinkDurationMs;
  final int blinkPhaseMs;
  final int saccadeDurationMs;
  final int saccadePhaseMs;
  final double lookX;
  final double lookY;

  _PetPose sample(double t, PetMotion motion) {
    final ms = t * 1000;
    final breathe = Curves.easeInOut.transform(
      _alternate(ms + breathePhaseMs, 2800),
    );
    final bob = Curves.easeInOut.transform(_alternate(ms + bobPhaseMs, 3400));
    final blink = _blinkScale(_cycle(ms + blinkPhaseMs, blinkDurationMs));
    final glance = _saccade(_cycle(ms + saccadePhaseMs, saccadeDurationMs));
    // The eyes arrive first and the head follows one beat later; that tiny
    // offset is what reads as attention instead of drift.
    final followed = _saccade(
      _cycle(ms + saccadePhaseMs - 180, saccadeDurationMs),
    );
    final speakingPulse = Curves.easeInOut.transform(
      _alternate(ms + breathePhaseMs, 420),
    );
    final wander = math.sin((ms + saccadePhaseMs) / 2600 * 2 * math.pi);
    final scanCycle = _cycle(ms + blinkPhaseMs, 1350);
    final scan = scanCycle < 0.815
        ? -1 + 2 * Curves.easeInOut.transform(scanCycle / 0.815)
        : 1 - 2 * Curves.easeOut.transform((scanCycle - 0.815) / 0.185);
    final keyPress = _alternate(ms + bobPhaseMs, 170);
    final squintCycle = _cycle(ms + saccadePhaseMs * 1.7, 11000);
    final squint = squintCycle < 0.064
        ? math.sin(squintCycle / 0.064 * math.pi)
        : 0.0;

    switch (motion) {
      case PetMotion.idle:
        return _PetPose(
          breatheX: 1 + 0.022 * breathe,
          breatheY: 1 - 0.018 * breathe,
          bob: -1.1 * bob,
          blink: blink,
          eyeX: glance.dx,
          eyeY: glance.dy - squint * 0.6,
          eyeScaleX: 1 + 0.08 * squint,
          eyeScaleY: 1 - 0.5 * squint,
          tilt: followed.dx * 0.008,
        );
      case PetMotion.listening:
      case PetMotion.needsYou:
        final attention = motion == PetMotion.needsYou
            ? _attentionHop(ms)
            : (hop: 0.0, turn: 0.0);
        return _PetPose(
          breatheX: 1 + 0.012 * breathe,
          breatheY: 1 - 0.008 * breathe,
          bob: -0.45 * bob,
          blink: blink,
          eyeX: glance.dx * 0.22,
          eyeY: glance.dy * 0.16,
          eyeScaleX: 1.06,
          eyeScaleY: 1.06,
          tilt: followed.dx * 0.004 + attention.turn,
          brows: motion == PetMotion.needsYou ? 1 : 0,
          hop: attention.hop,
        );
      case PetMotion.thinking:
        return _PetPose(
          breatheX: 1 + 0.015 * breathe,
          breatheY: 1 - 0.012 * breathe,
          bob: -0.65 * bob,
          blink: blink,
          eyeX: math.max(lookX.abs(), 1.6) * 0.9 * wander + glance.dx * 0.18,
          eyeY: -math.max(lookY.abs(), 1.3) * 0.9 + glance.dy * 0.1,
          eyeScaleY: 0.9,
          tilt: (lookX.isNegative ? -1 : 1) * 0.035 + followed.dx * 0.003,
        );
      case PetMotion.speaking:
        return _PetPose(
          breatheX: 1 + 0.014 * speakingPulse,
          breatheY: 1 - 0.02 * speakingPulse,
          bob: -0.35 * bob - 0.35 * speakingPulse,
          blink: blink,
          eyeX: glance.dx * 0.2,
          eyeY: glance.dy * 0.12,
          eyeScaleX: 1.02,
          eyeScaleY: 1 - 0.08 * speakingPulse,
          tilt: (lookX.isNegative ? -1 : 1) * (speakingPulse - 0.5) * 0.018,
          mouthOpen: speakingPulse,
        );
      case PetMotion.working:
        return _PetPose(
          breatheX: 1 + 0.012 * breathe,
          breatheY: 1 - 0.01 * breathe,
          bob: -0.35 * bob - 0.35 * keyPress,
          blink: blink,
          eyeX: scan * math.max(lookX.abs(), 1.8) * 1.05,
          eyeY: lookY.abs() * 0.55,
          eyeScaleX: 1.04,
          eyeScaleY: 0.94,
          tilt: scan * 0.012,
        );
      case PetMotion.done:
        return _PetPose(
          breatheX: 1 + 0.012 * breathe,
          breatheY: 1 - 0.01 * breathe,
          bob: -0.5 * bob,
          glyph: _EyeGlyph.happy,
          tilt: math.sin(ms / 900) * 0.01,
        );
      case PetMotion.error:
        return _PetPose(
          breatheX: 1 + 0.006 * breathe,
          breatheY: 1 - 0.004 * breathe,
          glyph: _EyeGlyph.cross,
          brows: -1,
        );
      case PetMotion.offline:
        return const _PetPose(eyeY: 0.15);
    }
  }

  /// Reduced motion / off-screen: a still frame that still carries the state
  /// (working eyes aside, happy eyes when done, raised brows, crossed eyes).
  _PetPose staticPose(PetMotion motion) {
    return switch (motion) {
      PetMotion.listening => const _PetPose(eyeScaleX: 1.06, eyeScaleY: 1.06),
      PetMotion.needsYou => const _PetPose(
        eyeScaleX: 1.06,
        eyeScaleY: 1.06,
        brows: 1,
      ),
      PetMotion.thinking => _PetPose(
        eyeX: -math.max(lookX.abs(), 1.6) * 0.9,
        eyeY: -math.max(lookY.abs(), 1.3) * 0.9,
        eyeScaleY: 0.9,
        tilt: (lookX.isNegative ? -1 : 1) * 0.035,
      ),
      PetMotion.speaking => const _PetPose(eyeScaleX: 1.02),
      PetMotion.working => _PetPose(
        eyeX: math.max(lookX.abs(), 1.8) * 1.05,
        eyeY: lookY.abs() * 0.55,
        eyeScaleX: 1.04,
        eyeScaleY: 0.94,
      ),
      PetMotion.done => const _PetPose(glyph: _EyeGlyph.happy),
      PetMotion.error => const _PetPose(glyph: _EyeGlyph.cross, brows: -1),
      PetMotion.offline => const _PetPose(eyeY: 0.15),
      PetMotion.idle => const _PetPose(),
    };
  }

  Offset _saccade(double progress) {
    const stops = <(double, double, double)>[
      (0, 0, 0),
      (0.15, 0, 0),
      (0.165, -0.8, -0.9),
      (0.31, -0.8, -0.9),
      (0.325, 1, 0.1),
      (0.47, 1, 0.1),
      (0.485, -0.15, 0.85),
      (0.63, -0.15, 0.85),
      (0.645, 0.75, -0.8),
      (0.79, 0.75, -0.8),
      (0.805, -1, -0.15),
      (0.985, -1, -0.15),
      (1, 0, 0),
    ];
    for (var index = 1; index < stops.length; index += 1) {
      final next = stops[index];
      if (progress <= next.$1) {
        final previous = stops[index - 1];
        final span = next.$1 - previous.$1;
        final t = span == 0 ? 1.0 : (progress - previous.$1) / span;
        return Offset(
          (previous.$2 + (next.$2 - previous.$2) * t) * lookX,
          (previous.$3 + (next.$3 - previous.$3) * t) * lookY,
        );
      }
    }
    return Offset.zero;
  }

  /// Every 3.2 s a gentle hop with a two-beat wiggle while the face needs the
  /// user; seeded phase so several waiting faces do not hop in unison.
  ({double hop, double turn}) _attentionHop(double ms) {
    final t = ((ms + saccadePhaseMs) % 3200) / 3200;
    if (t >= 0.28) return (hop: 0.0, turn: 0.0);
    final k = t / 0.28;
    return (
      hop: -math.sin(k * math.pi) * 0.07,
      turn: math.sin(k * math.pi * 4) * 0.09 * (1 - k),
    );
  }
}

double _unit(int seed, String salt) =>
    (petHash('$seed|$salt') % 1000003) / 1000003;

double _cycle(double elapsedMs, int durationMs) =>
    (elapsedMs % durationMs) / durationMs;

double _alternate(double elapsedMs, int oneWayDurationMs) {
  final cycle = oneWayDurationMs * 2;
  final value = elapsedMs % cycle;
  return value <= oneWayDurationMs
      ? value / oneWayDurationMs
      : (cycle - value) / oneWayDurationMs;
}

double _blinkScale(double progress) {
  if (progress <= 0.972) return 1;
  if (progress <= 0.986) {
    return 1 - 0.92 * Curves.easeIn.transform((progress - 0.972) / 0.014);
  }
  return 0.08 +
      0.92 *
          Curves.easeOut.transform(
            ((progress - 0.986) / 0.014).clamp(0.0, 1.0),
          );
}

class _PetPainter extends CustomPainter {
  _PetPainter({
    required this.visual,
    required this.motion,
    required this.clock,
    required this.cheerAt,
  }) : _profile = _PetMotionProfile.fromSeed(visual.seed),
       super(repaint: clock);

  final PetVisual visual;
  final PetMotion motion;
  final ValueListenable<double>? clock;
  final double cheerAt;
  final _PetMotionProfile _profile;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final t = clock?.value;
    final head = Rect.fromLTWH(s * 0.07, s * 0.05, s * 0.86, s * 0.9);
    final cheering = t != null && t - cheerAt < 1.4;
    var pose = t == null
        ? _profile.staticPose(motion)
        : _profile.sample(t, motion);

    var hop = pose.hop;
    var tilt = pose.tilt;
    if (cheering) {
      final elapsed = t - cheerAt;
      final cheerHop = elapsed < 0.5
          ? -math.sin((elapsed / 0.5) * math.pi) * 0.06
          : 0.0;
      pose = _PetPose(
        breatheX: pose.breatheX,
        breatheY: pose.breatheY,
        bob: pose.bob,
        blink: pose.blink,
        eyeX: pose.eyeX,
        eyeY: pose.eyeY,
        eyeScaleX: pose.eyeScaleX,
        eyeScaleY: pose.eyeScaleY,
        tilt: tilt,
        glyph: _EyeGlyph.happy,
        brows: 0,
        hop: hop + cheerHop,
        mouthOpen: pose.mouthOpen,
      );
      hop += cheerHop;
      tilt += math.sin(elapsed * 9) * 0.05 * (1 - elapsed / 1.4);
    }

    canvas.save();
    canvas.translate(
      head.center.dx,
      head.center.dy + pose.bob * s * 0.01 + hop * s,
    );
    canvas.rotate(tilt);
    canvas.scale(pose.breatheX, pose.breatheY);
    canvas.translate(-head.center.dx, -head.center.dy);

    final path = _silhouette(visual.kind, head);
    final body = Paint()..color = visual.headColor;
    canvas.drawPath(path, body);
    _paintSurface(canvas, path, head, visual.headColor);
    if (visual.headColor.computeLuminance() > 0.68) {
      final edge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.016
        ..color = const Color(0xFF232428).withValues(alpha: 0.12);
      canvas.drawPath(path, edge);
    }

    final ink = visual.headColor.computeLuminance() > 0.42
        ? const Color(0xFF232428)
        : Colors.white;
    _paintEyes(
      canvas,
      head: head,
      ink: ink,
      pose: pose,
      faceSize: s,
      alive: t != null,
    );
    _paintMouth(canvas, head, ink, motion, cheering, pose);

    canvas.restore();
  }

  void _paintSurface(Canvas canvas, Path path, Rect head, Color color) {
    canvas.save();
    canvas.clipPath(path);
    final highlight = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.45),
        radius: 0.95,
        colors: [
          Colors.white.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0),
        ],
      ).createShader(head);
    canvas.drawRect(head, highlight);
    canvas.restore();
  }

  void _paintEyes(
    Canvas canvas, {
    required Rect head,
    required Color ink,
    required _PetPose pose,
    required double faceSize,
    required bool alive,
  }) {
    final halfW = head.width * 0.049 * pose.eyeScaleX;
    final halfH = head.height * 0.0875 * pose.eyeScaleY * pose.blink;
    final gap = head.width * 0.28;
    final centerY = head.top + head.height * 0.47;
    final left = Offset(head.center.dx - gap / 2, centerY);
    final right = Offset(head.center.dx + gap / 2, centerY);
    // Eye travel is amplified so a glance reads at roster size; the head
    // still follows with the reference's one-beat delay.
    final eyeGain = faceSize * 0.01 * 2.4;
    final dx = pose.eyeX * eyeGain;
    final dy = pose.eyeY * eyeGain;

    final paint = Paint()..color = ink;
    for (final (index, center) in [left, right].indexed) {
      final c = center + Offset(dx, dy);
      if (pose.brows != 0) {
        _paintBrow(canvas, head, c, halfW, halfH, index == 0, pose.brows, ink);
      }
      if (pose.glyph == _EyeGlyph.cross) {
        final r = head.width * 0.05;
        final stroke = Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = head.width * 0.045
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(c + Offset(-r, -r), c + Offset(r, r), stroke);
        canvas.drawLine(c + Offset(r, -r), c + Offset(-r, r), stroke);
        continue;
      }
      if (pose.glyph == _EyeGlyph.happy) {
        final w = math.max(halfW * 1.35, faceSize * 0.026);
        final h = math.max(halfH * 0.75, faceSize * 0.024);
        final stroke = Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.4, halfW * 0.95);
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - w, c.dy + h * 0.45)
            ..quadraticBezierTo(
              c.dx,
              c.dy - h * 1.35,
              c.dx + w,
              c.dy + h * 0.45,
            ),
          stroke,
        );
        continue;
      }
      if (pose.blink < 0.12) {
        final stroke = Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = head.width * 0.035
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(c.dx - halfW, c.dy),
          Offset(c.dx + halfW, c.dy),
          stroke,
        );
        continue;
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: halfW * 2, height: halfH * 2),
          Radius.circular(halfW),
        ),
        paint,
      );
      if (!alive || halfH < head.height * 0.04) continue;
      final lead = Offset(
        (dx * 0.22).clamp(-halfW * 0.45, halfW * 0.45),
        (dy * 0.22).clamp(-halfH * 0.45, halfH * 0.45),
      );
      if (ink.computeLuminance() > 0.45) {
        canvas.drawCircle(
          c + lead,
          math.min(halfW, halfH) * 0.62,
          Paint()..color = const Color(0xFF1C1917).withValues(alpha: 0.92),
        );
      } else {
        canvas.drawCircle(
          Offset(c.dx - halfW * 0.28, c.dy - halfH * 0.34) + lead,
          math.max(0.9, math.min(halfW, halfH) * 0.38),
          Paint()..color = Colors.white.withValues(alpha: 0.82),
        );
      }
    }
  }

  void _paintBrow(
    Canvas canvas,
    Rect head,
    Offset c,
    double halfW,
    double halfH,
    bool leftEye,
    double brows,
    Color ink,
  ) {
    final outward = leftEye ? -1.0 : 1.0;
    final lift =
        halfH +
        head.height * 0.055 +
        (brows > 0 ? brows * head.height * 0.028 : 0);
    final half = math.max(halfW * 1.2, head.width * 0.04);
    final tilt = brows < 0 ? -brows * head.height * 0.035 : 0.0;
    final inner = Offset(c.dx - outward * half, c.dy - lift - tilt);
    final outer = Offset(c.dx + outward * half, c.dy - lift + tilt * 0.35);
    final mid = Offset(
      (inner.dx + outer.dx) / 2,
      math.min(inner.dy, outer.dy) -
          (brows > 0 ? head.height * 0.014 : head.height * 0.004),
    );
    canvas.drawPath(
      Path()
        ..moveTo(inner.dx, inner.dy)
        ..quadraticBezierTo(mid.dx, mid.dy, outer.dx, outer.dy),
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.2, math.min(halfW, halfH) * 0.55),
    );
  }

  void _paintMouth(
    Canvas canvas,
    Rect head,
    Color ink,
    PetMotion motion,
    bool cheering,
    _PetPose pose,
  ) {
    final center = Offset(head.center.dx, head.top + head.height * 0.66);
    final inkPaint = Paint()..color = ink.withValues(alpha: 0.55);
    if (motion == PetMotion.speaking || cheering) {
      final open = 0.3 + 0.7 * pose.mouthOpen;
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: head.width * 0.1,
          height: head.height * 0.075 * open,
        ),
        inkPaint,
      );
      return;
    }
    if (motion == PetMotion.error) {
      final stroke = Paint()
        ..color = ink.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = head.width * 0.03
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(center.dx - head.width * 0.06, center.dy + head.height * 0.025)
        ..quadraticBezierTo(
          center.dx,
          center.dy - head.height * 0.01,
          center.dx + head.width * 0.06,
          center.dy + head.height * 0.025,
        );
      canvas.drawPath(path, stroke);
      return;
    }
    if (motion == PetMotion.needsYou) {
      canvas.drawCircle(center, head.width * 0.025, inkPaint);
      return;
    }
    final stroke = Paint()
      ..color = ink.withValues(alpha: 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = head.width * 0.028
      ..strokeCap = StrokeCap.round;
    final smile = motion == PetMotion.done || cheering ? 0.075 : 0.05;
    final path = Path()
      ..moveTo(center.dx - head.width * smile, center.dy)
      ..quadraticBezierTo(
        center.dx,
        center.dy + head.height * 0.018,
        center.dx + head.width * smile,
        center.dy,
      );
    canvas.drawPath(path, stroke);
  }

  Path _union(List<Path> parts) =>
      parts.reduce((a, b) => Path.combine(PathOperation.union, a, b));

  Path _silhouette(PetKind kind, Rect head) {
    final l = head.left;
    final t = head.top;
    final w = head.width;
    final h = head.height;
    final cx = head.center.dx;
    switch (kind) {
      case PetKind.auto:
      case PetKind.organic:
        return Path()
          ..moveTo(cx, t)
          ..cubicTo(
            l + 0.70 * w,
            t,
            l + 0.86 * w,
            t + 0.16 * h,
            l + 0.90 * w,
            t + 0.40 * h,
          )
          ..cubicTo(
            l + 0.95 * w,
            t + 0.66 * h,
            l + 0.99 * w,
            t + 0.86 * h,
            l + 0.78 * w,
            t + 0.96 * h,
          )
          ..cubicTo(
            l + 0.60 * w,
            t + 1.02 * h,
            l + 0.40 * w,
            t + 1.02 * h,
            l + 0.22 * w,
            t + 0.96 * h,
          )
          ..cubicTo(
            l + 0.01 * w,
            t + 0.86 * h,
            l + 0.05 * w,
            t + 0.66 * h,
            l + 0.10 * w,
            t + 0.40 * h,
          )
          ..cubicTo(l + 0.14 * w, t + 0.16 * h, l + 0.30 * w, t, cx, t)
          ..close();
      case PetKind.round:
        return Path()
          ..addOval(Rect.fromCircle(center: head.center, radius: h * 0.48));
      case PetKind.boxy:
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l + 0.05 * w, t + 0.06 * h, 0.9 * w, 0.86 * h),
            Radius.circular(w * 0.24),
          ),
        );
      case PetKind.capsule:
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l + 0.27 * w, t + 0.01 * h, 0.46 * w, 0.96 * h),
            Radius.circular(w * 0.23),
          ),
        );
      case PetKind.nub:
        return _union([
          Path()..addOval(
            Rect.fromCircle(center: Offset(cx, t + 0.6 * h), radius: h * 0.38),
          ),
          Path()..addOval(
            Rect.fromCircle(center: Offset(cx, t + 0.14 * h), radius: w * 0.13),
          ),
        ]);
      case PetKind.cloud:
        return _union([
          Path()..addOval(
            Rect.fromCircle(
              center: Offset(l + 0.24 * w, t + 0.52 * h),
              radius: w * 0.2,
            ),
          ),
          Path()..addOval(
            Rect.fromCircle(center: Offset(cx, t + 0.36 * h), radius: w * 0.26),
          ),
          Path()..addOval(
            Rect.fromCircle(
              center: Offset(l + 0.78 * w, t + 0.52 * h),
              radius: w * 0.2,
            ),
          ),
          Path()..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(l + 0.06 * w, t + 0.5 * h, 0.88 * w, 0.44 * h),
              Radius.circular(w * 0.16),
            ),
          ),
        ]);
      case PetKind.droplet:
        final path = Path()
          ..moveTo(cx, t)
          ..cubicTo(
            l + 0.72 * w,
            t + 0.24 * h,
            l + 0.98 * w,
            t + 0.48 * h,
            l + 0.98 * w,
            t + 0.64 * h,
          )
          ..arcToPoint(
            Offset(l + 0.02 * w, t + 0.64 * h),
            radius: Radius.circular(w * 0.48),
            clockwise: true,
          )
          ..cubicTo(
            l + 0.02 * w,
            t + 0.48 * h,
            l + 0.28 * w,
            t + 0.24 * h,
            cx,
            t,
          )
          ..close();
        return path;
      case PetKind.hexagon:
        final points = <Offset>[
          for (var index = 0; index < 6; index += 1)
            Offset(
              cx + math.cos(-math.pi / 2 + index * math.pi / 3) * w * 0.47,
              head.center.dy +
                  math.sin(-math.pi / 2 + index * math.pi / 3) * h * 0.47,
            ),
        ];
        return Path()..addPolygon(points, true);
      case PetKind.sun:
        final points = <Offset>[
          for (var index = 0; index < 16; index += 1)
            Offset(
              cx +
                  math.cos(-math.pi / 2 + index * math.pi / 8) *
                      (index.isEven ? w * 0.48 : w * 0.385),
              head.center.dy +
                  math.sin(-math.pi / 2 + index * math.pi / 8) *
                      (index.isEven ? h * 0.48 : h * 0.385),
            ),
        ];
        return Path()..addPolygon(points, true);
      case PetKind.triangle:
        final points = <Offset>[
          Offset(cx, t),
          Offset(l + w, t + 0.92 * h),
          Offset(l, t + 0.92 * h),
        ];
        return Path()..addPolygon(points, true);
    }
  }

  @override
  bool shouldRepaint(_PetPainter oldDelegate) {
    return oldDelegate.visual.kind != visual.kind ||
        oldDelegate.visual.seed != visual.seed ||
        oldDelegate.visual.color != visual.color ||
        oldDelegate.motion != motion ||
        oldDelegate.clock != clock ||
        oldDelegate.cheerAt != cheerAt;
  }
}
