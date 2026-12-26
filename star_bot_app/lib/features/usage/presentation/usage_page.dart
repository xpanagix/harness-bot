import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_models.dart';
import '../../../core/providers.dart';
import '../../../design/widgets/pet_face.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/data_palette.dart';
import '../../chat/presentation/widgets/common.dart';
import '../../shared/presentation/page_nav.dart';

class UsagePage extends ConsumerStatefulWidget {
  const UsagePage({super.key});

  @override
  ConsumerState<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends ConsumerState<UsagePage>
    with SingleTickerProviderStateMixin {
  static const _heatDays = 182;
  int _days = 7;
  UsageReport? _report;
  UsageReport? _heat;
  bool _loading = true;
  String? _error;
  int _generation = 0;
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  );
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduceMotion && _intro.value != 1) _intro.value = 1;
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  void _playIntro() {
    if (_reduceMotion) {
      _intro.value = 1;
    } else {
      _intro.forward(from: 0);
    }
  }

  Future<void> _load({bool quiet = false}) async {
    final generation = ++_generation;
    final replay = _report == null;
    setState(() {
      if (!quiet) _loading = true;
      _error = null;
    });
    final client = ref.read(apiClientProvider);
    final heatFuture = client
        .usage(days: _heatDays)
        .then<UsageReport?>((report) => report)
        .catchError((Object _) => null);
    try {
      final report = await client.usage(days: _days);
      final heat = await heatFuture;
      if (!mounted || generation != _generation) return;
      setState(() {
        _report = report;
        _heat = heat;
        _loading = false;
      });
      if (replay) _playIntro();
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error is ApiException && error.statusCode == 404
            ? '后端还没有提供用量接口，请重启后端后再试。'
            : '$error';
        _loading = false;
      });
    }
  }

  void _setDays(int days) {
    if (days == _days) return;
    setState(() {
      _days = days;
      _report = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final report = _report;
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageNav(
              title: '用量',
              subtitle: 'Token 消耗与成本',
              onBack: () => context.pop(),
              trailing: IconButton(
                onPressed: () => _load(quiet: true),
                icon: Icon(AppIcons.refresh, size: 19, color: palette.muted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  for (final days in const [7, 30, 90]) ...[
                    SoftChip(
                      label: '$days 天',
                      selected: _days == days,
                      onTap: () => _setDays(days),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                color: palette.lime,
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? _ErrorState(message: _error!, onRetry: _load)
                    : report == null || report.total.isEmpty
                    ? const _EmptyState()
                    : ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                        children: [
                          _ConsoleCard(report: report, intro: _intro),
                          if (_heat != null && _heat!.total.tokens > 0) ...[
                            const SizedBox(height: 12),
                            _HeatCard(daily: _heat!.daily, intro: _intro),
                          ],
                          const SizedBox(height: 12),
                          _TrendCard(report: report, intro: _intro),
                          if (report.byModel.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _ModelShareCard(
                              models: report.byModel,
                              currency: report.currency,
                              intro: _intro,
                            ),
                            const SizedBox(height: 12),
                            _TopModelsCard(
                              models: report.byModel,
                              currency: report.currency,
                              intro: _intro,
                            ),
                          ],
                          if (report.byBot.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _RankCard(
                              title: 'Agent 排行',
                              items: report.byBot,
                              totalTokens: report.total.tokens,
                              currency: report.currency,
                              showAvatar: true,
                              intro: _intro,
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

BoxDecoration _card(StarPalette palette) => BoxDecoration(
  color: palette.surface,
  borderRadius: BorderRadius.circular(kRadiusLg),
  border: Border.all(color: palette.border),
);

double _introValue(Animation<double> intro, double begin, double end) {
  if (end <= begin) return 1;
  final t = ((intro.value - begin) / (end - begin)).clamp(0.0, 1.0);
  return Curves.easeOutCubic.transform(t);
}

class _ConsoleCard extends StatelessWidget {
  const _ConsoleCard({required this.report, required this.intro});

  final UsageReport report;
  final Animation<double> intro;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = DataPalette.of(context);
    final total = report.total;
    final cached = total.cacheReadTokens.clamp(0, total.promptTokens);
    final uncached = (total.promptTokens - cached).clamp(0, total.promptTokens);
    final output = total.completionTokens;
    final parts = uncached + cached + output;
    final hitRate = total.promptTokens <= 0
        ? '—'
        : '${(cached * 100 / total.promptTokens).round()}%';
    final perTurn = total.turns <= 0 ? null : total.cost / total.turns;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: _card(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: tone.spend,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '用量概览',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.muted,
                  fontSize: 11,
                  letterSpacing: 0.2,
                ),
              ),
              const Spacer(),
              Text(
                '近 ${report.days} 天',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _money(total.cost, report.currency),
                style: context.textTheme.headlineMedium?.copyWith(
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -1.2,
                  height: 1,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '花费',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: palette.faint,
                    fontSize: 10.5,
                  ),
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${_compact(total.tokens)} tokens',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: palette.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${total.turns} 轮',
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.faint,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 13),
          AnimatedBuilder(
            animation: intro,
            builder: (context, child) => Transform.scale(
              alignment: Alignment.centerLeft,
              scaleX: _introValue(intro, 0, 0.38),
              child: child,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 8,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    double span(int value) =>
                        parts <= 0 ? 0 : width * value / parts;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: palette.surfaceHigh),
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: span(uncached),
                          child: ColoredBox(color: tone.tokens),
                        ),
                        Positioned(
                          left: span(uncached),
                          top: 0,
                          bottom: 0,
                          width: span(cached),
                          child: ColoredBox(
                            color: tone.tokens.withValues(alpha: 0.42),
                          ),
                        ),
                        Positioned(
                          left: span(uncached + cached),
                          top: 0,
                          bottom: 0,
                          width: span(output),
                          child: ColoredBox(color: tone.output),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 14,
            runSpacing: 5,
            children: [
              _LegendItem(
                color: tone.tokens,
                label: '输入',
                value: _compact(uncached),
              ),
              _LegendItem(
                color: tone.tokens.withValues(alpha: 0.42),
                label: '缓存',
                value: _compact(cached),
              ),
              _LegendItem(
                color: tone.output,
                label: '输出',
                value: _compact(output),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: palette.border),
          const SizedBox(height: 11),
          Row(
            children: [
              _MiniStat(label: '轮次', value: '${total.turns}'),
              _StatDivider(color: palette.border),
              _MiniStat(
                label: '缓存命中',
                value: hitRate,
                color: hitRate == '—' ? null : tone.spend,
              ),
              _StatDivider(color: palette.border),
              _MiniStat(label: '缓存读取', value: _compact(cached)),
              _StatDivider(color: palette.border),
              _MiniStat(
                label: '每轮花费',
                value: perTurn == null ? '—' : _money(perTurn, report.currency),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(color: palette.faint, fontSize: 10, height: 1),
        ),
        const SizedBox(width: 4),
        Text(
          value,
          style: TextStyle(
            color: palette.muted,
            fontSize: 10.5,
            height: 1,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color ?? palette.text,
              height: 1.1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.labelSmall?.copyWith(
              color: palette.faint,
              fontSize: 9.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  const _StatDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 9),
      color: color,
    );
  }
}

class _HeatCard extends StatefulWidget {
  const _HeatCard({required this.daily, required this.intro}) : weeks = 26;

  final List<UsageBucket> daily;
  final Animation<double> intro;
  final int weeks;

  @override
  State<_HeatCard> createState() => _HeatCardState();
}

class _HeatCardState extends State<_HeatCard> {
  static const _gap = 2.5;
  static const _labelWidth = 14.0;

  String? _selected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = DataPalette.of(context);
    final weeks = widget.weeks;
    final tokensByDay = <String, int>{
      for (final bucket in widget.daily)
        if (bucket.day != null && bucket.tokens > 0) bucket.day!: bucket.tokens,
    };
    final peak = tokensByDay.values.fold<int>(
      0,
      (value, tokens) => tokens > value ? tokens : value,
    );
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstDay = today.subtract(
      Duration(days: today.weekday - 1 + (weeks - 1) * 7),
    );
    final totalTokens = tokensByDay.values.fold<int>(
      0,
      (sum, tokens) => sum + tokens,
    );
    var activeDays = 0;
    var longest = 0;
    var streak = 0;
    for (var offset = 0; offset < weeks * 7; offset += 1) {
      final day = firstDay.add(Duration(days: offset));
      if (day.isAfter(today)) break;
      if ((tokensByDay[_dayKey(day)] ?? 0) > 0) {
        activeDays += 1;
        streak += 1;
        longest = math.max(longest, streak);
      } else {
        streak = 0;
      }
    }
    final selected = _selected;
    final selectedTokens = selected == null ? null : tokensByDay[selected] ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
      decoration: _card(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '活跃',
                style: context.textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '活跃 $activeDays 天 · 最长连续 $longest 天',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10.5,
                ),
              ),
              const Spacer(),
              Text(
                selected != null
                    ? '${_dayLabel(selected)} · '
                          '${selectedTokens == 0 ? '无用量' : '${_compact(selectedTokens!)} tokens'}'
                    : '共 ${_compact(totalTokens)} tokens',
                style: context.textTheme.labelSmall?.copyWith(
                  color: selected != null ? palette.text : palette.faint,
                  fontSize: 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: '近 $weeks 周每日 token 用量热力图',
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cell =
                      ((constraints.maxWidth -
                                  _labelWidth -
                                  _gap * (weeks - 1)) /
                              weeks)
                          .clamp(6.0, 11.0);
                  final labels = ['一', '', '三', '', '五', '', ''];
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: _labelWidth,
                        child: Column(
                          children: [
                            for (var row = 0; row < 7; row += 1)
                              SizedBox(
                                height: cell,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    labels[row],
                                    style: TextStyle(
                                      fontSize: 9,
                                      height: 1,
                                      color: palette.faint,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      for (var column = 0; column < weeks; column += 1) ...[
                        if (column > 0) const SizedBox(width: _gap),
                        AnimatedBuilder(
                          animation: widget.intro,
                          child: Column(
                            children: [
                              for (var row = 0; row < 7; row += 1) ...[
                                if (row > 0) const SizedBox(height: _gap),
                                _HeatCell(
                                  size: cell,
                                  date: firstDay.add(
                                    Duration(days: column * 7 + row),
                                  ),
                                  today: today,
                                  tokens:
                                      tokensByDay[_dayKey(
                                        firstDay.add(
                                          Duration(days: column * 7 + row),
                                        ),
                                      )] ??
                                      0,
                                  peak: peak,
                                  selected:
                                      _selected ==
                                      _dayKey(
                                        firstDay.add(
                                          Duration(days: column * 7 + row),
                                        ),
                                      ),
                                  onTap: () {
                                    final key = _dayKey(
                                      firstDay.add(
                                        Duration(days: column * 7 + row),
                                      ),
                                    );
                                    AppHaptics.selection();
                                    setState(() {
                                      _selected = _selected == key ? null : key;
                                    });
                                  },
                                ),
                              ],
                            ],
                          ),
                          builder: (context, child) => Opacity(
                            opacity: _introValue(
                              widget.intro,
                              0.08 + column * 0.012,
                              0.3 + column * 0.012,
                            ),
                            child: child,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text('少', style: TextStyle(fontSize: 9.5, color: palette.faint)),
              const SizedBox(width: 3),
              for (var level = 0; level <= 4; level += 1) ...[
                if (level > 0) const SizedBox(width: 2.5),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _heatColor(palette, tone, level),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
              const SizedBox(width: 3),
              Text('多', style: TextStyle(fontSize: 9.5, color: palette.faint)),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeatCell extends StatelessWidget {
  const _HeatCell({
    required this.size,
    required this.date,
    required this.today,
    required this.tokens,
    required this.peak,
    required this.selected,
    required this.onTap,
  });

  final double size;
  final DateTime date;
  final DateTime today;
  final int tokens;
  final int peak;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = DataPalette.of(context);
    if (date.isAfter(today)) {
      return SizedBox(width: size, height: size);
    }
    final level = tokens <= 0 || peak <= 0
        ? 0
        : ((tokens / peak) * 4).ceil().clamp(1, 4);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: _heatColor(palette, tone, level),
          borderRadius: BorderRadius.circular(2),
          border: selected ? Border.all(color: palette.text, width: 1.5) : null,
        ),
      ),
    );
  }
}

Color _heatColor(StarPalette palette, DataPalette tone, int level) {
  if (level <= 0) return palette.surfaceHigh;
  return tone.heat[(level - 1).clamp(0, tone.heat.length - 1)];
}

class _TrendCard extends StatefulWidget {
  const _TrendCard({required this.report, required this.intro});

  final UsageReport report;
  final Animation<double> intro;

  @override
  State<_TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<_TrendCard> {
  int? _selected;

  @override
  void didUpdateWidget(covariant _TrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report.days != widget.report.days) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = DataPalette.of(context);
    final daily = widget.report.daily;
    final maxTokens = daily.fold<int>(
      0,
      (value, item) => item.tokens > value ? item.tokens : value,
    );
    final maxCost = daily.fold<double>(
      0,
      (value, item) => item.cost > value ? item.cost : value,
    );
    final selected = _selected != null && _selected! < daily.length
        ? daily[_selected!]
        : null;
    final tokens = selected?.tokens ?? widget.report.total.tokens;
    final cost = selected?.cost ?? widget.report.total.cost;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: _card(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '成本与 tokens',
                style: context.textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              _LegendItem(color: tone.tokens, label: 'tokens', value: ''),
              const SizedBox(width: 10),
              _LegendItem(color: tone.spend, label: '花费', value: ''),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                _compact(tokens),
                style: context.textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.6,
                  height: 1,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'tokens',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10.5,
                ),
              ),
              const Spacer(),
              Text(
                _money(cost, widget.report.currency),
                style: context.textTheme.bodyMedium?.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tone.spend,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            selected == null
                ? '近 ${widget.report.days} 天 · 点击图表查看单日'
                : '${_dayLabel(selected.day ?? '')} · 输入 ${_compact(selected.promptTokens)} · '
                      '输出 ${_compact(selected.completionTokens)} · 缓存 ${_compact(selected.cacheReadTokens)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.labelSmall?.copyWith(
              color: palette.faint,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final slot = daily.isEmpty
                  ? 0.0
                  : constraints.maxWidth / daily.length;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  if (daily.isEmpty || slot <= 0) return;
                  final index = (details.localPosition.dx / slot).floor().clamp(
                    0,
                    daily.length - 1,
                  );
                  setState(() {
                    _selected = _selected == index ? null : index;
                  });
                  AppHaptics.selection();
                },
                child: SizedBox(
                  height: 128,
                  child: AnimatedBuilder(
                    animation: widget.intro,
                    builder: (context, child) => CustomPaint(
                      size: Size.infinite,
                      painter: _TrendPainter(
                        tokens: [for (final item in daily) item.tokens],
                        costs: [for (final item in daily) item.cost],
                        maxTokens: maxTokens,
                        maxCost: maxCost,
                        colorTokens: tone.tokens,
                        colorSpend: tone.spend,
                        grid: palette.border,
                        surface: palette.surface,
                        selected: _selected,
                        progress: _introValue(widget.intro, 0.06, 0.5),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Text(
                _dayLabel(daily.isEmpty ? '' : daily.first.day ?? ''),
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10,
                ),
              ),
              const Spacer(),
              Text(
                '今天',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter({
    required this.tokens,
    required this.costs,
    required this.maxTokens,
    required this.maxCost,
    required this.colorTokens,
    required this.colorSpend,
    required this.grid,
    required this.surface,
    required this.selected,
    required this.progress,
  });

  final List<int> tokens;
  final List<double> costs;
  final int maxTokens;
  final double maxCost;
  final Color colorTokens;
  final Color colorSpend;
  final Color grid;
  final Color surface;
  final int? selected;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (tokens.isEmpty) return;
    const top = 6.0;
    const bottom = 2.0;
    final height = size.height - top - bottom;
    if (height <= 0) return;

    final gridPaint = Paint()
      ..color = grid.withValues(alpha: 0.65)
      ..strokeWidth = 1;
    for (var line = 0; line <= 2; line += 1) {
      final y = top + height * line / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, 0, size.width * progress.clamp(0.0, 1.0), size.height),
    );

    Offset point(int index, double value, double max) {
      final x = tokens.length == 1
          ? size.width / 2
          : size.width * index / (tokens.length - 1);
      final ratio = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
      return Offset(x, top + height - ratio * height);
    }

    if (tokens.length > 1) {
      final area = Path()
        ..moveTo(0, top + height)
        ..lineTo(
          point(0, tokens.first.toDouble(), maxTokens.toDouble()).dx,
          top + height,
        );
      for (var index = 0; index < tokens.length; index += 1) {
        final p = point(index, tokens[index].toDouble(), maxTokens.toDouble());
        area.lineTo(p.dx, p.dy);
      }
      area
        ..lineTo(
          point(tokens.length - 1, 0, maxTokens.toDouble()).dx,
          top + height,
        )
        ..close();
      final fill = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colorTokens.withValues(alpha: 0.16),
            colorTokens.withValues(alpha: 0.01),
          ],
        ).createShader(Rect.fromLTWH(0, top, size.width, height));
      canvas.drawPath(area, fill);
    }

    Paint line(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final tokenPath = Path();
    for (var index = 0; index < tokens.length; index += 1) {
      final p = point(index, tokens[index].toDouble(), maxTokens.toDouble());
      if (index == 0) {
        tokenPath.moveTo(p.dx, p.dy);
      } else {
        tokenPath.lineTo(p.dx, p.dy);
      }
    }
    // Cost is proportional to tokens, so the two lines sit on the same path;
    // keep the token line soft and wide and the spend line dashed on top of it.
    canvas.drawPath(
      tokenPath,
      line(colorTokens.withValues(alpha: 0.5))..strokeWidth = 2.6,
    );

    if (maxCost > 0) {
      final costPath = Path();
      for (var index = 0; index < costs.length; index += 1) {
        final p = point(index, costs[index], maxCost);
        if (index == 0) {
          costPath.moveTo(p.dx, p.dy);
        } else {
          costPath.lineTo(p.dx, p.dy);
        }
      }
      _drawDashed(
        canvas,
        costPath,
        line(colorSpend)..strokeWidth = 1.6,
        dash: 7,
        gap: 5,
      );
    }

    canvas.restore();
    if (progress < 0.98) return;

    final index = selected;
    if (index == null || index < 0 || index >= tokens.length) return;
    final x = tokens.length == 1
        ? size.width / 2
        : size.width * index / (tokens.length - 1);
    canvas.drawLine(
      Offset(x, top),
      Offset(x, top + height),
      Paint()
        ..color = grid.withValues(alpha: 0.9)
        ..strokeWidth = 1,
    );
    final tokenPoint = point(
      index,
      tokens[index].toDouble(),
      maxTokens.toDouble(),
    );
    canvas.drawCircle(tokenPoint, 5, Paint()..color = surface);
    canvas.drawCircle(tokenPoint, 3.2, Paint()..color = colorTokens);
    if (maxCost > 0) {
      final costPoint = point(index, costs[index], maxCost);
      canvas.drawCircle(costPoint, 5, Paint()..color = surface);
      canvas.drawCircle(costPoint, 3.2, Paint()..color = colorSpend);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) =>
      oldDelegate.selected != selected ||
      oldDelegate.progress != progress ||
      oldDelegate.maxTokens != maxTokens ||
      oldDelegate.maxCost != maxCost ||
      !listEquals(oldDelegate.tokens, tokens) ||
      !listEquals(oldDelegate.costs, costs);
}

void _drawDashed(
  Canvas canvas,
  Path path,
  Paint paint, {
  double dash = 5,
  double gap = 3,
}) {
  for (final metric in path.computeMetrics()) {
    var distance = 0.0;
    while (distance < metric.length) {
      final end = math.min(distance + dash, metric.length);
      canvas.drawPath(metric.extractPath(distance, end), paint);
      distance = end + gap;
    }
  }
}

class _ModelShareCard extends StatelessWidget {
  const _ModelShareCard({
    required this.models,
    required this.currency,
    required this.intro,
  });

  final List<UsageBucket> models;
  final String currency;
  final Animation<double> intro;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = DataPalette.of(context);
    final useCost = models.any((model) => model.cost > 0);
    final sorted = [...models]
      ..sort(
        (left, right) => useCost
            ? right.cost.compareTo(left.cost)
            : right.tokens.compareTo(left.tokens),
      );
    final totalValue = sorted.fold<double>(
      0,
      (sum, model) => sum + (useCost ? model.cost : model.tokens.toDouble()),
    );
    if (totalValue <= 0) return const SizedBox.shrink();

    final entries = <_ShareEntry>[];
    final limited = sorted.take(4).toList();
    for (var index = 0; index < limited.length; index += 1) {
      final model = limited[index];
      final value = useCost ? model.cost : model.tokens.toDouble();
      entries.add(
        _ShareEntry(
          label: _modelName(model),
          value: value,
          share: value / totalValue,
          color: tone.shares[index % tone.shares.length],
        ),
      );
    }
    final rest = sorted.skip(limited.length);
    final restValue = rest.fold<double>(
      0,
      (sum, model) => sum + (useCost ? model.cost : model.tokens.toDouble()),
    );
    if (restValue > 0) {
      entries.add(
        _ShareEntry(
          label: '其他 ${rest.length} 个',
          value: restValue,
          share: restValue / totalValue,
          color: tone.shares.last,
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: _card(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '模型占比',
                style: context.textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                useCost ? '按成本' : '按 tokens',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 108,
                height: 108,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AnimatedBuilder(
                      animation: intro,
                      builder: (context, child) => CustomPaint(
                        size: const Size.square(108),
                        painter: _DonutPainter(
                          values: [for (final entry in entries) entry.value],
                          colors: [for (final entry in entries) entry.color],
                          track: palette.surfaceHigh,
                          progress: _introValue(intro, 0.14, 0.62),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          useCost
                              ? _money(totalValue, currency)
                              : _compact(totalValue.round()),
                          style: context.textTheme.titleMedium?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          useCost ? '总成本' : '总 tokens',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                            fontSize: 9.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  children: [
                    for (var i = 0; i < entries.length; i += 1) ...[
                      AnimatedBuilder(
                        animation: intro,
                        builder: (context, child) => Opacity(
                          opacity: _introValue(
                            intro,
                            0.24 + i * 0.06,
                            0.5 + i * 0.06,
                          ),
                          child: child,
                        ),
                        child: _ShareRow(entry: entries[i]),
                      ),
                      if (i != entries.length - 1) const SizedBox(height: 9),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShareEntry {
  const _ShareEntry({
    required this.label,
    required this.value,
    required this.share,
    required this.color,
  });

  final String label;
  final double value;
  final double share;
  final Color color;
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({required this.entry});

  final _ShareEntry entry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final percent = entry.share * 100;
    final percentLabel = percent >= 10
        ? '${percent.round()}%'
        : percent >= 1
        ? '${percent.toStringAsFixed(1)}%'
        : '<1%';
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: entry.color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            entry.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.bodySmall?.copyWith(
              fontSize: 11.5,
              color: palette.text,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          percentLabel,
          style: context.textTheme.labelSmall?.copyWith(
            color: palette.muted,
            fontSize: 10.5,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.values,
    required this.colors,
    required this.track,
    required this.progress,
  });

  final List<double> values;
  final List<Color> colors;
  final Color track;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (sum, value) => sum + value);
    const stroke = 13.0;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - stroke) / 2,
    );
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawCircle(rect.center, rect.width / 2, trackPaint);
    if (total <= 0 || progress <= 0) return;
    var start = -math.pi / 2 + (1 - progress) * 0.22;
    for (var index = 0; index < values.length; index += 1) {
      final sweep = values[index] / total * math.pi * 2 * progress;
      final gap = sweep > 0.12 ? 0.035 : 0.0;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = colors[index];
      canvas.drawArc(rect, start + gap / 2, sweep - gap, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      !listEquals(oldDelegate.values, values) ||
      !listEquals(oldDelegate.colors, colors);
}

class _TopModelsCard extends StatelessWidget {
  const _TopModelsCard({
    required this.models,
    required this.currency,
    required this.intro,
  });

  final List<UsageBucket> models;
  final String currency;
  final Animation<double> intro;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = DataPalette.of(context);
    final useCost = models.any((model) => model.cost > 0);
    final sorted = [...models]
      ..sort(
        (left, right) => useCost
            ? right.cost.compareTo(left.cost)
            : right.tokens.compareTo(left.tokens),
      );
    final totalValue = sorted.fold<double>(
      0,
      (sum, model) => sum + (useCost ? model.cost : model.tokens.toDouble()),
    );
    if (totalValue <= 0) return const SizedBox.shrink();
    final top = sorted.take(6).toList();
    final peak = useCost ? top.first.cost : top.first.tokens.toDouble();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: _card(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '模型排行',
                style: context.textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                useCost ? '按成本' : '按 tokens',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var index = 0; index < top.length; index += 1) ...[
            if (index > 0)
              Container(
                height: 1,
                color: palette.border.withValues(alpha: 0.6),
              ),
            _ModelRow(
              index: index,
              model: top[index],
              currency: currency,
              useCost: useCost,
              peak: peak,
              color: tone.shares[index % tone.shares.length],
              intro: intro,
            ),
          ],
        ],
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({
    required this.index,
    required this.model,
    required this.currency,
    required this.useCost,
    required this.peak,
    required this.color,
    required this.intro,
  });

  final int index;
  final UsageBucket model;
  final String currency;
  final bool useCost;
  final double peak;
  final Color color;
  final Animation<double> intro;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final value = useCost ? model.cost : model.tokens.toDouble();
    final share = peak <= 0 ? 0.0 : (value / peak).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 18,
            child: Text(
              '${index + 1}',
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.faint,
                fontSize: 10.5,
                height: 1.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _modelName(model),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: palette.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      useCost
                          ? _money(model.cost, currency)
                          : _compact(model.tokens),
                      style: context.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: palette.text,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 4,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColoredBox(color: palette.surfaceHigh),
                              AnimatedBuilder(
                                animation: intro,
                                builder: (context, child) =>
                                    FractionallySizedBox(
                                      alignment: Alignment.centerLeft,
                                      widthFactor:
                                          share *
                                          _introValue(
                                            intro,
                                            0.3 + index * 0.05,
                                            0.62 + index * 0.05,
                                          ),
                                      child: child,
                                    ),
                                child: ColoredBox(color: color),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_compact(model.tokens)} tokens · ${model.turns} 轮',
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.faint,
                        fontSize: 10,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RankCard extends StatelessWidget {
  const _RankCard({
    required this.title,
    required this.items,
    required this.totalTokens,
    required this.currency,
    this.showAvatar = false,
    required this.intro,
  });

  final String title;
  final List<UsageBucket> items;
  final int totalTokens;
  final String currency;
  final bool showAvatar;
  final Animation<double> intro;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final sorted = [...items]
      ..sort((left, right) => right.tokens - left.tokens);
    final peak = sorted.isEmpty ? 0 : sorted.first.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: _card(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: context.textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                _compact(totalTokens),
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var index = 0; index < sorted.length; index += 1) ...[
            if (index > 0)
              Divider(
                height: 1,
                thickness: 1,
                color: palette.border.withValues(alpha: 0.6),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  if (showAvatar) ...[
                    PetFace(
                      visual: resolvePet(
                        sorted[index].avatar ?? '',
                        emoji: sorted[index].emoji ?? '',
                        name: sorted[index].name ?? 'Agent',
                      ),
                      size: 26,
                      animate: false,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (showAvatar
                                  ? sorted[index].name
                                  : sorted[index].model) ??
                              (showAvatar ? '未绑定 Agent' : '未知模型'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: palette.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          showAvatar
                              ? '${sorted[index].turns} 轮 · ${_money(sorted[index].cost, currency)}'
                              : _money(sorted[index].cost, currency),
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _compact(sorted[index].tokens),
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.muted,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 44,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: AnimatedBuilder(
                        animation: intro,
                        builder: (context, child) => LinearProgressIndicator(
                          value: peak <= 0
                              ? 0
                              : (sorted[index].tokens / peak).clamp(0, 1) *
                                    _introValue(
                                      intro,
                                      0.32 + index * 0.05,
                                      0.64 + index * 0.05,
                                    ),
                          minHeight: 3,
                          backgroundColor: palette.surfaceHigh,
                          color: palette.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 90, 24, 24),
      children: [
        const Center(child: IconBadge(icon: AppIcons.barChart, size: 48)),
        const SizedBox(height: 16),
        Text(
          '还没有用量数据',
          textAlign: TextAlign.center,
          style: context.textTheme.titleMedium?.copyWith(fontSize: 16),
        ),
        const SizedBox(height: 6),
        Text(
          '发一条消息或运行一次任务后，这里会记录 token 消耗与成本。',
          textAlign: TextAlign.center,
          style: context.textTheme.bodySmall?.copyWith(
            color: palette.muted,
            height: 1.55,
          ),
        ),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
      children: [
        Icon(AppIcons.cloudOff, size: 36, color: palette.muted),
        const SizedBox(height: 14),
        Text(
          message,
          textAlign: TextAlign.center,
          style: context.textTheme.bodySmall?.copyWith(color: palette.danger),
        ),
        const SizedBox(height: 18),
        Center(
          child: SoftChip(label: '重试', icon: AppIcons.refresh, onTap: onRetry),
        ),
      ],
    );
  }
}

String _modelName(UsageBucket model) {
  final name = model.model?.trim() ?? '';
  return name.isEmpty ? '未知模型' : name;
}

String _compact(int value) {
  if (value >= 10000000) return '${(value / 1000000).round()}M';
  if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
  if (value >= 10000) return '${(value / 1000).round()}K';
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
  return '$value';
}

String _money(double value, String currency) {
  if (value <= 0) return '—';
  final symbol = currency == 'CNY' ? '¥' : '\$';
  if (value < 0.01) return '$symbol${value.toStringAsFixed(4)}';
  if (value < 1) return '$symbol${value.toStringAsFixed(3)}';
  return '$symbol${value.toStringAsFixed(2)}';
}

String _dayKey(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

String _dayLabel(String day) {
  final date = DateTime.tryParse(day);
  if (date == null) return '';
  return '${date.month}/${date.day}';
}
