import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_models.dart';
import '../../../../core/providers.dart';
import '../../../../core/utils/format.dart';
import '../../../../design/widgets/app_toast.dart';
import '../../../../design/widgets/bot_visuals.dart';
import '../../../../design/widgets/brand_mark.dart';
import '../../../../design/widgets/pet_face.dart';
import '../../../../theme/app_theme.dart';
import '../chat_providers.dart';
import 'common.dart';

import 'package:star_bot_app/core/haptics.dart';

class SessionDrawer extends ConsumerStatefulWidget {
  const SessionDrawer({
    super.key,
    required this.onNewSession,
    required this.onNewSessionSettings,
    required this.onOpenSettings,
    required this.onEditBot,
    required this.onOpenArtifacts,
  });

  final VoidCallback onNewSession;
  final VoidCallback onNewSessionSettings;
  final VoidCallback onOpenSettings;
  final ValueChanged<BotInfo?> onEditBot;
  final VoidCallback onOpenArtifacts;

  @override
  ConsumerState<SessionDrawer> createState() => _SessionDrawerState();
}

class _SessionDrawerState extends ConsumerState<SessionDrawer> {
  final TextEditingController _search = TextEditingController();
  final Set<String> _selected = {};
  String _query = '';
  String _rawQuery = '';
  bool _batch = false;
  Timer? _searchTimer;
  List<SearchHit> _hits = const [];
  bool _searching = false;
  bool _searchFailed = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final raw = _search.text.trim();
      final value = raw.toLowerCase();
      if (value == _query) return;
      _query = value;
      _rawQuery = raw;
      _searchTimer?.cancel();
      _searchTimer = null;
      if (value.isEmpty) {
        setState(() {
          _hits = const [];
          _searching = false;
          _searchFailed = false;
        });
        return;
      }
      setState(() {
        _searching = true;
        _searchFailed = false;
      });
      _searchTimer = Timer(const Duration(milliseconds: 350), _runSearch);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(chatControllerProvider.notifier).refreshBots();
    });
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  List<SessionInfo> get _filtered {
    final sessions = ref.read(chatControllerProvider).sessions;
    if (_query.isEmpty) return sessions;
    return sessions
        .where((item) => item.title.toLowerCase().contains(_query))
        .toList();
  }

  Future<void> _runSearch() async {
    final raw = _rawQuery;
    if (raw.isEmpty) return;
    try {
      final hits = await ref.read(apiClientProvider).search(raw);
      if (!mounted || raw != _rawQuery) return;
      setState(() {
        _hits = hits;
        _searching = false;
        _searchFailed = false;
      });
    } catch (_) {
      if (!mounted || raw != _rawQuery) return;
      setState(() {
        _hits = const [];
        _searching = false;
        _searchFailed = true;
      });
    }
  }

  void _openHit(SearchHit hit) {
    FocusScope.of(context).unfocus();
    AppHaptics.selection();
    if (hit.isRoom) {
      final roomId = hit.roomId ?? '';
      if (roomId.isEmpty) return;
      final messageId = hit.messageId ?? '';
      Navigator.of(context).pop();
      final encoded = Uri.encodeComponent(roomId);
      context.push(
        messageId.isEmpty
            ? '/rooms?room=$encoded'
            : '/rooms?room=$encoded&message=${Uri.encodeComponent(messageId)}',
      );
      return;
    }
    final sessionId = hit.sessionId ?? '';
    if (sessionId.isEmpty) return;
    Navigator.of(context).pop();
    final controller = ref.read(chatControllerProvider.notifier);
    if (hit.isMessage && hit.seq != null) {
      unawaited(
        controller.openSession(
          sessionId,
          jumpSeq: hit.seq,
          jumpSource: hit.source ?? 'agent',
        ),
      );
    } else {
      unawaited(controller.openSession(sessionId));
    }
  }

  BotInfo? _botById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final bot in ref.read(chatControllerProvider).bots) {
      if (bot.id == id) return bot;
    }
    return null;
  }

  void _openSession(String id) {
    Navigator.of(context).pop();
    ref.read(chatControllerProvider.notifier).openSession(id);
  }

  void _toggleBatch() {
    AppHaptics.selection();
    setState(() {
      _batch = !_batch;
      _selected.clear();
    });
  }

  Future<void> _openBot(BotInfo bot) async {
    final config = ref.read(appConfigProvider);
    final controller = ref.read(chatControllerProvider.notifier);
    final activeId = ref.read(chatControllerProvider).current?.botId ?? '';
    final overlay = Overlay.of(context, rootOverlay: true);
    Navigator.of(context).pop();
    AppHaptics.selection();
    if (activeId == bot.id) {
      await controller.newSession(
        preset: 'auto',
        modelTier: config.modelTier,
        botId: '',
      );
      AppToast.showOn(overlay, '已退出该 Agent，回到自动模式');
      return;
    }
    final lastId = (bot.lastSession?['id'] ?? '').toString();
    if (lastId.isNotEmpty) {
      await controller.openSession(lastId);
      return;
    }
    await controller.newSession(
      preset: bot.preset.isEmpty ? 'auto' : bot.preset,
      modelTier: bot.model.isEmpty ? config.modelTier : bot.model,
      botId: bot.id,
    );
  }

  void _snack(String text) {
    AppToast.show(context, text);
  }

  Future<void> _showSessionMenu(SessionInfo session) async {
    AppHaptics.selection();
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _SessionMenuSheet(session: session),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'rename':
        await _rename(session);
      case 'pin':
        await ref.read(chatControllerProvider.notifier).togglePin(session.id);
      case 'batch':
        setState(() {
          _batch = true;
          _selected.clear();
        });
      case 'delete':
        await _delete(session);
    }
  }

  Future<void> _rename(SessionInfo session) async {
    final controller = TextEditingController(text: session.title);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        final palette = context.palette;
        return AlertDialog(
          title: const Text('重命名会话'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 60,
            style: context.textTheme.bodyLarge,
            decoration: InputDecoration(
              hintText: '会话标题',
              hintStyle: TextStyle(color: palette.faint),
              counterStyle: TextStyle(color: palette.faint),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('取消', style: TextStyle(color: palette.muted)),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: Text('保存', style: TextStyle(color: palette.lime)),
            ),
          ],
        );
      },
    );
    final text = result?.trim() ?? '';
    if (text.isNotEmpty) {
      await ref
          .read(chatControllerProvider.notifier)
          .renameSession(session.id, text);
      AppHaptics.selection();
    }
    controller.dispose();
  }

  Future<void> _delete(SessionInfo session) async {
    final palette = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除会话？'),
        content: Text(
          '「${session.title}」及其事件记录将被永久清除。',
          style: context.textTheme.bodyMedium?.copyWith(
            color: palette.muted,
            height: 1.55,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('取消', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('删除', style: TextStyle(color: palette.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    AppHaptics.medium();
    await ref.read(chatControllerProvider.notifier).deleteSession(session.id);
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) {
      _snack('请选择会话');
      return;
    }
    final palette = context.palette;
    final count = _selected.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除 $count 个会话'),
        content: Text(
          '会话、工作区与产物将一并删除，无法恢复。',
          style: context.textTheme.bodyMedium?.copyWith(
            color: palette.muted,
            height: 1.55,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('取消', style: TextStyle(color: palette.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('删除', style: TextStyle(color: palette.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    AppHaptics.medium();
    final failed = await ref
        .read(chatControllerProvider.notifier)
        .deleteSessions(_selected.toList());
    if (!mounted) return;
    setState(() {
      _batch = false;
      _selected.clear();
    });
    _snack(failed > 0 ? '$failed 个删除失败' : '已删除');
  }

  void _go(String route) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop();
    context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(chatControllerProvider);
    final config = ref.watch(appConfigProvider);
    final sessions = _filtered;
    final pinned = sessions.where((item) => item.pinned).toList();
    final recent = sessions.where((item) => !item.pinned).toList();
    final width = math.min(MediaQuery.sizeOf(context).width * 0.88, 360.0);

    return Drawer(
      width: width,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(24),
          ),
          border: Border(right: BorderSide(color: palette.border)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 6, 4),
                child: Row(
                  children: [
                    const BrandMark(size: 36),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _batch ? '批量管理' : 'Star Bot',
                            style: context.textTheme.titleMedium?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _batch ? '已选 ${_selected.length}' : '会话与智能体',
                            style: context.textTheme.labelSmall?.copyWith(
                              color: _batch ? palette.lilac : palette.muted,
                              letterSpacing: 0,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!_batch && state.sessions.isNotEmpty)
                      IconButton(
                        onPressed: _toggleBatch,
                        icon: Icon(
                          AppIcons.checklist,
                          size: 19,
                          color: palette.muted,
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
              if (state.bots.isNotEmpty && !_batch)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: SizedBox(
                    height: 84,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      children: [
                        for (final bot in state.bots)
                          _AgentTile(
                            bot: bot,
                            active: state.current?.botId == bot.id,
                            onTap: () => _openBot(bot),
                            onLongPress: () {
                              Navigator.of(context).pop();
                              widget.onEditBot(bot);
                            },
                          ),
                        _AgentTile(
                          bot: null,
                          active: false,
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onEditBot(null);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              if (!_batch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                  child: TapScale(
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onNewSession();
                    },
                    onLongPress: () {
                      Navigator.of(context).pop();
                      widget.onNewSessionSettings();
                    },
                    scale: 0.98,
                    child: Container(
                      height: 42,
                      decoration: BoxDecoration(
                        color: palette.text,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ChatPlusGlyph(size: 16, color: palette.bg),
                          const SizedBox(width: 7),
                          Text(
                            '新建会话',
                            style: context.textTheme.labelLarge?.copyWith(
                              color: palette.bg,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!_batch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    decoration: BoxDecoration(
                      color: palette.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.search, size: 17, color: palette.faint),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _search,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: palette.text,
                            ),
                            decoration: InputDecoration(
                              hintText: '搜索会话和消息',
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                              hintStyle: context.textTheme.bodySmall?.copyWith(
                                color: palette.faint,
                              ),
                            ),
                          ),
                        ),
                        if (_searching && _query.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: palette.muted,
                              ),
                            ),
                          ),
                        if (_query.isNotEmpty)
                          GestureDetector(
                            onTap: () => _search.clear(),
                            child: Icon(
                              AppIcons.close,
                              size: 15,
                              color: palette.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: _query.isNotEmpty && !_batch
                    ? _SearchResults(
                        query: _rawQuery,
                        hits: _hits,
                        searching: _searching,
                        failed: _searchFailed,
                        botFor: _botById,
                        onOpen: _openHit,
                        fallbackSessions: sessions,
                        onOpenSession: _openSession,
                      )
                    : sessions.isEmpty
                    ? _EmptyHistory(query: _query)
                    : ListView(
                        padding: EdgeInsets.fromLTRB(
                          10,
                          4,
                          10,
                          _batch ? 12 : 4,
                        ),
                        children: [
                          if (pinned.isNotEmpty) ...[
                            const _SectionLabel('置顶'),
                            for (final session in pinned)
                              _SessionTile(
                                session: session,
                                active: state.current?.id == session.id,
                                bot: _botFor(session),
                                batch: _batch,
                                selected: _selected.contains(session.id),
                                onTap: () => _batch
                                    ? _toggleSelect(session.id)
                                    : _openSession(session.id),
                                onMore: () => _showSessionMenu(session),
                              ),
                          ],
                          if (recent.isNotEmpty) ...[
                            const _SectionLabel('最近'),
                            for (final session in recent)
                              _SessionTile(
                                session: session,
                                active: state.current?.id == session.id,
                                bot: _botFor(session),
                                batch: _batch,
                                selected: _selected.contains(session.id),
                                onTap: () => _batch
                                    ? _toggleSelect(session.id)
                                    : _openSession(session.id),
                                onMore: () => _showSessionMenu(session),
                              ),
                          ],
                        ],
                      ),
              ),
              if (_batch)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: palette.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _toggleBatch,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.text,
                            side: BorderSide(color: palette.border),
                            minimumSize: const Size(0, 44),
                          ),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: _selected.isEmpty ? null : _deleteSelected,
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.danger,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: palette.surfaceHigh,
                            disabledForegroundColor: palette.faint,
                            minimumSize: const Size(0, 44),
                          ),
                          child: Text('删除 ${_selected.length}'),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                _DrawerLink(
                  icon: AppIcons.groups,
                  label: '房间',
                  onTap: () => _go('/rooms'),
                ),
                _DrawerLink(
                  icon: AppIcons.schedule,
                  label: '自动化',
                  onTap: () => _go('/automations'),
                ),
                _DrawerLink(
                  icon: AppIcons.barChart,
                  label: '用量',
                  onTap: () => _go('/usage'),
                ),
                _DrawerLink(
                  icon: AppIcons.star,
                  label: '收藏',
                  onTap: () => _go('/favorites'),
                ),
                if (state.current != null)
                  _DrawerLink(
                    icon: AppIcons.folderOpen,
                    label: '产物',
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      Navigator.of(context).pop();
                      widget.onOpenArtifacts();
                    },
                  ),
                _DrawerLink(
                  icon: AppIcons.settings,
                  label: '设置',
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    Navigator.of(context).pop();
                    widget.onOpenSettings();
                  },
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: palette.border)),
                  ),
                  child: Row(
                    children: [
                      ConnectionDot(connected: state.connected, size: 8),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.connected ? '已连接' : '未连接',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: state.connected
                                ? palette.text
                                : palette.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          AppHaptics.selection();
                          final next = config.themeMode == 'dark'
                              ? 'light'
                              : 'dark';
                          ref
                              .read(appConfigProvider.notifier)
                              .setThemeMode(next);
                        },
                        icon: Icon(
                          config.themeMode == 'dark'
                              ? AppIcons.lightMode
                              : AppIcons.darkMode,
                          size: 19,
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _toggleSelect(String id) {
    AppHaptics.selection();
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  BotInfo? _botFor(SessionInfo session) {
    final id = session.botId;
    if (id == null || id.isEmpty) return null;
    for (final bot in ref.read(chatControllerProvider).bots) {
      if (bot.id == id) return bot;
    }
    return null;
  }
}

class _AgentTile extends StatelessWidget {
  const _AgentTile({
    required this.bot,
    required this.active,
    required this.onTap,
    this.onLongPress,
  });

  final BotInfo? bot;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = bot == null
        ? palette.limeTone
        : accentForBot(bot!.avatar, bot!.emoji, palette);
    final motion = bot == null
        ? PetMotion.idle
        : petMotionFor(status: (bot!.lastSession?['status'] ?? '').toString());
    return TapScale(
      onTap: onTap,
      onLongPress: onLongPress,
      scale: 0.94,
      child: Container(
        width: 62,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          children: [
            if (bot == null)
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.surfaceHigh,
                  borderRadius: BorderRadius.circular(42 * 0.3),
                  border: Border.all(color: palette.border),
                ),
                child: Icon(AppIcons.add, size: 19, color: palette.muted),
              )
            else
              AgentBadge(
                avatar: bot!.avatar,
                emoji: bot!.emoji,
                name: bot!.name,
                size: 42,
                selected: active,
                motion: motion,
                showStatus: motion != PetMotion.idle,
              ),
            const SizedBox(height: 5),
            Text(
              bot?.name ?? '新建',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: context.textTheme.labelSmall?.copyWith(
                color: active ? tone.color : palette.muted,
                fontSize: 9,
                letterSpacing: 0.1,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerLink extends StatelessWidget {
  const _DrawerLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      scale: 0.99,
      haptic: false,
      child: Container(
        height: 38,
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: palette.border)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: palette.muted),
            const SizedBox(width: 10),
            Text(
              label,
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.text,
                fontSize: 12.5,
              ),
            ),
            const Spacer(),
            Icon(AppIcons.chevronRight, size: 17, color: palette.faint),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
      child: Text(
        text,
        style: context.textTheme.labelSmall?.copyWith(
          color: context.palette.muted,
          letterSpacing: 0,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.active,
    this.bot,
    required this.batch,
    required this.selected,
    required this.onTap,
    required this.onMore,
  });

  final SessionInfo session;
  final bool active;
  final BotInfo? bot;
  final bool batch;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final statusColor = session.isRunning
        ? palette.lime
        : session.needsConfirmation
        ? palette.warning
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TapScale(
        onTap: onTap,
        onLongPress: batch ? null : onMore,
        scale: 0.985,
        child: AnimatedContainer(
          duration: kAppDuration,
          curve: kAppCurve,
          padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
          decoration: BoxDecoration(
            color: selected
                ? palette.dangerSoft
                : active
                ? palette.surfaceHigh
                : Colors.transparent,
            borderRadius: BorderRadius.circular(kRadiusMd),
            border: Border.all(
              color: selected
                  ? palette.danger.withValues(alpha: 0.3)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              if (statusColor != null)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(right: 9),
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: active
                            ? palette.text
                            : palette.text.withValues(alpha: 0.86),
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (bot != null) ...[
                          PetFace(
                            visual: resolvePet(
                              bot!.avatar,
                              emoji: bot!.emoji,
                              name: bot!.name,
                            ),
                            size: 11,
                            animate: false,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          presetLabel(session.preset),
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                            fontSize: 10,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 2,
                          height: 2,
                          decoration: BoxDecoration(
                            color: palette.faint,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          relativeTime(session.updatedAt),
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                            fontSize: 10,
                          ),
                        ),
                        if (session.pinned) ...[
                          const SizedBox(width: 6),
                          Icon(
                            AppIcons.pushPin,
                            size: 10,
                            color: palette.faint,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (batch)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: AnimatedContainer(
                    duration: kAppDuration,
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: selected ? palette.danger : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? palette.danger : palette.faint,
                        width: 1.5,
                      ),
                    ),
                    child: selected
                        ? const Icon(
                            AppIcons.check,
                            size: 14,
                            color: Colors.white,
                          )
                        : null,
                  ),
                )
              else
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onMore,
                  icon: Icon(
                    AppIcons.moreHoriz,
                    size: 18,
                    color: active ? palette.muted : palette.faint,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.query,
    required this.hits,
    required this.searching,
    required this.failed,
    required this.botFor,
    required this.onOpen,
    required this.fallbackSessions,
    required this.onOpenSession,
  });

  final String query;
  final List<SearchHit> hits;
  final bool searching;
  final bool failed;
  final BotInfo? Function(String? id) botFor;
  final ValueChanged<SearchHit> onOpen;
  final List<SessionInfo> fallbackSessions;
  final ValueChanged<String> onOpenSession;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (searching && hits.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(height: 14),
            Text(
              '正在搜索「$query」',
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.muted,
              ),
            ),
          ],
        ),
      );
    }
    if (failed) {
      if (fallbackSessions.isEmpty) {
        return _SearchEmpty(
          icon: AppIcons.cloudOff,
          title: '搜索暂时不可用',
          hint: '请检查连接后重试',
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 12),
        children: [
          const _SectionLabel('仅匹配会话标题'),
          for (final session in fallbackSessions)
            _FallbackSessionTile(
              session: session,
              onTap: () => onOpenSession(session.id),
            ),
        ],
      );
    }
    if (hits.isEmpty) {
      return _SearchEmpty(
        icon: AppIcons.searchOff,
        title: '没有匹配的结果',
        hint: '换个关键词试试',
      );
    }
    final sessions = hits.where((hit) => hit.isSession).toList();
    final messages = hits.where((hit) => hit.isMessage).toList();
    final rooms = hits.where((hit) => hit.isRoom).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 12),
      children: [
        if (sessions.isNotEmpty) ...[
          const _SectionLabel('会话'),
          for (final hit in sessions)
            _SearchTile(
              hit: hit,
              bot: botFor(hit.botId),
              onTap: () => onOpen(hit),
            ),
        ],
        if (messages.isNotEmpty) ...[
          const _SectionLabel('消息'),
          for (final hit in messages)
            _SearchTile(
              hit: hit,
              bot: botFor(hit.botId),
              onTap: () => onOpen(hit),
            ),
        ],
        if (rooms.isNotEmpty) ...[
          const _SectionLabel('房间'),
          for (final hit in rooms)
            _SearchTile(hit: hit, bot: null, onTap: () => onOpen(hit)),
        ],
      ],
    );
  }
}

class _SearchTile extends StatelessWidget {
  const _SearchTile({
    required this.hit,
    required this.bot,
    required this.onTap,
  });

  final SearchHit hit;
  final BotInfo? bot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isRoom = hit.isRoom;
    final isSession = hit.isSession;
    final label = isRoom
        ? '房间'
        : isSession
        ? '会话'
        : hit.source == 'user'
        ? '你的消息'
        : '回复';
    final seedAvatar = isRoom ? (hit.botAvatar ?? '') : (bot?.avatar ?? '');
    final seedEmoji = isRoom ? (hit.botEmoji ?? '') : (bot?.emoji ?? '');
    final seedName = isRoom ? (hit.botName ?? '房间') : (bot?.name ?? 'Star Bot');
    final visual = seedAvatar.isEmpty && seedEmoji.isEmpty
        ? null
        : resolvePet(seedAvatar, emoji: seedEmoji, name: seedName);
    final time = relativeTime(hit.ts);
    return TapScale(
      onTap: onTap,
      scale: 0.985,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kRadiusMd),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.surfaceHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: visual != null
                  ? PetFace(visual: visual, size: 22, animate: false)
                  : Icon(
                      isRoom
                          ? AppIcons.groups
                          : isSession
                          ? AppIcons.forum
                          : AppIcons.description,
                      size: 17,
                      color: palette.muted,
                    ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          hit.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodyMedium?.copyWith(
                            color: palette.text,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (time.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          time,
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isSession ? '会话标题匹配' : hit.snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.muted,
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.faint,
                      fontSize: 9.5,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 17, color: palette.faint),
          ],
        ),
      ),
    );
  }
}

class _FallbackSessionTile extends StatelessWidget {
  const _FallbackSessionTile({required this.session, required this.onTap});

  final SessionInfo session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      scale: 0.985,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            Icon(AppIcons.forum, size: 16, color: palette.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                session.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: palette.text,
                  fontSize: 13.5,
                ),
              ),
            ),
            Text(
              relativeTime(session.updatedAt),
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.faint,
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchEmpty extends StatelessWidget {
  const _SearchEmpty({
    required this.icon,
    required this.title,
    required this.hint,
  });

  final IconData icon;
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28, color: palette.faint),
          const SizedBox(height: 12),
          Text(
            title,
            style: context.textTheme.bodySmall?.copyWith(color: palette.muted),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: context.textTheme.labelSmall?.copyWith(color: palette.faint),
          ),
        ],
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              query.isEmpty ? AppIcons.forum : AppIcons.searchOff,
              size: 30,
              color: palette.faint,
            ),
            const SizedBox(height: 12),
            Text(
              query.isEmpty ? '还没有会话' : '没有匹配的会话',
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.muted,
              ),
            ),
            if (query.isEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '开始第一次对话吧',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SessionMenuSheet extends StatelessWidget {
  const _SessionMenuSheet({required this.session});

  final SessionInfo session;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kRadiusXl),
        ),
        border: Border.all(color: palette.border),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SheetHandle(),
              const SizedBox(height: 14),
              _MenuRow(
                icon: AppIcons.edit,
                label: '重命名',
                onTap: () => Navigator.of(context).pop('rename'),
              ),
              _MenuRow(
                icon: session.pinned ? AppIcons.pushPin : AppIcons.pushPin,
                label: session.pinned ? '取消置顶' : '置顶会话',
                onTap: () => Navigator.of(context).pop('pin'),
              ),
              _MenuRow(
                icon: AppIcons.checklist,
                label: '批量管理',
                onTap: () => Navigator.of(context).pop('batch'),
              ),
              _MenuRow(
                icon: AppIcons.deleteOutline,
                label: '删除会话',
                danger: true,
                onTap: () => Navigator.of(context).pop('delete'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = danger ? palette.danger : palette.text;
    return TapScale(
      onTap: onTap,
      scale: 0.98,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
        decoration: BoxDecoration(
          color: danger ? palette.dangerSoft : palette.surfaceHigh,
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(
            color: danger
                ? palette.danger.withValues(alpha: 0.2)
                : palette.border,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 12),
            Text(
              label,
              style: context.textTheme.bodyMedium?.copyWith(
                color: color,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
