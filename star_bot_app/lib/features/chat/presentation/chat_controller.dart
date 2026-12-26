import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_models.dart';
import '../../../core/providers.dart';
import '../domain/chat_models.dart';
import '../domain/chat_reducer.dart';

String _statusTextFor(SessionInfo info) {
  return switch (info.status) {
    'running' => '正在运行…',
    'waiting_confirmation' =>
      info.pendingCount > 1 ? '等待你确认 ${info.pendingCount} 个操作' : '等待你确认操作',
    'paused' => '已暂停',
    'error' =>
      (info.error ?? '').trim().isNotEmpty ? info.error!.trim() : '执行出错',
    _ => '',
  };
}

class ChatController extends Notifier<ChatViewState> {
  ApiClient? _api;
  SseConnection? _stream;
  Timer? _tokenTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;
  bool _emptyPruned = false;
  int _bootGeneration = 0;
  int _sessionGeneration = 0;
  int _modelSyncSeq = 0;
  DateTime? _turnStartedAt;

  @override
  ChatViewState build() {
    _disposed = false;
    ref.watch(connectionProvider);
    _api = ref.read(apiClientProvider);
    ref.onDispose(_dispose);
    Future.microtask(bootstrap);
    return ChatViewState();
  }

  ApiClient? get _client => _api;

  void _notify() {
    if (_disposed) return;
    state = state.copyWith(revision: state.revision + 1);
  }

  void _setError(String message) {
    if (_disposed) return;
    state.lastError = message;
    _notify();
  }

  void clearError() {
    if (state.lastError == null) return;
    state = state.copyWith(clearLastError: true, revision: state.revision + 1);
  }

  void clearJump() {
    if (state.jumpSeq == null) return;
    state = state.copyWith(clearJump: true);
  }

  void _dispose() {
    _disposed = true;
    _bootGeneration += 1;
    _sessionGeneration += 1;
    _stream?.abort();
    _stream = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _tokenTimer?.cancel();
    _tokenTimer = null;
  }

  Future<void> bootstrap() async {
    final api = _client;
    if (api == null) return;
    final generation = ++_bootGeneration;
    state = state.copyWith(
      booting: true,
      connected: false,
      clearConfigError: true,
      revision: state.revision + 1,
    );

    try {
      await api.health();
      var models = <ModelInfo>[];
      var presets = <PresetInfo>[];
      try {
        models = (await api.models()).models;
      } catch (_) {}
      try {
        presets = await api.presets();
      } catch (_) {}
      if (_disposed || generation != _bootGeneration) return;

      state = state.copyWith(
        models: models,
        presets: presets,
        connected: true,
        booting: false,
        clearConfigError: true,
        revision: state.revision + 1,
      );

      await refreshSessions();
      await refreshBots();
      if (_disposed || generation != _bootGeneration) return;

      final config = ref.read(appConfigProvider);
      if (state.current == null) {
        final lastId = config.lastSessionId;
        if (lastId != null && lastId.isNotEmpty) {
          await openSession(lastId, quiet: true);
        }
        if (state.current == null && state.sessions.isNotEmpty) {
          await openSession(state.sessions.first.id, quiet: true);
        }
      }
      if (_disposed || generation != _bootGeneration) return;
      await _pruneEmptySessions();
    } catch (error) {
      if (_disposed || generation != _bootGeneration) return;
      state = state.copyWith(
        connected: false,
        booting: false,
        configError: '无法连接后端：${_messageOf(error)}',
        revision: state.revision + 1,
      );
    }
  }

  Future<void> refreshSessions() async {
    final api = _client;
    if (api == null) return;
    try {
      final list = await api.sessions();
      if (_disposed) return;
      list.sort((left, right) {
        final pinned = (right.pinned ? 1 : 0) - (left.pinned ? 1 : 0);
        if (pinned != 0) return pinned;
        return right.updatedAtDate.compareTo(left.updatedAtDate);
      });
      final currentId = state.current?.id;
      var next = state.copyWith(sessions: list, revision: state.revision + 1);
      if (currentId != null) {
        for (final item in list) {
          if (item.id == currentId) {
            next = next.copyWith(current: item);
            break;
          }
        }
      }
      state = next;
    } catch (_) {}
  }

