const String kDefaultBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000',
);

const String kDefaultToken = String.fromEnvironment('API_TOKEN');

class AppConfig {
  const AppConfig({
    required this.baseUrl,
    required this.token,
    this.lastSessionId,
    this.modelTier = 'default',
    this.confirmation = 'risky',
    this.haptics = true,
    this.themeMode = 'light',
    this.denseMessages = false,
    this.onboarded = false,
    this.reduceMotion = false,
    this.autoRead = false,
    this.ttsRate = 0.5,
  });

  final String baseUrl;
  final String token;
  final String? lastSessionId;
  final String modelTier;
  final String confirmation;
  final bool haptics;
  final String themeMode;
  final bool denseMessages;
  final bool onboarded;
  final bool reduceMotion;
  final bool autoRead;
  final double ttsRate;

  bool get hasToken => token.trim().isNotEmpty;

  String get normalizedBaseUrl {
    final trimmed = baseUrl.trim();
    if (trimmed.isEmpty) return kDefaultBaseUrl;
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  AppConfig copyWith({
    String? baseUrl,
    String? token,
    String? lastSessionId,
    bool clearLastSession = false,
    String? modelTier,
    String? confirmation,
    bool? haptics,
    String? themeMode,
    bool? denseMessages,
    bool? onboarded,
    bool? reduceMotion,
    bool? autoRead,
    double? ttsRate,
  }) {
    return AppConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      token: token ?? this.token,
      lastSessionId: clearLastSession
          ? null
          : (lastSessionId ?? this.lastSessionId),
      modelTier: modelTier ?? this.modelTier,
      confirmation: confirmation ?? this.confirmation,
      haptics: haptics ?? this.haptics,
      themeMode: themeMode ?? this.themeMode,
      denseMessages: denseMessages ?? this.denseMessages,
      onboarded: onboarded ?? this.onboarded,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      autoRead: autoRead ?? this.autoRead,
      ttsRate: ttsRate ?? this.ttsRate,
    );
  }

  static const defaults = AppConfig(
    baseUrl: kDefaultBaseUrl,
    token: kDefaultToken,
    modelTier: 'default',
    confirmation: 'risky',
    haptics: true,
    themeMode: 'light',
  );
}
