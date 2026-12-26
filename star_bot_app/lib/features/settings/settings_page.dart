import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/tts.dart';
import '../../theme/app_theme.dart';

import 'package:star_bot_app/core/haptics.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final TextEditingController _baseUrl;
  late final TextEditingController _token;
  bool _tokenVisible = false;
  bool _testing = false;
  String? _testResult;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    final config = ref.read(appConfigProvider);
    _baseUrl = TextEditingController(text: config.baseUrl);
    _token = TextEditingController(text: config.token);
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    FocusScope.of(context).unfocus();
    final config = ref.read(appConfigProvider);
    final probe = ApiClient(
      AppConfig(
        baseUrl: _baseUrl.text.trim().isEmpty
            ? config.baseUrl
            : _baseUrl.text.trim(),
        token: _token.text.trim(),
      ),
    );
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final health = await probe.health();
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testOk = true;
        _testResult = '连接成功 · v${health.version} · ${health.model}';
      });
      AppHaptics.light();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testOk = false;
        _testResult = error is ApiException ? error.message : '$error';
      });
      AppHaptics.heavy();
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final baseUrl = _baseUrl.text.trim();
    if (baseUrl.isEmpty) {
      _showMessage('请填写后端地址');
      return;
    }
    await ref
        .read(appConfigProvider.notifier)
        .saveConnection(baseUrl: baseUrl, token: _token.text);
    if (!mounted) return;
    AppHaptics.medium();
    _showMessage('连接已保存');
    context.pop();
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  static const _previewTtsId = '__settings_tts_preview';

  Future<void> _previewTts() async {
    if (TtsService.speakingId.value == _previewTtsId) {
      AppHaptics.selection();
      await TtsService.stop();
      return;
    }
    AppHaptics.light();
    final started = await TtsService.speak(
      '你好，我是 Star Bot。朗读正常，这是当前的语速效果。',
      rate: ref.read(appConfigProvider).ttsRate,
      id: _previewTtsId,
    );
    if (!started) {
      if (!mounted) return;
      final hint = TtsService.failureHint ?? '没有可用的语音引擎，无法朗读';
      _showMessage(hint);
      return;
    }
    TtsService.listenFailure((_) {
      if (!mounted) return;
      final hint = TtsService.failureHint;
      if (hint != null) _showMessage(hint);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final config = ref.watch(appConfigProvider);
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _SettingsNav(onBack: () => context.pop()),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                children: [
                  _SectionLabel('连接'),
                  _Panel(
                    children: [
                      _Field(
                        label: '后端地址',
                        controller: _baseUrl,
                        hint: 'http://10.0.2.2:8000',
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                      ),
                      Divider(color: palette.border, height: 1),
                      _Field(
                        label: 'API Token',
                        controller: _token,
                        hint: '未启用鉴权可留空',
                        obscureText: !_tokenVisible,
                        autocorrect: false,
                        suffix: IconButton(
                          onPressed: () =>
                              setState(() => _tokenVisible = !_tokenVisible),
                          icon: Icon(
                            _tokenVisible
                                ? AppIcons.visibilityOff
                                : AppIcons.visibility,
                            size: 20,
                            color: palette.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _GhostButton(
                          label: _testing ? '测试中…' : '测试连接',
                          busy: _testing,
                          onTap: _testing ? null : _testConnection,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _PrimaryButton(label: '保存并重连', onTap: _save),
                      ),
                    ],
                  ),
                  if (_testResult != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            _testOk
                                ? AppIcons.checkCircle
                                : AppIcons.errorOutline,
                            size: 16,
                            color: _testOk ? palette.lime : palette.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _testResult!,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: _testOk ? palette.muted : palette.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 28),
                  _SectionLabel('对话'),
                  _Panel(
                    children: [
                      _SegmentedRow(
                        label: '默认模型',
                        options: const {
                          'fast': '快速',
                          'default': '均衡',
                          'strong': '深度',
                        },
                        value: config.modelTier,
                        onChanged: (value) {
                          AppHaptics.selection();
                          ref
                              .read(appConfigProvider.notifier)
                              .setModelTier(value);
                        },
                      ),
                      Divider(color: palette.border, height: 1),
                      _SegmentedRow(
                        label: '确认策略',
                        options: const {
                          'always': '每次',
                          'risky': '风险',
                          'never': '自动',
                        },
                        value: config.confirmation,
                        onChanged: (value) {
                          AppHaptics.selection();
                          ref
                              .read(appConfigProvider.notifier)
                              .setConfirmation(value);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  _SectionLabel('外观与反馈'),
                  _Panel(
                    children: [
                      _SegmentedRow(
                        label: '主题',
                        options: const {
                          'light': '浅色',
                          'dark': '深色',
                          'system': '跟随系统',
                        },
                        value: config.themeMode,
                        onChanged: (value) {
                          AppHaptics.selection();
                          ref
                              .read(appConfigProvider.notifier)
                              .setThemeMode(value);
                        },
                      ),
                      Divider(color: palette.border, height: 1),
                      _SegmentedRow(
                        label: '消息密度',
                        options: const {'standard': '标准', 'compact': '紧凑'},
                        value: config.denseMessages ? 'compact' : 'standard',
                        onChanged: (value) {
                          AppHaptics.selection();
                          ref
                              .read(appConfigProvider.notifier)
                              .setDenseMessages(value == 'compact');
                        },
                      ),
                      Divider(color: palette.border, height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '触感反馈',
                                style: context.textTheme.bodyMedium,
                              ),
                            ),
                            Switch(
                              value: config.haptics,
                              activeThumbColor: palette.onLimeFill,
                              activeTrackColor: palette.limeFill,
                              inactiveThumbColor: palette.muted,
                              inactiveTrackColor: palette.surfaceHigh,
                              onChanged: (value) {
                                AppHaptics.selection();
                                ref
                                    .read(appConfigProvider.notifier)
                                    .setHaptics(value);
                              },
                            ),
                          ],
                        ),
                      ),
                      Divider(color: palette.border, height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '减少动效',
                                    style: context.textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '关闭页面转场与列表入场动画',
                                    style: context.textTheme.labelSmall
                                        ?.copyWith(
                                          color: palette.muted,
                                          fontSize: 11.5,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: config.reduceMotion,
                              activeThumbColor: palette.onLimeFill,
                              activeTrackColor: palette.limeFill,
                              inactiveThumbColor: palette.muted,
                              inactiveTrackColor: palette.surfaceHigh,
                              onChanged: (value) {
                                AppHaptics.selection();
                                ref
                                    .read(appConfigProvider.notifier)
                                    .setReduceMotion(value);
                              },
                            ),
                          ],
                        ),
                      ),
                      Divider(color: palette.border, height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '新手引导',
                                style: context.textTheme.bodyMedium,
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                AppHaptics.selection();
                                ref
                                    .read(appConfigProvider.notifier)
                                    .setOnboarded(false);
                                _showMessage('下次进入空对话时会再次显示引导');
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: palette.muted,
                                minimumSize: const Size(0, 34),
                              ),
                              child: const Text(
                                '重新查看',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  _SectionLabel('语音'),
                  _Panel(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '自动朗读',
                                    style: context.textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '每轮回答结束后用系统语音读出',
                                    style: context.textTheme.labelSmall
                                        ?.copyWith(
                                          color: palette.muted,
                                          fontSize: 11.5,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: config.autoRead,
                              activeThumbColor: palette.onLimeFill,
                              activeTrackColor: palette.limeFill,
                              inactiveThumbColor: palette.muted,
                              inactiveTrackColor: palette.surfaceHigh,
                              onChanged: (value) {
                                AppHaptics.selection();
                                ref
                                    .read(appConfigProvider.notifier)
                                    .setAutoRead(value);
                              },
                            ),
                          ],
                        ),
                      ),
                      Divider(color: palette.border, height: 1),
                      _SegmentedRow(
                        label: '语速',
                        options: const {'0.35': '慢', '0.5': '标准', '0.65': '快'},
                        value: config.ttsRate.toString(),
                        onChanged: (value) {
                          AppHaptics.selection();
                          ref
                              .read(appConfigProvider.notifier)
                              .setTtsRate(double.tryParse(value) ?? 0.5);
                        },
                      ),
                      Divider(color: palette.border, height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '试听语音',
                                style: context.textTheme.bodyMedium,
                              ),
                            ),
                            ValueListenableBuilder<String>(
                              valueListenable: TtsService.speakingId,
                              builder: (context, speakingId, _) {
                                final playing = speakingId == _previewTtsId;
                                return TextButton(
                                  onPressed: _previewTts,
                                  style: TextButton.styleFrom(
                                    foregroundColor: palette.muted,
                                    minimumSize: const Size(0, 34),
                                  ),
                                  child: Text(
                                    playing ? '停止' : '播放',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  _SectionLabel('关于'),
                  _Panel(
                    children: [
                      _InfoRow(label: 'Star Bot', value: '通用智能体 · Flutter 客户端'),
                      Divider(color: palette.border, height: 1),
                      _InfoRow(label: '当前地址', value: config.normalizedBaseUrl),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Center(
                    child: Text(
                      'STAR BOT · 让每一轮对话都更接近答案',
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.faint,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsNav extends StatelessWidget {
  const _SettingsNav({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          const SizedBox(width: 8),
          IconButton(
            onPressed: onBack,
            icon: Icon(AppIcons.back, size: 19, color: palette.text),
          ),
          Expanded(
            child: Text(
              '设置',
              style: context.textTheme.titleMedium?.copyWith(fontSize: 17),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Text(
        text,
        style: context.textTheme.labelSmall?.copyWith(
          color: context.palette.muted,
          letterSpacing: 1.3,
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusLg),
        border: Border.all(color: palette.border),
      ),
      child: Column(children: children),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.hint,
    this.keyboardType,
    this.obscureText = false,
    this.autocorrect = true,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool autocorrect;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: context.textTheme.bodyMedium),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: keyboardType,
              obscureText: obscureText,
              autocorrect: autocorrect,
              enableSuggestions: !obscureText,
              style: context.textTheme.bodyMedium?.copyWith(
                color: palette.text,
              ),
              decoration: InputDecoration(
                hintText: hint,
                isDense: true,
                border: InputBorder.none,
                hintStyle: context.textTheme.bodyMedium?.copyWith(
                  color: palette.faint,
                ),
              ),
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }
}

class _SegmentedRow extends StatelessWidget {
  const _SegmentedRow({
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.textTheme.bodyMedium),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: palette.surfaceHigh,
              borderRadius: BorderRadius.circular(kRadiusSm),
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
                          color: entry.key == value
                              ? palette.surface
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(kRadiusXs),
                          border: Border.all(
                            color: entry.key == value
                                ? palette.border
                                : Colors.transparent,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            entry.value,
                            style: context.textTheme.labelMedium?.copyWith(
                              color: entry.key == value
                                  ? palette.text
                                  : palette.muted,
                              fontWeight: entry.key == value
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          Text(label, style: context.textTheme.bodyMedium),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: kAppDuration,
        curve: kAppCurve,
        height: 44,
        decoration: BoxDecoration(
          color: enabled ? palette.limeFill : palette.surfaceHigh,
          borderRadius: BorderRadius.circular(kRadiusMd),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: palette.limeFill.withValues(alpha: 0.2),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Center(
          child: Text(
            label,
            style: context.textTheme.labelLarge?.copyWith(
              color: enabled ? palette.onLimeFill : palette.faint,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _GhostButton extends StatelessWidget {
  const _GhostButton({
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: palette.border),
        ),
        child: Center(
          child: busy
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: palette.lime,
                  ),
                )
              : Text(
                  label,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: palette.text,
                  ),
                ),
        ),
      ),
    );
  }
}