  Future<void> refreshBots() async {
    final api = _client;
    if (api == null) return;
    try {
      final bots = await api.bots();
      if (_disposed) return;
      state = state.copyWith(bots: bots, revision: state.revision + 1);
    } catch (_) {}
  }

  Future<void> retryConnection() async {
    await bootstrap();
  }

  Future<void> openSession(
    String id, {
    bool quiet = false,
    int? jumpSeq,
    String jumpSource = '',
  }) async {
    final api = _client;
    if (api == null) return;
    stopStream();
    final generation = ++_sessionGeneration;
    state = state.copyWith(
      clearCurrent: true,
      messages: [],
      approvals: [],
      status: 'idle',
      statusText: '',
      lastSeq: 0,
      streamingId: '',
      optimisticUserId: '',
      pendingTool: '',
      toolIndex: {},
      clearPendingModel: true,
      references: [],
      loadingSession: true,
      approvalBusy: false,
      revision: state.revision + 1,
    );

    try {
      final info = await api.session(id);
      final frames = await api.rawEvents(id, after: 0);
      if (_disposed || generation != _sessionGeneration) return;

      final next = ChatViewState(
        sessions: state.sessions,
        bots: state.bots,
        presets: state.presets,
        models: state.models,
        current: info,
        booting: false,
        connected: true,
      );
      for (final frame in frames) {
        ChatReducer.applyFrame(next, frame);
      }
      next.status = info.status;
      next.statusText = _statusTextFor(info);
      next.approvals = [];
      if (jumpSeq != null) {
        next.jumpSeq = jumpSeq;
        next.jumpSource = jumpSource;
      }

      if (info.pendingCount > 0) {
        try {
          final pending = await api.pending(id);
          if (_disposed || generation != _sessionGeneration) return;
          next.approvals = ChatReducer.toApprovals(pending);
        } catch (_) {}
      }

      next.revision = state.revision + 1;
      state = next;

      unawaited(ref.read(appConfigProvider.notifier).rememberSession(id));
      unawaited(refreshSessions());
      _startStream(next.lastSeq);
    } catch (error) {
      if (_disposed || generation != _sessionGeneration) return;
      final notFound = error is ApiException && error.statusCode == 404;
      if (notFound) {
        unawaited(ref.read(appConfigProvider.notifier).rememberSession(null));
      }
      if (quiet && notFound) {
        state = state.copyWith(loadingSession: false);
        return;
      }
      if (quiet) {
        state = state.copyWith(
          loadingSession: false,
          configError: '载入上次会话失败：${_messageOf(error)}',
          revision: state.revision + 1,
        );
      } else {
        state = state.copyWith(loadingSession: false);
        _setError(_messageOf(error));
      }
    }
  }

  Future<void> newSession({
    String? preset,
    String? modelTier,
    String? confirmation,
    String? botId,
  }) async {
    final config = ref.read(appConfigProvider);
    final targetPreset = preset ?? 'auto';
    final targetModel = modelTier ?? config.modelTier;
    final targetBot = botId ?? '';

    for (final item in state.sessions) {
      final reusable =
          item.title == '新会话' &&
          item.lastSeq == 0 &&
          (item.status == 'idle' || item.status == 'error') &&
          item.preset == targetPreset &&
          (item.botId ?? '') == targetBot;
      if (reusable) {
        await openSession(item.id, quiet: true);
        return;
      }
    }

    if (_currentIsEmpty) {
      await _deleteSessionSilently(state.current!.id);
    }
    await _createSession(
      preset: targetPreset,
      modelTier: targetModel,
      confirmation: confirmation ?? config.confirmation,
      botId: botId,
    );
  }

