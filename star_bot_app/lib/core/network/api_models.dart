String asString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  return value is String ? value : value.toString();
}

int asInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(asString(value)) ?? fallback;
}

bool asBool(dynamic value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value == null) return fallback;
  final text = asString(value).toLowerCase();
  return text == 'true' || text == '1';
}

Map<String, dynamic> asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return const {};
}

List<Map<String, dynamic>> asMapList(dynamic value) {
  if (value is! List) return const [];
  return value.map(asMap).toList(growable: false);
}

class HealthInfo {
  const HealthInfo({
    required this.status,
    required this.version,
    required this.model,
    required this.presets,
    required this.features,
  });

  final String status;
  final String version;
  final String model;
  final List<String> presets;
  final List<String> features;

  factory HealthInfo.fromJson(Map<String, dynamic> json) {
    return HealthInfo(
      status: asString(json['status']),
      version: asString(json['version']),
      model: asString(json['model']),
      presets: (json['presets'] as List? ?? const [])
          .map((item) => asString(item))
          .toList(growable: false),
      features: (json['features'] as List? ?? const [])
          .map((item) => asString(item))
          .toList(growable: false),
    );
  }
}

class ModelInfo {
  const ModelInfo({required this.tier, required this.model});

  final String tier;
  final String model;

  factory ModelInfo.fromJson(Map<String, dynamic> json) {
    return ModelInfo(
      tier: asString(json['tier'], 'default'),
      model: asString(json['model']),
    );
  }
}

class ModelsInfo {
  const ModelsInfo({
    required this.models,
    required this.defaultModel,
    required this.strong,
    required this.fast,
  });

  final List<ModelInfo> models;
  final String defaultModel;
  final String strong;
  final String fast;

  factory ModelsInfo.fromJson(Map<String, dynamic> json) {
    final rawModels = json['models'];
    final models = rawModels is List
        ? rawModels.map((item) => ModelInfo.fromJson(asMap(item))).toList()
        : <ModelInfo>[];
    return ModelsInfo(
      models: models,
      defaultModel: asString(json['default']),
      strong: asString(json['strong']),
      fast: asString(json['fast']),
    );
  }

  String nameFor(String tier) {
    for (final item in models) {
      if (item.tier == tier) return item.model;
    }
    return switch (tier) {
      'strong' => strong,
      'fast' => fast,
      _ => defaultModel,
    };
  }
}

class PresetInfo {
  const PresetInfo({
    required this.name,
    required this.description,
    required this.tools,
  });

  final String name;
  final String description;
  final List<String> tools;

  factory PresetInfo.fromJson(Map<String, dynamic> json) {
    return PresetInfo(
      name: asString(json['name']),
      description: asString(json['description']),
      tools: (json['tools'] as List? ?? const [])
          .map((item) => asString(item))
          .toList(growable: false),
    );
  }
}

class SessionInfo {
  const SessionInfo({
    required this.id,
    required this.title,
    required this.preset,
    required this.model,
    required this.status,
    required this.confirmation,
    required this.createdAt,
    required this.updatedAt,
    required this.lastSeq,
    required this.pendingCount,
    required this.pinned,
    this.botId,
    this.error,
    this.metadata = const {},
  });

  final String id;
  final String title;
  final String preset;
  final String model;
  final String status;
  final String confirmation;
  final String createdAt;
  final String updatedAt;
  final int lastSeq;
  final int pendingCount;
  final bool pinned;
  final String? botId;
  final String? error;
  final Map<String, dynamic> metadata;

  DateTime get updatedAtDate =>
      DateTime.tryParse(updatedAt)?.toLocal() ??
      DateTime.fromMillisecondsSinceEpoch(0);

  bool get isRunning => status == 'running';
  bool get needsConfirmation => status == 'waiting_confirmation';

  factory SessionInfo.fromJson(Map<String, dynamic> json) {
    return SessionInfo(
      id: asString(json['id']),
      title: asString(json['title'], '新会话'),
      preset: asString(json['preset'], 'auto'),
      model: asString(json['model']),
      status: asString(json['status'], 'idle'),
      confirmation: asString(json['confirmation'], 'risky'),
      createdAt: asString(json['created_at']),
      updatedAt: asString(json['updated_at']),
      lastSeq: asInt(json['last_seq']),
      pendingCount: asInt(json['pending_count']),
      pinned: asBool(json['pinned']),
      botId: json['bot_id'] == null ? null : asString(json['bot_id']),
      error: json['error'] == null ? null : asString(json['error']),
      metadata: asMap(json['metadata']),
    );
  }

