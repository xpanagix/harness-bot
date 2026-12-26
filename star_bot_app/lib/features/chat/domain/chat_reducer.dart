import 'dart:convert';

import '../../../core/network/api_models.dart';
import 'chat_models.dart';

int _idSeed = 0;

String _nextId(String prefix) {
  _idSeed += 1;
  return '$prefix-$_idSeed';
}

String _cap(String text, int limit) {
  if (text.length <= limit) return text;
  return '${text.substring(0, limit)}\n[…截断 ${text.length - limit} 字]';
}

String _pretty(Object? value) {
  try {
    return const JsonEncoder.withIndent('  ').convert(value);
  } catch (_) {
    return '$value';
  }
}

String iconForTool(String name) {
  final key = name.toLowerCase();
  if (key.contains('search')) return 'search';
  if (key.contains('fetch') || key.contains('url')) return 'world';
  if (key.contains('report')) return 'report';
  if (key.contains('image') ||
      key.contains('generate') ||
      key.contains('draw')) {
    return 'report';
  }
  if (key.contains('remember')) return 'brain';
  if (key.contains('file')) return 'file';
  if (key.contains('terminal') || key.contains('bash')) return 'terminal';
  if (key.contains('browser')) return 'browser';
  if (key.contains('tracker')) return 'list';
  if (key.contains('task')) return 'users';
  return 'tool';
}

UiMessage _makeMessage(
  MessageRole role,
  String content, {
  String? id,
  List<UiAttachment>? attachments,
}) {
  return UiMessage(
    id: id ?? _nextId(role.name),
    role: role,
    content: content,
    attachments: attachments,
  );
}

List<UiAttachment> normalizeAttachments(dynamic raw) {
  if (raw is! List) return [];
  return raw
      .map((item) => UiAttachment.fromJson(asMap(item)))
      .where((item) => item.id.isNotEmpty || item.localPath.isNotEmpty)
      .toList();
}

class ChatReducer {
  static bool applyFrame(ChatViewState state, EventFrame frame) {
    final seq = frame.seq;
    if (seq != null && seq > state.lastSeq) {
      state.lastSeq = seq;
    }
    final data = frame.data;

    switch (frame.type) {
      case 'token':
        return _applyToken(state, data);
      case 'message':
        return _applyMessage(state, frame);
      case 'action':
        return _applyAction(state, data);
      case 'observation':
        return _applyObservation(state, data);
      case 'approval_required':
        return _applyApprovalRequired(state, data);
      case 'approval_resolved':
        state.approvals = [];
        state.status = 'running';
        state.statusText = data['decision'] == 'reject'
            ? '已拒绝操作，继续处理…'
            : '已批准，继续执行…';
        return true;
      case 'status':
        return _applyStatus(state, data);
      case 'error':
        return _applyError(state, data);
      case 'rejection':
        return _applyRejection(state, data);
      case 'condensation':
        return _applyCondensation(state, data);
      case 'usage':
        return _applyUsage(state, data);
      default:
        return false;
    }
  }

  // 上一轮的工具步骤属于历史，换轮次时只丢弃过期的 id 映射。
  static void _resetToolIndex(ChatViewState state) {
    state.toolIndex.clear();
  }

  static UiMessage? _findToolGroup(ChatViewState state) {
    var start = 0;
    for (var index = state.messages.length - 1; index >= 0; index -= 1) {
      final role = state.messages[index].role;
      if (role == MessageRole.user || role == MessageRole.system) {
        start = index + 1;
        break;
      }
    }
    for (var index = state.messages.length - 1; index >= start; index -= 1) {
      final message = state.messages[index];
      if (message.role == MessageRole.tool && !message.toolClosed) {
        return message;
      }
    }
    return null;
  }

  static UiMessage _ensureToolGroup(ChatViewState state) {
    final existing = _findToolGroup(state);
    if (existing != null) return existing;
    final group = _makeMessage(MessageRole.tool, '');
    state.messages.add(group);
    return group;
  }