  Future<SessionInfo?> _createSession({
    required String preset,
    required String modelTier,
    required String confirmation,
    String? botId,
  }) async {
    final api = _client;
    if (api == null) return null;
    stopStream();
    try {
      final info = await api.createSession(
        SessionCreate(
          preset: preset,
          model: modelTier,
          confirmation: confirmation,
          botId: botId,
        ),
      );
      if (_disposed) return null;
      final next = ChatViewState(
        sessions: state.sessions,
        bots: state.bots,
        presets: state.presets,
        models: state.models,
        current: info,
        status: info.status,
        statusText: _statusTextFor(info),
        booting: false,
        connected: true,
        revision: state.revision + 1,
      );
      state = next;
      unawaited(ref.read(appConfigProvider.notifier).rememberSession(info.id));
      unawaited(refreshSessions());
      return info;
    } catch (error) {
      final status = error is ApiException ? error.statusCode : 0;
      _setError(status == 422 ? '后端未更新，请重启服务' : _messageOf(error));
      return null;
    }
  }

  Future<bool> sendMessage(String raw, {bool clearComposer = true}) async {
    final api = _client;
    if (api == null) return false;
    final text = raw.trim();
    final pending = clearComposer
        ? List<UiAttachment>.from(state.composerAttachments)
        : <UiAttachment>[];
    final references = clearComposer
        ? List<UiReference>.from(state.references)
        : <UiReference>[];
    if (text.isEmpty && pending.isEmpty && references.isEmpty) return false;
    if (state.compacting) {
      _setError('正在压缩上下文，请稍候');
      return false;
    }
    if (state.isRunning || state.isWaiting) {
      if (text.isEmpty) {
        _setError(state.isWaiting ? '请先处理待确认操作' : '正在执行中，请稍候');
        return false;
      }
      if (pending.isNotEmpty || references.isNotEmpty) {
        _setError('附件和引用会在本轮结束后恢复，请先只发文字');
        return false;
      }
      enqueuePrompt(text);
      return true;
    }
    if (!state.connected) {
      _setError('后端未连接，请检查设置');
      return false;
    }

    if ((state.pendingModelTier ?? '').isNotEmpty) {
      await flushPendingModel();
    }

    if (state.current == null) {
      final config = ref.read(appConfigProvider);
      final created = await _createSession(
        preset: 'auto',
        modelTier: config.modelTier,
        confirmation: config.confirmation,
      );
      if (created == null) return false;
    }
    final current = state.current;
    if (current == null) return false;

    final uploaded = <UiAttachment>[];
    if (pending.isNotEmpty) {
      state = state.copyWith(uploading: true, revision: state.revision + 1);
      try {
        for (final item in pending) {
          if (item.id.isNotEmpty) {
            uploaded.add(item);
            continue;
          }
          final info = await api.upload(current.id, item.localPath, item.name);
          if (_disposed) return false;
          uploaded.add(
            UiAttachment(
              id: info.id,
              name: info.name,
              size: info.size,
              mime: info.mime,
              kind: info.kind,
              width: info.width,
              height: info.height,
              pages: info.pages,
              error: info.error,
              localPath: item.localPath,
            ),
          );
        }
      } catch (error) {
        if (_disposed) return false;
        state = state.copyWith(uploading: false);
        _setError(_messageOf(error));
        return false;
      }
      if (_disposed) return false;
      state = state.copyWith(uploading: false);
    }

    final localId = ChatReducer.addOptimisticUser(
      state,
      text,
      uploaded,
      references,
    );
    state.status = 'running';
    state.statusText = '正在思考…';
    if (clearComposer) {
      state.composerAttachments = [];
      state.references = [];
    }
    _notify();

    try {
      await api.sendMessage(
        current.id,
        text,
        uploaded.map((item) => item.id).where((id) => id.isNotEmpty).toList(),
        referenceSessionIds: references
            .map((item) => item.sessionId)
            .where((id) => id.isNotEmpty)
            .toList(),
      );
      if (_disposed) return false;
      unawaited(
        ref.read(appConfigProvider.notifier).rememberSession(current.id),
      );
      _turnStartedAt = DateTime.now();
      _startStream(state.lastSeq);
      return true;
    } catch (error) {
      if (_disposed) return false;
      final messages = state.messages
          .where((message) => message.id != localId)
          .toList();
      state.messages = messages;
      state.optimisticUserId = '';
      state.status = 'error';
      state.statusText = '发送失败';
      if (clearComposer) state.composerAttachments = uploaded;
      _notify();
      _setError(_messageOf(error));
      return false;
    }
  }

