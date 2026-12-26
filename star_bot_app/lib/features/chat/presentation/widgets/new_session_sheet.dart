import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_models.dart';
import '../../../../core/providers.dart';
import '../../../../design/widgets/bot_visuals.dart';
import '../../../../theme/app_theme.dart';
import '../chat_providers.dart';
import 'common.dart';
import 'package:star_bot_app/core/haptics.dart';

Future<void> showNewSessionSheet(BuildContext context) async {
  AppHaptics.selection();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => const _NewSessionSheet(),
  );
}

class _NewSessionSheet extends ConsumerStatefulWidget {
  const _NewSessionSheet();

  @override
  ConsumerState<_NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends ConsumerState<_NewSessionSheet> {
  late String _model;
  late String _confirmation;
  String _botId = '';
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    final config = ref.read(appConfigProvider);
    final state = ref.read(chatControllerProvider);
    _model = config.modelTier;
    _confirmation = config.confirmation;
    _botId = state.current?.botId ?? '';
  }

  Future<void> _create() async {
    if (_creating) return;
    setState(() => _creating = true);
    AppHaptics.medium();
    Navigator.of(context).pop();
    await ref
        .read(chatControllerProvider.notifier)
        .newSession(
          preset: 'auto',
          modelTier: _model,
          confirmation: _confirmation,
          botId: _botId.isEmpty ? null : _botId,
        );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(chatControllerProvider);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Column(
                children: [
                  const SheetHandle(),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '新建对话',
                        style: context.textTheme.titleLarge?.copyWith(
                          fontSize: 19,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '自动规划，随时可以打断',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (state.bots.isNotEmpty) ...[
                      _SectionLabel('选择智能体'),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 82,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            _AgentTile(
                              label: '默认助手',
                              selected: _botId.isEmpty,
                              onTap: () {
                                AppHaptics.selection();
                                setState(() => _botId = '');
                              },
                              badge: AgentBadge(
                                avatar: 'avatar-star',
                                name: 'Star Bot',
                                size: 42,
                                selected: _botId.isEmpty,
                              ),
                            ),
                            for (final bot in state.bots)
                              _AgentTile(
                                label: bot.name,
                                selected: _botId == bot.id,
                                onTap: () {
                                  AppHaptics.selection();
                                  setState(() => _botId = bot.id);
                                },
                                badge: AgentBadge(
                                  avatar: bot.avatar,
                                  emoji: bot.emoji,
                                  name: bot.name,
                                  size: 42,
                                  selected: _botId == bot.id,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    _SectionLabel('执行模式'),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                      decoration: BoxDecoration(
                        color: palette.limeSoft,
                        borderRadius: BorderRadius.circular(kRadiusLg),
                        border: Border.all(
                          color: palette.lime.withValues(alpha: 0.24),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: palette.surface,
                              borderRadius: BorderRadius.circular(kRadiusSm),
                            ),
                            child: StarGlyph(
                              size: 20,
                              color: palette.lime,
                              secondary: palette.lime.withValues(alpha: 0.45),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '自动',
                                      style: context.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.limeFill,
                                        borderRadius: BorderRadius.circular(
                                          kRadiusPill,
                                        ),
                                      ),
                                      child: Text(
                                        'AUTO',
                                        style: context.textTheme.labelSmall
                                            ?.copyWith(
                                              color: palette.onLimeFill,
                                              fontSize: 8,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.8,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  presetDescriptions['auto'] ?? '',
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: palette.muted,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    _SectionLabel('对话偏好'),
                    const SizedBox(height: 10),
                    Container(
                      decoration: BoxDecoration(
                        color: palette.surfaceHigh,
                        borderRadius: BorderRadius.circular(kRadiusLg),
                      ),
                      child: Column(
                        children: [
                          _PrefRow(
                            label: '回答强度',
                            child: _OptionRow(
                              options: const {
                                'fast': '快速',
                                'default': '均衡',
                                'strong': '深度',
                              },
                              value: _model,
                              onChanged: (value) {
                                AppHaptics.selection();
                                setState(() => _model = value);
                              },
                            ),
                          ),
                          Divider(color: palette.border, height: 1),
                          _PrefRow(
                            label: '确认策略',
                            child: _OptionRow(
                              options: const {
                                'always': '每次',
                                'risky': '风险',
                                'never': '自动',
                              },
                              value: _confirmation,
                              onChanged: (value) {
                                AppHaptics.selection();
                                setState(() => _confirmation = value);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: TapScale(
                onTap: _creating ? null : _create,
                scale: 0.98,
                haptic: false,
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: palette.limeFill,
                    borderRadius: BorderRadius.circular(kRadiusLg),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      StarGlyph(size: 15, color: palette.onLimeFill),
                      const SizedBox(width: 8),
                      Text(
                        '开始新对话',
                        style: context.textTheme.labelLarge?.copyWith(
                          color: palette.onLimeFill,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: context.textTheme.labelSmall?.copyWith(
        color: context.palette.muted,
        letterSpacing: 1.2,
      ),
    );
  }
}

class _AgentTile extends StatelessWidget {
  const _AgentTile({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.badge,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 66,
        margin: const EdgeInsets.only(right: 10),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: selected ? palette.limeSoft : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? palette.lime.withValues(alpha: 0.4)
                      : Colors.transparent,
                ),
              ),
              child: badge,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                color: selected ? palette.text : palette.muted,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrefRow extends StatelessWidget {
  const _PrefRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: [
          SizedBox(
            width: 62,
            child: Text(
              label,
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.muted,
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusSm),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          for (final entry in options.entries)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(entry.key),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: kAppDuration,
                  curve: kAppCurve,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: value == entry.key
                        ? palette.limeSoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(kRadiusXs),
                  ),
                  child: Center(
                    child: Text(
                      entry.value,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: value == entry.key
                            ? palette.lime
                            : palette.muted,
                        fontWeight: value == entry.key
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
