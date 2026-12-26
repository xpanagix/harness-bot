import 'package:flutter/services.dart';

/// Mirrors the in-app theme onto Android's per-app night mode, so the native
/// launch window and its splash asset resolve to the same palette as the
/// Flutter UI that replaces them.
abstract final class SystemNightMode {
  static const _channel = MethodChannel('starbot/system');
  static String? _applied;

  static Future<void> apply(String themeMode) async {
    if (themeMode == _applied) return;
    _applied = themeMode;
    final dark = switch (themeMode) {
      'dark' => true,
      'light' => false,
      _ => null,
    };
    try {
      await _channel.invokeMethod<void>('applyNightMode', dark);
    } on MissingPluginException {
      // Hosts without the Android channel keep their own window background.
    }
  }
}
