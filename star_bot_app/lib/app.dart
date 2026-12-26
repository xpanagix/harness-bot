import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/providers.dart';
import 'core/system_night_mode.dart';
import 'core/tts.dart';
import 'design/widgets/brand_mark.dart';
import 'features/artifacts/presentation/artifact_page.dart';
import 'features/automations/presentation/automations_page.dart';
import 'features/chat/domain/chat_models.dart';
import 'features/chat/presentation/chat_page.dart';
import 'features/chat/presentation/chat_providers.dart';
import 'features/favorites/presentation/favorites_page.dart';
import 'features/rooms/presentation/rooms_page.dart';
import 'features/settings/settings_page.dart';
import 'features/usage/presentation/usage_page.dart';
import 'theme/app_theme.dart';

import 'package:star_bot_app/core/haptics.dart';

final _router = GoRouter(
  initialLocation: '/chat',
  observers: [appRouteObserver],
  routes: [
    GoRoute(path: '/chat', builder: (context, state) => const ChatPage()),
    GoRoute(
      path: '/settings',
      builder: (context, state) => const SettingsPage(),
    ),
    GoRoute(
      path: '/rooms',
      builder: (context, state) {
        final query = state.uri.queryParameters;
        return RoomsPage(
          initialRoomId: query['room'] ?? '',
          initialMessageId: query['message'] ?? '',
        );
      },
    ),
    GoRoute(
      path: '/automations',
      builder: (context, state) => const AutomationsPage(),
    ),
    GoRoute(path: '/usage', builder: (context, state) => const UsagePage()),
    GoRoute(
      path: '/favorites',
      builder: (context, state) => const FavoritesPage(),
    ),
    GoRoute(
      path: '/artifact',
      builder: (context, state) {
        final query = state.uri.queryParameters;
        return ArtifactPage(
          sessionId: query['sessionId'] ?? '',
          path: query['path'] ?? '',
        );
      },
    ),
  ],
);