  SessionInfo copyWith({
    String? title,
    String? preset,
    String? model,
    String? status,
    String? confirmation,
    String? updatedAt,
    int? lastSeq,
    int? pendingCount,
    bool? pinned,
    String? botId,
    String? error,
    Map<String, dynamic>? metadata,
  }) {
    return SessionInfo(
      id: id,
      title: title ?? this.title,
      preset: preset ?? this.preset,
      model: model ?? this.model,
      status: status ?? this.status,
      confirmation: confirmation ?? this.confirmation,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSeq: lastSeq ?? this.lastSeq,
      pendingCount: pendingCount ?? this.pendingCount,
      pinned: pinned ?? this.pinned,
      botId: botId ?? this.botId,
      error: error ?? this.error,
      metadata: metadata ?? this.metadata,
    );
  }
}

class SessionCreate {
  const SessionCreate({
    this.title,
    this.preset = 'auto',
    this.model,
    this.confirmation = 'risky',
    this.botId,
  });

  final String? title;
  final String preset;
  final String? model;
  final String confirmation;
  final String? botId;

  Map<String, dynamic> toJson() => {
    if (title != null && title!.trim().isNotEmpty) 'title': title!.trim(),
    'preset': preset,
    if (model != null && model!.isNotEmpty) 'model': model,
    'confirmation': confirmation,
    if (botId != null && botId!.isNotEmpty) 'bot_id': botId,
  };
}

class BotInfo {
  const BotInfo({
    required this.id,
    required this.name,
    required this.emoji,
    required this.avatar,
    required this.role,
    required this.preset,
    required this.model,
    required this.modelId,
    required this.pinned,
    required this.createdAt,
    required this.updatedAt,
    this.lastSession,
  });

  final String id;
  final String name;
  final String emoji;
  final String avatar;
  final String role;
  final String preset;
  final String model;
  final String modelId;
  final bool pinned;
  final String createdAt;
  final String updatedAt;
  final Map<String, dynamic>? lastSession;

  factory BotInfo.fromJson(Map<String, dynamic> json) {
    return BotInfo(
      id: asString(json['id']),
      name: asString(json['name'], 'Agent'),
      emoji: asString(json['emoji'], '🤖'),
      avatar: asString(json['avatar'], 'avatar-user'),
      role: asString(json['role']),
      preset: asString(json['preset'], 'auto'),
      model: asString(json['model'], 'default'),
      modelId: asString(json['model_id']),
      pinned: asBool(json['pinned']),
      createdAt: asString(json['created_at']),
      updatedAt: asString(json['updated_at']),
      lastSession: json['last_session'] == null
          ? null
          : asMap(json['last_session']),
    );
  }
}

class UploadInfo {
  const UploadInfo({
    required this.id,
    required this.name,
    required this.size,
    required this.mime,
    required this.kind,
    required this.path,
    required this.extractedChars,
    this.pages,
    this.width,
    this.height,
    this.error,
    this.createdAt,
  });

  final String id;
  final String name;
  final int size;
  final String mime;
  final String kind;
  final String path;
  final int extractedChars;
  final int? pages;
  final int? width;
  final int? height;
  final String? error;
  final String? createdAt;

  factory UploadInfo.fromJson(Map<String, dynamic> json) {
    return UploadInfo(
      id: asString(json['id']),
      name: asString(json['name'], '文件'),
      size: asInt(json['size']),
      mime: asString(json['mime'], 'application/octet-stream'),
      kind: asString(json['kind'], 'other'),
      path: asString(json['path']),
      extractedChars: asInt(json['extracted_chars']),
      pages: json['pages'] == null ? null : asInt(json['pages']),
      width: json['width'] == null ? null : asInt(json['width']),
      height: json['height'] == null ? null : asInt(json['height']),
      error: json['error'] == null ? null : asString(json['error']),
      createdAt: json['created_at'] == null
          ? null
          : asString(json['created_at']),
    );
  }
}

class PendingAction {
  const PendingAction({
    required this.id,
    required this.toolName,
    required this.toolCallId,
    required this.summary,
    required this.securityRisk,
    this.action,
    this.thought,
  });

  final String id;
  final String toolName;
  final String toolCallId;
  final String summary;
  final String securityRisk;
  final Map<String, dynamic>? action;
  final String? thought;

  factory PendingAction.fromJson(Map<String, dynamic> json) {
    return PendingAction(
      id: asString(json['id']),
      toolName: asString(json['tool_name'], '操作'),
      toolCallId: asString(json['tool_call_id']),
      summary: asString(json['summary']),
      securityRisk: asString(json['security_risk']),
      action: json['action'] == null ? null : asMap(json['action']),
      thought: json['thought'] == null ? null : asString(json['thought']),
    );
  }
}

