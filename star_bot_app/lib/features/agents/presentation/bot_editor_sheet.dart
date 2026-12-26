import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_models.dart';
import '../../../core/providers.dart';
import '../../../design/widgets/bot_visuals.dart';
import '../../../design/widgets/pet_face.dart';
import '../../../theme/app_theme.dart';
import '../../chat/presentation/chat_providers.dart';
import '../../chat/presentation/widgets/common.dart';
import 'agent_transfer.dart';
import 'package:star_bot_app/core/haptics.dart';

Future<void> showBotEditorSheet(BuildContext context, {BotInfo? bot}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _BotEditorSheet(bot: bot),
  );
}

class _BotEditorSheet extends ConsumerStatefulWidget {
  const _BotEditorSheet({this.bot});

  final BotInfo? bot;

  @override
  ConsumerState<_BotEditorSheet> createState() => _BotEditorSheetState();
}

class _BotEditorSheetState extends ConsumerState<_BotEditorSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.bot?.name ?? '',
  );
  late final TextEditingController _role = TextEditingController(
    text: widget.bot?.role ?? '',
  );
  final TextEditingController _memoryInput = TextEditingController();

  String? _botId;
  late String _avatar = widget.bot?.avatar ?? 'avatar-user';
  PetVisual get _pet => resolvePet(_avatar, name: _name.text.trim());
  void _setPet(PetVisual visual) => setState(() => _avatar = encodePet(visual));
  late String _preset = widget.bot?.preset ?? 'auto';
  late String _model = widget.bot?.model ?? 'default';
  bool _busy = false;
  String _notice = '';
  bool _memoryOpen = false;
  bool _memoryBusy = false;
  bool _loadingMemory = false;
  List<MemoryNote> _notes = const [];

  @override
  void initState() {
    super.initState();
    _botId = widget.bot?.id;
  }

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    _memoryInput.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    if (name.isEmpty) {
      _showMessage('先给 Agent 起个名字');
      return;
    }
    final api = ref.read(apiClientProvider);
    setState(() => _busy = true);
    try {
      if (_botId == null) {
        final created = await api.createBot(
          name: name,
          avatar: _avatar,
          role: _role.text.trim(),
          preset: _preset,
          model: _model,
        );
        if (!mounted) return;
        setState(() => _botId = created.id);
      } else {
        await api.updateBot(
          _botId!,
          name: name,
          avatar: _avatar,
          role: _role.text.trim(),
          preset: _preset,
          model: _model,
        );
      }
      await ref.read(chatControllerProvider.notifier).refreshBots();
      if (!mounted) return;
      AppHaptics.medium();
      _showMessage('已保存');
    } catch (error) {
      if (!mounted) return;
      _showMessage('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await importAgentFile(ref);
      if (!mounted || result == null) return;
      final bot = result.bot;
      setState(() {
        _botId = bot.id;
        _name.text = bot.name;
        _avatar = bot.avatar;
        _role.text = bot.role;
        _preset = bot.preset;
        _model = bot.model;
      });
      AppHaptics.medium();
      _showMessage(
        result.memoryCount > 0
            ? '已导入 ${bot.name}，含 ${result.memoryCount} 条记忆'
            : '已导入 ${bot.name}',
      );
    } on AgentImportException catch (error) {
      if (!mounted) return;
      _showMessage(error.message);
    } catch (error) {
      if (!mounted) return;
      _showMessage('导入失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final id = _botId;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final palette = context.palette;
        return AlertDialog(
          title: const Text('删除 Agent'),
          content: Text(
            '已开始的对话会保留，但不再出现在花名册里。',
            style: context.textTheme.bodyMedium?.copyWith(
              color: palette.muted,
              height: 1.55,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('取消', style: TextStyle(color: palette.muted)),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('删除', style: TextStyle(color: palette.danger)),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).deleteBot(id);
      final controller = ref.read(chatControllerProvider.notifier);
      await controller.refreshBots();
      await controller.refreshSessions();
      if (!mounted) return;
      AppHaptics.heavy();
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      _showMessage('$error');
      setState(() => _busy = false);
    }
  }

  Future<void> _openMemory() async {
    if (_botId == null) return;
    setState(() {
      _memoryOpen = true;
      _loadingMemory = true;
    });
    await _loadMemory();
  }

  Future<void> _loadMemory() async {
    final id = _botId;
    if (id == null) return;
    try {
      final notes = await ref.read(apiClientProvider).botMemory(id);
      if (!mounted) return;
      setState(() {
        _notes = notes;
        _loadingMemory = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMemory = false);
    }
  }

  Future<void> _addMemory() async {
    final id = _botId;
    final text = _memoryInput.text.trim();
    if (id == null || text.isEmpty || _memoryBusy) return;
    setState(() => _memoryBusy = true);
    try {
      await ref.read(apiClientProvider).addBotMemory(id, text);
      if (!mounted) return;
      _memoryInput.clear();
      AppHaptics.light();
      await _loadMemory();
    } catch (error) {
      if (!mounted) return;
      _showMessage('$error');
    } finally {
      if (mounted) setState(() => _memoryBusy = false);
    }
  }

  Future<void> _deleteMemory(String noteId) async {
    final id = _botId;
    if (id == null) return;
    try {
      await ref.read(apiClientProvider).deleteBotMemory(id, noteId);
      if (!mounted) return;
      setState(() {
        _notes = _notes.where((note) => note.id != noteId).toList();
      });
      AppHaptics.selection();
    } catch (error) {
      if (!mounted) return;
      _showMessage('$error');
    }
  }

  void _showMessage(String text) {
    setState(() => _notice = text);
  }

  BotInfo? _currentBot() {
    final id = _botId;
    if (id == null) return null;
    for (final bot in ref.read(chatControllerProvider).bots) {
      if (bot.id != id) continue;
      return BotInfo(
        id: id,
        name: _name.text.trim().isEmpty ? bot.name : _name.text.trim(),
        emoji: bot.emoji,
        avatar: _avatar,
        role: _role.text.trim(),
        preset: _preset,
        model: _model,
        modelId: bot.modelId,
        pinned: bot.pinned,
        createdAt: bot.createdAt,
        updatedAt: bot.updatedAt,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final screen = MediaQuery.sizeOf(context).height;
    final height = math.min(screen * 0.9, screen - inset - 12);
    final presets = ref.watch(chatControllerProvider.select((s) => s.presets));
    final models = ref.watch(chatControllerProvider.select((s) => s.models));

    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SizedBox(
        height: height,
        child: Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 10),
                const SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
                  child: Row(
                    children: [
                      if (_memoryOpen)
                        IconButton(
                          onPressed: () => setState(() => _memoryOpen = false),
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            AppIcons.back,
                            size: 17,
                            color: palette.muted,
                          ),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _memoryOpen
                                  ? '记忆 · ${_name.text.trim().isEmpty ? 'Agent' : _name.text.trim()}'
                                  : (_botId == null ? '新建 Agent' : '编辑 Agent'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.titleMedium?.copyWith(
                                fontSize: 18,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _memoryOpen
                                  ? '它记住的偏好和事实，可随时删除'
                                  : '身份、角色与能力，决定它怎么干活',
                              style: context.textTheme.labelSmall?.copyWith(
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          AppIcons.close,
                          size: 20,
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _memoryOpen
                      ? _buildMemory(context, palette)
                      : _buildSettings(context, palette, presets, models),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettings(
    BuildContext context,
    StarPalette palette,
    List<PresetInfo> presets,
    List<ModelInfo> models,
  ) {
    final presetOptions = presets.isEmpty
        ? const [
            PresetInfo(name: 'auto', description: '', tools: []),
            PresetInfo(name: 'research', description: '', tools: []),
            PresetInfo(name: 'execute', description: '', tools: []),
          ]
        : presets;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Column(
                    children: [
                      PetFace(
                        visual: _pet,
                        size: 84,
                        interactive: true,
                        semanticLabel: '宠物预览，点击互动',
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: 260,
                        child: TextField(
                          controller: _name,
                          textAlign: TextAlign.center,
                          maxLength: 20,
                          onChanged: (_) => setState(() => _notice = ''),
                          style: context.textTheme.titleLarge?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            hintText: '给 Agent 起个名字',
                            hintStyle: context.textTheme.titleLarge?.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: palette.faint,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            counterText: '',
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _botId == null ? '创建后可在对话中直接召唤' : '在抽屉的花名册里随时找到它',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.muted,
                        ),
                      ),
                      if (_botId == null)
                        TextButton.icon(
                          onPressed: _busy ? null : _import,
                          icon: const Icon(AppIcons.attachFile, size: 15),
                          label: const Text('从 .agent.json 导入'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            foregroundColor: palette.muted,
                            textStyle: context.textTheme.labelMedium,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 14, 2, 2),
                  child: Row(
                    children: [
                      Text(
                        '宠物外观',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.muted,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          AppHaptics.selection();
                          _setPet(
                            petForName(
                              '${_name.text}-${math.Random().nextInt(1 << 30)}',
                            ),
                          );
                        },
                        icon: const Icon(Icons.shuffle, size: 15),
                        label: const Text('随机'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: VisualDensity.compact,
                          foregroundColor: palette.muted,
                          textStyle: context.textTheme.labelMedium,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          AppHaptics.selection();
                          _setPet(petForName(_name.text.trim()));
                        },
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: VisualDensity.compact,
                          foregroundColor: palette.muted,
                          textStyle: context.textTheme.labelMedium,
                        ),
                        child: const Text('跟随名字'),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kind in kPetKinds)
                      if (kind != PetKind.auto)
                        _PetChoice(
                          selected: _pet.kind == kind,
                          onTap: () {
                            AppHaptics.selection();
                            _setPet(
                              PetVisual(
                                kind: kind,
                                seed: _pet.seed,
                                color: _pet.color,
                              ),
                            );
                          },
                          child: PetFace(
                            visual: PetVisual(
                              kind: kind,
                              seed: _pet.seed,
                              color: _pet.color,
                            ),
                            size: 36,
                            animate: false,
                            semanticLabel: petKindLabel(kind),
                          ),
                        ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 9,
                  runSpacing: 9,
                  children: [
                    _ColorChoice(
                      color: _pet.headColor,
                      label: '自动',
                      selected: _pet.color == null,
                      onTap: () {
                        AppHaptics.selection();
                        _setPet(PetVisual(kind: _pet.kind, seed: _pet.seed));
                      },
                    ),
                    for (final color in kPetColors)
                      _ColorChoice(
                        color: color,
                        selected: _pet.color?.toARGB32() == color.toARGB32(),
                        onTap: () {
                          AppHaptics.selection();
                          _setPet(_pet.copyWith(color: color));
                        },
                      ),
                  ],
                ),
                const _SectionLabel('角色设定'),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(kRadiusLg),
                  ),
                  child: TextField(
                    controller: _role,
                    minLines: 3,
                    maxLines: 5,
                    maxLength: 600,
                    style: context.textTheme.bodyMedium?.copyWith(height: 1.55),
                    decoration: InputDecoration(
                      hintText: '例如：你是团队的研究员，先给结论再给证据，报告要带来源。',
                      hintStyle: context.textTheme.bodySmall?.copyWith(
                        color: palette.faint,
                      ),
                      border: InputBorder.none,
                      counterStyle: context.textTheme.labelSmall?.copyWith(
                        color: palette.faint,
                      ),
                    ),
                  ),
                ),
                const _SectionLabel('能力组合'),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - 8) / 2;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in presetOptions)
                          SizedBox(
                            width: width,
                            child: _PresetCard(
                              label: presetLabel(preset.name),
                              icon: _presetIcon(preset.name),
                              tone: _presetTone(preset.name, palette),
                              selected: _preset == preset.name,
                              onTap: () {
                                AppHaptics.selection();
                                setState(() => _preset = preset.name);
                              },
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  '自动会按需调用全部工具；专精模式只保留该场景的工具，更专注。',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: palette.faint,
                    height: 1.5,
                  ),
                ),
                const _SectionLabel('默认强度'),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(kRadiusLg),
                  ),
                  child: Row(
                    children: [
                      for (final tier in const ['fast', 'default', 'strong'])
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              AppHaptics.selection();
                              setState(() => _model = tier);
                            },
                            behavior: HitTestBehavior.opaque,
                            child: AnimatedContainer(
                              duration: kAppDuration,
                              curve: kAppCurve,
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: _model == tier
                                    ? palette.surface
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(kRadiusSm),
                              ),
                              child: Center(
                                child: Text(
                                  modelLabel(tier),
                                  style: context.textTheme.labelMedium
                                      ?.copyWith(
                                        color: _model == tier
                                            ? palette.text
                                            : palette.muted,
                                        fontWeight: _model == tier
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
                ),
                if (models.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      models
                          .map((item) => item.model)
                          .where((m) => m.isNotEmpty)
                          .join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.faint,
                      ),
                    ),
                  ),
                if (_botId != null) ...[
                  const SizedBox(height: 18),
                  TapScale(
                    onTap: () {
                      AppHaptics.selection();
                      final bot = _currentBot();
                      if (bot == null) return;
                      showAgentShareSheet(context, bot);
                    },
                    scale: 0.98,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                      decoration: BoxDecoration(
                        color: palette.surfaceHigh,
                        borderRadius: BorderRadius.circular(kRadiusLg),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            AppIcons.openInNew,
                            size: 18,
                            color: palette.muted,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '分享 / 导出',
                            style: context.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            AppIcons.chevronRight,
                            size: 20,
                            color: palette.faint,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TapScale(
                    onTap: _openMemory,
                    scale: 0.98,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                      decoration: BoxDecoration(
                        color: palette.surfaceHigh,
                        borderRadius: BorderRadius.circular(kRadiusLg),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            AppIcons.psychologyAlt,
                            size: 18,
                            color: palette.lilac,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '记忆',
                            style: context.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            AppIcons.chevronRight,
                            size: 20,
                            color: palette.faint,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton(
                      onPressed: _busy ? null : _delete,
                      child: Text(
                        '删除这个 Agent',
                        style: context.textTheme.bodySmall?.copyWith(
                          color: palette.danger,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        _buildSaveBar(context, palette),
      ],
    );
  }

  Widget _buildSaveBar(BuildContext context, StarPalette palette) {
    final enabled = !_busy;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_notice.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(AppIcons.infoOutline, size: 14, color: palette.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _notice,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          TapScale(
            onTap: enabled ? _save : null,
            scale: 0.98,
            haptic: false,
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: enabled ? palette.limeFill : palette.surfaceHigh,
                borderRadius: BorderRadius.circular(kRadiusLg),
              ),
              child: Center(
                child: _busy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.onLimeFill,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          StarGlyph(
                            size: 14,
                            color: enabled ? palette.onLimeFill : palette.faint,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _botId == null ? '创建 Agent' : '保存修改',
                            style: context.textTheme.labelLarge?.copyWith(
                              color: enabled
                                  ? palette.onLimeFill
                                  : palette.faint,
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
    );
  }

  IconData _presetIcon(String name) => switch (name) {
    'research' => AppIcons.travelExplore,
    'research_team' => AppIcons.groups,
    'general' => AppIcons.bolt,
    'execute' => AppIcons.terminal,
    _ => AppIcons.autoAwesome,
  };

  AccentTone _presetTone(String name, StarPalette palette) => switch (name) {
    'research' => palette.skyTone,
    'research_team' => palette.lilacTone,
    'general' => palette.mintTone,
    'execute' => palette.apricotTone,
    _ => palette.limeTone,
  };

  Widget _buildMemory(BuildContext context, StarPalette palette) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Text(
                '${_notes.length} 条',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                ),
              ),
              const Spacer(),
              if (_loadingMemory)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: palette.lime,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _notes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      _loadingMemory
                          ? '正在读取记忆…'
                          : '还没有记忆。对话里说「记住…」它会自己写进来，也可以在下面手动添加。',
                      textAlign: TextAlign.center,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: palette.muted,
                        height: 1.65,
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  itemCount: _notes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final note = _notes[index];
                    return Container(
                      padding: const EdgeInsets.fromLTRB(13, 11, 6, 11),
                      decoration: BoxDecoration(
                        color: palette.surfaceHigh,
                        borderRadius: BorderRadius.circular(kRadiusLg),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              note.text,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: palette.text,
                                height: 1.55,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => _deleteMemory(note.id),
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              AppIcons.close,
                              size: 16,
                              color: palette.faint,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(kRadiusLg),
                  ),
                  child: TextField(
                    controller: _memoryInput,
                    maxLength: 200,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addMemory(),
                    onChanged: (_) => setState(() {}),
                    style: context.textTheme.bodySmall?.copyWith(
                      fontSize: 13.5,
                    ),
                    decoration: InputDecoration(
                      hintText: '添加一条记忆…',
                      hintStyle: context.textTheme.bodySmall?.copyWith(
                        color: palette.faint,
                      ),
                      border: InputBorder.none,
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              TapScale(
                onTap: _memoryInput.text.trim().isEmpty || _memoryBusy
                    ? null
                    : _addMemory,
                scale: 0.94,
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _memoryInput.text.trim().isEmpty
                        ? palette.surfaceHigh
                        : palette.limeFill,
                    borderRadius: BorderRadius.circular(kRadiusLg),
                  ),
                  child: _memoryBusy
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.onLimeFill,
                          ),
                        )
                      : Text(
                          '添加',
                          style: context.textTheme.labelMedium?.copyWith(
                            color: _memoryInput.text.trim().isEmpty
                                ? palette.faint
                                : palette.onLimeFill,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
      child: Text(
        text,
        style: context.textTheme.labelSmall?.copyWith(
          color: context.palette.muted,
          letterSpacing: 1.3,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.label,
    required this.icon,
    required this.tone,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final AccentTone tone;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      scale: 0.97,
      haptic: false,
      child: AnimatedContainer(
        duration: kAppDuration,
        curve: kAppCurve,
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? tone.soft : palette.surfaceHigh,
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(
            color: selected
                ? tone.color.withValues(alpha: 0.4)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: selected ? tone.color : palette.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.labelMedium?.copyWith(
                  color: selected ? palette.text : palette.muted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            if (selected) Icon(AppIcons.check, size: 15, color: tone.color),
          ],
        ),
      ),
    );
  }
}

class _PetChoice extends StatelessWidget {
  const _PetChoice({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      scale: 0.92,
      haptic: false,
      child: AnimatedContainer(
        duration: kAppDuration,
        curve: kAppCurve,
        width: 46,
        height: 46,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(
            color: selected
                ? palette.text.withValues(alpha: 0.62)
                : palette.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _ColorChoice extends StatelessWidget {
  const _ColorChoice({
    required this.color,
    required this.selected,
    required this.onTap,
    this.label,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      scale: 0.9,
      haptic: false,
      child: Container(
        width: label == null ? 26 : 44,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: label == null ? color : palette.surfaceHigh,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: selected
                ? palette.text
                : label == null
                ? palette.border
                : Colors.transparent,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: label == null
            ? null
            : Text(
                label!,
                style: context.textTheme.labelSmall?.copyWith(
                  color: selected ? palette.text : palette.muted,
                  fontSize: 10,
                ),
              ),
      ),
    );
  }
}