  static String _groupProgress(UiMessage group) {
    final total = group.toolSteps.length;
    final finished = group.toolSteps
        .where(
          (step) =>
              step.status == ToolStatus.done ||
              step.status == ToolStatus.error ||
              step.status == ToolStatus.rejected ||
              step.status == ToolStatus.stopped,
        )
        .length;
    ToolStep? running;
    for (final step in group.toolSteps) {
      if (step.status == ToolStatus.running) running = step;
    }
    if (running != null) {
      return '正在执行 ${running.name} · 已完成 $finished/$total 步';
    }
    return '已完成 $finished/$total 步';
  }

  static void _syncToolGroup(UiMessage group) {
    if (group.toolSteps.isNotEmpty) {
      final last = group.toolSteps.last;
      group.toolIcon = last.icon;
      group.toolStatus = last.status;
    }
    group.content = _groupProgress(group);
  }

  static ({UiMessage group, ToolStep step})? _findToolStep(
    ChatViewState state,
    String key,
  ) {
    final mapped = state.toolIndex[key];
    if (mapped != null) {
      for (final message in state.messages) {
        if (message.role != MessageRole.tool) continue;
        for (final step in message.toolSteps) {
          if (step.id == mapped) return (group: message, step: step);
        }
      }
    }

    final group = _findToolGroup(state);
    if (group == null) return null;
    for (var index = group.toolSteps.length - 1; index >= 0; index -= 1) {
      final step = group.toolSteps[index];
      if (step.status == ToolStatus.running) {
        return (group: group, step: step);
      }
    }
    return null;
  }

  static UiMessage _ensureDraft(ChatViewState state) {
    for (final message in state.messages) {
      if (message.role == MessageRole.assistant && message.streaming) {
        return message;
      }
    }
    final draft = _makeMessage(MessageRole.assistant, '', id: 'draft')
      ..streaming = true;
    state.messages.add(draft);
    state.streamingId = draft.id;
    return draft;
  }

  static bool _finalizeDraft(ChatViewState state) {
    final index = state.messages.indexWhere(
      (message) => message.role == MessageRole.assistant && message.streaming,
    );
    if (index < 0) {
      state.streamingId = '';
      return false;
    }

    final message = state.messages[index];
    message.streaming = false;
    if (message.content.trim().isEmpty && message.reasoning.trim().isEmpty) {
      state.messages.removeAt(index);
      state.streamingId = '';
      return true;
    }
    if (message.id == 'draft') {
      message.id = _nextId('assistant');
    }
    state.streamingId = '';
    return true;
  }

  static bool _applyToken(ChatViewState state, Map<String, dynamic> data) {
    final kind = asString(data['kind']);
    final text = asString(data['text']);
    if (text.isEmpty) return false;

    if (kind == 'content' || kind == 'reasoning') {
      final draft = _ensureDraft(state);
      if (kind == 'content') {
        draft.content += text;
      } else {
        draft.reasoning += text;
      }
      if (state.status != 'running') {
        state.status = 'running';
        state.statusText = state.pendingTool.isNotEmpty
            ? '正在使用 ${state.pendingTool}…'
            : '正在思考…';
      }
      return true;
    }

    if (kind == 'tool_name') {
      state.pendingTool = text;
      state.statusText = '准备调用 $text…';
      return true;
    }

    return false;
  }

