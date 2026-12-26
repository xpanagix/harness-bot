import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_models.dart';
import '../../../../core/providers.dart';
import '../../../../design/widgets/app_icons.dart';
import '../../../../design/widgets/pet_face.dart';
import '../chat_providers.dart';
import 'package:star_bot_app/core/haptics.dart';

// 浅色：dsh-claude-slider 的玻璃卡 + Canvas 火箭尾焰；
// 深色：dsh-effort-slider 的渐变卡 + WebGL 火焰轨道。
const _kTiers = ['fast', 'default', 'strong'];
const _kAccent = Color(0xFF4D6BFE);
const _kLightText = Color(0xFF1E293B);
const _kLightMuted = Color(0xFF64748B);
const _kSlate = Color(0xFF94A3B8);

const _kBudget = <String, (String, String)>{
  'fast': ('1k ~ 4k Tokens', '轻量思考 · 快速响应'),
  'default': ('4k ~ 16k Tokens', '标准推理 · 日常任务'),
  'strong': ('32k ~ 64k Tokens', '极限思考 · 全算力攻坚'),
};

const _kDescriptions = <String, String>{
  'fast': '先给答案，推理从简，适合闲聊与快速确认。',
  'default': '在速度与深度之间取平衡，覆盖大多数日常任务。',
  'strong': '多步推理、检索与校验，适合复杂研究与长任务。',
};

class EffortPanel extends ConsumerStatefulWidget {
  const EffortPanel({super.key});

  @override
  ConsumerState<EffortPanel> createState() => _EffortPanelState();
}

class _EffortPanelState extends ConsumerState<EffortPanel> {
  int? _previewIndex;
  bool _saved = false;
  int _commitSeq = 0;
  Timer? _savedTimer;

  @override
  void dispose() {
    _savedTimer?.cancel();
    super.dispose();
  }

  String _resolveTier() {
    final state = ref.read(chatControllerProvider);
    final config = ref.read(appConfigProvider);
    if ((state.pendingModelTier ?? '').isNotEmpty) {
      return state.pendingModelTier!;
    }
    return state.currentTier.isNotEmpty ? state.currentTier : config.modelTier;
  }

  void _impact(int index) {
    switch (_kTiers[index.clamp(0, 2)]) {
      case 'fast':
        AppHaptics.light();
      case 'strong':
        AppHaptics.heavy();
      default:
        AppHaptics.medium();
    }
  }

  Future<void> _commit(int index) async {
    final tier = _kTiers[index.clamp(0, 2)];
    final current = _resolveTier();
    if (tier == current) {
      if (_previewIndex != null) setState(() => _previewIndex = null);
      return;
    }

    _impact(index);
    _savedTimer?.cancel();
    if (_saved) setState(() => _saved = false);

    final seq = ++_commitSeq;
    await ref.read(chatControllerProvider.notifier).setModelTier(tier);
    if (!mounted || seq != _commitSeq) return;
    setState(() {
      _previewIndex = null;
      _saved = true;
    });
    _savedTimer = Timer(const Duration(milliseconds: 1700), () {
      if (mounted) setState(() => _saved = false);
    });
  }

  void _preview(int index) {
    if (_previewIndex == index) return;
    AppHaptics.selection();
    setState(() => _previewIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatControllerProvider);
    final config = ref.watch(appConfigProvider);
    final tier = (state.pendingModelTier ?? '').isNotEmpty
        ? state.pendingModelTier!
        : (state.currentTier.isNotEmpty ? state.currentTier : config.modelTier);
    final activeIndex = _kTiers.indexOf(tier).clamp(0, _kTiers.length - 1);
    final displayIndex = _previewIndex ?? activeIndex;
    final displayTier = _kTiers[displayIndex];
    final pending = state.isRunning || state.isWaiting;
    final modelName = state.currentModelName.isEmpty
        ? '未绑定模型'
        : state.currentModelName;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bot = state.currentBot;
    final pet =
        (bot == null
                ? starBotPet()
                : resolvePet(bot.avatar, emoji: bot.emoji, name: bot.name))
            .copyWith(color: _kAccent);

    return dark
        ? _FireCard(
            index: displayIndex,
            tier: displayTier,
            modelName: modelName,
            pending: pending,
            saved: _saved,
            onPreview: _preview,
            onCommit: _commit,
          )
        : _ClaudeCard(
            index: displayIndex,
            tier: displayTier,
            modelName: modelName,
            pending: pending,
            saved: _saved,
            pet: pet,
            onPreview: _preview,
            onCommit: _commit,
          );
  }
}

class _ClaudeCard extends StatelessWidget {
  const _ClaudeCard({
    required this.index,
    required this.tier,
    required this.modelName,
    required this.pending,
    required this.saved,
    required this.pet,
    required this.onPreview,
    required this.onCommit,
  });

