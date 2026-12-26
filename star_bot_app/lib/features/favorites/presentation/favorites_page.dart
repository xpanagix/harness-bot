import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics.dart';
import '../../../design/widgets/bot_visuals.dart';
import '../../../theme/app_theme.dart';
import '../../chat/presentation/chat_providers.dart';
import '../../shared/presentation/page_nav.dart';
import '../domain/starred_message.dart';
import 'starred_controller.dart';

class FavoritesPage extends ConsumerWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final items = ref.watch(starredMessagesProvider);
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageNav(
              title: '收藏',
              subtitle: items.isEmpty ? '长按消息即可收藏' : '${items.length} 条收藏',
              onBack: () => context.pop(),
            ),
            Expanded(
              child: items.isEmpty
                  ? const _EmptyFavorites()
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) =>
                          _FavoriteCard(item: items[index]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FavoriteCard extends ConsumerWidget {
  const _FavoriteCard({required this.item});

  final StarredMessage item;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    if (item.sessionId.isEmpty) return;
    AppHaptics.selection();
    await ref
        .read(chatControllerProvider.notifier)
        .openSession(
          item.sessionId,
          jumpSeq: item.seq > 0 ? item.seq : null,
          jumpSource: item.source,
        );
    if (!context.mounted) return;
    context.go('/chat');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final who = item.isUser ? '你' : 'Star Bot';
    final clock =
        '${item.savedAt.month.toString().padLeft(2, '0')}-${item.savedAt.day.toString().padLeft(2, '0')} '
        '${item.savedAt.hour.toString().padLeft(2, '0')}:${item.savedAt.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StarGlyph(size: 12, color: palette.lime),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  item.sessionTitle.isEmpty ? '未命名会话' : item.sessionTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: palette.muted,
                    fontSize: 12.5,
                  ),
                ),
              ),
              Text(
                '$who · $clock',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => _open(context, ref),
            child: Text(
              item.text,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodyMedium?.copyWith(
                color: palette.text,
                fontSize: 14.5,
                height: 1.55,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              if (item.sessionId.isNotEmpty && item.seq > 0)
                TextButton.icon(
                  onPressed: () => _open(context, ref),
                  icon: Icon(
                    AppIcons.travelExplore,
                    size: 16,
                    color: palette.muted,
                  ),
                  label: const Text('回到原对话', style: TextStyle(fontSize: 12.5)),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.muted,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
              const Spacer(),
              IconButton(
                tooltip: '复制',
                onPressed: () async {
                  AppHaptics.selection();
                  await Clipboard.setData(ClipboardData(text: item.text));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(const SnackBar(content: Text('已复制')));
                },
                icon: Icon(
                  AppIcons.contentCopy,
                  size: 18,
                  color: palette.muted,
                ),
              ),
              IconButton(
                tooltip: '取消收藏',
                onPressed: () {
                  AppHaptics.light();
                  ref
                      .read(starredMessagesProvider.notifier)
                      .remove(item.id);
                },
                icon: Icon(
                  AppIcons.star,
                  size: 18,
                  fill: 1,
                  color: palette.lime,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyFavorites extends StatelessWidget {
  const _EmptyFavorites();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.starBorder, size: 34, color: palette.faint),
            const SizedBox(height: 14),
            Text(
              '还没有收藏',
              style: context.textTheme.titleMedium?.copyWith(
                color: palette.text,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '在对话里长按任意一条消息，选择「收藏」，重要的回答就会留在这里。',
              textAlign: TextAlign.center,
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.muted,
                fontSize: 13,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
