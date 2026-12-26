import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../../design/widgets/bot_visuals.dart';
import '../../../../design/widgets/pet_face.dart';
import '../../../../theme/app_theme.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.connected,
    required this.configError,
    required this.onRetry,
    required this.onOpenSettings,
    this.botName,
    this.pet,
    this.motion = PetMotion.idle,
    this.showGuide = false,
    this.onDismissGuide,
  });

  final bool connected;
  final String? configError;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;
  final String? botName;
  final PetVisual? pet;
  final PetMotion motion;
  final bool showGuide;
  final VoidCallback? onDismissGuide;

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 6) return '夜深了，想探索什么？';
    if (hour < 12) return '早上好，今天想探索什么？';
    if (hour < 19) return '下午好，今天想探索什么？';
    return '晚上好，想探索什么？';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final offline = !connected || configError != null;
    final name = (botName ?? '').trim();

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 128),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 146).clamp(
                0,
                double.infinity,
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      if (pet != null)
                        PetFace(
                          visual: pet!,
                          size: 30,
                          motion: motion,
                          interactive: true,
                          semanticLabel: '星宝',
                        )
                      else
                        StarGlyph(size: 18, color: palette.muted),
                      const SizedBox(width: 9),
                      Text(
                        name.isEmpty ? 'Star Bot' : name,
                        style: context.textTheme.labelLarge?.copyWith(
                          color: palette.muted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    name.isEmpty ? _greeting : '和 $name 聊聊',
                    style: context.textTheme.headlineSmall?.copyWith(
                      fontSize: 26,
                      height: 1.28,
                      letterSpacing: -0.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '描述一个任务，Star 会检索、执行并持续汇报。',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: palette.muted,
                      fontSize: 13.5,
                      height: 1.6,
                    ),
                  ),
                  if (showGuide && !offline) ...[
                    const SizedBox(height: 22),
                    _GuideCard(onDismiss: onDismissGuide ?? () {}),
                  ],
                  if (offline) ...[
                    const SizedBox(height: 20),
                    _OfflineCard(
                      message: configError ?? '后端未连接，请检查地址与网络',
                      onRetry: onRetry,
                      onOpenSettings: onOpenSettings,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(kRadiusLg),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.autoAwesome, size: 14, color: palette.muted),
                  const SizedBox(width: 7),
                  Text(
                    '星宝小贴士',
                    style: context.textTheme.labelMedium?.copyWith(
                      color: palette.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const _GuideRow(
                icon: AppIcons.forum,
                title: '直接说任务',
                detail: '说清目标和结果，Star 会自己规划、检索并执行。',
              ),
              const SizedBox(height: 10),
              const _GuideRow(
                icon: AppIcons.groups,
                title: '叫上伙伴',
                detail: '输入 @ 点名其他 agent，或者去房间多方讨论。',
              ),
              const SizedBox(height: 10),
              const _GuideRow(
                icon: AppIcons.checklist,
                title: '留下结果',
                detail: '长按消息复制，⋯ 里可以多选导出 Markdown。',
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onDismiss,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.muted,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('知道了', style: TextStyle(fontSize: 13)),
                ),
              ),
            ],
          ),
        )
        .animate()
        .fadeIn(duration: 320.ms, curve: kAppCurve)
        .slideY(begin: 0.04, end: 0, duration: 380.ms, curve: kAppCurve);
  }
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.surfaceHigh,
            borderRadius: BorderRadius.circular(kRadiusSm),
          ),
          child: Icon(icon, size: 15, color: palette.muted),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: context.textTheme.labelMedium?.copyWith(
                  color: palette.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.muted,
                  fontSize: 11.5,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OfflineCard extends StatelessWidget {
  const _OfflineCard({
    required this.message,
    required this.onRetry,
    required this.onOpenSettings,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Icon(AppIcons.wifiOff, size: 18, color: palette.danger),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '无法连接后端',
                  style: context.textTheme.labelMedium?.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.labelSmall?.copyWith(
                    color: palette.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              foregroundColor: palette.text,
            ),
            child: const Text('重试', style: TextStyle(fontSize: 12.5)),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: onOpenSettings,
            icon: Icon(AppIcons.settings, size: 17, color: palette.muted),
          ),
        ],
      ),
    );
  }
}