  Future<void> continueRun() async {
    if (state.isRunning || state.isWaiting) return;
    await sendMessage(
      '请从上次中断的地方继续刚才的任务，直接接着做，不要重复已经完成的部分。',
      clearComposer: false,
    );
  }

  void enqueuePrompt(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final item = UiQueuedPrompt(
      id: 'q-${DateTime.now().microsecondsSinceEpoch}',
      text: trimmed,
      ts: DateTime.now(),
    );
    state = state.copyWith(
      queued: [...state.queued, item],
      revision: state.revision + 1,
    );
  }

  void removeQueued(String id) {
    final next = state.queued.where((item) => item.id != id).toList();
    if (next.length == state.queued.length) return;
    state = state.copyWith(queued: next, revision: state.revision + 1);
  }

  void clearQueue() {
    if (state.queued.isEmpty) return;
    state = state.copyWith(queued: const [], revision: state.revision + 1);
  }

  String takeQueuedForEdit(String id) {
    for (final item in state.queued) {
      if (item.id != id) continue;
      removeQueued(id);
      return item.text;
    }
    return '';
  }

  void _drainQueue() {
    if (_disposed || state.queued.isEmpty) return;
    if (!state.connected) return;
    final next = state.queued.first;
    state = state.copyWith(queued: state.queued.skip(1).toList());
    unawaited(sendMessage(next.text, clearComposer: false));
  }

  void _stampTurnMetrics() {
    final started = _turnStartedAt;
    if (started == null) return;
    _turnStartedAt = null;
    final messages = state.messages;
    var lastUser = -1;
    for (var index = messages.length - 1; index >= 0; index -= 1) {
      if (messages[index].role == MessageRole.user) {
        lastUser = index;
        break;
      }
    }
    UiMessage? lastAssistant;
    var tokens = 0;
    for (var index = lastUser + 1; index < messages.length; index += 1) {
      final message = messages[index];
      if (message.role != MessageRole.assistant) continue;
      if (message.content.trim().isEmpty) continue;
      lastAssistant = message;
      tokens += estimateTokens(message.content);
    }
    if (lastAssistant == null) return;
    final elapsed = DateTime.now().difference(started).inMilliseconds;
    lastAssistant
      ..durationMs = elapsed
      ..tokenCount = tokens
      ..model = (state.current?.model ?? '').trim();
  }

  void addComposerAttachments(List<UiAttachment> items) {
    if (items.isEmpty) return;
    state.composerAttachments = [...state.composerAttachments, ...items];
    _notify();
  }

  void removeComposerAttachment(String key) {
    state.composerAttachments = state.composerAttachments
        .where((item) => item.key != key)
        .toList();
    _notify();
  }

  void clearComposerAttachments() {
    if (state.composerAttachments.isEmpty) return;
    state.composerAttachments = [];
    _notify();
  }

  void setReferences(List<UiReference> items) {
    final current = state.current?.id ?? '';
    final seen = <String>{};
    final next = <UiReference>[];
    for (final item in items) {
      if (item.sessionId == current || item.sessionId.isEmpty) continue;
      if (!seen.add(item.sessionId)) continue;
      next.add(item);
      if (next.length == 3) break;
    }
    state.references = next;
    _notify();
  }

  void removeReference(String sessionId) {
    final next = state.references
        .where((item) => item.sessionId != sessionId)
        .toList();
    if (next.length == state.references.length) return;
    state.references = next;
    _notify();
  }

  void clearReferences() {
    if (state.references.isEmpty) return;
    state.references = [];
    _notify();
  }