class StarBotApp extends ConsumerWidget {
  const StarBotApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    AppHaptics.enabled = config.haptics;
    return MaterialApp.router(
      title: 'Star Bot',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeModeFrom(config.themeMode),
      themeAnimationDuration: const Duration(milliseconds: 320),
      themeAnimationCurve: kAppCurve,
      routerConfig: _router,
      builder: (context, child) {
        return BrandLaunch(
          reduceMotion: config.reduceMotion,
          child: _AppLifecycle(
            child: MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: config.reduceMotion),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.6,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AppLifecycle extends ConsumerStatefulWidget {
  const _AppLifecycle({required this.child});

  final Widget child;

  @override
  ConsumerState<_AppLifecycle> createState() => _AppLifecycleState();
}

class _AppLifecycleState extends ConsumerState<_AppLifecycle>
    with WidgetsBindingObserver {
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  bool _runningWhenLeft = false;
  bool _completedWhileAway = false;
  Timer? _resumeTimer;
  Timer? _noticeTimer;
  bool _noticeVisible = false;
  String _noticeText = '';
  String _notifiedMessageId = '';

  String _latestAssistantId(ChatViewState chat) {
    for (final message in chat.messages.reversed) {
      if (message.role != MessageRole.assistant) continue;
      if (message.content.trim().isEmpty) continue;
      return message.id;
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final config = ref.read(appConfigProvider);
    unawaited(SystemNightMode.apply(config.themeMode));
    TtsService.configureServer(baseUrl: config.baseUrl, token: config.token);
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _noticeTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasResumed = _lifecycle == AppLifecycleState.resumed;
    _lifecycle = state;
    if (state != AppLifecycleState.resumed) {
      if (wasResumed && state != AppLifecycleState.inactive) {
        _runningWhenLeft = ref.read(chatControllerProvider).isRunning;
        _completedWhileAway = false;
      }
      return;
    }

    final config = ref.read(appConfigProvider);
    if (config.baseUrl.isEmpty) return;
    unawaited(_syncAfterResume());
  }

  // 后台期间 SSE 可能被系统挂起，回前台先强制补一次事件再判断是否结束。
  Future<void> _syncAfterResume() async {
    final shouldCheck = _runningWhenLeft || _completedWhileAway;
    await ref
        .read(chatControllerProvider.notifier)
        .ensureStream(force: true)
        .timeout(const Duration(seconds: 6), onTimeout: () {});
    if (!mounted || !shouldCheck) return;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(
      const Duration(milliseconds: 700),
      _checkCompletionAfterResume,
    );
  }

  // SSE 在后台可能收不到收尾事件，回到前台后等一次状态同步再判断。
  void _checkCompletionAfterResume() {
    if (!mounted) return;
    final chat = ref.read(chatControllerProvider);
    final finished = !chat.isRunning && !chat.isWaiting;
    if (finished && (_runningWhenLeft || _completedWhileAway)) {
      _notifyCompletion();
    }
    _runningWhenLeft = false;
    _completedWhileAway = false;
  }

  void _notifyCompletion() {
    if (!mounted) return;
    final chat = ref.read(chatControllerProvider);
    final messageId = _latestAssistantId(chat);
    if (messageId.isEmpty || messageId == _notifiedMessageId) return;
    _notifiedMessageId = messageId;
    final name = (chat.currentBot?.name ?? '').trim();
    final who = name.isEmpty ? 'Star' : name;
    final text = switch (chat.status) {
      'paused' => '$who 停下来了，等你继续',
      'error' => '$who 这轮执行出错了',
      _ => '$who 完成了这次任务',
    };
    if (ref.read(appConfigProvider).haptics) {
      AppHaptics.medium();
    }
    _showNotice(text);
  }

  void _showNotice(String text) {
    _noticeTimer?.cancel();
    setState(() {
      _noticeText = text;
      _noticeVisible = true;
    });
    _noticeTimer = Timer(const Duration(seconds: 5), _dismissNotice);
  }

  void _dismissNotice() {
    _noticeTimer?.cancel();
    _noticeTimer = null;
    if (!mounted || !_noticeVisible) return;
    setState(() => _noticeVisible = false);
  }

  void _openChatFromNotice() {
    _dismissNotice();
    _router.go('/chat');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appConfigProvider.select((value) => value.themeMode), (
      previous,
      next,
    ) {
      unawaited(SystemNightMode.apply(next));
    });
    ref.listen(connectionProvider, (previous, next) {
      TtsService.configureServer(baseUrl: next.baseUrl, token: next.token);
    });
    ref.listen(chatControllerProvider.select((value) => value.status), (
      previous,
      next,
    ) {
      final finished =
          previous == 'running' &&
          (next == 'idle' || next == 'error' || next == 'paused');
      if (!finished) return;
      if (_lifecycle != AppLifecycleState.resumed) {
        _completedWhileAway = true;
        return;
      }
      if (_runningWhenLeft || !chatRouteVisible.value) {
        _notifyCompletion();
        _runningWhenLeft = false;
      }
    });
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.viewPaddingOf(context).bottom + 84,
          child: IgnorePointer(
            ignoring: !_noticeVisible,
            child: AnimatedSlide(
              offset: _noticeVisible ? Offset.zero : const Offset(0, 0.25),
              duration: const Duration(milliseconds: 260),
              curve: kAppCurve,
              child: AnimatedOpacity(
                opacity: _noticeVisible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: _CompletionNotice(
                  text: _noticeText,
                  onOpen: _openChatFromNotice,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CompletionNotice extends StatelessWidget {
  const _CompletionNotice({required this.text, required this.onOpen});

  final String text;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          decoration: BoxDecoration(
            color: palette.surfaceHigh,
            borderRadius: BorderRadius.circular(kRadiusLg),
            border: Border.all(color: palette.border),
            boxShadow: [
              BoxShadow(
                color: palette.shadow,
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: palette.limeSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  AppIcons.checkCircle,
                  size: 15,
                  color: palette.text,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: palette.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: onOpen,
                style: TextButton.styleFrom(
                  foregroundColor: palette.text,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  '查看',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