  final int index;
  final String tier;
  final String modelName;
  final bool pending;
  final bool saved;
  final PetVisual pet;
  final ValueChanged<int> onPreview;
  final ValueChanged<int> onCommit;

  @override
  Widget build(BuildContext context) {
    final isMax = tier == 'strong';
    final budget = _kBudget[tier]!;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kLightText.withValues(alpha: 0.06)),
        boxShadow: [
          if (isMax)
            BoxShadow(
              color: _kAccent.withValues(alpha: 0.16),
              blurRadius: 22,
              spreadRadius: -8,
            ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '推理强度',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: _kLightText.withValues(alpha: 0.9),
                ),
              ),
              const SizedBox(width: 8),
              _TierBadge(label: modelLabel(tier), isMax: isMax),
              const Spacer(),
              _PetChip(pet: pet, active: isMax),
            ],
          ),
          const SizedBox(height: 6),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: _kSlate.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _kAccent.withValues(alpha: 0.2)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: budget.$1,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          color: _kAccent,
                        ),
                      ),
                      TextSpan(
                        text: ' · ',
                        style: TextStyle(
                          color: _kLightText.withValues(alpha: 0.3),
                        ),
                      ),
                      TextSpan(
                        text: budget.$2,
                        style: TextStyle(
                          color: _kLightText.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 11),
                  maxLines: 1,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '更快',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: _kAccent.withValues(alpha: 0.8),
                ),
              ),
              Text(
                '更强',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: _kAccent.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            slider: true,
            label: '回答强度',
            value: modelLabel(tier),
            increasedValue: index < 2 ? modelLabel(_kTiers[index + 1]) : null,
            decreasedValue: index > 0 ? modelLabel(_kTiers[index - 1]) : null,
            onIncrease: index < 2 ? () => onCommit(index + 1) : null,
            onDecrease: index > 0 ? () => onCommit(index - 1) : null,
            child: _ClaudeTrack(
              index: index,
              pet: pet,
              onPreview: onPreview,
              onCommit: onCommit,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < _kTiers.length; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onCommit(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 150),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: i == index
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: i == index ? _kAccent : _kLightMuted,
                      ),
                      child: Text(modelLabel(_kTiers[i])),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _kDescriptions[tier] ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.4,
              color: _kLightText.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
          _FooterRow(
            dark: false,
            modelName: modelName,
            pending: pending,
            saved: saved,
          ),
        ],
      ),
    );
  }
}

class _TierBadge extends StatelessWidget {
  const _TierBadge({required this.label, required this.isMax});

  final String label;
  final bool isMax;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: isMax ? Colors.white : _kAccent,
      ),
    );
    if (!isMax) return text;
    return ShaderMask(
      shaderCallback: (bounds) => ui.Gradient.linear(
        bounds.topLeft,
        bounds.bottomRight,
        const [Color(0xFFA855F7), _kAccent],
      ),
      blendMode: BlendMode.srcIn,
      child: text,
    );
  }
}

class _PetChip extends StatelessWidget {
  const _PetChip({required this.pet, required this.active});

  final PetVisual pet;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _kAccent.withValues(alpha: 0.10),
        border: Border.all(
          color: _kAccent.withValues(alpha: active ? 1 : 0.45),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: _kAccent.withValues(alpha: active ? 0.55 : 0.28),
            blurRadius: active ? 14 : 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: PetFace(visual: pet, size: 21, animate: true),
    );
  }
}

class _FooterRow extends StatelessWidget {
  const _FooterRow({
    required this.dark,
    required this.modelName,
    required this.pending,
    required this.saved,
  });

