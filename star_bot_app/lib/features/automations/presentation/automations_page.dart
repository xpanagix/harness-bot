import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_models.dart';
import '../../../core/providers.dart';
import '../../../theme/app_theme.dart';
import '../../../design/widgets/pet_face.dart';
import '../../../design/widgets/time_picker_sheet.dart';
import '../../chat/presentation/widgets/common.dart';
import '../../shared/presentation/page_nav.dart';
import 'package:star_bot_app/core/haptics.dart';

const _weekdays = [
  ('mon', '一'),
  ('tue', '二'),
  ('wed', '三'),
  ('thu', '四'),
  ('fri', '五'),
  ('sat', '六'),
  ('sun', '日'),
];

const _intervalPresets = [
  (30, '30 分钟'),
  (60, '1 小时'),
  (360, '6 小时'),
  (1440, '每天'),
];

class AutomationsPage extends ConsumerStatefulWidget {
  const AutomationsPage({super.key});

  @override
  ConsumerState<AutomationsPage> createState() => _AutomationsPageState();
}

class _AutomationsPageState extends ConsumerState<AutomationsPage>
    with WidgetsBindingObserver {
  List<AutomationInfo> _items = const [];
  List<BotInfo> _bots = const [];
  bool _loading = true;
  String? _error;
  String _runningId = '';
  Timer? _poll;
  String? _trackedRunId;
  int _trackedRunSince = 0;
  DateTime? _trackedDeadline;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load(quiet: true);
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait([api.automations(), api.bots()]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<AutomationInfo>;
        _bots = results[1] as List<BotInfo>;
        _loading = false;
        _error = null;
      });
      _syncPolling();
    } catch (error) {
      if (!mounted || quiet) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  void _beginTrackingRun(String id) {
    _trackedRunId = id;
    _trackedRunSince = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 2;
    _trackedDeadline = DateTime.now().add(const Duration(minutes: 15));
    _syncPolling();
  }

  void _syncPolling() {
    if (_trackedDeadline != null && DateTime.now().isAfter(_trackedDeadline!)) {
      _trackedRunId = null;
    }
    final tracked = _trackedRunId;
    if (tracked != null) {
      AutomationInfo? item;
      for (final one in _items) {
        if (one.id == tracked) {
          item = one;
          break;
        }
      }
      final settled =
          item != null &&
          item.lastStatus != null &&
          item.lastStatus != 'running' &&
          (item.lastRunTs ?? 0) >= _trackedRunSince;
      if (item == null || settled) {
        _trackedRunId = null;
        _trackedDeadline = null;
      }
    }
    final busy =
        _trackedRunId != null ||
        _items.any((item) => item.lastStatus == 'running');
    if (busy) {
      _poll ??= Timer.periodic(const Duration(seconds: 3), (_) {
        if (mounted) _load(quiet: true);
      });
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openEditor([AutomationInfo? item]) async {
    if (_bots.isEmpty) {
      _snack('先创建一个 Agent');
      return;
    }
    final result = await showAutomationEditorSheet(
      context,
      automation: item,
      bots: _bots,
    );
    if (result == null) return;
    _snack(result == 'deleted' ? '已删除' : '已保存');
    await _load();
  }

  Future<void> _toggle(AutomationInfo item, bool enabled) async {
    AppHaptics.selection();
    try {
      final updated = await ref
          .read(apiClientProvider)
          .updateAutomation(item.id, enabled: enabled);
      if (!mounted) return;
      setState(() {
        _items = [for (final one in _items) one.id == item.id ? updated : one];
      });
    } catch (error) {
      _snack('$error');
    }
  }

  Future<void> _runNow(AutomationInfo item) async {
    if (_runningId.isNotEmpty) return;
    AppHaptics.medium();
    setState(() => _runningId = item.id);
    try {
      await ref.read(apiClientProvider).runAutomation(item.id);
      if (!mounted) return;
      _snack('已开始运行');
      _beginTrackingRun(item.id);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (mounted) await _load(quiet: true);
    } catch (error) {
      _snack('$error');
    } finally {
      if (mounted) setState(() => _runningId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageNav(
              title: '自动化',
              onBack: () => context.pop(),
              trailing: IconButton(
                onPressed: () => _openEditor(),
                icon: Icon(AppIcons.add, size: 22, color: palette.text),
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
                    : ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                        children: [
                          const _Hero(),
                          const SizedBox(height: 18),
                          if (_items.isEmpty)
                            _EmptyState(onCreate: _openEditor)
                          else
                            for (final item in _items) ...[
                              _AutomationCard(
                                item: item,
                                running: _runningId == item.id,
                                onTap: () => _openEditor(item),
                                onToggle: (value) => _toggle(item, value),
                                onRun: () => _runNow(item),
                              ),
                              const SizedBox(height: 12),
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

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kRadiusLg),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.limeSoft, palette.cardTop],
        ),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.schedule, size: 12, color: palette.lime),
              const SizedBox(width: 6),
              Text(
                'AUTOMATIONS',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.muted,
                  letterSpacing: 1.5,
                  fontSize: 9,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '让 Agent 按时上班',
            style: context.textTheme.titleMedium?.copyWith(
              fontSize: 18,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '按天、按周或每隔几小时自动跑一次。任务在后端执行，关掉 App 也会继续。',
            style: context.textTheme.bodySmall?.copyWith(
              color: palette.muted,
              height: 1.55,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _AutomationCard extends StatelessWidget {
  const _AutomationCard({
    required this.item,
    required this.running,
    required this.onTap,
    required this.onToggle,
    required this.onRun,
  });

  final AutomationInfo item;
  final bool running;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final next = _nextLabel(item.nextRunTs);
    final status = _statusLabel(item);
    return AnimatedOpacity(
      duration: kAppDuration,
      opacity: item.enabled ? 1 : 0.62,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(kRadiusLg),
          border: Border.all(color: palette.border),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(kRadiusLg),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 11, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PetFace(
                        visual: resolvePet(
                          item.botAvatar,
                          emoji: item.botEmoji,
                        ),
                        size: 38,
                        animate: false,
                        semanticLabel: item.name,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${item.botName} · ${item.scheduleText}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.labelSmall?.copyWith(
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: item.enabled,
                        activeThumbColor: palette.onLimeFill,
                        activeTrackColor: palette.limeFill,
                        inactiveThumbColor: palette.muted,
                        inactiveTrackColor: palette.surfaceHigh,
                        onChanged: onToggle,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Divider(color: palette.border, height: 1),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        AppIcons.notifications,
                        size: 14,
                        color: palette.faint,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '下次 $next',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ),
                      SoftChip(
                        label: status.label,
                        color: status.color(palette),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: running ? null : onRun,
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: palette.limeFill,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: running
                              ? SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.onLimeFill,
                                  ),
                                )
                              : Text(
                                  '立即运行',
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: palette.onLimeFill,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                  if (item.lastError != null && item.lastError!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        item.lastError!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.danger,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusLg),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        children: [
          const IconBadge(icon: AppIcons.alarm, size: 44, iconSize: 20),
          const SizedBox(height: 13),
          Text(
            '还没有自动化',
            style: context.textTheme.titleMedium?.copyWith(fontSize: 15.5),
          ),
          const SizedBox(height: 6),
          Text(
            '比如「每天早上 9 点整理行业动态」，交给一个 Agent 定时执行。',
            textAlign: TextAlign.center,
            style: context.textTheme.bodySmall?.copyWith(
              color: palette.muted,
              height: 1.55,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          TapScale(
            onTap: onCreate,
            scale: 0.97,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: palette.limeFill,
                borderRadius: BorderRadius.circular(kRadiusMd),
              ),
              child: Text(
                '创建第一个',
                style: context.textTheme.labelLarge?.copyWith(
                  color: palette.onLimeFill,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      ),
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

class _StatusView {
  const _StatusView(this.label, this.color);

  final String label;
  final Color Function(StarPalette palette) color;
}

_StatusView _statusLabel(AutomationInfo item) {
  if (!item.enabled) return _StatusView('已暂停', (p) => p.muted);
  switch (item.lastStatus) {
    case 'running':
      return _StatusView('正在运行', (p) => p.lime);
    case 'ok':
      return _StatusView('上次成功', (p) => p.lime);
    case 'error':
      return _StatusView('上次失败', (p) => p.danger);
    case 'waiting':
      return _StatusView('等待审批', (p) => p.warning);
    case 'timeout':
      return _StatusView('上次超时', (p) => p.danger);
    case null:
    case '':
      return _StatusView('等待首次运行', (p) => p.muted);
    default:
      return _StatusView(item.lastStatus!, (p) => p.muted);
  }
}

String _nextLabel(int? ts) {
  if (ts == null) return '未排期';
  final date = DateTime.fromMillisecondsSinceEpoch(ts * 1000).toLocal();
  final now = DateTime.now();
  final hh = date.hour.toString().padLeft(2, '0');
  final mm = date.minute.toString().padLeft(2, '0');
  final startOfDay = DateTime(now.year, now.month, now.day);
  final days = DateTime(
    date.year,
    date.month,
    date.day,
  ).difference(startOfDay).inDays;
  if (days == 0) return '今天 $hh:$mm';
  if (days == 1) return '明天 $hh:$mm';
  if (days == 2) return '后天 $hh:$mm';
  const labels = ['日', '一', '二', '三', '四', '五', '六'];
  return '周${labels[date.weekday % 7]} $hh:$mm';
}

Future<String?> showAutomationEditorSheet(
  BuildContext context, {
  AutomationInfo? automation,
  required List<BotInfo> bots,
}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _AutomationEditor(automation: automation, bots: bots),
  );
}

class _AutomationEditor extends ConsumerStatefulWidget {
  const _AutomationEditor({required this.automation, required this.bots});

  final AutomationInfo? automation;
  final List<BotInfo> bots;

  @override
  ConsumerState<_AutomationEditor> createState() => _AutomationEditorState();
}

class _AutomationEditorState extends ConsumerState<_AutomationEditor> {
  late final TextEditingController _name;
  late final TextEditingController _prompt;
  late final TextEditingController _interval;
  late String _botId;
  late String _kind;
  late String _time;
  late Set<String> _days;
  late bool _enabled;
  bool _busy = false;
  String _notice = '';

  @override
  void initState() {
    super.initState();
    final item = widget.automation;
    _name = TextEditingController(text: item?.name ?? '');
    _prompt = TextEditingController(text: item?.prompt ?? '');
    _interval = TextEditingController(text: '${item?.intervalMinutes ?? 60}');
    _botId = item?.botId ?? (widget.bots.isEmpty ? '' : widget.bots.first.id);
    _kind = item?.scheduleKind ?? 'daily';
    _time = item?.timeOfDay ?? '09:00';
    _days = {
      ...(item == null || item.weekdays.isEmpty
          ? const ['mon', 'tue', 'wed', 'thu', 'fri']
          : item.weekdays),
    };
    _enabled = item?.enabled ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _prompt.dispose();
    _interval.dispose();
    super.dispose();
  }

  void _showMessage(String text) {
    setState(() => _notice = text);
  }

  int get _intervalMinutes {
    final value = int.tryParse(_interval.text.trim()) ?? 60;
    return value.clamp(5, 10080);
  }

  Future<void> _pickTime() async {
    final parts = _time.split(':');
    final initial = TimeOfDay(
      hour: (parts.length > 1 ? int.tryParse(parts[0]) : null) ?? 9,
      minute: (parts.length > 1 ? int.tryParse(parts[1]) : null) ?? 0,
    );
    final picked = await showStarTimePicker(context, initial: initial);
    if (picked == null || !mounted) return;
    setState(() {
      _time =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    final prompt = _prompt.text.trim();
    if (name.isEmpty) {
      _showMessage('给这个任务起个名字');
      return;
    }
    if (prompt.isEmpty) {
      _showMessage('写下要它做什么');
      return;
    }
    if (_botId.isEmpty) {
      _showMessage('先选择一个 Agent');
      return;
    }
    if (_kind == 'weekly' && _days.isEmpty) {
      _showMessage('至少选一天');
      return;
    }
    setState(() {
      _notice = '';
      _busy = true;
    });
    final draft = AutomationDraft(
      name: name,
      botId: _botId,
      prompt: prompt,
      scheduleKind: _kind,
      timeOfDay: _time,
      weekdays: _kind == 'weekly' ? _days.toList() : const [],
      intervalMinutes: _intervalMinutes,
      enabled: _enabled,
    );
    try {
      final api = ref.read(apiClientProvider);
      final item = widget.automation;
      if (item == null) {
        await api.createAutomation(draft);
      } else {
        await api.updateAutomation(item.id, draft: draft);
      }
      if (!mounted) return;
      AppHaptics.medium();
      Navigator.of(context).pop('saved');
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showMessage('$error');
    }
  }

  Future<void> _remove() async {
    final item = widget.automation;
    if (item == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除自动化'),
        content: const Text('删除后不再按计划运行，已产生的对话会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).deleteAutomation(item.id);
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showMessage('$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final screen = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        height: math.min(screen * 0.92, screen - 80),
        decoration: BoxDecoration(
          color: palette.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(color: palette.border),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 10, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.automation == null ? '新建自动化' : '编辑自动化',
                        style: context.textTheme.titleMedium?.copyWith(
                          fontSize: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        AppIcons.close,
                        size: 20,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
                  children: [
                    _Label('名称'),
                    _FieldBox(
                      child: TextField(
                        controller: _name,
                        maxLength: 30,
                        onChanged: (_) => setState(() => _notice = ''),
                        textInputAction: TextInputAction.next,
                        style: context.textTheme.bodyMedium,
                        decoration: InputDecoration(
                          hintText: '例如：每日行业简报',
                          counterText: '',
                          isDense: true,
                          border: InputBorder.none,
                          hintStyle: context.textTheme.bodyMedium?.copyWith(
                            color: palette.faint,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _Label('交给哪个 Agent'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final bot in widget.bots)
                          SoftChip(
                            label: bot.name,
                            avatar: PetFace(
                              visual: resolvePet(
                                bot.avatar,
                                emoji: bot.emoji,
                                name: bot.name,
                              ),
                              size: 15,
                              animate: false,
                            ),
                            selected: bot.id == _botId,
                            onTap: () => setState(() {
                              _notice = '';
                              _botId = bot.id;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _Label('要它做什么'),
                    _FieldBox(
                      child: TextField(
                        controller: _prompt,
                        maxLength: 1000,
                        minLines: 4,
                        maxLines: 7,
                        onChanged: (_) => setState(() => _notice = ''),
                        style: context.textTheme.bodyMedium?.copyWith(
                          height: 1.5,
                        ),
                        decoration: InputDecoration(
                          hintText: '例如：整理过去 24 小时的 AI 行业动态，按重要性排序，附来源链接。',
                          counterStyle: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          hintStyle: context.textTheme.bodyMedium?.copyWith(
                            color: palette.faint,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _Label('什么时候'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final entry in const [
                          ('daily', '每天'),
                          ('weekly', '每周'),
                          ('interval', '每隔'),
                        ])
                          SoftChip(
                            label: entry.$2,
                            selected: _kind == entry.$1,
                            onTap: () => setState(() {
                              _notice = '';
                              _kind = entry.$1;
                            }),
                          ),
                      ],
                    ),
                    if (_kind != 'interval') ...[
                      const SizedBox(height: 14),
                      _FieldBox(
                        child: InkWell(
                          onTap: _pickTime,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  AppIcons.accessTime,
                                  size: 16,
                                  color: palette.muted,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '运行时间',
                                    style: context.textTheme.bodyMedium,
                                  ),
                                ),
                                Text(
                                  _time,
                                  style: context.textTheme.bodyMedium?.copyWith(
                                    color: palette.lime,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (_kind == 'weekly') ...[
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          for (final day in _weekdays) ...[
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  AppHaptics.selection();
                                  setState(() {
                                    _notice = '';
                                    if (!_days.remove(day.$1)) {
                                      _days.add(day.$1);
                                    }
                                  });
                                },
                                behavior: HitTestBehavior.opaque,
                                child: AnimatedContainer(
                                  duration: kAppDuration,
                                  curve: kAppCurve,
                                  height: 38,
                                  margin: const EdgeInsets.only(right: 6),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _days.contains(day.$1)
                                        ? palette.limeSoft
                                        : palette.surfaceHigh,
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: _days.contains(day.$1)
                                          ? palette.lime.withValues(alpha: 0.5)
                                          : palette.border,
                                    ),
                                  ),
                                  child: Text(
                                    day.$2,
                                    style: context.textTheme.labelMedium
                                        ?.copyWith(
                                          color: _days.contains(day.$1)
                                              ? palette.text
                                              : palette.muted,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (_kind == 'interval') ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in _intervalPresets)
                            SoftChip(
                              label: preset.$2,
                              selected: _intervalMinutes == preset.$1,
                              onTap: () => setState(() {
                                _interval.text = '${preset.$1}';
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _FieldBox(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Text('自定义', style: context.textTheme.bodyMedium),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: _interval,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(5),
                                  ],
                                  textAlign: TextAlign.right,
                                  style: context.textTheme.bodyMedium?.copyWith(
                                    color: palette.text,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '分钟 · 5 到 10080',
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: palette.faint,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: palette.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('启用', style: context.textTheme.bodyMedium),
                                Text(
                                  '关闭后保留配置，不再自动运行',
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: palette.faint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _enabled,
                            activeThumbColor: palette.onLime,
                            activeTrackColor: palette.lime,
                            inactiveThumbColor: palette.muted,
                            inactiveTrackColor: palette.surfaceHigh,
                            onChanged: (value) {
                              AppHaptics.selection();
                              setState(() => _enabled = value);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (_notice.isNotEmpty) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _notice,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    GestureDetector(
                      onTap: _busy ? null : _save,
                      child: Container(
                        height: 48,
                        decoration: BoxDecoration(
                          color: _busy ? palette.surfaceHigh : palette.lime,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Center(
                          child: _busy
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.lime,
                                  ),
                                )
                              : Text(
                                  '保存',
                                  style: context.textTheme.labelLarge?.copyWith(
                                    color: palette.onLime,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    if (widget.automation != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Center(
                          child: TextButton(
                            onPressed: _busy ? null : _remove,
                            child: Text(
                              '删除这个自动化',
                              style: TextStyle(color: palette.danger),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: context.textTheme.labelSmall?.copyWith(
          color: context.palette.muted,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

class _FieldBox extends StatelessWidget {
  const _FieldBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: child,
    );
  }
}
