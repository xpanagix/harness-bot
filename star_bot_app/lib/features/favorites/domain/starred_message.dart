import 'dart:convert';

class StarredMessage {
  const StarredMessage({
    required this.id,
    required this.sessionId,
    required this.sessionTitle,
    required this.role,
    required this.text,
    required this.savedAt,
    this.seq = 0,
    this.source = 'agent',
  });

  final String id;
  final String sessionId;
  final String sessionTitle;
  final String role;
  final String text;
  final DateTime savedAt;
  final int seq;
  final String source;

  bool get isUser => role == 'user';

  Map<String, dynamic> toJson() => {
    'id': id,
    'sessionId': sessionId,
    'sessionTitle': sessionTitle,
    'role': role,
    'text': text,
    'savedAt': savedAt.toIso8601String(),
    'seq': seq,
    'source': source,
  };

  factory StarredMessage.fromJson(Map<String, dynamic> json) {
    return StarredMessage(
      id: '${json['id'] ?? ''}',
      sessionId: '${json['sessionId'] ?? ''}',
      sessionTitle: '${json['sessionTitle'] ?? ''}',
      role: '${json['role'] ?? 'assistant'}',
      text: '${json['text'] ?? ''}',
      savedAt:
          DateTime.tryParse('${json['savedAt'] ?? ''}')?.toLocal() ??
          DateTime.now(),
      seq: int.tryParse('${json['seq'] ?? 0}') ?? 0,
      source: '${json['source'] ?? 'agent'}',
    );
  }

  String encode() => jsonEncode(toJson());

  factory StarredMessage.decode(String raw) {
    return StarredMessage.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }
}