  final bool dark;
  final String modelName;
  final bool pending;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    final muted = dark ? const Color(0xFF6A6080) : const Color(0xFF94A3B8);
    final strong = dark ? const Color(0xFFC8B8E0) : const Color(0xFF475569);
    return Row(
      children: [
        Expanded(
          child: Text(
            modelName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.3,
              fontFamily: 'monospace',
              color: muted,
            ),
          ),
        ),
        const SizedBox(width: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.25),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.centerRight,
            children: [...previousChildren, ?currentChild],
          ),
          child: pending
              ? Text(
                  '本轮结束后生效',
                  key: const ValueKey('pending'),
                  style: TextStyle(fontSize: 10, color: muted),
                )
              : saved
              ? Row(
                  key: const ValueKey('saved'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.check, size: 12, color: strong),
                    const SizedBox(width: 3),
                    Text(
                      '已保存',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: strong,
                      ),
                    ),
                  ],
                )
              : Text(
                  '拖动或点按切换',
                  key: const ValueKey('hint'),
                  style: TextStyle(fontSize: 10, color: muted),
                ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 浅色轨道：dsh-claude-slider 的 rocket_thrust Canvas 引擎
// ---------------------------------------------------------------------------

class _ClaudeTrack extends StatefulWidget {
  const _ClaudeTrack({
    required this.index,
    required this.pet,
    required this.onPreview,
    required this.onCommit,
  });

  final int index;
  final PetVisual pet;
  final ValueChanged<int> onPreview;
  final ValueChanged<int> onCommit;

  @override
  State<_ClaudeTrack> createState() => _ClaudeTrackState();
}

class _ClaudeTrackState extends State<_ClaudeTrack>
    with SingleTickerProviderStateMixin {
  static const double _trackHeight = 32;
  static const double _height = 44;
  static const double _thumb = 28;
  static const double _pad = 14;

  late final Ticker _ticker;
  final math.Random _random = math.Random();
  late final List<_ThrustParticle> _particles = List.generate(
    128,
    (_) => _ThrustParticle(_random),
  );

  late double _ratio = widget.index / 2;
  double _time = 0;
  double _lastMs = 0;
  double _nowMs = 0;
  double _lastTouch = 0;
  double _idleDecay = 1;
  double _burstUntil = -1;
  double _afterglowUntil = -1;
  bool _prevMax = false;
  bool _dragging = false;
  bool _reduce = false;
  int _budget = 0;
  int _dragTier = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce == _reduce) return;
    _reduce = reduce;
    if (reduce) {
      _ticker.stop();
      _ratio = widget.index / 2;
    } else {
      _lastMs = 0;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final nowMs = elapsed.inMicroseconds / 1000.0;
    _nowMs = nowMs;
    final rawDt = (nowMs - _lastMs) / 16.667;
    _lastMs = nowMs;
    final dt = rawDt.clamp(0.1, 2.5);
    final isMax = widget.index == 2;

    if (isMax && !_prevMax) _burstUntil = nowMs + 650;
    if (!isMax && _prevMax) _afterglowUntil = nowMs + 400;
    _prevMax = isMax;

    final targetDecay = (nowMs - _lastTouch) > 1500 ? 0.6 : 1.0;
    _idleDecay +=
        (targetDecay - _idleDecay) * (1 - math.pow(0.88, dt).toDouble());

    final target = widget.index / 2;
    _ratio += (target - _ratio) * (1 - math.pow(0.78, dt).toDouble());
    if ((_ratio - target).abs() < 0.0005) _ratio = target;

    final tierT = _ratio * 3;
    final l1 = tierT.clamp(0.0, 1.0);
    final l2 = (tierT - 1).clamp(0.0, 1.0);
    final l3 = (tierT - 2).clamp(0.0, 1.0);
    final burstT = math.max(0.0, _burstUntil - nowMs) / 650;
    final speedBoost =
        1 + l1 * 0.12 + l2 * 0.22 + l3 * 0.46 + (burstT > 0 ? 0.8 * burstT : 0);
    _time += 0.035 * dt * speedBoost * _idleDecay;

    _budget = _budgetFor(_ratio);
    if (burstT > 0) _budget = 128;
    if (_ratio > 0.015) {
      final overdrive = isMax ? 1.0 : ((_ratio - 0.65) / 0.35).clamp(0.0, 1.0);
      for (var i = 0; i < _budget && i < _particles.length; i++) {
        final p = _particles[i];
        p.relDist += p.vx * 0.02 * (1 + overdrive * 1.5) * dt;
        if (p.relDist > 1) {
          p.relDist = 0;
          p.y = 0.5 + (_random.nextDouble() - 0.5) * 0.18;
        }
      }
    }
    setState(() {});
  }

  int _budgetFor(double ratio) {
    if (ratio < 0.02) return 0;
    if (ratio < 0.4) return (6 + (ratio / 0.4) * 8).round();
    if (ratio < 0.95) return (18 + ((ratio - 0.4) / 0.55) * 34).round();
    return (60 + ((ratio - 0.95) / 0.05) * 68).round();
  }

  double _progressAt(double dx, double width) =>
      ((dx - _pad) / (width - _thumb)).clamp(0.0, 1.0);

  int _tierAt(double progress) => (progress * 2).round().clamp(0, 2);

  void _begin(double dx, double width) {
    _lastTouch = _nowMs;
    _dragging = true;
    _dragTier = _tierAt(_progressAt(dx, width));
    widget.onPreview(_dragTier);
  }

  void _update(double dx, double width) {
    _lastTouch = _nowMs;
    _dragTier = _tierAt(_progressAt(dx, width));
    widget.onPreview(_dragTier);
  }

  void _finish() {
    _lastTouch = _nowMs;
    _dragging = false;
    widget.onCommit(_dragTier);
  }

  @override
  Widget build(BuildContext context) {
    final isMax = widget.index == 2;
    final nowMs = _reduce ? 0.0 : _nowMs;
    final breathe = 0.5 - 0.5 * math.cos(nowMs / 1800 * math.pi * 2);
    final burstT = _reduce ? 0.0 : math.max(0.0, _burstUntil - _nowMs) / 650;
    final afterglowT = _reduce
        ? 0.0
        : math.max(0.0, _afterglowUntil - _nowMs) / 400;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return SizedBox(
          height: _height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final tier = _tierAt(
                _progressAt(details.localPosition.dx, width),
              );
              _lastTouch = _nowMs;
              widget.onPreview(tier);
              widget.onCommit(tier);
            },
            onHorizontalDragStart: (details) =>
                _begin(details.localPosition.dx, width),
            onHorizontalDragUpdate: (details) =>
                _update(details.localPosition.dx, width),
            onHorizontalDragEnd: (_) => _finish(),
            onHorizontalDragCancel: _finish,
            child: Center(
              child: Container(
                height: _trackHeight,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: _kSlate.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isMax ? _kAccent : _kAccent.withValues(alpha: 0.25),
                  ),
                  boxShadow: isMax
                      ? [
                          BoxShadow(
                            color: _kAccent.withValues(alpha: 0.85),
                            blurRadius: 28,
                          ),
                          BoxShadow(
                            color: _Ink(_kAccent).light(0.95),
                            blurRadius: 14,
                          ),
                          BoxShadow(
                            color: _kAccent.withValues(alpha: 0.4),
                            blurRadius: 14,
                            spreadRadius: -2,
                          ),
                        ]
                      : null,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: CustomPaint(
                          painter: _ThrustPainter(
                            ratio: _ratio,
                            time: _time,
                            isMax: isMax,
                            burstT: burstT,
                            afterglowT: afterglowT,
                            budget: _budget,
                            particles: _particles,
                          ),
                        ),
                      ),
                    ),
                    for (var i = 0; i < _kTiers.length; i++)
                      Positioned(
                        left:
                            _pad +
                            (width - _thumb) * (i / (_kTiers.length - 1)) -
                            2,
                        top: _trackHeight / 2 - 2,
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i / (_kTiers.length - 1) <= _ratio + 0.02
                                ? Colors.white.withValues(alpha: 0.9)
                                : _kSlate.withValues(alpha: 0.55),
                            boxShadow: i / (_kTiers.length - 1) <= _ratio + 0.02
                                ? [
                                    BoxShadow(
                                      color: Colors.white.withValues(
                                        alpha: 0.65,
                                      ),
                                      blurRadius: 4,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                    Positioned(
                      left: (width - _thumb) * _ratio,
                      top: (_trackHeight - _thumb) / 2,
                      width: _thumb,
                      height: _thumb,
                      child: Transform.scale(
                        scale: isMax ? 1 + 0.1 * breathe : 1,
                        child: AnimatedScale(
                          scale: _dragging ? 0.92 : 1,
                          duration: const Duration(milliseconds: 160),
                          curve: const Cubic(0.34, 1.56, 0.64, 1),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.white, Color(0xFFF1F5F9)],
                              ),
                              boxShadow: isMax
                                  ? [
                                      BoxShadow(
                                        color: _kAccent.withValues(alpha: 0.95),
                                        blurRadius: 24,
                                      ),
                                      BoxShadow(
                                        color: _Ink(_kAccent).light(0.75),
                                        blurRadius: 42,
                                      ),
                                      const BoxShadow(
                                        color: Colors.white,
                                        spreadRadius: 2,
                                      ),
                                    ]
                                  : _dragging
                                  ? [
                                      BoxShadow(
                                        color: _kAccent.withValues(alpha: 0.9),
                                        blurRadius: 14,
                                      ),
                                      BoxShadow(
                                        color: _kAccent,
                                        spreadRadius: 1.5,
                                      ),
                                    ]
                                  : [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.25,
                                        ),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.08,
                                        ),
                                        spreadRadius: 1,
                                      ),
                                    ],
                            ),
                            child: Center(
                              child: PetFace(
                                visual: widget.pet,
                                size: 19,
                                animate: !_reduce,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ThrustParticle {
  _ThrustParticle(math.Random random)
    : relDist = random.nextDouble(),
      y = random.nextDouble(),
      vx = 0.6 + random.nextDouble() * 2.4,
      size = 1.2 + random.nextDouble() * 3.6,
      phase = random.nextDouble() * math.pi * 2;

  double relDist;
  double y;
  final double vx;
  final double size;
  final double phase;
}

class _Ink {
  const _Ink(this.base);

  final Color base;

  Color main(double alpha) => base.withValues(alpha: alpha.clamp(0.0, 1.0));

  Color light(double alpha) => Color.lerp(
    base,
    Colors.white,
    0.55,
  )!.withValues(alpha: alpha.clamp(0.0, 1.0));

  Color deep(double alpha) => Color.lerp(
    base,
    Colors.black,
    0.7,
  )!.withValues(alpha: alpha.clamp(0.0, 1.0));

  Color secondary(double alpha) {
    final r = base.r * 255;
    final g = base.g * 255;
    final b = base.b * 255;
    return Color.fromARGB(
      (alpha.clamp(0.0, 1.0) * 255).round(),
      math.min(255, (r * 0.75 + b * 0.35).round()),
      math.min(255, (g * 0.85 + r * 0.25).round()),
      math.min(255, (b * 0.75 + g * 0.35).round()),
    );
  }
}

class _ThrustPainter extends CustomPainter {
  _ThrustPainter({
    required this.ratio,
    required this.time,
    required this.isMax,
    required this.burstT,
    required this.afterglowT,
    required this.budget,
    required this.particles,
  });

  final double ratio;
  final double time;
  final bool isMax;
  final double burstT;
  final double afterglowT;
  final int budget;
  final List<_ThrustParticle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    if (ratio <= 0.015) return;
    final w = size.width;
    final h = size.height;
    const pad = 14.0;
    const thumb = 28.0;
    final thumbX = pad + (w - thumb) * ratio;
    final ink = _Ink(_kAccent);
    final overdrive = isMax ? 1.0 : ((ratio - 0.65) / 0.35).clamp(0.0, 1.0);
    final tierT = ratio * 3;
    final l2 = (tierT - 1).clamp(0.0, 1.0);
    final l3 = (tierT - 2).clamp(0.0, 1.0);

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(11)),
    );

    canvas.drawRect(
      Rect.fromLTWH(0, 0, thumbX, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(thumbX, 0),
          [ink.deep(0.45), ink.main(0.85), ink.light(1)],
          const [0, 0.65, 1],
        ),
    );

    final plumeLen = math.min(thumbX, 75 + overdrive * 45);
    final plumeTop = h / 2 - 8 - overdrive * 4;
    final plumeBottom = h / 2 + 8 + overdrive * 4;
    final plume = Path()
      ..moveTo(thumbX, plumeTop)
      ..lineTo(thumbX - plumeLen, h / 2)
      ..lineTo(thumbX, plumeBottom)
      ..close();
    canvas.drawPath(
      plume,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(thumbX - plumeLen, h / 2),
          Offset(thumbX, h / 2),
          [ink.deep(0), ink.main(0.75), ink.light(0.95), Colors.white],
          const [0, 0.4, 0.85, 1],
        ),
    );

    for (var m = 1; m <= 4; m++) {
      final mx = thumbX - (m / 5) * plumeLen;
      final ms = (1 - m / 5) * (4 + overdrive * 3);
      canvas.save();
      canvas.translate(mx, h / 2);
      canvas.rotate(math.pi / 4);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: ms, height: ms),
        Paint()..color = Colors.white,
      );
      canvas.restore();
    }

    final white = Paint()..color = Colors.white;
    final light = Paint()..color = ink.light(0.95);
    final main = Paint()..color = ink.main(0.85);
    for (var i = 0; i < budget && i < particles.length; i++) {
      final p = particles[i];
      final px = thumbX - p.relDist * thumbX;
      final py =
          h / 2 +
          (p.y - 0.5) * (p.relDist * h * 0.65) +
          math.sin(time * 7 + p.phase + p.relDist * 11) * p.relDist * 2.2;
      final sz = p.size * (1 + overdrive * 0.4);
      canvas.drawRect(
        Rect.fromLTWH(px, py, sz * 1.4, sz * 0.8),
        i % 4 == 0 ? white : (i.isEven ? light : main),
      );
    }

    if (l2 > 0.01) {
      for (var m = 0; m < 4; m++) {
        final mx = thumbX - 20 - m * 15 * (1 + overdrive * 0.3);
        if (mx < pad) continue;
        final mr = h * (0.18 + m * 0.06);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(mx, h / 2),
            width: mr * 0.72,
            height: mr * 2,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, 1.8 - m * 0.3)
            ..color = ink.light((0.55 - m * 0.1) * l2),
        );
      }

      canvas.drawRect(
        Rect.fromLTWH(0, h / 2 - 0.7, thumbX, 1.4),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, h / 2),
            Offset(thumbX, h / 2),
            [ink.light(0), ink.light(0.2 * l2), ink.light(0.5 * l2)],
            const [0, 0.35, 1],
          ),
      );
      final spine = Paint()..color = ink.light(0.28 * l2);
      canvas.drawRect(Rect.fromLTWH(0, 1.2, thumbX, 0.8), spine);
      canvas.drawRect(Rect.fromLTWH(0, h - 2, thumbX, 0.8), spine);

      final sweepX = ((time * 0.5) % 1) * (thumbX + 140) - 70;
      canvas.drawRect(
        Rect.fromLTWH(sweepX - 55, 0, 110, h),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(sweepX - 55, 0),
            Offset(sweepX + 55, 0),
            [ink.light(0), ink.light(0.26 * l2), ink.light(0)],
            const [0, 0.5, 1],
          ),
      );
    }

    if (l3 > 0.01) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, thumbX, h),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, 0),
            Offset(0, h),
            [ink.light(0), ink.light(0.15 * l3), ink.light(0)],
            const [0, 0.5, 1],
          ),
      );

      final rayR = math.max(h * 1.15, 36.0);
      for (var r = 0; r < 12; r++) {
        final ra = time * 1.7 + (r / 12) * math.pi * 2;
        final rl = rayR * (0.5 + 0.5 * math.sin(time * 3 + r * 1.7));
        final end = Offset(
          thumbX + math.cos(ra) * rl,
          h / 2 + math.sin(ra) * rl,
        );
        canvas.drawLine(
          Offset(thumbX, h / 2),
          end,
          Paint()
            ..strokeWidth = 1.7
            ..shader = ui.Gradient.linear(Offset(thumbX, h / 2), end, [
              ink.light(0.5 * l3),
              ink.light(0),
            ]),
        );
      }

      for (var s = 0; s < 18; s++) {
        final sa = time * (1.5 + (s % 5) * 0.32) + s * 0.71;
        final sr = h * (0.42 + (s % 3) * 0.2);
        final sxp = thumbX + math.cos(sa) * sr * 0.7;
        final syp = h / 2 + math.sin(sa) * sr;
        if (sxp < -4 || sxp > thumbX + 4) continue;
        final ss = 1.0 + 0.7 * math.sin(time * 6 + s);
        canvas.drawRect(
          Rect.fromLTWH(sxp - ss, syp - ss, ss * 2, ss * 2),
          Paint()
            ..color = s % 3 == 0
                ? const Color(0xF2FFFFFF)
                : ink.light(0.7 * l3),
        );
      }

      for (var k = 0; k < 3; k++) {
        final ph = (time * 1.05 + k / 3) % 1;
        final rr = ph * w * 0.55;
        final aa = (1 - ph) * 0.48 * l3;
        if (aa < 0.02) continue;
        canvas.drawCircle(
          Offset(thumbX, h / 2),
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4 * (1 - ph) + 0.6
            ..color = ink.light(aa),
        );
      }

      final rim = Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, 0),
          Offset(thumbX, 0),
          [ink.light(0), ink.main(0.28 * l3), ink.light(0)],
          [0, (0.5 + 0.35 * math.sin(time * 0.9)).clamp(0.0, 1.0), 1],
        );
      canvas.drawRect(Rect.fromLTWH(0, 0, thumbX, 1.6), rim);
      canvas.drawRect(Rect.fromLTWH(0, h - 1.6, thumbX, 1.6), rim);
    }

    if (burstT > 0) {
      final shockRadius = (1 - burstT) * w * 0.85;
      canvas.drawCircle(
        Offset(thumbX, h / 2),
        shockRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5 * burstT
          ..color = ink.main(burstT * 0.75),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, 0, thumbX, h),
        Paint()..color = Colors.white.withValues(alpha: burstT * 0.2),
      );
    }

    if (afterglowT > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, thumbX, h),
        Paint()..color = ink.light(afterglowT * 0.25),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ThrustPainter oldDelegate) => true;
}

