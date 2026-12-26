import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/starred_message.dart';

final starredMessagesProvider =
    NotifierProvider<StarredController, List<StarredMessage>>(
      StarredController.new,
    );

class StarredController extends Notifier<List<StarredMessage>> {
  bool _loaded = false;
  bool _disposed = false;

  @override
  List<StarredMessage> build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return const [];
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final rows = await ref.read(configStoreProvider).loadStarred();
      final items = <StarredMessage>[];
      for (final row in rows) {
        try {
          items.add(StarredMessage.decode(row));
        } catch (_) {
          continue;
        }
      }
      if (_disposed) return;
      items.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      state = items;
    } catch (_) {
      // Favorites are optional; a failed read just starts empty.
    }
  }

  bool contains(String id) => state.any((item) => item.id == id);

  Future<void> toggle(StarredMessage message) async {
    if (contains(message.id)) {
      await remove(message.id);
      return;
    }
    state = [message, ...state];
    await _persist();
  }

  Future<void> remove(String id) async {
    if (!contains(id)) return;
    state = state.where((item) => item.id != id).toList();
    await _persist();
  }

  Future<void> _persist() {
    return ref
        .read(configStoreProvider)
        .saveStarred(state.map((item) => item.encode()).toList());
  }
}