class ArtifactInfo {
  const ArtifactInfo({
    required this.path,
    required this.size,
    required this.modifiedAt,
  });

  final String path;
  final int size;
  final String modifiedAt;

  factory ArtifactInfo.fromJson(Map<String, dynamic> json) {
    return ArtifactInfo(
      path: asString(json['path']),
      size: asInt(json['size']),
      modifiedAt: asString(json['modified_at']),
    );
  }
}

class RoomMember {
  const RoomMember({
    required this.id,
    required this.name,
    required this.emoji,
    required this.avatar,
  });

  final String id;
  final String name;
  final String emoji;
  final String avatar;

  factory RoomMember.fromJson(Map<String, dynamic> json) {
    return RoomMember(
      id: asString(json['id']),
      name: asString(json['name'], 'Agent'),
      emoji: asString(json['emoji'], '🤖'),
      avatar: asString(json['avatar'], 'avatar-user'),
    );
  }
}

class RoomInfo {
  const RoomInfo({
    required this.id,
    required this.name,
    required this.emoji,
    required this.mode,
    required this.memberIds,
    required this.members,
    required this.updatedAt,
    this.memoryCount = 0,
    this.lastMessage,
  });

  final String id;
  final String name;
  final String emoji;
  final String mode;
  final List<String> memberIds;
  final List<RoomMember> members;
  final String updatedAt;
  final int memoryCount;
  final String? lastMessage;

  String get modeLabel => mode == 'roundtable' ? '圆桌' : '单聊';

  factory RoomInfo.fromJson(Map<String, dynamic> json) {
    final last = asMap(json['last_message']);
    final text = asString(last['text']);
    final speaker = asString(last['bot_name']);
    return RoomInfo(
      id: asString(json['id']),
      name: asString(json['name'], '房间'),
      emoji: asString(json['emoji'], '👥'),
      mode: asString(json['mode'], 'single'),
      memberIds: (json['member_ids'] as List? ?? const [])
          .map(asString)
          .toList(growable: false),
      members: asMapList(json['members'])
          .map(RoomMember.fromJson)
          .toList(growable: false),
      updatedAt: asString(json['updated_at']),
      memoryCount: asInt(json['memory_count']),
      lastMessage: text.isEmpty
          ? null
          : speaker.isEmpty
          ? text
          : '$speaker：$text',
    );
  }
}

class RoomMessage {
  const RoomMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.status,
    required this.createdAt,
    required this.botId,
    required this.botName,
    required this.botEmoji,
    required this.botAvatar,
  });

  final String id;
  final String role;
  final String text;
  final String status;
  final String createdAt;
  final String botId;
  final String botName;
  final String botEmoji;
  final String botAvatar;

  bool get isUser => role == 'user';
  bool get pending => status == 'pending';

  factory RoomMessage.fromJson(Map<String, dynamic> json) {
    return RoomMessage(
      id: asString(json['id']),
      role: asString(json['role'], 'agent'),
      text: asString(json['text']),
      status: asString(json['status'], 'done'),
      createdAt: asString(json['created_at']),
      botId: asString(json['bot_id']),
      botName: asString(json['bot_name']),
      botEmoji: asString(json['bot_emoji'], '🤖'),
      botAvatar: asString(json['bot_avatar'], 'avatar-user'),
    );
  }
}

class RoomMessagesPage {
  const RoomMessagesPage({required this.messages, required this.pending});

  final List<RoomMessage> messages;
  final bool pending;

  factory RoomMessagesPage.fromJson(Map<String, dynamic> json) {
    return RoomMessagesPage(
      messages: asMapList(json['messages'])
          .map(RoomMessage.fromJson)
          .toList(growable: false),
      pending: asBool(json['pending']),
    );
  }
}

class AutomationInfo {
  const AutomationInfo({
    required this.id,
    required this.name,
    required this.botId,
    required this.botName,
    required this.botEmoji,
    required this.botAvatar,
    required this.prompt,
    required this.scheduleKind,
    required this.scheduleText,
    required this.timeOfDay,
    required this.weekdays,
    required this.intervalMinutes,
    required this.enabled,
    this.nextRunTs,
    this.lastRunTs,
    this.lastStatus,
    this.lastError,
    this.lastSessionId,
  });