  Future<bool> compactSession() async {
    final api = _client;
    final current = state.current;
    if (api == null || current == null) {
      _setError('先打开一个会话');
      return false;
    }
    if (state.compacting) return false;
    if (state.isRunning || state.isWaiting) {
      _setError('请等这一轮结束再压缩');
      return false;
    }
    state.compacting = true;
    state.statusText = '正在压缩上下文…';
    _notify();
    try {
      final info = await api.compactSession(current.id);
      if (_disposed || state.current?.id != current.id) return false;
      final frames = await api.rawEvents(current.id, after: state.lastSeq);
      if (_disposed || state.current?.id != current.id) return false;
      for (final frame in frames) {
        ChatReducer.applyFrame(state, frame);
      }
      _applySessionInfo(info);
      state.compacting = false;
      _notify();
      return true;
    } catch (error) {
      if (_disposed) return false;
      state.compacting = false;
      _notify();
      _setError(_messageOf(error));
      return false;
    }
  }

  Future<void> resolveApproval(String decision) async {
    final api = _client;
    final current = state.current;
    if (api == null || current == null || state.approvalBusy) return;
    state.approvalBusy = true;
    _notify();
    try {
      final info = await api.resolveApproval(current.id, decision);
      if (_disposed || state.current?.id != current.id) return;
      state.approvals = [];
      _applySessionInfo(info);
      _notify();
      _startStream(state.lastSeq);
    } catch (error) {
      if (_disposed) return;
      if (error is ApiException && error.statusCode == 409) {
        await _reconcileApprovals();
        _setError('该操作已处理，状态已刷新');
      } else {
        _setError(_messageOf(error));
      }
    } finally {
      if (!_disposed) {
        state.approvalBusy = false;
        _notify();
      }
    }
  }

  Future<void> _reconcileApprovals() async {
    final api = _client;
    final current = state.current;
    if (api == null || current == null) return;
    state.approvals = [];
    _notify();
    try {
      final info = await api.session(current.id);
      if (_disposed || state.current?.id != current.id) return;
      _applySessionInfo(info);
      if (info.pendingCount > 0) {
        try {
          final actions = await api.pending(current.id);
          if (!_disposed && state.current?.id == current.id) {
            state.approvals = ChatReducer.toApprovals(actions);
          }
        } catch (_) {}
      }
      _notify();
      if (info.status == 'running' || info.status == 'waiting_confirmation') {
        _startStream(state.lastSeq);
      }
    } catch (_) {}
  }

  Future<void> interrupt() async {
    final api = _client;
    final current = state.current;
    if (api == null || current == null) return;
    try {
      await api.interrupt(current.id);
      if (_disposed || state.current?.id != current.id) return;
      state.status = 'paused';
      state.statusText = '已暂停';
      state.pendingTool = '';
      _notify();
    } catch (error) {
      _setError(_messageOf(error));
    }
  }

  Future<void> setModelTier(String tier) async {
    await ref.read(appConfigProvider.notifier).setModelTier(tier);
    final api = _client;
    final current = state.current;
    if (api == null) return;
    if (current == null) {
      state = state.copyWith(clearPendingModel: true);
      return;
    }
    if (state.isRunning || state.isWaiting) {
      state.pendingModelTier = tier;
      _notify();
      return;
    }
    // 不按模型名提前返回：default 与 fast 可能配置成同一个模型，
    // 这时仍要更新会话档位；后端对相同模型是幂等的。

    final seq = ++_modelSyncSeq;
    try {
      final info = await api.updateSession(current.id, model: tier);
      if (_disposed || seq != _modelSyncSeq || state.current?.id != info.id) {
        return;
      }
      state.pendingModelTier = null;
      _applySessionInfo(info);
      _notify();
    } catch (error) {
      if (_disposed || seq != _modelSyncSeq) return;
      if (error is ApiException && error.statusCode == 409) {
        state.pendingModelTier = tier;
        _notify();
        return;
      }
      final status = error is ApiException ? error.statusCode : 0;
      _setError(
        status == 400 || status == 422 ? '后端未更新，请重启服务' : _messageOf(error),
      );
    }
  }

