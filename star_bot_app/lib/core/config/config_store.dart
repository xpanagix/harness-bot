import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_config.dart';

class ConfigStore {
  ConfigStore({FlutterSecureStorage? secureStorage, this._preferences})
    : _secure = secureStorage ?? const FlutterSecureStorage();

  static const _baseUrlKey = 'starbot.base_url';
  static const _tokenKey = 'starbot.api_token';
  static const _lastSessionKey = 'starbot.last_session';
  static const _modelTierKey = 'starbot.model_tier';
  static const _confirmationKey = 'starbot.confirmation';
  static const _hapticsKey = 'starbot.haptics';
  static const _themeModeKey = 'starbot.theme_mode';
  static const _denseMessagesKey = 'starbot.dense_messages';
  static const _onboardedKey = 'starbot.onboarded';
  static const _reduceMotionKey = 'starbot.reduce_motion';
  static const _autoReadKey = 'starbot.auto_read';
  static const _ttsRateKey = 'starbot.tts_rate';

  final FlutterSecureStorage _secure;
  SharedPreferences? _preferences;

  Future<SharedPreferences> get _prefs async =>
      _preferences ??= await SharedPreferences.getInstance();

  Future<AppConfig> load() async {
    final prefs = await _prefs;
    String token = kDefaultToken;
    try {
      token = await _secure.read(key: _tokenKey) ?? token;
    } catch (_) {
      // Secure storage can be unavailable on freshly booted emulators.
    }

    return AppConfig(
      baseUrl: prefs.getString(_baseUrlKey) ?? kDefaultBaseUrl,
      token: token,
      lastSessionId: prefs.getString(_lastSessionKey),
      modelTier: prefs.getString(_modelTierKey) ?? 'default',
      confirmation: prefs.getString(_confirmationKey) ?? 'risky',
      haptics: prefs.getBool(_hapticsKey) ?? true,
      themeMode: prefs.getString(_themeModeKey) ?? 'light',
      denseMessages: prefs.getBool(_denseMessagesKey) ?? false,
      onboarded: prefs.getBool(_onboardedKey) ?? false,
      reduceMotion: prefs.getBool(_reduceMotionKey) ?? false,
      autoRead: prefs.getBool(_autoReadKey) ?? false,
      ttsRate: prefs.getDouble(_ttsRateKey) ?? 0.5,
    );
  }

  Future<void> saveConnection({
    required String baseUrl,
    required String token,
  }) async {
    final prefs = await _prefs;
    await prefs.setString(_baseUrlKey, baseUrl.trim());
    try {
      if (token.trim().isEmpty) {
        await _secure.delete(key: _tokenKey);
      } else {
        await _secure.write(key: _tokenKey, value: token.trim());
      }
    } catch (_) {
      // The in-memory config still works for this launch.
    }
  }

  Future<void> saveLastSession(String? sessionId) async {
    final prefs = await _prefs;
    if (sessionId == null || sessionId.isEmpty) {
      await prefs.remove(_lastSessionKey);
    } else {
      await prefs.setString(_lastSessionKey, sessionId);
    }
  }

  Future<void> saveModelTier(String tier) async {
    final prefs = await _prefs;
    await prefs.setString(_modelTierKey, tier);
  }

  Future<void> saveConfirmation(String mode) async {
    final prefs = await _prefs;
    await prefs.setString(_confirmationKey, mode);
  }

  Future<void> saveHaptics(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_hapticsKey, enabled);
  }

  Future<void> saveThemeMode(String mode) async {
    final prefs = await _prefs;
    await prefs.setString(_themeModeKey, mode);
  }

  Future<void> saveDenseMessages(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_denseMessagesKey, enabled);
  }

  Future<void> saveOnboarded(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_onboardedKey, value);
  }

  Future<void> saveReduceMotion(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_reduceMotionKey, value);
  }

  Future<void> saveAutoRead(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_autoReadKey, value);
  }

  Future<void> saveTtsRate(double value) async {
    final prefs = await _prefs;
    await prefs.setDouble(_ttsRateKey, value);
  }

  Future<String> loadDraft(String sessionId) async {
    final prefs = await _prefs;
    return prefs.getString('starbot.draft.$sessionId') ?? '';
  }

  Future<void> saveDraft(String sessionId, String text) async {
    if (sessionId.isEmpty) return;
    final prefs = await _prefs;
    final key = 'starbot.draft.$sessionId';
    if (text.trim().isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, text);
    }
  }

  Future<List<String>> loadStarred() async {
    final prefs = await _prefs;
    return prefs.getStringList('starbot.starred') ?? const [];
  }

  Future<void> saveStarred(List<String> rows) async {
    final prefs = await _prefs;
    await prefs.setStringList('starbot.starred', rows);
  }
}