  final String id;
  final String name;
  final String botId;
  final String botName;
  final String botEmoji;
  final String botAvatar;
  final String prompt;
  final String scheduleKind;
  final String scheduleText;
  final String timeOfDay;
  final List<String> weekdays;
  final int intervalMinutes;
  final bool enabled;
  final int? nextRunTs;
  final int? lastRunTs;
  final String? lastStatus;
  final String? lastError;
  final String? lastSessionId;

  DateTime? get nextRun => nextRunTs == null || nextRunTs! <= 0
      ? null
      : DateTime.fromMillisecondsSinceEpoch(nextRunTs! * 1000);

  factory AutomationInfo.fromJson(Map<String, dynamic> json) {
    return AutomationInfo(
      id: asString(json['id']),
      name: asString(json['name'], '自动化'),
      botId: asString(json['bot_id']),
      botName: asString(json['bot_name']),
      botEmoji: asString(json['bot_emoji'], '🤖'),
      botAvatar: asString(json['bot_avatar'], 'avatar-user'),
      prompt: asString(json['prompt']),
      scheduleKind: asString(json['schedule_kind'], 'daily'),
      scheduleText: asString(json['schedule_text']),
      timeOfDay: asString(json['time_of_day'], '09:00'),
      weekdays: (json['weekdays'] as List? ?? const [])
          .map(asString)
          .toList(growable: false),
      intervalMinutes: asInt(json['interval_minutes'], 60),
      enabled: asBool(json['enabled'], true),
      nextRunTs: json['next_run_ts'] == null
          ? null
          : asInt(json['next_run_ts']),
      lastRunTs: json['last_run_ts'] == null
          ? null
          : asInt(json['last_run_ts']),
      lastStatus: json['last_status'] == null
          ? null
          : asString(json['last_status']),
      lastError: json['last_error'] == null
          ? null
          : asString(json['last_error']),
      lastSessionId: json['last_session_id'] == null
          ? null
          : asString(json['last_session_id']),
    );
  }
}

class AutomationDraft {
  const AutomationDraft({
    required this.name,
    required this.botId,
    required this.prompt,
    this.scheduleKind = 'daily',
    this.timeOfDay = '09:00',
    this.weekdays = const [],
    this.intervalMinutes = 60,
    this.enabled = true,
  });

  final String name;
  final String botId;
  final String prompt;
  final String scheduleKind;
  final String timeOfDay;
  final List<String> weekdays;
  final int intervalMinutes;
  final bool enabled;

  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    'bot_id': botId,
    'prompt': prompt.trim(),
    'schedule_kind': scheduleKind,
    'time_of_day': timeOfDay,
    'weekdays': weekdays,
    'interval_minutes': intervalMinutes,
    'enabled': enabled,
  };
}

class MemoryNote {
  const MemoryNote({
    required this.id,
    required this.text,
    required this.source,
    required this.createdAt,
  });

  final String id;
  final String text;
  final String source;
  final String createdAt;

  factory MemoryNote.fromJson(Map<String, dynamic> json) {
    return MemoryNote(
      id: asString(json['id']),
      text: asString(json['text']),
      source: asString(json['source'], 'manual'),
      createdAt: asString(json['created_at']),
    );
  }
}

class UsageBucket {
  const UsageBucket({
    required this.promptTokens,
    required this.completionTokens,
    required this.cacheReadTokens,
    required this.cacheWriteTokens,
    required this.reasoningTokens,
    required this.tokens,
    required this.cost,
    required this.turns,
    this.day,
    this.model,
    this.botId,
    this.name,
    this.emoji,
    this.avatar,
  });

  final int promptTokens;
  final int completionTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;
  final int tokens;
  final double cost;
  final int turns;
  final String? day;
  final String? model;
  final String? botId;
  final String? name;
  final String? emoji;
  final String? avatar;

  bool get isEmpty => tokens <= 0 && turns <= 0;

  factory UsageBucket.fromJson(Map<String, dynamic> json) {
    return UsageBucket(
      promptTokens: asInt(json['prompt_tokens']),
      completionTokens: asInt(json['completion_tokens']),
      cacheReadTokens: asInt(json['cache_read_tokens']),
      cacheWriteTokens: asInt(json['cache_write_tokens']),
      reasoningTokens: asInt(json['reasoning_tokens']),
      tokens: asInt(json['tokens']),
      cost: (json['cost'] as num?)?.toDouble() ?? 0,
      turns: asInt(json['turns']),
      day: json['day'] == null ? null : asString(json['day']),
      model: json['model'] == null ? null : asString(json['model']),
      botId: json['bot_id'] == null ? null : asString(json['bot_id']),
      name: json['name'] == null ? null : asString(json['name']),
      emoji: json['emoji'] == null ? null : asString(json['emoji']),
      avatar: json['avatar'] == null ? null : asString(json['avatar']),
    );
  }
}

