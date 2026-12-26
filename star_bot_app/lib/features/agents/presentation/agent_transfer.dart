import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_models.dart';
import '../../../core/providers.dart';
import '../../../design/widgets/pet_face.dart';
import '../../../theme/app_theme.dart';
import '../../chat/presentation/chat_providers.dart';
import '../../chat/presentation/widgets/common.dart';
import 'package:star_bot_app/core/haptics.dart';

const _kAgentKind = 'star-bot.agent';
const _kPresets = {'auto', 'research', 'research_team', 'general'};

class AgentImportException implements Exception {
  const AgentImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

Map<String, dynamic> _agentJson(BotInfo bot, List<MemoryNote> notes) {
  return {
    'kind': _kAgentKind,
    'version': 1,
    'name': bot.name,
    'avatar': bot.avatar,
    'role': bot.role,
    'preset': bot.preset,
    'model': bot.model,
    'memory': [for (final note in notes) note.text],
    'exported_at': DateTime.now().toUtc().toIso8601String(),
  };
}

String _fileName(String name) {
  final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-');
  return '${safe.isEmpty ? 'agent' : safe}.agent.json';
}

Future<({BotInfo bot, int memoryCount})?> importAgentFile(WidgetRef ref) async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['json'],
  );
  if (picked.isEmpty) return null;
  final bytes = await picked.first.readAsBytes();
  if (bytes.isEmpty) {
    throw const AgentImportException('这个文件读不出内容');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(bytes));
  } catch (_) {
    throw const AgentImportException('不是有效的 JSON 文件');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const AgentImportException('文件里没有 Agent 配置');
  }
  final name = (decoded['name'] ?? '').toString().trim();
  if (name.isEmpty) {
    throw const AgentImportException('配置缺少 Agent 名字');
  }
  if (name.length > 40) {
    throw const AgentImportException('Agent 名字超过 40 个字');
  }
  final role = (decoded['role'] ?? '').toString().trim();
  final preset = (decoded['preset'] ?? '').toString();
  final model = (decoded['model'] ?? '').toString();
  final avatar = (decoded['avatar'] ?? '').toString();
  final memory = [
    for (final item in (decoded['memory'] as List? ?? const []))
      if (item.toString().trim().isNotEmpty)
        item.toString().trim()._clip(0, 200),
  ];
  final api = ref.read(apiClientProvider);
  final bot = await api.createBot(
    name: name,
    avatar: avatar.isEmpty || avatar.length > 40 ? 'avatar-user' : avatar,
    role: role._clip(0, 2000),
    preset: _kPresets.contains(preset) ? preset : 'auto',
    model: model.isEmpty || model.length > 100 ? 'default' : model,
  );
  var memoryCount = 0;
  for (final text in memory.take(30)) {
    try {
      await api.addBotMemory(bot.id, text);
      memoryCount += 1;
    } catch (_) {
      // 单条记忆失败不影响 Agent 本身导入
    }
  }
  await ref.read(chatControllerProvider.notifier).refreshBots();
  return (bot: bot, memoryCount: memoryCount);
}

Future<void> showAgentShareSheet(BuildContext context, BotInfo bot) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (context) => _AgentShareSheet(bot: bot),
  );
}

extension on String {
  String _clip(int start, int max) =>
      length <= max ? this : substring(start, max);
}

class _AgentShareSheet extends ConsumerStatefulWidget {
  const _AgentShareSheet({required this.bot});

  final BotInfo bot;

  @override
  ConsumerState<_AgentShareSheet> createState() => _AgentShareSheetState();
}

class _AgentShareSheetState extends ConsumerState<_AgentShareSheet> {
  List<MemoryNote> _notes = const [];
  bool _loading = true;
  bool _busy = false;
  String _notice = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final notes = await ref.read(apiClientProvider).botMemory(widget.bot.id);
      if (!mounted) return;
      setState(() {
        _notes = notes;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String get _json =>
      const JsonEncoder.withIndent('  ')
          .convert(_agentJson(widget.bot, _notes));

  Future<void> _copy() async {
    if (_busy) return;
    await Clipboard.setData(ClipboardData(text: _json));
    if (!mounted) return;
    AppHaptics.medium();
    setState(() => _notice = '已复制，可粘贴到任何地方');
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = '';
    });
    try {
      final uri = await FilePicker.saveFile(
        fileName: _fileName(widget.bot.name),
        bytes: Uint8List.fromList(utf8.encode(_json)),
        mimeType: 'application/json',
        dialogTitle: '导出 Agent',
      );
      if (!mounted) return;
      if (uri == null) {
        setState(() => _busy = false);
        return;
      }
      AppHaptics.medium();
      setState(() {
        _busy = false;
        _notice = '已保存 ${_fileName(widget.bot.name)}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = '保存失败：$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final bot = widget.bot;
    final pet = resolvePet(bot.avatar, emoji: bot.emoji, name: bot.name);
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.border),
                    ),
                    child: PetFace(visual: pet, size: 30, animate: false),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '分享 ${bot.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.titleMedium?.copyWith(
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _loading
                              ? '正在读取记忆…'
                              : '角色设定、能力组合、默认强度与 ${_notes.length} 条记忆',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            _ShareAction(
              icon: AppIcons.contentCopy,
              label: '复制 JSON',
              hint: '粘贴到聊天或笔记，随时备份',
              onTap: _loading ? null : _copy,
            ),
            _ShareAction(
              icon: AppIcons.insertDriveFile,
              label: '保存 .agent.json',
              hint: '发到另一台设备，从文件导入即可',
              onTap: _loading || _busy ? null : _save,
            ),
            if (_notice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _notice,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.muted,
                      fontSize: 10.5,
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

class _ShareAction extends StatelessWidget {
  const _ShareAction({
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onTap != null;
    return TapScale(
      onTap: onTap,
      scale: 0.99,
      haptic: false,
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
        decoration: BoxDecoration(
          color: palette.surfaceHigh,
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: enabled ? palette.text : palette.faint),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: enabled ? palette.text : palette.faint,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hint,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.faint,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 17, color: palette.faint),
          ],
        ),
      ),
    );
  }
}
