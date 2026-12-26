import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'api_models.dart';

class ApiException implements Exception {
  const ApiException(this.message, [this.statusCode = 0]);

  final String message;
  final int statusCode;

  @override
  String toString() => message;
}

class SseConnection {
  SseConnection({required this.frames, required this._abort});

  final Stream<EventFrame> frames;
  final void Function() _abort;

  void abort() => _abort();
}

class ApiClient {
  ApiClient(this.config)
    : _dio = Dio(
        BaseOptions(
          baseUrl: config.normalizedBaseUrl,
          connectTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 30),
          headers: {
            if (config.hasToken) 'Authorization': 'Bearer ${config.token}',
            'Accept': 'application/json',
          },
        ),
      );

  final AppConfig config;
  final Dio _dio;

  String get baseUrl => config.normalizedBaseUrl;

  Map<String, dynamic> _headers([Map<String, String>? extra]) => {
    if (config.hasToken) 'Authorization': 'Bearer ${config.token}',
    ...?extra,
  };

  Future<T> _request<T>(
    String path, {
    String method = 'GET',
    Object? data,
    Map<String, dynamic>? query,
    Duration? timeout,
    T Function(dynamic value)? decode,
  }) async {
    try {
      final response = await _dio.request<dynamic>(
        path,
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          headers: _headers({'content-type': 'application/json'}),
          receiveTimeout: timeout,
          sendTimeout: timeout,
        ),
      );
      return decode == null ? response.data as T : decode(response.data);
    } on DioException catch (error) {
      throw _toApiException(error);
    }
  }

  ApiException _toApiException(DioException error) {
    final status = error.response?.statusCode ?? 0;
    final data = error.response?.data;
    String detail = '';
    if (data is Map) {
      final raw = data['detail'];
      if (raw is String) {
        detail = raw;
      } else if (raw is List) {
        detail = raw
            .map((item) => item is Map ? asString(item['msg']) : '$item')
            .where((item) => item.isNotEmpty)
            .join('; ');
      }
    } else if (data is String) {
      detail = data;
    }
    if (detail.isEmpty) {
      detail = switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => '连接超时，请检查后端地址和网络',
        DioExceptionType.connectionError => '无法连接后端，请检查地址、端口和防火墙',
        DioExceptionType.cancel => '请求已取消',
        _ => status > 0 ? 'HTTP $status' : '网络请求失败',
      };
    }
    return ApiException(detail, status);
  }

  Future<HealthInfo> health() async {
    final raw = await _request<Map<String, dynamic>>('/v1/health');
    return HealthInfo.fromJson(raw);
  }

  Future<ModelsInfo> models() async {
    final raw = await _request<Map<String, dynamic>>('/v1/models');
    return ModelsInfo.fromJson(raw);
  }

  Future<List<PresetInfo>> presets() async {
    final raw = await _request<List<dynamic>>('/v1/presets');
    return raw.map((item) => PresetInfo.fromJson(asMap(item))).toList();
  }

  Future<List<SessionInfo>> sessions() async {
    final raw = await _request<List<dynamic>>('/v1/sessions');
    return raw.map((item) => SessionInfo.fromJson(asMap(item))).toList();
  }

  Future<SessionInfo> session(String id) async {
    final raw = await _request<Map<String, dynamic>>('/v1/sessions/$id');
    return SessionInfo.fromJson(raw);
  }

  Future<SessionInfo> createSession(SessionCreate body) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/sessions',
      method: 'POST',
      data: body.toJson(),
      timeout: const Duration(seconds: 120),
    );
    return SessionInfo.fromJson(raw);
  }

  Future<SessionInfo> updateSession(
    String id, {
    String? title,
    bool? pinned,
    String? model,
  }) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/sessions/$id',
      method: 'PUT',
      data: {'title': ?title, 'pinned': ?pinned, 'model': ?model},
    );
    return SessionInfo.fromJson(raw);
  }

  Future<void> deleteSession(String id) async {
    await _request<dynamic>(
      '/v1/sessions/$id',
      method: 'DELETE',
      query: const {'purge': true},
    );
  }

  Future<void> sendMessage(
    String sessionId,
    String content,
    List<String> attachmentIds, {
    List<String> referenceSessionIds = const [],
  }) async {
    await _request<dynamic>(
      '/v1/sessions/$sessionId/messages',
      method: 'POST',
      data: {
        'content': content,
        'attachment_ids': attachmentIds,
        if (referenceSessionIds.isNotEmpty)
          'reference_session_ids': referenceSessionIds,
      },
    );
  }

  Future<SessionInfo> compactSession(String sessionId) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/sessions/$sessionId/compact',
      method: 'POST',
      timeout: const Duration(minutes: 3),
    );
    return SessionInfo.fromJson(raw);
  }

  Future<List<SearchHit>> search(String query, {int limit = 40}) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/search',
      query: {'q': query, 'limit': limit},
      timeout: const Duration(seconds: 40),
    );
    return asMapList(raw['items']).map(SearchHit.fromJson).toList();
  }

  Future<UsageReport> usage({int days = 7}) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/usage',
      query: {'days': days},
    );
    return UsageReport.fromJson(raw);
  }

  Future<List<EventFrame>> rawEvents(String sessionId, {int after = 0}) async {
    // 长会话的事件可能超过单页上限：按 seq 逐页拉取，直到不足一页。
    const pageSize = 1000;
    final all = <EventFrame>[];
    var cursor = after;
    while (true) {
      final raw = await _request<List<dynamic>>(
        '/v1/sessions/$sessionId/raw-events',
        query: {'after': cursor, 'limit': pageSize},
        timeout: const Duration(seconds: 120),
      );
      final batch = raw.map((item) => EventFrame.fromJson(asMap(item))).toList();
      all.addAll(batch);
      if (batch.length < pageSize) break;
      final next = batch.last.seq;
      if (next == null || next <= cursor) break;
      cursor = next;
    }
    return all;
  }

  Future<UploadInfo> upload(
    String sessionId,
    String filePath,
    String name,
  ) async {
    try {
      final form = FormData.fromMap({
        'file': await MultipartFile.fromFile(filePath, filename: name),
        'name': name,
      });
      final response = await _dio.post<dynamic>(
        '/v1/sessions/$sessionId/uploads',
        data: form,
        options: Options(
          headers: _headers(),
          sendTimeout: const Duration(minutes: 3),
          receiveTimeout: const Duration(minutes: 3),
        ),
      );
      return UploadInfo.fromJson(asMap(response.data));
    } on DioException catch (error) {
      throw _toApiException(error);
    }
  }

  Future<List<PendingAction>> pending(String sessionId) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/sessions/$sessionId/pending',
    );
    final actions = raw['actions'];
    if (actions is! List) return const [];
    return actions.map((item) => PendingAction.fromJson(asMap(item))).toList();
  }

  Future<SessionInfo> resolveApproval(
    String sessionId,
    String decision, {
    String? reason,
  }) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/sessions/$sessionId/approval',
      method: 'POST',
      data: {
        'decision': decision,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      },
    );
    return SessionInfo.fromJson(raw);
  }

  Future<SessionInfo> interrupt(String sessionId) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/sessions/$sessionId/interrupt',
      method: 'POST',
    );
    return SessionInfo.fromJson(raw);
  }

  Future<List<BotInfo>> bots() async {
    final raw = await _request<List<dynamic>>('/v1/bots');
    return raw.map((item) => BotInfo.fromJson(asMap(item))).toList();
  }

  Future<BotInfo> createBot({
    required String name,
    String emoji = '🤖',
    String avatar = 'avatar-user',
    String role = '',
    String preset = 'auto',
    String model = 'default',
    bool pinned = false,
  }) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/bots',
      method: 'POST',
      data: {
        'name': name,
        'emoji': emoji,
        'avatar': avatar,
        'role': role,
        'preset': preset,
        'model': model,
        'pinned': pinned,
      },
    );
    return BotInfo.fromJson(raw);
  }

  Future<BotInfo> updateBot(
    String id, {
    String? name,
    String? emoji,
    String? avatar,
    String? role,
    String? preset,
    String? model,
    bool? pinned,
  }) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/bots/$id',
      method: 'PUT',
      data: {
        'name': ?name,
        'emoji': ?emoji,
        'avatar': ?avatar,
        'role': ?role,
        'preset': ?preset,
        'model': ?model,
        'pinned': ?pinned,
      },
    );
    return BotInfo.fromJson(raw);
  }

  Future<void> deleteBot(String id) async {
    await _request<dynamic>('/v1/bots/$id', method: 'DELETE');
  }

  Future<List<ArtifactInfo>> artifacts(String sessionId) async {
    final raw = await _request<List<dynamic>>(
      '/v1/sessions/$sessionId/artifacts',
    );
    return raw.map((item) => ArtifactInfo.fromJson(asMap(item))).toList();
  }

  Future<({String text, bool truncated})> artifactText(
    String sessionId,
    String path,
  ) async {
    try {
      final response = await _dio.get<dynamic>(
        '/v1/sessions/$sessionId/artifacts/${_encodePath(path)}',
        options: Options(
          headers: _headers(),
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 120),
        ),
      );
      final raw = asString(response.data);
      const limit = 300000;
      if (raw.length > limit) {
        return (text: raw.substring(0, limit), truncated: true);
      }
      return (text: raw, truncated: false);
    } on DioException catch (error) {
      throw _toApiException(error);
    }
  }

  Future<List<RoomInfo>> rooms() async {
    final raw = await _request<List<dynamic>>('/v1/rooms');
    return raw.map((item) => RoomInfo.fromJson(asMap(item))).toList();
  }

  Future<RoomInfo> createRoom({
    required String name,
    String emoji = '👥',
    required List<String> memberIds,
    String mode = 'single',
  }) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/rooms',
      method: 'POST',
      data: {
        'name': name.trim(),
        'emoji': emoji,
        'member_ids': memberIds,
        'mode': mode,
      },
    );
    return RoomInfo.fromJson(raw);
  }

  Future<RoomInfo> updateRoom(
    String id, {
    String? name,
    String? emoji,
    List<String>? memberIds,
    String? mode,
  }) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/rooms/$id',
      method: 'PUT',
      data: {
        'name': ?name,
        'emoji': ?emoji,
        'member_ids': ?memberIds,
        'mode': ?mode,
      },
    );
    return RoomInfo.fromJson(raw);
  }

  Future<void> deleteRoom(String id) async {
    await _request<dynamic>('/v1/rooms/$id', method: 'DELETE');
  }

  Future<List<MemoryNote>> roomMemory(String roomId) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/rooms/$roomId/memory',
    );
    return asMapList(raw['notes']).map(MemoryNote.fromJson).toList();
  }

  Future<MemoryNote> addRoomMemory(String roomId, String text) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/rooms/$roomId/memory',
      method: 'POST',
      data: {'text': text.trim()},
    );
    return MemoryNote.fromJson(raw);
  }

  Future<void> deleteRoomMemory(String roomId, String noteId) async {
    await _request<dynamic>(
      '/v1/rooms/$roomId/memory/$noteId',
      method: 'DELETE',
    );
  }

  Future<RoomMessagesPage> roomMessages(String roomId) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/rooms/$roomId/messages',
    );
    return RoomMessagesPage.fromJson(raw);
  }

  Future<RoomMessagesPage> sendRoomMessage(
    String roomId,
    String content,
  ) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/rooms/$roomId/messages',
      method: 'POST',
      data: {'content': content},
    );
    return RoomMessagesPage.fromJson(raw);
  }

  Future<List<AutomationInfo>> automations() async {
    final raw = await _request<List<dynamic>>('/v1/automations');
    return raw.map((item) => AutomationInfo.fromJson(asMap(item))).toList();
  }

  Future<AutomationInfo> createAutomation(AutomationDraft draft) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/automations',
      method: 'POST',
      data: draft.toJson(),
    );
    return AutomationInfo.fromJson(raw);
  }

  Future<AutomationInfo> updateAutomation(
    String id, {
    AutomationDraft? draft,
    bool? enabled,
  }) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/automations/$id',
      method: 'PUT',
      data: draft?.toJson() ?? {'enabled': enabled},
    );
    return AutomationInfo.fromJson(raw);
  }

  Future<void> deleteAutomation(String id) async {
    await _request<dynamic>('/v1/automations/$id', method: 'DELETE');
  }

  Future<void> runAutomation(String id) async {
    await _request<dynamic>(
      '/v1/automations/$id/run',
      method: 'POST',
      timeout: const Duration(seconds: 60),
    );
  }

  Future<List<MemoryNote>> botMemory(String botId) async {
    final raw = await _request<Map<String, dynamic>>('/v1/bots/$botId/memory');
    return asMapList(raw['notes']).map(MemoryNote.fromJson).toList();
  }

  Future<MemoryNote> addBotMemory(String botId, String text) async {
    final raw = await _request<Map<String, dynamic>>(
      '/v1/bots/$botId/memory',
      method: 'POST',
      data: {'text': text.trim()},
    );
    return MemoryNote.fromJson(raw);
  }

  Future<void> deleteBotMemory(String botId, String noteId) async {
    await _request<dynamic>('/v1/bots/$botId/memory/$noteId', method: 'DELETE');
  }

  String _encodePath(String path) => path
      .split('/')
      .where((part) => part.isNotEmpty)
      .map(Uri.encodeComponent)
      .join('/');

  String artifactUrl(String sessionId, String path) {
    final encoded = _encodePath(path);
    final token = config.hasToken
        ? '?token=${Uri.encodeQueryComponent(config.token)}'
        : '';
    return '$baseUrl/v1/sessions/$sessionId/artifacts/$encoded$token';
  }

  String uploadUrl(String sessionId, String uploadId) {
    final token = config.hasToken
        ? '?token=${Uri.encodeQueryComponent(config.token)}'
        : '';
    return '$baseUrl/v1/sessions/$sessionId/uploads/${Uri.encodeComponent(uploadId)}$token';
  }

  String resolveImageUrl(String sessionId, String raw) {
    final url = raw.trim();
    if (url.isEmpty) return '';
    if (RegExp(
      r'^(?:https?:|data:|content:)',
      caseSensitive: false,
    ).hasMatch(url)) {
      return url;
    }

    var path = url.replaceFirst(RegExp(r'^file://', caseSensitive: false), '');
    try {
      path = Uri.decodeComponent(path);
    } catch (_) {
      // Keep malformed escapes as written.
    }
    path = path.replaceAll('\\', '/');

    final marker = '/workspaces/$sessionId/';
    final markerIndex = path.indexOf(marker);
    if (markerIndex >= 0) {
      path = path.substring(markerIndex + marker.length);
    }
    path = path.replaceFirst(RegExp(r'^\.?/'), '');
    if (path.startsWith('workspace/')) {
      path = path.substring('workspace/'.length);
    }
    return artifactUrl(sessionId, path);
  }

  SseConnection connectEvents(String sessionId, {int after = 0}) {
    final cancelToken = CancelToken();
    final controller = StreamController<EventFrame>();
    var closed = false;

    Future<void> run() async {
      try {
        final response = await _dio.get<ResponseBody>(
          '/v1/sessions/$sessionId/events',
          queryParameters: {'after': after},
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            headers: _headers({'Accept': 'text/event-stream'}),
            receiveTimeout: null,
          ),
        );
        final body = response.data;
        if (body == null) {
          throw const ApiException('流式连接没有响应体');
        }

        final lines = utf8.decoder
            .bind(body.stream.cast<List<int>>())
            .transform(const LineSplitter());
        final dataLines = <String>[];

        void dispatch() {
          if (dataLines.isEmpty || closed) {
            dataLines.clear();
            return;
          }
          final raw = dataLines.join('\n');
          dataLines.clear();
          try {
            final decoded = jsonDecode(raw);
            if (!closed && decoded is Map) {
              controller.add(EventFrame.fromJson(asMap(decoded)));
            }
          } catch (_) {
            // Ignore malformed frames instead of killing the stream.
          }
        }

        await for (final line in lines) {
          if (closed) break;
          if (line.isEmpty) {
            dispatch();
            continue;
          }
          if (line.startsWith(':')) continue;
          final colon = line.indexOf(':');
          final field = colon < 0 ? line : line.substring(0, colon);
          var value = colon < 0 ? '' : line.substring(colon + 1);
          if (value.startsWith(' ')) value = value.substring(1);
          if (field == 'data') {
            dataLines.add(value);
          }
        }
        dispatch();
      } catch (error, stack) {
        if (!closed && !cancelToken.isCancelled) {
          controller.addError(error, stack);
        }
      } finally {
        if (!closed) {
          closed = true;
          await controller.close();
        }
      }
    }

    unawaited(run());

    void abort() {
      if (closed) return;
      closed = true;
      cancelToken.cancel();
      controller.close();
    }

    return SseConnection(frames: controller.stream, abort: abort);
  }
}