  static bool _applyUserMessage(
    ChatViewState state,
    EventFrame frame,
    String content,
    List<UiAttachment> attachments,
  ) {
    if (content.isEmpty && attachments.isEmpty) return false;

    if (state.optimisticUserId.isNotEmpty) {
      UiMessage? optimistic;
      for (final message in state.messages) {
        if (message.id == state.optimisticUserId) {
          optimistic = message;
          break;
        }
      }
      if (optimistic != null) {
        if (content.trim().isNotEmpty) optimistic.content = content;
        if (attachments.isNotEmpty) {
          optimistic.attachments = [
            for (var index = 0; index < attachments.length; index += 1)
              if (index < optimistic.attachments.length &&
                  optimistic.attachments[index].localPath.isNotEmpty)
                attachments[index].copyWith(
                  localPath: optimistic.attachments[index].localPath,
                )
              else
                attachments[index],
          ];
        }
        optimistic.id = 'user-${frame.seq ?? _nextId('u')}';
        state.optimisticUserId = '';
        return true;
      }
      state.optimisticUserId = '';
    }

    final last = state.messages.isEmpty ? null : state.messages.last;
    if (last != null &&
        last.role == MessageRole.user &&
        content.trim().isNotEmpty &&
        last.content.trim() == content.trim() &&
        DateTime.now().difference(last.ts).inSeconds < 15) {
      last.id = 'user-${frame.seq ?? _nextId('u')}';
      if (attachments.isNotEmpty) last.attachments = attachments;
      return true;
    }

    _resetToolIndex(state);
    state.messages.add(
      _makeMessage(
        MessageRole.user,
        content,
        id: 'user-${frame.seq ?? _nextId('u')}',
        attachments: attachments,
      ),
    );
    return true;
  }

  static bool _applyMessage(ChatViewState state, EventFrame frame) {
    final data = frame.data;
    final source = asString(data['source']);
    final content = asString(data['content']);
    final reasoning = asString(data['reasoning_content']);

    if (source == 'user') {
      return _applyUserMessage(
        state,
        frame,
        content,
        normalizeAttachments(data['attachments']),
      );
    }

    // SDK 内部环境提示（如恢复对话的纠偏指令）不属于对话内容。
    if (source == 'environment') return false;

    if (content.isEmpty && reasoning.isEmpty) return false;

    UiMessage? draft;
    for (final message in state.messages) {
      if (message.role == MessageRole.assistant && message.streaming) {
        draft = message;
        break;
      }
    }

    if (draft != null) {
      if (content.isNotEmpty) draft.content = content;
      if (reasoning.isNotEmpty) draft.reasoning = reasoning;
      draft.streaming = false;
      if (draft.id == 'draft') {
        draft.id = 'assistant-${frame.seq ?? _nextId('a')}';
      }
      state.streamingId = '';
      return true;
    }

    final message = _makeMessage(
      MessageRole.assistant,
      content,
      id: 'assistant-${frame.seq ?? _nextId('a')}',
    );
    message.reasoning = reasoning;
    state.messages.add(message);
    return true;
  }

  static bool _applyAction(ChatViewState state, Map<String, dynamic> data) {
    final toolName = asString(data['tool_name'], '工具');
    final summary = asString(data['summary'], toolName);
    final toolCallId = asString(data['tool_call_id']);
    final risk = asString(data['security_risk']);

    _finalizeDraft(state);

    final detailParts = <String>[];
    final thought = asString(data['thought']);
    if (thought.isNotEmpty) detailParts.add('思考：$thought');
    if (data['action'] != null) detailParts.add(_pretty(data['action']));

    final group = _ensureToolGroup(state);
    final stepId = 'step-${toolCallId.isEmpty ? _nextId('s') : toolCallId}';
    final step = ToolStep(
      id: stepId,
      name: toolName,
      icon: iconForTool(toolName),
      status: ToolStatus.running,
      summary: _cap(summary, 2000),
      detail: _cap(detailParts.join('\n\n'), 6000),
      risk: risk,
    );
    group.toolSteps.add(step);
    _syncToolGroup(group);
    state.toolIndex[toolCallId.isEmpty ? stepId : toolCallId] = stepId;
    state.pendingTool = toolName;
    state.statusText = '正在执行 $toolName…';
    return true;
  }