  Future<void> flushPendingModel() async {
    final tier = state.pendingModelTier;
    if (tier == null || tier.isEmpty) return;
    if (state.current == null) {
      state = state.copyWith(clearPendingModel: true);
      _notify();
      return;
    }
    if (state.isRunning || state.isWaiting) return;
    state.pendingModelTier = null;
    _notify();
    await setModelTier(tier);
  }

  Future<void> renameSession(String id, String title) async {
    final api = _client;
    final trimmed = title.trim();
    if (api == null || trimmed.isEmpty) return;
    try {
      final info = await api.updateSession(id, title: trimmed);
      if (_disposed) return;
      final sessions = [
        for (final item in state.sessions)
          if (item.id == id) item.copyWith(title: info.title) else item,
      ];
      state.sessions = sessions;
      if (state.current?.id == id) {
        state.current = info;
      }
      _notify();
    } catch (error) {
      _setError(_messageOf(error));
    }
  }

  Future<void> togglePin(String id) async {
    final api = _client;
    if (api == null) return;
    SessionInfo? target;
    for (final item in state.sessions) {
      if (item.id == id) {
        target = item;
        break;
      }
    }
    target ??= state.current?.id == id ? state.current : null;
    if (target == null) return;
    try {
      final info = await api.updateSession(id, pinned: !target.pinned);
      if (_disposed) return;
      if (state.current?.id == id) state.current = info;
      await refreshSessions();
    } catch (error) {
      _setError(_messageOf(error));
    }
  }

  Future<bool> deleteSession(String id) async {
    final api = _client;
    if (api == null) return false;
    final wasCurrent = state.current?.id == id;
    try {
      await api.deleteSession(id);
    } catch (error) {
      _setError(_messageOf(error));
      return false;
    }
    if (_disposed) return false;
    if (wasCurrent) {
      stopStream();
      state = state.copyWith(
        clearCurrent: true,
        messages: [],
        approvals: [],
        status: 'idle',
        statusText: '',
        lastSeq: 0,
        streamingId: '',
        optimisticUserId: '',
        pendingTool: '',
        toolIndex: {},
        references: [],
        loadingSession: false,
        revision: state.revision + 1,
      );
      unawaited(ref.read(appConfigProvider.notifier).rememberSession(null));
      await refreshSessions();
      if (!_disposed && state.sessions.isNotEmpty) {
        await openSession(state.sessions.first.id, quiet: true);
      }
    } else {
      await refreshSessions();
    }
    return true;
  }

  Future<int> deleteSessions(List<String> ids) async {
    final api = _client;
    if (api == null || ids.isEmpty) return 0;
    final removed = <String>{};
    for (final id in ids) {
      try {
        await api.deleteSession(id);
        removed.add(id);
      } catch (_) {}
    }
    if (_disposed) return ids.length - removed.length;
    final wasCurrent =
        state.current != null && removed.contains(state.current!.id);
    if (removed.isNotEmpty) {
      state.sessions = state.sessions
          .where((item) => !removed.contains(item.id))
          .toList();
    }
    if (wasCurrent) {
      stopStream();
      state = state.copyWith(
        clearCurrent: true,
        messages: [],
        approvals: [],
        status: 'idle',
        statusText: '',
        lastSeq: 0,
        streamingId: '',
        optimisticUserId: '',
        pendingTool: '',
        toolIndex: {},
        references: [],
        loadingSession: false,
      );
      unawaited(ref.read(appConfigProvider.notifier).rememberSession(null));
    }
    _notify();
    await refreshSessions();
    if (!_disposed && wasCurrent && state.sessions.isNotEmpty) {
      await openSession(state.sessions.first.id, quiet: true);
    }
    return ids.length - removed.length;
  }

