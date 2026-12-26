import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/tts.dart';
import '../../../design/widgets/app_toast.dart';
import '../../../design/widgets/pet_face.dart';
import '../../../theme/app_theme.dart';
import '../../agents/presentation/bot_editor_sheet.dart';
import '../domain/chat_models.dart';
import '../domain/chat_reducer.dart';
import 'chat_providers.dart';
import 'widgets/approval_card.dart';
import 'widgets/artifacts_sheet.dart';
import 'widgets/common.dart';
import 'widgets/composer.dart';
import 'widgets/empty_state.dart';
import 'widgets/markdown_body.dart';
import 'widgets/message_tile.dart';
import 'widgets/new_session_sheet.dart';
import 'widgets/session_drawer.dart';

import 'package:star_bot_app/core/haptics.dart';

bool _selectable(UiMessage message) {
  if (message.role != MessageRole.user &&
      message.role != MessageRole.assistant) {
    return false;
  }
  return message.content.trim().isNotEmpty || message.attachments.isNotEmpty;
}

/// 聊天页是否处于最上层，用于判断完成通知要不要打断当前页面。
final ValueNotifier<bool> chatRouteVisible = ValueNotifier<bool>(false);

final RouteObserver<PageRoute<dynamic>> appRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key});

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> with RouteAware {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scroll = ScrollController();
  final ComposerPanelController _composerPanel = ComposerPanelController();
  final Map<String, GlobalKey> _messageKeys = {};
  bool _stick = true;
  double _panelExtra = 0;
  String _highlightId = '';
  Timer? _highlightTimer;
  bool _selecting = false;
  final Set<String> _selected = {};
  bool _routeSubscribed = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!_routeSubscribed && route is PageRoute) {
      appRouteObserver.subscribe(this, route);
      _routeSubscribed = true;
      chatRouteVisible.value = route.isCurrent;
    }
  }

  @override
  void didPushNext() => chatRouteVisible.value = false;

  @override
  void didPopNext() => chatRouteVisible.value = true;

  @override
  void dispose() {
    if (_routeSubscribed) appRouteObserver.unsubscribe(this);
    _composerPanel.dispose();
    _highlightTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final gap = position.maxScrollExtent - position.pixels;
    final stick = gap < 120;
    if (stick != _stick) {
      setState(() => _stick = stick);
    }
  }

  void _scheduleBottom({bool animated = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if ((_scroll.position.pixels - target).abs() < 2) return;
      if (animated) {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 320),
          curve: kAppCurve,
        );
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  void _onPanelHeight(double height) {
    if (!mounted) return;
    if ((height - _panelExtra).abs() < 0.5) return;
    setState(() => _panelExtra = height);
    if (_stick) _scheduleBottom();
  }

  GlobalKey _messageKey(String id) =>
      _messageKeys.putIfAbsent(id, GlobalKey.new);

  void _jumpToMessage(int seq, String source) {
    final targetId = '${source == 'user' ? 'user' : 'assistant'}-$seq';
    _highlightTimer?.cancel();
    _highlightTimer = null;
    if (!mounted) return;
    setState(() {
      _stick = false;
      _highlightId = targetId;
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _attemptJump(targetId, 0),
    );
  }

  void _maybeAutoRead() {
    final config = ref.read(appConfigProvider);
    if (!config.autoRead) return;
    final messages = ref.read(chatControllerProvider).messages;
    for (final message in messages.reversed) {
      if (message.role != MessageRole.assistant) continue;
      final text = message.content.trim();
      if (text.isEmpty) continue;
      unawaited(TtsService.speak(text, rate: config.ttsRate, id: message.id));
      return;
    }
  }

  void _jumpToIndex(int index) {
    final messages = ref.read(chatControllerProvider).messages;
    if (index < 0 || index >= messages.length) return;
    AppHaptics.selection();
    final target = messages[index];
    _highlightTimer?.cancel();
    setState(() {
      _stick = false;
      _highlightId = target.id;
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _attemptJump(target.id, 0),
    );
  }

  // ListView.builder 只构建可视区域，先用已构建消息的实测偏移推算目标位置，
  // 再逐帧校正，避免为整段历史建索引。
  void _attemptJump(String targetId, int attempt) {
    if (!mounted || !_scroll.hasClients) return;
    final messages = ref.read(chatControllerProvider).messages;
    final target = messages.indexWhere((message) => message.id == targetId);
    if (target < 0) {
      _clearHighlight();
      return;
    }
    final position = _scroll.position;
    final targetContext = _messageKeys[targetId]?.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.22,
        duration: const Duration(milliseconds: 280),
        curve: kAppCurve,
      );
      _highlightTimer = Timer(const Duration(milliseconds: 1900), () {
        if (mounted) _clearHighlight();
      });
      return;
    }
    if (attempt >= 6) {
      _clearHighlight();
      return;
    }

    if (attempt == 0) {
      final count = messages.length;
      final ratio = count <= 1 ? 0.0 : target / (count - 1);
      _scroll.jumpTo(
        (position.maxScrollExtent * ratio)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble(),
      );
    } else {
      final built = <({int index, double offset})>[];
      for (var index = 0; index < messages.length; index += 1) {
        final context = _messageKeys[messages[index].id]?.currentContext;
        final box = context?.findRenderObject();
        if (box is! RenderBox || !box.attached) continue;
        final offset = RenderAbstractViewport.of(box)
            .getOffsetToReveal(box, 0)
            .offset;
        built.add((index: index, offset: offset));
      }
      if (built.isEmpty) return;
      built.sort((left, right) => left.index.compareTo(right.index));
      final first = built.first;
      final last = built.last;
      final span = last.index - first.index;
      final average = span > 0
          ? (last.offset - first.offset) / span
          : position.viewportDimension * 0.5;
      var nearest = built.first;
      for (final item in built) {
        if ((item.index - target).abs() < (nearest.index - target).abs()) {
          nearest = item;
        }
      }
      final next =
          nearest.offset +
          (target - nearest.index) * average -
          position.viewportDimension * 0.18;
      _scroll.jumpTo(next.clamp(0.0, position.maxScrollExtent).toDouble());
    }
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _attemptJump(targetId, attempt + 1),
    );
  }

  void _clearHighlight() {
    _highlightTimer?.cancel();
    _highlightTimer = null;
    if (!mounted || _highlightId.isEmpty) return;
    setState(() => _highlightId = '');
  }

  void _openDrawer() {
    AppHaptics.selection();
    _scaffoldKey.currentState?.openDrawer();
  }

  void _openSettings() {
    context.push('/settings');
  }

  Future<void> _showMore() async {
    AppHaptics.selection();
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _MoreSheet(
        canSelect: ref.read(chatControllerProvider).messages.any(_selectable),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'refresh':
        final id = ref.read(chatControllerProvider).current?.id;
        if (id == null || id.isEmpty) {
          await ref.read(chatControllerProvider.notifier).bootstrap();
        } else {
          await ref
              .read(chatControllerProvider.notifier)
              .openSession(id, quiet: true);
        }
      case 'artifacts':
        final id = ref.read(chatControllerProvider).current?.id;
        if (id == null || id.isEmpty) return;
        showArtifactsSheet(context, sessionId: id);
      case 'new_settings':
        showNewSessionSheet(context);
      case 'compact':
        final ok = await ref
            .read(chatControllerProvider.notifier)
            .compactSession();
        if (ok) _scheduleBottom();
      case 'select':
        AppHaptics.selection();
        setState(() {
          _selecting = true;
          _selected.clear();
        });
      case 'settings':
        _openSettings();
    }
  }

  void _toggleSelect(String id) {
    AppHaptics.selection();
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _exitSelection() {
    if (!_selecting) return;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _selectAll() {
    final selectable = ref
        .read(chatControllerProvider)
        .messages
        .where(_selectable)
        .map((message) => message.id)
        .toList();
    AppHaptics.selection();
    setState(() {
      if (_selected.length == selectable.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(selectable);
      }
    });
  }

  List<UiMessage> _selectedMessages() {
    return ref
        .read(chatControllerProvider)
        .messages
        .where((message) => _selected.contains(message.id))
        .toList();
  }

  String _selectionText(List<UiMessage> messages, String assistantName) {
    final now = DateTime.now();
    final stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final title = (ref.read(chatControllerProvider).current?.title ?? '')
        .trim();
    final buffer = StringBuffer(
      '# ${title.isEmpty ? 'Star Bot 对话' : title}\n\n',
    );
    buffer.write('> 导出自 Star Bot · $stamp · ${messages.length} 条消息\n\n');
    for (final message in messages) {
      final isUser = message.role == MessageRole.user;
      final label = isUser
          ? '你'
          : (assistantName.isEmpty ? 'Star Bot' : assistantName);
      final ts = message.ts;
      final clock =
          '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}';
      buffer.write('**$label** · $clock\n\n');
      if (message.references.isNotEmpty) {
        buffer.write(
          '> 引用：${message.references.map((item) => item.title).join('、')}\n\n',
        );
      }
      final content = message.content.trim();
      if (content.isNotEmpty) buffer.write('$content\n\n');
      if (message.attachments.isNotEmpty) {
        buffer.write(
          '附件：${message.attachments.map((item) => item.name).join('、')}\n\n',
        );
      }
      buffer.write('---\n\n');
    }
    return '${buffer.toString().trimRight()}\n';
  }

  String _selectionFileName({String extension = 'md'}) {
    final title = (ref.read(chatControllerProvider).current?.title ?? '')
        .trim();
    final safe = (title.isEmpty ? 'star-bot' : title).replaceAll(
      RegExp(r'[\\/:*?"<>|\s]+'),
      '-',
    );
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    return '$safe-$stamp.$extension';
  }

  Future<void> _copySelection(String assistantName) async {
    final messages = _selectedMessages();
    if (messages.isEmpty) return;
    final text = _selectionText(messages, assistantName);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    AppHaptics.medium();
    AppToast.show(context, '已复制 ${messages.length} 条消息');
  }

  Future<void> _exportSelection(String assistantName) async {
    final messages = _selectedMessages();
    if (messages.isEmpty) return;
    final text = _selectionText(messages, assistantName);
    try {
      final uri = await FilePicker.saveFile(
        fileName: _selectionFileName(),
        bytes: Uint8List.fromList(utf8.encode(text)),
        mimeType: 'text/markdown',
        dialogTitle: '导出对话',
      );
      if (!mounted) return;
      if (uri == null) return;
      AppHaptics.medium();
      _exitSelection();
      AppToast.show(context, '已导出 Markdown');
    } catch (error) {
      if (!mounted) return;
      AppToast.show(context, '导出失败：$error');
    }
  }

  Future<void> _exportSelectionImage(String assistantName) async {
    final messages = _selectedMessages();
    if (messages.isEmpty) return;
    final palette = context.palette;
    final theme = Theme.of(context);
    final rawTitle = (ref.read(chatControllerProvider).current?.title ?? '')
        .trim();
    final key = GlobalKey();
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -4000,
        top: 0,
        child: Material(
          color: palette.bg,
          child: SizedBox(
            width: 720,
            child: RepaintBoundary(
              key: key,
              child: _ExportCard(
                title: rawTitle.isEmpty ? 'Star Bot 对话' : rawTitle,
                assistantName: assistantName,
                messages: messages,
                palette: palette,
                textTheme: theme.textTheme,
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = key.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final ratio = boundary.size.height > 4000 ? 1.0 : 2.0;
      final image = await boundary.toImage(pixelRatio: ratio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      final uri = await FilePicker.saveFile(
        fileName: _selectionFileName(extension: 'png'),
        bytes: data.buffer.asUint8List(),
        mimeType: 'image/png',
        dialogTitle: '导出对话图片',
      );
      if (!mounted) return;
      if (uri == null) return;
      AppHaptics.medium();
      _exitSelection();
      AppToast.show(context, '已导出图片');
    } catch (error) {
      if (!mounted) return;
      AppToast.show(context, '导出失败：$error');
    } finally {
      entry.remove();
    }
  }

  Future<bool> _send(String text) async {
    if (text.trim() == '/compact') {
      final ok = await ref
          .read(chatControllerProvider.notifier)
          .compactSession();
      if (ok) _scheduleBottom();
      return true;
    }
    final ok = await ref
        .read(chatControllerProvider.notifier)
        .sendMessage(text);
    if (ok) _scheduleBottom();
    return ok;
  }

  Future<void> _approve() async {
    AppHaptics.medium();
    await ref.read(chatControllerProvider.notifier).resolveApproval('approve');
  }

  Future<void> _reject() async {
    AppHaptics.heavy();
    await ref.read(chatControllerProvider.notifier).resolveApproval('reject');
  }

  void _showError(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
    ref.read(chatControllerProvider.notifier).clearError();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(chatControllerProvider);

    ref.listen(chatControllerProvider.select((value) => value.lastError), (
      previous,
      next,
    ) {
      if (next == null || next.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showError(next));
    });

    ref.listen(chatControllerProvider.select((value) => value.current?.id), (
      previous,
      next,
    ) {
      if (next == null || next == previous) return;
      _messageKeys.clear();
      _clearHighlight();
      _stick = true;
      if (_selecting) {
        _selecting = false;
        _selected.clear();
      }
      _scheduleBottom();
    });

    ref.listen(chatControllerProvider, (previous, next) {
      if (previous == null) return;
      if (_stick) {
        final previousLength = previous.messages.length;
        final nextLength = next.messages.length;
        final grew = nextLength > previousLength;
        final streaming = next.streamingId.isNotEmpty;
        if (grew || streaming) _scheduleBottom();
      }
    });

    ref.listen(
      chatControllerProvider.select(
        (value) => (value.jumpSeq, value.jumpSource),
      ),
      (previous, next) {
        final seq = next.$1;
        if (seq == null) return;
        ref.read(chatControllerProvider.notifier).clearJump();
        _jumpToMessage(seq, next.$2);
      },
    );

    ref.listen(chatControllerProvider.select((value) => value.status), (
      previous,
      next,
    ) {
      if (previous == null || previous == next) return;
      if (next == 'idle' &&
          (previous == 'running' || previous == 'waiting_confirmation')) {
        _maybeAutoRead();
      }
    });

    if (_stick && state.messages.isNotEmpty) {
      _scheduleBottom();
    }

    final current = state.current;
    final bot = state.currentBot;
    final pet = bot == null
        ? starBotPet()
        : resolvePet(bot.avatar, emoji: bot.emoji, name: bot.name);
    final assistantName = (bot?.name ?? '').trim().isEmpty
        ? 'Star Bot'
        : bot!.name;
    final toolRunning = state.messages.any(
      (message) =>
          message.toolSteps.any((step) => step.status == ToolStatus.running),
    );
    String? runningTool;
    for (final message in state.messages.reversed) {
      for (final step in message.toolSteps.reversed) {
        if (step.status != ToolStatus.running) continue;
        runningTool = step.name;
        break;
      }
      if (runningTool != null) break;
    }
    if (runningTool == null && state.pendingTool.isNotEmpty) {
      runningTool = state.pendingTool;
    }
    final petMotion = petMotionFor(
      status: state.status,
      toolRunning: toolRunning,
      streaming: state.messages.any((message) => message.streaming),
      offline: !state.connected && current != null,
    );
    final showEmpty =
        !state.booting && !state.loadingSession && state.messages.isEmpty;
    final onboarded = ref.watch(
      appConfigProvider.select((value) => value.onboarded),
    );

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: palette.bg,
      resizeToAvoidBottomInset: true,
      drawerScrimColor: Colors.black.withValues(alpha: 0.22),
      drawer: SessionDrawer(
        onNewSession: () =>
            ref.read(chatControllerProvider.notifier).newSession(),
        onNewSessionSettings: () => showNewSessionSheet(context),
        onOpenSettings: _openSettings,
        onEditBot: (bot) => showBotEditorSheet(context, bot: bot),
        onOpenArtifacts: () {
          final id = ref.read(chatControllerProvider).current?.id;
          if (id == null || id.isEmpty) return;
          showArtifactsSheet(context, sessionId: id);
        },
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (_selecting)
              _SelectNavBar(
                count: _selected.length,
                allSelected:
                    state.messages.where(_selectable).length ==
                        _selected.length &&
                    _selected.isNotEmpty,
                onCancel: _exitSelection,
                onSelectAll: _selectAll,
              )
            else
              _NavBar(
                title: (state.currentBot?.name ?? '').trim().isEmpty
                    ? 'Star Bot'
                    : state.currentBot!.name,
                pet: pet,
                motion: petMotion,
                runningTool: runningTool,
                onMenu: _openDrawer,
                onTitleTap: () => _composerPanel.openEffort(),
                onNew: () =>
                    ref.read(chatControllerProvider.notifier).newSession(),
                onMore: _showMore,
              ),
            if (!state.connected && current != null && !state.booting)
              _OfflineStrip(
                onRetry: () =>
                    ref.read(chatControllerProvider.notifier).bootstrap(),
                onSettings: _openSettings,
              ),
            Expanded(
              child: Stack(
                children: [
                  if (state.booting && state.messages.isEmpty)
                    const _BootScreen()
                  else if (state.loadingSession && state.messages.isEmpty)
                    const _LoadingScreen()
                  else if (showEmpty)
                    EmptyState(
                      connected: state.connected,
                      configError: state.configError,
                      botName: state.currentBot?.name,
                      pet: pet,
                      motion: petMotion,
                      showGuide: !onboarded,
                      onDismissGuide: () => ref
                          .read(appConfigProvider.notifier)
                          .setOnboarded(true),
                      onRetry: () => ref
                          .read(chatControllerProvider.notifier)
                          .retryConnection(),
                      onOpenSettings: _openSettings,
                    )
                  else
                    _MessageList(
                      controller: _scroll,
                      state: state,
                      assistantPet: pet,
                      extraBottom: _panelExtra,
                      highlightId: _highlightId,
                      keyFor: _messageKey,
                      selecting: _selecting,
                      selectedIds: _selected,
                      onToggleSelect: _toggleSelect,
                      onQuote: _composerPanel.insertText,
                    ),
                  if (!_selecting &&
                      state.messages.length >= 8 &&
                      !showEmpty &&
                      !state.booting)
                    Positioned(
                      right: 0,
                      top: 92,
                      bottom: 136 + _panelExtra,
                      child: _ConversationMinimap(
                        messages: state.messages,
                        controller: _scroll,
                        onJump: _jumpToIndex,
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSize(
                          duration: kAppDuration,
                          curve: kAppCurve,
                          alignment: Alignment.bottomCenter,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: kEmphasisCurve,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: Tween<double>(
                                      begin: 0.86,
                                      end: 1,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: _stick
                                ? const SizedBox(
                                    key: ValueKey('latest-hidden'),
                                    width: double.infinity,
                                  )
                                : Padding(
                                    key: const ValueKey('latest-shown'),
                                    padding: const EdgeInsets.only(
                                      right: 16,
                                      bottom: 8,
                                    ),
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: _ScrollToLatestButton(
                                        onTap: () {
                                          AppHaptics.light();
                                          setState(() => _stick = true);
                                          _scheduleBottom(animated: true);
                                        },
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        if (_selecting)
                          _SelectionBar(
                            count: _selected.length,
                            onCopy: () => _copySelection(assistantName),
                            onExport: () => _exportSelection(assistantName),
                            onExportImage: () =>
                                _exportSelectionImage(assistantName),
                          )
                        else ...[
                          if (state.approvals.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                              child: ApprovalCard(
                                approvals: state.approvals,
                                busy: state.approvalBusy,
                                onApprove: _approve,
                                onReject: _reject,
                              ),
                            )
                          else if (state.status == 'paused' ||
                              state.status == 'error')
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                              child: _ResumeBar(
                                paused: state.status == 'paused',
                                onResume: () async {
                                  AppHaptics.medium();
                                  await ref
                                      .read(chatControllerProvider.notifier)
                                      .continueRun();
                                },
                              ),
                            ),
                          Composer(
                            onSend: _send,
                            panelController: _composerPanel,
                            onPanelHeight: _onPanelHeight,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({
    required this.title,
    required this.onMenu,
    required this.onNew,
    required this.onMore,
    required this.onTitleTap,
    this.pet,
    this.motion = PetMotion.idle,
    this.runningTool,
  });

  final String title;
  final VoidCallback onMenu;
  final VoidCallback onNew;
  final VoidCallback onMore;
  final VoidCallback onTitleTap;
  final PetVisual? pet;
  final PetMotion motion;
  final String? runningTool;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            _NavIcon(
              onTap: onMenu,
              child: Icon(AppIcons.menu, size: 24, color: palette.text),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TapScale(
                  onTap: onTitleTap,
                  haptic: false,
                  scale: 0.97,
                  child: Container(
                    height: 44,
                    constraints: const BoxConstraints(minWidth: 96),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(kRadiusPill),
                      border: Border.all(color: palette.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (pet != null) ...[
                          _PetStatusFace(
                            pet: pet!,
                            motion: motion,
                            toolName: runningTool,
                            semanticLabel: '$title 的状态',
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textTheme.titleMedium?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          AppIcons.keyboardArrowDown,
                          size: 16,
                          color: palette.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _NavIcon(
              onTap: onNew,
              child: Icon(AppIcons.editSquare, size: 24, color: palette.text),
            ),
            const SizedBox(width: 8),
            _NavIcon(
              onTap: onMore,
              child: Icon(AppIcons.moreHoriz, size: 24, color: palette.text),
            ),
          ],
        ),
      ),
    );
  }
}

class _PetStatusFace extends StatelessWidget {
  const _PetStatusFace({
    required this.pet,
    required this.motion,
    required this.semanticLabel,
    this.toolName,
  });

  final PetVisual pet;
  final PetMotion motion;
  final String semanticLabel;
  final String? toolName;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final face = PetFace(
      visual: pet,
      size: 28,
      motion: motion,
      interactive: true,
      semanticLabel: semanticLabel,
    );
    final tool = (toolName ?? '').trim();
    if (tool.isEmpty) return face;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        face,
        Positioned(
          right: -3,
          bottom: -3,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: kEmphasisCurve,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Container(
              key: ValueKey(tool),
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: palette.surface,
                shape: BoxShape.circle,
                border: Border.all(color: palette.border),
                boxShadow: [
                  BoxShadow(
                    color: palette.shadow.withValues(alpha: 0.35),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Icon(
                toolGlyphFor(iconForTool(tool)),
                size: 9,
                color: palette.text,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MoreSheet extends StatelessWidget {
  const _MoreSheet({this.canSelect = false});

  final bool canSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(7, 10, 7, 8),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: palette.border),
          boxShadow: [
            BoxShadow(
              color: palette.shadow,
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHandle(),
            const SizedBox(height: 10),
            _MoreRow(
              icon: AppIcons.refresh,
              label: '刷新连接',
              onTap: () => Navigator.of(context).pop('refresh'),
            ),
            _MoreRow(
              icon: AppIcons.menuBook,
              label: '产物',
              onTap: () => Navigator.of(context).pop('artifacts'),
            ),
            _MoreRow(
              icon: AppIcons.layers,
              label: '压缩上下文',
              onTap: () => Navigator.of(context).pop('compact'),
            ),
            if (canSelect)
              _MoreRow(
                icon: AppIcons.checklist,
                label: '选择消息导出',
                onTap: () => Navigator.of(context).pop('select'),
              ),
            _MoreRow(
              icon: AppIcons.editNote,
              label: '新建会话设置',
              onTap: () => Navigator.of(context).pop('new_settings'),
            ),
            _MoreRow(
              icon: AppIcons.settings,
              label: '设置',
              onTap: () => Navigator.of(context).pop('settings'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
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
      haptic: false,
      scale: 0.99,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: palette.muted),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: palette.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectNavBar extends StatelessWidget {
  const _SelectNavBar({
    required this.count,
    required this.allSelected,
    required this.onCancel,
    required this.onSelectAll,
  });

  final int count;
  final bool allSelected;
  final VoidCallback onCancel;
  final VoidCallback onSelectAll;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            _NavIcon(
              onTap: () {
                AppHaptics.selection();
                onCancel();
              },
              child: Icon(AppIcons.close, size: 22, color: palette.text),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                count == 0 ? '选择消息' : '已选 $count 条',
                style: context.textTheme.titleMedium?.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: onSelectAll,
              style: TextButton.styleFrom(
                foregroundColor: palette.muted,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                textStyle: context.textTheme.labelMedium,
              ),
              child: Text(allSelected ? '取消全选' : '全选'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.onCopy,
    required this.onExport,
    required this.onExportImage,
  });

  final int count;
  final VoidCallback onCopy;
  final VoidCallback onExport;
  final VoidCallback onExportImage;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = count > 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: palette.bg,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: enabled ? onCopy : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.text,
                  side: BorderSide(color: palette.border),
                  minimumSize: const Size(0, 44),
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                ),
                child: const Text('复制', style: TextStyle(fontSize: 13.5)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: enabled ? onExportImage : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.text,
                  side: BorderSide(color: palette.border),
                  minimumSize: const Size(0, 44),
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.image, size: 16),
                    SizedBox(width: 5),
                    Text('图片', style: TextStyle(fontSize: 13.5)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: enabled ? onExport : null,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.limeFill,
                  foregroundColor: palette.onLimeFill,
                  disabledBackgroundColor: palette.surfaceHigh,
                  disabledForegroundColor: palette.faint,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                ),
                icon: const Icon(AppIcons.insertDriveFile, size: 17),
                label: Text(
                  enabled ? '导出 $count 条' : '选择消息',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationMinimap extends StatelessWidget {
  const _ConversationMinimap({
    required this.messages,
    required this.controller,
    required this.onJump,
  });

  final List<UiMessage> messages;
  final ScrollController controller;
  final ValueChanged<int> onJump;

  int _indexAt(double dy, double height) {
    if (height <= 0 || messages.isEmpty) return 0;
    final ratio = (dy / height).clamp(0.0, 1.0);
    return (ratio * (messages.length - 1)).round();
  }

  /// Only turn boundaries are marked, so the rail reads as a scale instead of
  /// a wall of uneven dashes.
  List<int> _markers() {
    final indexes = <int>[];
    for (var index = 0; index < messages.length; index += 1) {
      final role = messages[index].role;
      if (role == MessageRole.user || role == MessageRole.system) {
        indexes.add(index);
      }
    }
    if (indexes.length <= 36) return indexes;
    final step = (indexes.length / 36).ceil();
    return [
      for (var index = 0; index < indexes.length; index += step) indexes[index],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final count = messages.length;
    final markers = _markers();
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        const inset = 8.0;
        final usable = (height - inset * 2).clamp(0.0, height);
        return Semantics(
          label: '对话进度',
          hint: '上下滑动快速跳转到对应消息',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) =>
                onJump(_indexAt(details.localPosition.dy, height)),
            onVerticalDragUpdate: (details) =>
                onJump(_indexAt(details.localPosition.dy, height)),
            child: SizedBox(
              width: 26,
              height: height,
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) {
                  final position = controller.hasClients
                      ? controller.position
                      : null;
                  final maxExtent = position?.maxScrollExtent ?? 0;
                  final viewport = position?.viewportDimension ?? 0;
                  final total = maxExtent + (viewport <= 0 ? height : viewport);
                  final windowFraction = viewport <= 0 || total <= 0
                      ? 0.14
                      : (viewport / total).clamp(0.1, 0.45);
                  final offsetFraction = maxExtent <= 0
                      ? 0.0
                      : ((position?.pixels ?? 0) / maxExtent).clamp(0.0, 1.0);
                  final windowHeight = (height * windowFraction).clamp(
                    26.0,
                    height,
                  );
                  final windowTop = (height - windowHeight) * offsetFraction;
                  final stepRatio = count <= 1 ? 0.0 : 1 / (count - 1);
                  return Stack(
                    children: [
                      Positioned(
                        right: 7,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 1, color: palette.border),
                      ),
                      for (final index in markers)
                        Positioned(
                          right: 10,
                          top: inset + (usable - 2) * index * stepRatio,
                          child: Container(
                            width: 5,
                            height: 2,
                            decoration: BoxDecoration(
                              color: messages[index].role == MessageRole.system
                                  ? palette.limeFill
                                  : palette.muted.withValues(alpha: 0.38),
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),
                      Positioned(
                        right: 4,
                        top: windowTop,
                        child: Container(
                          width: 5,
                          height: windowHeight,
                          decoration: BoxDecoration(
                            color: palette.text.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ExportCard extends StatelessWidget {
  const _ExportCard({
    required this.title,
    required this.assistantName,
    required this.messages,
    required this.palette,
    required this.textTheme,
  });

  final String title;
  final String assistantName;
  final List<UiMessage> messages;
  final StarPalette palette;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return Container(
      color: palette.bg,
      padding: const EdgeInsets.fromLTRB(40, 36, 40, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: palette.limeFill,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  AppIcons.autoAwesome,
                  size: 17,
                  color: palette.onLimeFill,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'STAR BOT · $stamp · ${messages.length} 条消息',
            style: textTheme.labelSmall?.copyWith(
              color: palette.faint,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 24),
          for (var index = 0; index < messages.length; index += 1) ...[
            _exportMessage(messages[index]),
            if (index != messages.length - 1) const SizedBox(height: 22),
          ],
          const SizedBox(height: 26),
          Divider(color: palette.border, height: 1),
          const SizedBox(height: 12),
          Text(
            'STAR BOT · 让每一轮对话都更接近答案',
            style: textTheme.labelSmall?.copyWith(
              color: palette.faint,
              fontSize: 10,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _exportMessage(UiMessage message) {
    final isUser = message.role == MessageRole.user;
    final who = message.role == MessageRole.system
        ? '系统'
        : (isUser ? '你' : assistantName);
    final ts = message.ts;
    final clock =
        '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}';
    final content = message.content.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              who,
              style: textTheme.labelMedium?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isUser ? palette.text : palette.muted,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              clock,
              style: textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                color: palette.faint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (isUser)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.border),
            ),
            child: Text(
              content,
              style: textTheme.bodyLarge?.copyWith(
                fontSize: 15,
                height: 1.55,
                color: palette.text,
              ),
            ),
          )
        else if (content.isEmpty)
          Text(
            '（空消息）',
            style: textTheme.bodySmall?.copyWith(color: palette.faint),
          )
        else
          MarkdownBody(content, fontSize: 15),
        if (message.attachments.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '附件：${message.attachments.map((item) => item.name).join('、')}',
            style: textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: palette.muted,
            ),
          ),
        ],
      ],
    );
  }
}

class _ScrollToLatestButton extends StatelessWidget {
  const _ScrollToLatestButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: '回到最新消息',
      child: TapScale(
        onTap: onTap,
        haptic: false,
        scale: 0.9,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: palette.surface,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
            boxShadow: [
              BoxShadow(
                color: palette.shadow.withValues(alpha: 0.5),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(AppIcons.arrowDown, size: 18, color: palette.text),
        ),
      ),
    );
  }
}

class _NavIcon extends StatelessWidget {
  const _NavIcon({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      haptic: false,
      scale: 0.92,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.surface,
          shape: BoxShape.circle,
          border: Border.all(color: palette.border),
        ),
        child: child,
      ),
    );
  }
}

class _MessageList extends ConsumerWidget {
  const _MessageList({
    required this.controller,
    required this.state,
    required this.assistantPet,
    this.extraBottom = 0,
    this.highlightId = '',
    this.keyFor,
    this.selecting = false,
    this.selectedIds = const {},
    this.onToggleSelect,
    this.onQuote,
  });

  final ScrollController controller;
  final ChatViewState state;
  final PetVisual assistantPet;
  final double extraBottom;
  final String highlightId;
  final GlobalKey Function(String id)? keyFor;
  final bool selecting;
  final Set<String> selectedIds;
  final ValueChanged<String>? onToggleSelect;
  final ValueChanged<String>? onQuote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final messages = state.messages;
    final sessionId = state.current?.id ?? '';
    final botName = state.currentBot?.name;
    final assistantName = (botName == null || botName.isEmpty)
        ? 'Star Bot'
        : botName;
    final notifier = ref.read(chatControllerProvider.notifier);
    final dense = ref.watch(
      appConfigProvider.select((value) => value.denseMessages),
    );
    final showPending =
        state.isRunning && !messages.any((message) => message.streaming);
    final headers = <int, bool>{};
    var seenAssistant = false;
    for (var index = 0; index < messages.length; index += 1) {
      final role = messages[index].role;
      if (role == MessageRole.user || role == MessageRole.system) {
        seenAssistant = false;
      } else if (role == MessageRole.assistant) {
        headers[index] = !seenAssistant;
        seenAssistant = true;
      }
    }

    return ListView.builder(
      controller: controller,
      padding: EdgeInsets.fromLTRB(
        16,
        dense ? 4 : 6,
        16,
        (state.composerAttachments.isEmpty ? 126 : 212) + extraBottom,
      ),
      itemCount: messages.length + (showPending ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= messages.length) {
          return Padding(
            padding: EdgeInsets.only(bottom: dense ? 16 : 24),
            child:
                PendingReplyTile(
                      assistantName: assistantName,
                      assistantPet: assistantPet,
                      statusText: state.statusText,
                      showHeader: !seenAssistant,
                    )
                    .animate()
                    .fadeIn(duration: 220.ms, curve: kAppCurve)
                    .slideY(
                      begin: 0.05,
                      end: 0,
                      duration: 260.ms,
                      curve: kAppCurve,
                    ),
          );
        }
        final message = messages[index];
        final showDate =
            index == 0 || !_sameDay(messages[index - 1].ts, message.ts);
        final next = index + 1 < messages.length ? messages[index + 1] : null;
        final inTurn =
            message.role != MessageRole.user &&
            message.role != MessageRole.system &&
            next != null &&
            next.role != MessageRole.user &&
            next.role != MessageRole.system;
        final tile =
            MessageTile(
                  key: keyFor?.call(message.id) ?? ValueKey(message.id),
                  message: message,
                  sessionId: sessionId,
                  assistantName: assistantName,
                  assistantPet: assistantPet,
                  statusText: state.statusText,
                  isRunning: state.isRunning,
                  showHeader: headers[index] ?? true,
                  onToggleReasoning: () => notifier.toggleReasoning(message.id),
                  onToggleTool: () => notifier.toggleTool(message.id),
                  onToggleStep: (stepId) =>
                      notifier.toggleToolStep(message.id, stepId),
                  onQuote: onQuote,
                )
                .animate()
                .fadeIn(duration: 260.ms, curve: kAppCurve)
                .slideY(
                  begin: 0.06,
                  end: 0,
                  duration: 300.ms,
                  curve: kAppCurve,
                );
        final selectable = selecting && _selectable(message);
        final selected = selectable && selectedIds.contains(message.id);
        Widget row = Semantics(
          container: true,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 320),
            curve: kAppCurve,
            decoration: BoxDecoration(
              color: selected
                  ? palette.limeSoft.withValues(alpha: 0.6)
                  : message.id == highlightId
                  ? palette.limeSoft.withValues(alpha: 0.55)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? palette.lime.withValues(alpha: 0.45)
                    : Colors.transparent,
              ),
            ),
            child: tile,
          ),
        );
        if (selecting && _selectable(message)) {
          row = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              onToggleSelect?.call(message.id);
            },
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 12, 9, 0),
                  child: _SelectDot(selected: selected),
                ),
                Expanded(child: row),
              ],
            ),
          );
        }
        final gap = inTurn
            ? (dense ? 6.0 : 10.0)
            : message.role == MessageRole.tool
            ? (dense ? 8.0 : 12.0)
            : (dense ? 16.0 : 26.0);
        return Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDate) _DateDivider(ts: message.ts, dense: dense),
              row,
            ],
          ),
        );
      },
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

class _DateDivider extends StatelessWidget {
  const _DateDivider({required this.ts, required this.dense});

  final DateTime ts;
  final bool dense;

  String get _label {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(ts.year, ts.month, ts.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return '今天';
    if (diff == 1) return '昨天';
    if (ts.year == now.year) return '${ts.month} 月 ${ts.day} 日';
    return '${ts.year} 年 ${ts.month} 月 ${ts.day} 日';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: EdgeInsets.only(top: dense ? 4 : 8, bottom: dense ? 10 : 14),
      child: Center(
        child: Text(
          _label,
          style: context.textTheme.labelSmall?.copyWith(
            color: palette.faint,
            fontSize: 11.5,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }
}

class _SelectDot extends StatelessWidget {
  const _SelectDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AnimatedContainer(
      duration: kAppDuration,
      curve: kAppCurve,
      width: 21,
      height: 21,
      decoration: BoxDecoration(
        color: selected ? palette.limeFill : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? palette.limeFill : palette.faint,
          width: 1.5,
        ),
      ),
      child: selected
          ? Icon(AppIcons.check, size: 13, color: palette.onLimeFill)
          : null,
    );
  }
}

class _OfflineStrip extends StatelessWidget {
  const _OfflineStrip({required this.onRetry, required this.onSettings});

  final VoidCallback onRetry;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(kRadiusPill),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            Icon(AppIcons.wifiOff, size: 15, color: palette.danger),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                '连接中断，正在尝试重连…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.muted,
                  fontSize: 11.5,
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: palette.text,
              ),
              child: const Text('重试', style: TextStyle(fontSize: 12)),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onSettings,
              icon: Icon(AppIcons.settings, size: 16, color: palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResumeBar extends StatelessWidget {
  const _ResumeBar({required this.paused, required this.onResume});

  final bool paused;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusXl),
        border: Border.all(color: palette.border),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: 0.5),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(
            paused ? AppIcons.pauseCircle : AppIcons.errorOutline,
            size: 19,
            color: paused ? palette.text : palette.danger,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              paused ? '任务已暂停，可以继续执行' : '上一轮执行没有完成',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.muted,
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TapScale(
            onTap: onResume,
            haptic: false,
            scale: 0.95,
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.limeFill,
                borderRadius: BorderRadius.circular(kRadiusPill),
              ),
              child: Text(
                '继续任务',
                style: context.textTheme.labelLarge?.copyWith(
                  color: palette.onLimeFill,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BootScreen extends StatelessWidget {
  const _BootScreen();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const StarOrbitLoader(size: 88),
          const SizedBox(height: 24),
          Text(
            'Star Bot',
            style: context.textTheme.titleMedium?.copyWith(
              color: palette.text,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '正在连接你的智能体',
            style: context.textTheme.bodySmall?.copyWith(color: palette.muted),
          ),
        ],
      ),
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 26, 18, 20),
      children: [
        _skeleton(palette, 28, 180),
        const SizedBox(height: 18),
        _skeleton(palette, 16, double.infinity),
        const SizedBox(height: 10),
        _skeleton(palette, 16, double.infinity),
        const SizedBox(height: 10),
        _skeleton(palette, 16, 220),
        const SizedBox(height: 34),
        _skeleton(palette, 20, 100),
        const SizedBox(height: 14),
        _skeleton(palette, 16, double.infinity),
        const SizedBox(height: 10),
        _skeleton(palette, 16, double.infinity),
        const SizedBox(height: 10),
        _skeleton(palette, 16, 160),
      ],
    );
  }

  Widget _skeleton(StarPalette palette, double height, double width) {
    return Align(
      alignment: Alignment.centerLeft,
      child:
          Container(
                height: height,
                width: width,
                decoration: BoxDecoration(
                  color: palette.surfaceHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
              )
              .animate(onPlay: (controller) => controller.repeat())
              .shimmer(duration: 1400.ms, color: palette.surface, angle: 0.8),
    );
  }
}