class UsageReport {
  const UsageReport({
    required this.days,
    required this.since,
    required this.currency,
    required this.total,
    required this.daily,
    required this.byBot,
    required this.byModel,
  });

  final int days;
  final String since;
  final String currency;
  final UsageBucket total;
  final List<UsageBucket> daily;
  final List<UsageBucket> byBot;
  final List<UsageBucket> byModel;

  factory UsageReport.fromJson(Map<String, dynamic> json) {
    return UsageReport(
      days: asInt(json['days'], 7),
      since: asString(json['since']),
      currency: asString(json['currency'], 'CNY'),
      total: UsageBucket.fromJson(asMap(json['total'])),
      daily: asMapList(json['daily']).map(UsageBucket.fromJson).toList(),
      byBot: asMapList(json['by_bot']).map(UsageBucket.fromJson).toList(),
      byModel: asMapList(json['by_model']).map(UsageBucket.fromJson).toList(),
    );
  }
}

class SearchHit {
  const SearchHit({
    required this.kind,
    required this.title,
    required this.snippet,
    required this.ts,
    this.sessionId,
    this.roomId,
    this.messageId,
    this.botId,
    this.botName,
    this.botEmoji,
    this.botAvatar,
    this.seq,
    this.source,
  });

  final String kind;
  final String title;
  final String snippet;
  final String ts;
  final String? sessionId;
  final String? roomId;
  final String? messageId;
  final String? botId;
  final String? botName;
  final String? botEmoji;
  final String? botAvatar;
  final int? seq;
  final String? source;

  bool get isRoom => kind == 'room';
  bool get isMessage => kind == 'message';
  bool get isSession => kind == 'session';

  factory SearchHit.fromJson(Map<String, dynamic> json) {
    return SearchHit(
      kind: asString(json['kind'], 'message'),
      title: asString(json['title'], '会话'),
      snippet: asString(json['snippet']),
      ts: asString(json['ts']),
      sessionId: json['session_id'] == null
          ? null
          : asString(json['session_id']),
      roomId: json['room_id'] == null ? null : asString(json['room_id']),
      messageId: json['message_id'] == null
          ? null
          : asString(json['message_id']),
      botId: json['bot_id'] == null ? null : asString(json['bot_id']),
      botName: json['bot_name'] == null ? null : asString(json['bot_name']),
      botEmoji: json['bot_emoji'] == null ? null : asString(json['bot_emoji']),
      botAvatar: json['bot_avatar'] == null
          ? null
          : asString(json['bot_avatar']),
      seq: json['seq'] == null ? null : asInt(json['seq']),
      source: json['source'] == null ? null : asString(json['source']),
    );
  }
}

class EventFrame {
  const EventFrame({
    required this.seq,
    required this.type,
    required this.ts,
    required this.data,
  });

  final int? seq;
  final String type;
  final String ts;
  final Map<String, dynamic> data;

  factory EventFrame.fromJson(Map<String, dynamic> json) {
    return EventFrame(
      seq: json['seq'] == null ? null : asInt(json['seq']),
      type: asString(json['type'], 'message'),
      ts: asString(json['ts']),
      data: asMap(json['data']),
    );
  }
}

const presetLabels = <String, String>{
  'auto': '自动',
  'research': '研究',
  'research_team': '研究团队',
  'general': '通用',
};

const presetDescriptions = <String, String>{
  'auto': '简单问题直接答；复杂任务自动检索、执行或拆分给子智能体。',
  'research': '多源检索、交叉验证，输出带来源的研究结论。',
  'research_team': '研究、浏览器与评审协作，适合复杂课题。',
  'general': '日常问答与轻量任务，响应更快。',
};

const modelLabels = <String, String>{
  'fast': '快速',
  'default': '均衡',
  'strong': '深度',
};

const modelHints = <String, String>{
  'fast': '轻量问答',
  'default': '日常任务',
  'strong': '复杂研究',
};

String presetLabel(String preset) =>
    presetLabels[preset] ?? (preset.isEmpty ? '自动' : preset);

String modelLabel(String tier) =>
    modelLabels[tier] ?? (tier.isEmpty ? '均衡' : tier);

String statusLabel(String status) => switch (status) {
  'running' => '运行中',
  'waiting_confirmation' => '待确认',
  'paused' => '已暂停',
  'error' => '出错',
  _ => '',
};