  static bool _applyObservation(
    ChatViewState state,
    Map<String, dynamic> data,
  ) {
    final key = asString(data['tool_call_id'], asString(data['action_id']));
    final toolName = asString(data['tool_name'], '工具');
    final content = asString(data['content']);
    final failed = asBool(data['is_error']);

    final found = _findToolStep(state, key);
    if (found != null) {
      found.step.status = failed ? ToolStatus.error : ToolStatus.done;
      if (found.step.name.isEmpty) found.step.name = toolName;
      if (content.isNotEmpty) found.step.detail = _cap(content, 8000);
      _syncToolGroup(found.group);
      state.statusText = failed
          ? '${found.step.name} 执行失败'
          : '${found.step.name} 已完成';
      return true;
    }

    final group = _ensureToolGroup(state);
    final stepId = 'step-${key.isEmpty ? _nextId('obs') : key}';
    final step = ToolStep(
      id: stepId,
      name: toolName,
      icon: iconForTool(toolName),
      status: failed ? ToolStatus.error : ToolStatus.done,
      summary: '工具执行完成',
      detail: _cap(content, 8000),
      risk: '',
    );
    group.toolSteps.add(step);
    _syncToolGroup(group);
    state.toolIndex[key.isEmpty ? stepId : key] = stepId;
    state.statusText = failed ? '$toolName 执行失败' : '$toolName 已完成';
    return true;
  }

  static List<UiApproval> toApprovals(List<PendingAction> actions) {
    return [
      for (var index = 0; index < actions.length; index += 1)
        UiApproval(
          id: actions[index].id.isEmpty ? 'approval-$index' : actions[index].id,
          toolName: actions[index].toolName.isEmpty
              ? '操作'
              : actions[index].toolName,
          summary: actions[index].summary,
          risk: actions[index].securityRisk,
          thought: _cap(actions[index].thought ?? '', 800),
          actionText: actions[index].action == null
              ? ''
              : _cap(_pretty(actions[index].action), 1200),
        ),
    ];
  }

  static List<UiApproval> approvalsFromData(Map<String, dynamic> data) {
    final raw = data['actions'];
    if (raw is! List) return const [];
    return toApprovals(
      raw.map((item) => PendingAction.fromJson(asMap(item))).toList(),
    );
  }

  static String addOptimisticUser(
    ChatViewState state,
    String content,
    List<UiAttachment> attachments,
    List<UiReference> references,
  ) {
    _resetToolIndex(state);
    final message = _makeMessage(
      MessageRole.user,
      content,
      id: 'local-${DateTime.now().millisecondsSinceEpoch}',
      attachments: attachments,
    )..references = references;
    state.messages.add(message);
    state.optimisticUserId = message.id;
    return message.id;
  }

  static bool _applyApprovalRequired(
    ChatViewState state,
    Map<String, dynamic> data,
  ) {
    state.approvals = approvalsFromData(data);
    state.status = 'waiting_confirmation';
    state.statusText = state.approvals.isEmpty
        ? '等待你确认操作'
        : '等待你确认 ${state.approvals.length} 个操作';
    _finalizeDraft(state);
    return true;
  }

  /// 封档当前工具组：仍在执行的步骤标记为「已停止」，收起并停止接收后续步骤。
  /// 与小程序 reducer.ts 的 closeToolGroup 语义一致。
  static void _closeToolGroup(ChatViewState state) {
    final group = _findToolGroup(state);
    if (group == null) return;
    for (final step in group.toolSteps) {
      if (step.status == ToolStatus.running) step.status = ToolStatus.stopped;
    }
    group.toolOpen = false;
    group.toolClosed = true;
    _syncToolGroup(group);
  }

  static void _completeTurn(ChatViewState state) {
    _finalizeDraft(state);
    state.messages.removeWhere(
      (message) =>
          message.role == MessageRole.assistant &&
          message.content.trim().isEmpty &&
          message.reasoning.trim().isEmpty,
    );
    // 思考内容保留（默认收起），历史回看时仍然能看到当时的推理。
    _closeToolGroup(state);
    state.pendingTool = '';
    state.toolIndex.clear();
    state.streamingId = '';
  }