// ---------------------------------------------------------------------------
// 深色卡片：dsh-effort-slider 的火焰轨道
// ---------------------------------------------------------------------------

class _FireCard extends StatelessWidget {
  const _FireCard({
    required this.index,
    required this.tier,
    required this.modelName,
    required this.pending,
    required this.saved,
    required this.onPreview,
    required this.onCommit,
  });

  final int index;
  final String tier;
  final String modelName;
  final bool pending;
  final bool saved;
  final ValueChanged<int> onPreview;
  final ValueChanged<int> onCommit;

  static const _statusColors = {
    'fast': Color(0xFFC882A0),
    'default': Color(0xFF82AAC8),
    'strong': Color(0xFFC084FC),
  };

  @override
  Widget build(BuildContext context) {
    final status = _statusColors[tier] ?? const Color(0xFFAAA0C0);
    final isMax = index == 2;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Opacity(
                opacity: 0.6,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0x4DA855F7),
                        Color(0x263B82F6),
                        Color(0x33A855F7),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0E0A16), Color(0xFF140E20), Color(0xFF0C0818)],
              stops: [0, 0.5, 1],
            ),
            border: Border.all(color: const Color(0x1FA855F7)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 32,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'Effort',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                      color: const Color(0xFF8880A0),
                    ),
                  ),
                  const SizedBox(width: 7),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    switchInCurve: const Cubic(0.25, 0.46, 0.45, 0.94),
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.35),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [...previousChildren, ?currentChild],
                    ),
                    child: Text(
                      modelLabel(tier),
                      key: ValueKey(tier),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        fontStyle: FontStyle.italic,
                        fontFamily: 'serif',
                        letterSpacing: 0.6,
                        color: status,
                        shadows: isMax
                            ? [
                                Shadow(
                                  color: const Color(0xFFA855F7)
                                      .withValues(alpha: 0.7),
                                  blurRadius: 14,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                  const Spacer(),
                ],
              ),
              const SizedBox(height: 2),
              _FireTrack(
                index: index,
                onPreview: onPreview,
                onCommit: onCommit,
              ),
              const SizedBox(height: 8),
              _FooterRow(
                dark: true,
                modelName: modelName,
                pending: pending,
                saved: saved,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FireTrack extends StatefulWidget {
  const _FireTrack({
    required this.index,
    required this.onPreview,
    required this.onCommit,
  });

  final int index;
  final ValueChanged<int> onPreview;
  final ValueChanged<int> onCommit;

  @override
  State<_FireTrack> createState() => _FireTrackState();
}

class _FireTrackState extends State<_FireTrack>
    with SingleTickerProviderStateMixin {
  static const _height = 32.0;
  static const _thumb = 28.0;
  static const _pad = 14.0;

  ui.FragmentShader? _shader;
  late final Ticker _ticker;

  late double _value = widget.index / 2;
  double _draggingValue = 0;
  double _spring = 0.7;
  double _prevSpring = 0.7;
  double _springVelocity = 0;
  double _seconds = 0;
  double _lastMs = 0;
  bool _dragging = false;
  bool _reduce = false;

  @override
  void initState() {
    super.initState();
    _value = widget.index / 2;
    _spring = 0.15 + _value * 0.85;
    _prevSpring = _spring;
    _ticker = createTicker(_tick)..start();
    _loadShader();
  }

  Future<void> _loadShader() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/effort_fire.frag',
      );
      if (!mounted) return;
      setState(() {
        _shader = program.fragmentShader();
      });
    } catch (_) {
      // 着色器不可用时退回渐变轨道，交互不受影响。
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce == _reduce) return;
    _reduce = reduce;
    if (reduce) {
      _ticker.stop();
      _value = widget.index / 2;
      _spring = 0.15 + _value * 0.85;
      _prevSpring = _spring;
    } else {
      _lastMs = 0;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final nowMs = elapsed.inMicroseconds / 1000.0;
    final dtSec = ((nowMs - _lastMs) / 1000).clamp(0.0, 0.05);
    _lastMs = nowMs;
    if (dtSec <= 0) return;

    if (_dragging) {
      _value = _draggingValue;
    } else {
      final target = widget.index / 2;
      _value += (target - _value) * (1 - math.pow(0.72, dtSec * 60));
      if ((_value - target).abs() < 0.0005) _value = target;
    }

    _prevSpring = _spring;
    final targetSpring = 0.15 + _value * 0.85;
    if (_spring < targetSpring) {
      final force = (targetSpring - _spring) * 7;
      _springVelocity += force * dtSec;
      _springVelocity *= 1 - 0.55 * dtSec * 6;
      _spring += _springVelocity * dtSec;
      if (_spring > targetSpring) {
        _spring = targetSpring;
        _springVelocity = 0;
      }
    } else {
      _spring = targetSpring;
      _springVelocity = 0;
    }

    _seconds += dtSec;
    setState(() {});
  }

  double _progressAt(double dx, double width) =>
      ((dx - _pad) / (width - _thumb)).clamp(0.0, 1.0);

  int _tierAt(double progress) => (progress * 2).round().clamp(0, 2);

  void _preview(double progress) {
    final tier = _tierAt(progress);
    widget.onPreview(tier);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final thumbCenter = _pad + (width - _thumb) * _value;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 15,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var i = 0; i < _kTiers.length; i++)
                        Positioned(
                          left:
                              _pad +
                              (width - _thumb) * (i / (_kTiers.length - 1)) -
                              24,
                          width: 48,
                          top: 0,
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 150),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                              color: i == widget.index
                                  ? const Color(0xFFC084FC)
                                  : const Color(0xFF6A6080),
                            ),
                            child: Text(modelLabel(_kTiers[i])),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: _height,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      final progress = _progressAt(
                        details.localPosition.dx,
                        width,
                      );
                      final tier = _tierAt(progress);
                      setState(() {
                        _value = tier / 2;
                        _dragging = false;
                      });
                      widget.onPreview(tier);
                      widget.onCommit(tier);
                    },
                    onHorizontalDragStart: (details) {
                      final progress = _progressAt(
                        details.localPosition.dx,
                        width,
                      );
                      setState(() {
                        _dragging = true;
                        _draggingValue = progress;
                        _value = progress;
                      });
                      _preview(progress);
                    },
                    onHorizontalDragUpdate: (details) {
                      final progress = _progressAt(
                        details.localPosition.dx,
                        width,
                      );
                      setState(() {
                        _draggingValue = progress;
                        _value = progress;
                      });
                      _preview(progress);
                    },
                    onHorizontalDragEnd: (_) {
                      final tier = _tierAt(_value);
                      setState(() => _dragging = false);
                      widget.onCommit(tier);
                    },
                    onHorizontalDragCancel: () {
                      final tier = _tierAt(_value);
                      setState(() => _dragging = false);
                      widget.onCommit(tier);
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF08050E),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0x14A855F7)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFF0C0518),
                                    Color(0xFF06030C),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _FirePainter(
                                shader: _shader,
                                slider: _spring.clamp(0.15, 1.0),
                                prevSlider: _prevSpring.clamp(0.15, 1.0),
                                time: _reduce ? 3.0 : _seconds,
                                elapsed: _reduce ? 3.0 : _seconds,
                              ),
                            ),
                          ),
                          for (var i = 0; i < _kTiers.length; i++)
                            Positioned(
                              left:
                                  _pad +
                                  (width - _thumb) *
                                      (i / (_kTiers.length - 1)) -
                                  2,
                              top: _height / 2 - 2,
                              child: Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == widget.index
                                      ? const Color(0xFFC084FC)
                                      : const Color(0x40A855F7),
                                  boxShadow: i == widget.index
                                      ? [
                                          BoxShadow(
                                            color: const Color(0xFFA855F7)
                                                .withValues(alpha: 0.9),
                                            blurRadius: 8,
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              left: thumbCenter - 75,
              top: _height / 2 + 19 - 75,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _dragging ? 1 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: Container(
                    width: 150,
                    height: 150,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          Color(0x33A855F7),
                          Color(0x0FA855F7),
                          Color(0x04A855F7),
                          Color(0x00A855F7),
                        ],
                        stops: [0, 0.3, 0.55, 0.7],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: thumbCenter - _thumb / 2,
              top: 19 + (_height - _thumb) / 2,
              width: _thumb,
              height: _thumb,
              child: IgnorePointer(
                child: AnimatedScale(
                  scale: _dragging ? 0.92 : 1,
                  duration: const Duration(milliseconds: 350),
                  curve: const Cubic(0.34, 1.56, 0.64, 1),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFE8E0F0),
                          Color(0xFFC8B8E0),
                          Color(0xFFB8A8D8),
                        ],
                      ),
                      boxShadow: _dragging
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.4),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                              const BoxShadow(
                                color: Color(0x66A855F7),
                                spreadRadius: 1,
                              ),
                              BoxShadow(
                                color: const Color(0xFFA855F7)
                                    .withValues(alpha: 0.4),
                                blurRadius: 24,
                              ),
                              BoxShadow(
                                color: const Color(0xFFA855F7)
                                    .withValues(alpha: 0.2),
                                blurRadius: 48,
                              ),
                            ]
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.4),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                              const BoxShadow(
                                color: Color(0x26A855F7),
                                spreadRadius: 1,
                              ),
                            ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FirePainter extends CustomPainter {
  _FirePainter({
    required this.shader,
    required this.slider,
    required this.prevSlider,
    required this.time,
    required this.elapsed,
  });

  final ui.FragmentShader? shader;
  final double slider;
  final double prevSlider;
  final double time;
  final double elapsed;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = this.shader;
    if (shader == null) {
      final rect = Rect.fromLTWH(0, 0, size.width * slider, size.height);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(rect.width, 0),
            const [Color(0xFF4C1D95), Color(0xFFA855F7), Color(0xFFF0ABFC)],
            const [0, 0.75, 1],
          ),
      );
      return;
    }
    shader
      ..getUniformVec2('uSize').set(size.width, size.height)
      ..getUniformFloat('uTime').set(time)
      ..getUniformFloat('uSlider').set(slider)
      ..getUniformFloat('uPrevSlider').set(prevSlider)
      ..getUniformFloat('uElapsed').set(elapsed);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = shader
        ..blendMode = BlendMode.plus,
    );
  }

  @override
  bool shouldRepaint(covariant _FirePainter oldDelegate) => true;
}
