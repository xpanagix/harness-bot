import '../../../core/network/api_models.dart';

enum MessageRole { user, assistant, tool, system }

enum ToolStatus { none, running, done, error, rejected, stopped }

String formatBytes(int size) {
  if (size <= 0) return '0 B';
  if (size < 1024) return '$size B';
  if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
  return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String attachmentKindLabel(String kind) => switch (kind) {
  'image' => '图片',
  'document' => '文档',
  'text' => '文本',
  _ => '文件',
};

/// Rough token budget: CJK glyphs cost ~0.7 token, latin ~0.25.
int estimateTokens(String text) {
  if (text.isEmpty) return 0;
  var cjk = 0;
  var other = 0;
  for (final rune in text.runes) {
    if (rune >= 0x2E80) {
      cjk += 1;
    } else {
      other += 1;
    }
  }
  return (cjk * 0.7 + other * 0.26).ceil();
}

String formatTokenCount(int tokens) {
  if (tokens >= 1000000) {
    final value = tokens / 1000000;
    return '${value.toStringAsFixed(value >= 10 ? 0 : 1)}M';
  }
  if (tokens >= 1000) {
    final value = tokens / 1000;
    return '${value.toStringAsFixed(value >= 10 ? 0 : 1)}k';
  }
  return '$tokens';
}

String formatDuration(int milliseconds) {
  if (milliseconds < 1000) return '${milliseconds}ms';
  final seconds = milliseconds / 1000;
  if (seconds < 60) return '${seconds.toStringAsFixed(1)}s';
  final minutes = seconds ~/ 60;
  final rest = (seconds % 60).round();
  return '$minutes分$rest秒';
}

String formatCost(double cost) {
  if (cost <= 0) return '¥0';
  if (cost >= 1) return '¥${cost.toStringAsFixed(2)}';
  if (cost >= 0.01) return '¥${cost.toStringAsFixed(3)}';
  return '¥${cost.toStringAsFixed(4)}';
}

class UiQueuedPrompt {
  const UiQueuedPrompt({
    required this.id,
    required this.text,
    required this.ts,
  });

  final String id;
  final String text;
  final DateTime ts;
}

class UiAttachment {
  UiAttachment({
    required this.id,
    required this.name,
    required this.size,
    required this.mime,
    required this.kind,
    this.width,
    this.height,
    this.pages,
    this.error,
    this.localPath = '',
  });

  String id;
  final String name;
  final int size;
  final String mime;
  final String kind;
  final int? width;
  final int? height;
  final int? pages;
  final String? error;
  final String localPath;

  bool get isImage => kind == 'image';
  String get sizeLabel => formatBytes(size);
  String get kindLabel => attachmentKindLabel(kind);
  String get key => id.isNotEmpty ? id : '$name-$localPath-$size';

  factory UiAttachment.fromJson(Map<String, dynamic> json) {
    return UiAttachment(
      id: asString(json['id']),
      name: asString(json['name'], '文件'),
      size: asInt(json['size']),
      mime: asString(json['mime'], 'application/octet-stream'),
      kind: asString(json['kind'], 'other'),
      width: json['width'] == null ? null : asInt(json['width']),
      height: json['height'] == null ? null : asInt(json['height']),
      pages: json['pages'] == null ? null : asInt(json['pages']),
      error: json['error'] == null ? null : asString(json['error']),
      localPath: asString(json['localPath']),
    );
  }

  UiAttachment copyWith({
    String? id,
    String? name,
    int? size,
    String? mime,
    String? kind,
    int? width,
    int? height,
    int? pages,
    String? error,
    String? localPath,
  }) {
    return UiAttachment(
      id: id ?? this.id,
      name: name ?? this.name,
      size: size ?? this.size,
      mime: mime ?? this.mime,
      kind: kind ?? this.kind,
      width: width ?? this.width,
      height: height ?? this.height,
      pages: pages ?? this.pages,
      error: error ?? this.error,
      localPath: localPath ?? this.localPath,
    );
  }
}

class ToolStep {
  ToolStep({
    required this.id,
    required this.name,
    required this.icon,
    required this.status,
    required this.summary,
    required this.detail,
    required this.risk,
    this.open = false,
  });

  String id;
  String name;
  String icon;
  ToolStatus status;
  String summary;
  String detail;
  String risk;
  bool open;

  String get statusLabel => switch (status) {
    ToolStatus.running => '执行中',
    ToolStatus.done => '完成',
    ToolStatus.error => '出错',
    ToolStatus.rejected => '已拒绝',
    ToolStatus.stopped => '已停止',
    ToolStatus.none => '',
  };
}

class UiReference {
  const UiReference({required this.sessionId, required this.title});

  final String sessionId;
  final String title;

  static UiReference fromSession(SessionInfo info) =>
      UiReference(sessionId: info.id, title: info.title);
}

class UiMessage {
  UiMessage({
    required this.id,
    required this.role,
    this.content = '',
    this.reasoning = '',
    this.streaming = false,
    this.reasoningOpen = false,
    this.toolIcon = 'tool',
    this.toolStatus = ToolStatus.none,
    List<ToolStep>? toolSteps,
    this.toolOpen = true,
    this.toolClosed = false,
    List<UiAttachment>? attachments,
    List<UiReference>? references,
    this.compacted = false,
    this.compactSummary = '',
    this.compactForgotten = 0,
    this.model = '',
    this.durationMs,
    this.tokenCount,
    this.promptTokens,
    this.completionTokens,
    this.cost,
    this.currency = 'CNY',
    DateTime? ts,
  }) : toolSteps = toolSteps ?? [],
       attachments = attachments ?? [],
       references = references ?? [],
       ts = ts ?? DateTime.now();

  String id;
  MessageRole role;
  String content;
  String reasoning;
  bool streaming;
  bool reasoningOpen;
  String toolIcon;
  ToolStatus toolStatus;
  List<ToolStep> toolSteps;
  bool toolOpen;

  /// 轮次结束时封档：保留历史工具轨迹，只收起；后续步骤不再写进这一组。
  bool toolClosed;
  List<UiAttachment> attachments;
  List<UiReference> references;
  bool compacted;
  String compactSummary;
  int compactForgotten;
  String model;
  int? durationMs;
  int? tokenCount;
  int? promptTokens;
  int? completionTokens;
  double? cost;
  String currency;
  DateTime ts;

  bool get hasReasoning => reasoning.trim().isNotEmpty;
  bool get hasBody => content.trim().isNotEmpty || attachments.isNotEmpty;
  bool get hasUsage => promptTokens != null || completionTokens != null;

  int get tokenEstimate =>
      completionTokens ??
      tokenCount ??
      (estimateTokens(content) + estimateTokens(reasoning));
  int get stepCount => toolSteps.length;
  double? get tokensPerSecond {
    final duration = durationMs;
    if (duration == null || duration < 600) return null;
    final tokens = tokenEstimate;
    if (tokens <= 0) return null;
    return tokens / (duration / 1000);
  }
}

class UiApproval {
  const UiApproval({
    required this.id,
    required this.toolName,
    required this.summary,
    required this.risk,
    required this.actionText,
    required this.thought,
  });

  final String id;
  final String toolName;
  final String summary;
  final String risk;
  final String actionText;
  final String thought;
}

class ChatViewState {
  ChatViewState({
    List<SessionInfo>? sessions,
    List<BotInfo>? bots,
    List<PresetInfo>? presets,
    List<ModelInfo>? models,
    this.current,
    List<UiMessage>? messages,
    List<UiApproval>? approvals,
    this.status = 'idle',
    this.statusText = '',
    this.lastSeq = 0,
    this.streamingId = '',
    this.optimisticUserId = '',
    this.pendingTool = '',
    Map<String, String>? toolIndex,
    this.pendingModelTier,
    List<UiAttachment>? composerAttachments,
    List<UiReference>? references,
    List<UiQueuedPrompt>? queued,
    this.booting = true,
    this.loadingSession = false,
    this.connected = false,
    this.configError,
    this.lastError,
    this.uploading = false,
    this.compacting = false,
    this.approvalBusy = false,
    this.revision = 0,
    this.jumpSeq,
    this.jumpSource = '',
  }) : sessions = sessions ?? [],
       bots = bots ?? [],
       presets = presets ?? [],
       models = models ?? [],
       messages = messages ?? [],
       approvals = approvals ?? [],
       toolIndex = toolIndex ?? {},
       composerAttachments = composerAttachments ?? [],
       references = references ?? [],
       queued = queued ?? [];

  List<SessionInfo> sessions;
  List<BotInfo> bots;
  List<PresetInfo> presets;
  List<ModelInfo> models;
  SessionInfo? current;
  List<UiMessage> messages;
  List<UiApproval> approvals;
  String status;
  String statusText;
  int lastSeq;
  String streamingId;
  String optimisticUserId;
  String pendingTool;
  Map<String, String> toolIndex;
  String? pendingModelTier;
  List<UiAttachment> composerAttachments;
  List<UiReference> references;
  List<UiQueuedPrompt> queued;
  bool booting;
  bool loadingSession;
  bool connected;
  String? configError;
  String? lastError;
  bool uploading;
  bool compacting;
  bool approvalBusy;
  int revision;
  int? jumpSeq;
  String jumpSource;

  bool get isRunning => status == 'running';
  bool get isWaiting => status == 'waiting_confirmation';
  bool get isBusy => isRunning || isWaiting || uploading || compacting;
  bool get hasMessages => messages.isNotEmpty;

  BotInfo? get currentBot {
    final id = current?.botId;
    if (id == null || id.isEmpty) return null;
    for (final bot in bots) {
      if (bot.id == id) return bot;
    }
    return null;
  }

  String get presetLabelForCurrent => presetLabel(current?.preset ?? 'auto');

  String modelNameFor(String tier) {
    for (final item in models) {
      if (item.tier == tier) return item.model;
    }
    return switch (tier) {
      'strong' => '深度模型',
      'fast' => '快速模型',
      _ => '均衡模型',
    };
  }

  String get currentModelName {
    final model = current?.model;
    if (model != null && model.isNotEmpty) return model;
    return modelNameFor('default');
  }

  String get currentTier {
    final model = current?.model;
    if (model == null || model.isEmpty) return '';
    for (final item in models) {
      if (item.model == model) return item.tier;
    }
    return '';
  }

  ChatViewState copyWith({
    List<SessionInfo>? sessions,
    List<BotInfo>? bots,
    List<PresetInfo>? presets,
    List<ModelInfo>? models,
    SessionInfo? current,
    bool clearCurrent = false,
    List<UiMessage>? messages,
    List<UiApproval>? approvals,
    String? status,
    String? statusText,
    int? lastSeq,
    String? streamingId,
    String? optimisticUserId,
    String? pendingTool,
    Map<String, String>? toolIndex,
    String? pendingModelTier,
    bool clearPendingModel = false,
    List<UiAttachment>? composerAttachments,
    List<UiReference>? references,
    List<UiQueuedPrompt>? queued,
    bool? booting,
    bool? loadingSession,
    bool? connected,
    String? configError,
    bool clearConfigError = false,
    String? lastError,
    bool clearLastError = false,
    bool? uploading,
    bool? compacting,
    bool? approvalBusy,
    int? revision,
    int? jumpSeq,
    bool clearJump = false,
    String? jumpSource,
  }) {
    return ChatViewState(
      sessions: sessions ?? this.sessions,
      bots: bots ?? this.bots,
      presets: presets ?? this.presets,
      models: models ?? this.models,
      current: clearCurrent ? null : (current ?? this.current),
      messages: messages ?? this.messages,
      approvals: approvals ?? this.approvals,
      status: status ?? this.status,
      statusText: statusText ?? this.statusText,
      lastSeq: lastSeq ?? this.lastSeq,
      streamingId: streamingId ?? this.streamingId,
      optimisticUserId: optimisticUserId ?? this.optimisticUserId,
      pendingTool: pendingTool ?? this.pendingTool,
      toolIndex: toolIndex ?? this.toolIndex,
      pendingModelTier: clearPendingModel
          ? null
          : (pendingModelTier ?? this.pendingModelTier),
      composerAttachments: composerAttachments ?? this.composerAttachments,
      references: references ?? this.references,
      queued: queued ?? this.queued,
      booting: booting ?? this.booting,
      loadingSession: loadingSession ?? this.loadingSession,
      connected: connected ?? this.connected,
      configError: clearConfigError ? null : (configError ?? this.configError),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      uploading: uploading ?? this.uploading,
      compacting: compacting ?? this.compacting,
      approvalBusy: approvalBusy ?? this.approvalBusy,
      revision: revision ?? this.revision,
      jumpSeq: clearJump ? null : (jumpSeq ?? this.jumpSeq),
      jumpSource: jumpSource ?? this.jumpSource,
    );
  }
}