  static bool _applyStatus(ChatViewState state, Map<String, dynamic> data) {
    final status = asString(data['status']);
    if (status.isEmpty) return false;
    final detail = asString(data['detail']);
    state.status = status;

    switch (status) {
      case 'running':
        state.statusText = detail.contains('interrupt')
            ? '正在停止…'
            : state.pendingTool.isNotEmpty
            ? '正在使用 ${state.pendingTool}…'
            : '正在思考…';
        break;
      case 'waiting_confirmation':
        state.statusText = '等待你确认操作';
        break;
      case 'paused':
        state.statusText = '已暂停';
        state.pendingTool = '';
        state.approvals = [];
        _finalizeDraft(state);
        _closeToolGroup(state);
        break;
      case 'idle':
        state.statusText = '';
        state.approvals = [];
        _completeTurn(state);
        break;
      case 'error':
        state.statusText = '执行出错';
        state.pendingTool = '';
        state.approvals = [];
        _finalizeDraft(state);
        _closeToolGroup(state);
        break;
    }
    return true;
  }

  static bool _applyError(ChatViewState state, Map<String, dynamic> data) {
    final raw = asString(data['message'], '未知错误');
    final interrupted = RegExp(
      r'Tool call interrupted before completion',
      caseSensitive: false,
    ).hasMatch(raw);
    final content = interrupted ? '已暂停，上一轮工具调用被中断。' : '错误：${_cap(raw, 4000)}';

    state.status = interrupted ? 'paused' : 'error';
    state.statusText = interrupted ? '已暂停' : '执行出错';
    state.pendingTool = '';
    state.approvals = [];
    _finalizeDraft(state);
    _closeToolGroup(state);

    for (var index = state.messages.length - 1; index >= 0; index -= 1) {
      final message = state.messages[index];
      if (message.role == MessageRole.user ||
          message.role == MessageRole.assistant) {
        break;
      }
      if (message.role == MessageRole.system && message.content == content) {
        return true;
      }
    }

    state.messages.add(_makeMessage(MessageRole.system, content));
    return true;
  }

  static bool _applyUsage(ChatViewState state, Map<String, dynamic> data) {
    final prompt = asInt(data['prompt_tokens']);
    final completion = asInt(data['completion_tokens']);
    final rawCost = data['cost'];
    final cost = rawCost is num ? rawCost.toDouble() : null;
    if (prompt <= 0 && completion <= 0 && (cost == null || cost <= 0)) {
      return false;
    }

    // Usage belongs to the current turn: the last assistant message after the
    // last user message. Ignore turns that failed before producing a reply.
    var turnStart = -1;
    for (var index = state.messages.length - 1; index >= 0; index -= 1) {
      if (state.messages[index].role == MessageRole.user) {
        turnStart = index;
        break;
      }
    }
    for (var index = state.messages.length - 1; index > turnStart; index -= 1) {
      final message = state.messages[index];
      if (message.role != MessageRole.assistant) continue;
      message
        ..promptTokens = prompt
        ..completionTokens = completion
        ..cost = cost
        ..currency = asString(data['currency'], 'CNY');
      return true;
    }
    return false;
  }

  static bool _applyRejection(ChatViewState state, Map<String, dynamic> data) {
    final key = asString(data['tool_call_id'], asString(data['action_id']));
    final found = _findToolStep(state, key);
    if (found == null) return false;

    final reason = asString(data['reason']);
    found.step.status = ToolStatus.rejected;
    found.step.detail = _cap(
      [
        found.step.detail,
        if (reason.isNotEmpty) '拒绝原因：$reason',
      ].where((item) => item.isNotEmpty).join('\n\n'),
      6000,
    );
    _syncToolGroup(found.group);
    state.statusText =
        '${found.step.name.isEmpty ? '操作' : found.step.name} 已被拒绝';
    return true;
  }

  static bool _applyCondensation(
    ChatViewState state,
    Map<String, dynamic> data,
  ) {
    final summary = asString(data['summary']);
    final message = _makeMessage(MessageRole.system, '')
      ..compacted = true
      ..compactSummary = _cap(summary, 6000)
      ..compactForgotten = asInt(data['forgotten']);
    state.messages.add(message);
    return true;
  }
}