  Future<void> _deleteSessionSilently(String id) async {
    final api = _client;
    if (api == null) return;
    try {
      await api.deleteSession(id);
    } catch (_) {
      return;
    }
    if (_disposed) return;
    if (state.current?.id == id) {
      stopStream();
      state = state.copyWith(
        clearCurrent: true,
        messages: [],
        approvals: [],
        status: 'idle',
        statusText: '',
        lastSeq: 0,
        streamingId: '',
        optimisticUserId: '',
        pendingTool: '',
        toolIndex: {},
        references: [],
        loadingSession: false,
      );
    }
    state.sessions = state.sessions.where((item) => item.id != id).toList();
    _notify();
  }

  Future<void> _pruneEmptySessions() async {
    if (_emptyPruned) return;
    _emptyPruned = true;
    final empties = state.sessions
        .where(
          (item) =>
              item.title == '新会话' &&
              item.lastSeq == 0 &&
              (item.status == 'idle' || item.status == 'error'),
        )
        .toList();
    if (empties.length <= 1) return;

    final currentId = state.current?.id ?? '';
    final preferred = empties.any((item) => item.id == currentId)
        ? currentId
        : empties.first.id;
    var changed = false;
    for (final item in empties) {
      if (item.id == preferred) continue;
      await _deleteSessionSilently(item.id);
      changed = true;
      if (_disposed) return;
    }
    if (changed) await refreshSessions();
  }

  void toggleReasoning(String id) {
    for (final message in state.messages) {
      if (message.id != id) continue;
      message.reasoningOpen = !message.reasoningOpen;
      _notify();
      return;
    }
  }

  void toggleTool(String id) {
    for (final message in state.messages) {
      if (message.id != id) continue;
      message.toolOpen = !message.toolOpen;
      _notify();
      return;
    }
  }

  void toggleToolStep(String messageId, String stepId) {
    for (final message in state.messages) {
      if (message.id != messageId) continue;
      for (final step in message.toolSteps) {
        if (step.id != stepId) continue;
        step.open = !step.open;
        _notify();
        return;
      }
    }
  }

  bool get _currentIsEmpty {
    final current = state.current;
    if (current == null) return false;
    if (state.isRunning) return false;
    if (state.status != 'idle' && state.status != 'error') return false;
    return state.messages.isEmpty;
  }

