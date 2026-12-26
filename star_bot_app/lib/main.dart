import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/config/config_store.dart';
import 'core/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ConfigStore();
  AppConfig config;
  try {
    config = await store.load();
  } catch (_) {
    config = AppConfig.defaults;
  }
  runApp(
    ProviderScope(
      overrides: [
        configStoreProvider.overrideWithValue(store),
        initialConfigProvider.overrideWithValue(config),
      ],
      child: const StarBotApp(),
    ),
  );
}
