import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/app_config.dart';
import 'config/config_store.dart';
import 'network/api_client.dart';

final configStoreProvider = Provider<ConfigStore>((ref) => ConfigStore());

final initialConfigProvider = Provider<AppConfig>((ref) => AppConfig.defaults);

final appConfigProvider = NotifierProvider<AppConfigController, AppConfig>(
  AppConfigController.new,
);

final connectionProvider = Provider<({String baseUrl, String token})>((ref) {
  final config = ref.watch(appConfigProvider);
  return (baseUrl: config.baseUrl, token: config.token);
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final connection = ref.watch(connectionProvider);
  return ApiClient(
    AppConfig(baseUrl: connection.baseUrl, token: connection.token),
  );
});

class AppConfigController extends Notifier<AppConfig> {
  @override
  AppConfig build() => ref.watch(initialConfigProvider);

  ConfigStore get _store => ref.read(configStoreProvider);

  Future<void> saveConnection({
    required String baseUrl,
    required String token,
  }) async {
    final normalized = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    await _store.saveConnection(baseUrl: normalized, token: token);
    state = state.copyWith(baseUrl: normalized, token: token.trim());
  }

  Future<void> rememberSession(String? sessionId) async {
    await _store.saveLastSession(sessionId);
    state = sessionId == null || sessionId.isEmpty
        ? state.copyWith(clearLastSession: true)
        : state.copyWith(lastSessionId: sessionId);
  }

  Future<void> setModelTier(String tier) async {
    await _store.saveModelTier(tier);
    state = state.copyWith(modelTier: tier);
  }

  Future<void> setConfirmation(String mode) async {
    await _store.saveConfirmation(mode);
    state = state.copyWith(confirmation: mode);
  }

  Future<void> setHaptics(bool enabled) async {
    await _store.saveHaptics(enabled);
    state = state.copyWith(haptics: enabled);
  }

  Future<void> setThemeMode(String mode) async {
    await _store.saveThemeMode(mode);
    state = state.copyWith(themeMode: mode);
  }

  Future<void> setDenseMessages(bool enabled) async {
    await _store.saveDenseMessages(enabled);
    state = state.copyWith(denseMessages: enabled);
  }

  Future<void> setOnboarded(bool value) async {
    await _store.saveOnboarded(value);
    state = state.copyWith(onboarded: value);
  }

  Future<void> setReduceMotion(bool value) async {
    await _store.saveReduceMotion(value);
    state = state.copyWith(reduceMotion: value);
  }

  Future<void> setAutoRead(bool value) async {
    await _store.saveAutoRead(value);
    state = state.copyWith(autoRead: value);
  }

  Future<void> setTtsRate(double value) async {
    await _store.saveTtsRate(value);
    state = state.copyWith(ttsRate: value);
  }
}