  void stopStream() {
    _stream?.abort();
    _stream = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> ensureStream({bool force = false}) async {
    final api = _client;
    final current = state.current;
    if (api == null || current == null) return;
    if (!force && _stream != null) return;
    if (force) {
      _stream?.abort();
      _stream = null;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    }
    // SSE 结束后 connected 会停在 false，回到前台时补一次尾部事件恢复状态。
    if (!state.isRunning && !state.isWaiting) {
      if (!force && state.connected) return;
      try {
        final frames = await api.rawEvents(current.id, after: state.lastSeq);
        if (_disposed || state.current?.id != current.id) return;
        for (final frame in frames) {
          ChatReducer.applyFrame(state, frame);
        }
        if (!state.connected) state.connected = true;
        _notify();
      } catch (_) {}
      return;
    }
    try {
      final frames = await api.rawEvents(current.id, after: state.lastSeq);
      if (_disposed || state.current?.id != current.id) return;
      for (final frame in frames) {
        ChatReducer.applyFrame(state, frame);
      }
      final info = await api.session(current.id);
      if (_disposed || state.current?.id != current.id) return;
      _applySessionInfo(info);
      if (!state.connected) state.connected = true;
      _notify();
      if (info.status == 'running' || info.status == 'waiting_confirmation') {
        _startStream(state.lastSeq);
      }
    } catch (_) {
      _scheduleReconnect(current.id);
    }
  }

  void _applySessionInfo(SessionInfo info) {
    if (state.current?.id != info.id) return;
    state.current = info;
    state.status = info.status;
    state.statusText = _statusTextFor(info);
    state.sessions = [
      for (final item in state.sessions)
        if (item.id == info.id) info else item,
    ];
  }

  void _startStream(int after) {
    final api = _client;
    final current = state.current;
    if (api == null || current == null) return;
    _stream?.abort();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _tokenTimer?.cancel();
    _tokenTimer = null;

    final sessionId = current.id;
    final connection = api.connectEvents(sessionId, after: after);
    _stream = connection;

    connection.frames.listen(
      (frame) {
        if (_disposed || state.current?.id != sessionId) return;
        _handleFrame(frame);
      },
      onError: (Object error) {
        if (!identical(_stream, connection)) return;
        _stream = null;
        if (_disposed || state.current?.id != sessionId) return;
        state.connected = false;
        _notify();
        _scheduleReconnect(sessionId);
      },
      onDone: () {
        if (!identical(_stream, connection)) return;
        _stream = null;
        if (_disposed || state.current?.id != sessionId) return;
        _scheduleReconnect(sessionId);
      },
      cancelOnError: true,
    );

    if (!state.connected) {
      state.connected = true;
      _notify();
    }
  }

  void _scheduleReconnect(String sessionId) {
    if (_disposed) return;
    if (!state.isRunning && !state.isWaiting) return;
    if (_reconnectTimer != null) return;
    _reconnectTimer = Timer(const Duration(milliseconds: 1500), () {
      _reconnectTimer = null;
      unawaited(_reconnect(sessionId));
    });
  }

  Future<void> _reconnect(String sessionId) async {
    final api = _client;
    if (api == null || _disposed || state.current?.id != sessionId) return;
    if (!state.isRunning && !state.isWaiting) {
      state.connected = true;
      _notify();
      return;
    }
    try {
      final frames = await api.rawEvents(sessionId, after: state.lastSeq);
      if (_disposed || state.current?.id != sessionId) return;
      for (final frame in frames) {
        ChatReducer.applyFrame(state, frame);
      }
      _notify();

      final info = await api.session(sessionId);
      if (_disposed || state.current?.id != sessionId) return;
      _applySessionInfo(info);
      _notify();

      if (info.status == 'running' || info.status == 'waiting_confirmation') {
        _startStream(state.lastSeq);
      } else {
        state.connected = true;
        _notify();
      }
      unawaited(refreshSessions());
    } catch (_) {
      _scheduleReconnect(sessionId);
    }
  }

  void _handleFrame(EventFrame frame) {
    final changed = ChatReducer.applyFrame(state, frame);
    if (!changed) return;

    if (frame.type == 'token') {
      _tokenTimer?.cancel();
      _tokenTimer = Timer(const Duration(milliseconds: 120), () {
        _tokenTimer = null;
        if (_disposed) return;
        state.connected = true;
        _notify();
      });
      return;
    }

    _tokenTimer?.cancel();
    _tokenTimer = null;

    if (frame.type == 'status') {
      final status = asString(frame.data['status']);
      final current = state.current;
      if (current != null && status.isNotEmpty) {
        state.current = current.copyWith(
          status: status,
          pendingCount: status == 'waiting_confirmation'
              ? state.approvals.length
              : 0,
        );
      }
      if (status == 'idle' || status == 'paused' || status == 'error') {
        _stampTurnMetrics();
        unawaited(refreshSessions());
        unawaited(flushPendingModel());
        if (status == 'idle') _drainQueue();
      }
    }

    if (frame.type == 'approval_required') {
      state.approvalBusy = false;
      final current = state.current;
      if (current != null) {
        state.current = current.copyWith(
          status: 'waiting_confirmation',
          pendingCount: state.approvals.length,
        );
      }
    }

    if (frame.type == 'approval_resolved') {
      final current = state.current;
      if (current != null) {
        state.current = current.copyWith(status: 'running', pendingCount: 0);
      }
    }

    if (frame.type == 'message') {
      final source = asString(frame.data['source']);
      if (source == 'user' && state.current != null) {
        unawaited(
          ref
              .read(appConfigProvider.notifier)
              .rememberSession(state.current!.id),
        );
      }
    }

    state.connected = true;
    _notify();
  }

  String _messageOf(Object error) {
    if (error is ApiException) return error.message;
    return '$error';
  }
}
