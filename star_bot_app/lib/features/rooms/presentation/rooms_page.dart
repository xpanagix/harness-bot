import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_models.dart';
import '../../../core/providers.dart';
import '../../../design/widgets/bot_visuals.dart';
import '../../../design/widgets/pet_face.dart';
import '../../../theme/app_theme.dart';
import '../../chat/presentation/widgets/common.dart';
import '../../shared/presentation/page_nav.dart';
import 'package:star_bot_app/core/haptics.dart';

class RoomsPage extends ConsumerStatefulWidget {
  const RoomsPage({
    super.key,
    this.initialRoomId = '',
    this.initialMessageId = '',
  });

  final String initialRoomId;
  final String initialMessageId;

  @override
  ConsumerState<RoomsPage> createState() => _RoomsPageState();
}

class _RoomsPageState extends ConsumerState<RoomsPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  List<RoomInfo> _rooms = const [];
  List<BotInfo> _bots = const [];
  bool _loading = true;
  String? _error;

  RoomInfo? _room;
  List<RoomMessage> _messages = const [];
  bool _pending = false;
  bool _sending = false;
  bool _loadingMessages = false;
  String? _messagesError;
  Timer? _poll;
  Timer? _highlightTimer;
  String _highlightId = '';
  String _focusMessageId = '';
  bool _initialOpened = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _highlightTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait([api.rooms(), api.bots()]);
      if (!mounted) return;
      setState(() {
        _rooms = results[0] as List<RoomInfo>;
        _bots = results[1] as List<BotInfo>;
        _loading = false;
      });
      if (!_initialOpened && widget.initialRoomId.isNotEmpty) {
        _initialOpened = true;
        for (final item in _rooms) {
          if (item.id == widget.initialRoomId) {
            _openRoom(item, focusMessageId: widget.initialMessageId);
            break;
          }
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _createRoom() async {
    if (_bots.isEmpty) {
      _snack('先创建一个 Agent');
      return;
    }
    final room = await showModalBottomSheet<RoomInfo>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _CreateRoomSheet(bots: _bots),
    );
    if (room == null || !mounted) return;
    _rooms = [room, ..._rooms];
    _snack('房间已创建');
    _openRoom(room);
    unawaited(_load());
  }

  void _openRoom(RoomInfo room, {String focusMessageId = ''}) {
    _poll?.cancel();
    _highlightTimer?.cancel();
    _highlightId = '';
    _focusMessageId = focusMessageId;
    setState(() {
      _room = room;
      _messages = const [];
      _pending = false;
      _messagesError = null;
      _input.clear();
    });
    _refreshMessages(initial: true);
  }

  void _leaveRoom() {
    _poll?.cancel();
    _highlightTimer?.cancel();
    _highlightTimer = null;
    setState(() {
      _room = null;
      _messages = const [];
      _pending = false;
      _highlightId = '';
      _focusMessageId = '';
      _input.clear();
    });
    unawaited(_load());
  }

  Future<void> _refreshMessages({bool initial = false}) async {
    final room = _room;
    if (room == null) return;
    if (initial) {
      setState(() {
        _loadingMessages = true;
        _messagesError = null;
      });
    }
    try {
      final page = await ref.read(apiClientProvider).roomMessages(room.id);
      if (!mounted || _room?.id != room.id) return;
      final grew = page.messages.length != _messages.length;
      setState(() {
        _messages = page.messages;
        _pending = page.pending;
        _loadingMessages = false;
        _messagesError = null;
      });
      if (initial && _focusMessageId.isNotEmpty) {
        _focusMessage(_focusMessageId);
      } else if (initial || page.pending || grew) {
        _toBottom();
      }
      if (page.pending) {
        _schedulePoll();
      } else {
        _poll?.cancel();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMessages = false;
        if (initial && _messages.isEmpty) _messagesError = '$error';
      });
    }
  }

  void _schedulePoll() {
    if (_poll?.isActive ?? false) return;
    _poll = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted || _room == null) return;
      _refreshMessages();
    });
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 280),
        curve: kAppCurve,
      );
    });
  }

  void _focusMessage(String id) {
    _focusMessageId = '';
    final index = _messages.indexWhere((message) => message.id == id);
    if (index < 0) return;
    _highlightTimer?.cancel();
    setState(() => _highlightId = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final ratio = _messages.length <= 1
          ? 0.0
          : index / (_messages.length - 1);
      _scroll.animateTo(
        (_scroll.position.maxScrollExtent * ratio)
            .clamp(0.0, _scroll.position.maxScrollExtent)
            .toDouble(),
        duration: const Duration(milliseconds: 320),
        curve: kAppCurve,
      );
    });
    _highlightTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _highlightId = '');
    });
  }

  Future<void> _send() async {
    final room = _room;
    final text = _input.text.trim();
    if (room == null || text.isEmpty || _sending) return;
    if (_pending) {
      _snack('上一条还在回复');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    _input.clear();
    try {
      final page = await ref
          .read(apiClientProvider)
          .sendRoomMessage(room.id, text);
      if (!mounted) return;
      setState(() {
        _messages = page.messages;
        _pending = page.pending;
      });
      _toBottom();
      if (page.pending) _schedulePoll();
    } catch (error) {
      if (!mounted) return;
      _input.text = text;
      _snack('$error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _mention(String name) {
    final text = _input.text;
    final prefix = text.isEmpty || text.endsWith(' ') ? '' : ' ';
    _input.text = '$text$prefix@$name ';
    AppHaptics.selection();
  }

  Future<void> _pickMention() async {
    final room = _room;
    if (room == null || room.members.isEmpty) return;
    AppHaptics.selection();
    final name = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _MentionSheet(members: room.members),
    );
    if (name == null || !mounted) return;
    _mention(name);
  }

  Future<void> _deleteRoom(RoomInfo room) async {
    AppHaptics.medium();
    final palette = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除房间'),
        content: Text(
          '房间里的对话会一起删除，成员 Agent 不受影响。',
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
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(apiClientProvider).deleteRoom(room.id);
      if (!mounted) return;
      setState(
        () => _rooms = _rooms.where((item) => item.id != room.id).toList(),
      );
      _snack('房间已删除');
    } catch (error) {
      if (!mounted) return;
      _snack('$error');
    }
  }

  Future<void> _openRoomSettings() async {
    final room = _room;
    if (room == null) return;
    AppHaptics.selection();
    final updated = await showModalBottomSheet<RoomInfo>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _RoomSettingsSheet(room: room, bots: _bots),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _room = updated;
      _rooms = [
        for (final item in _rooms) item.id == updated.id ? updated : item,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final room = _room;
    return PopScope(
      canPop: room == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _room != null) _leaveRoom();
      },
      child: Scaffold(
        backgroundColor: palette.bg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              PageNav(
                title: room == null ? '房间' : room.name,
                subtitle: room == null
                    ? '让几个 Agent 接力干活'
                    : '${room.modeLabel} · ${room.members.length} 个 Agent',
                onBack: room == null
                    ? () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        context.pop();
                      }
                    : _leaveRoom,
                trailing: room == null
                    ? IconButton(
                        onPressed: _loading ? null : _createRoom,
                        icon: Icon(AppIcons.add, size: 22, color: palette.text),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SoftChip(
                            label: room.modeLabel,
                            icon: AppIcons.groups,
                          ),
                          const SizedBox(width: 2),
                          IconButton(
                            onPressed: _openRoomSettings,
                            icon: Icon(
                              AppIcons.settings,
                              size: 20,
                              color: palette.text,
                            ),
                          ),
                        ],
                      ),
              ),
              Expanded(
                child: room == null
                    ? _buildList(context, palette)
                    : _buildRoom(context, palette, room),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context, StarPalette palette) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.cloudOff, size: 30, color: palette.faint),
              const SizedBox(height: 12),
              Text(
                '房间加载失败',
                style: context.textTheme.bodyMedium?.copyWith(
                  color: palette.muted,
                ),
              ),
              const SizedBox(height: 14),
              SoftChip(label: '重试', icon: AppIcons.refresh, onTap: _load),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: palette.lime,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
        children: [
          _Hero(
            eyebrow: 'ROOMS',
            title: '把几个 Agent 拉进一个群',
            subtitle: '每说一句，由 @ 的成员或发言最少的成员回复；它能看到群里最近的对话。',
          ),
          const SizedBox(height: 18),
          if (_rooms.isEmpty)
            _RoomsEmpty(onCreate: _createRoom)
          else ...[
            for (final room in _rooms)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _RoomCard(
                  room: room,
                  onTap: () => _openRoom(room),
                  onLongPress: () => _deleteRoom(room),
                ),
              ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                '长按房间可删除',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRoom(BuildContext context, StarPalette palette, RoomInfo room) {
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            children: [
              for (final member in room.members)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.fromLTRB(8, 5, 11, 5),
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PetFace(
                        visual: resolvePet(
                          member.avatar,
                          emoji: member.emoji,
                          name: member.name,
                        ),
                        size: 17,
                        animate: false,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        member.name,
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.text,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _loadingMessages
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : _messagesError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '消息加载失败',
                        style: context.textTheme.bodySmall?.copyWith(
                          color: palette.muted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SoftChip(
                        label: '重试',
                        icon: AppIcons.refresh,
                        onTap: () => _refreshMessages(initial: true),
                      ),
                    ],
                  ),
                )
              : _messages.isEmpty
              ? _RoomEmpty(members: room.members, onMention: _mention)
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) => _RoomMessageTile(
                    message: _messages[index],
                    previous: index > 0 ? _messages[index - 1] : null,
                    roundtable: room.mode == 'roundtable',
                    highlighted: _messages[index].id == _highlightId,
                  ),
                ),
        ),
        _RoomComposer(
          controller: _input,
          pending: _pending,
          sending: _sending,
          onSend: _send,
          onMention: _pickMention,
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
  });

  final String eyebrow;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: palette.lime,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Text(
              eyebrow,
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.lime,
                letterSpacing: 1.6,
                fontSize: 9,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Text(
          title,
          style: context.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          style: context.textTheme.bodySmall?.copyWith(
            color: palette.muted,
            height: 1.55,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _RoomsEmpty extends StatelessWidget {
  const _RoomsEmpty({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusLg),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        children: [
          const IconBadge(icon: AppIcons.forum, size: 44, iconSize: 20),
          const SizedBox(height: 13),
          Text(
            '还没有房间',
            style: context.textTheme.titleMedium?.copyWith(fontSize: 15.5),
          ),
          const SizedBox(height: 5),
          Text(
            '把研究、执行、写作几个 Agent 拉进同一个群，让它们接力干活。',
            textAlign: TextAlign.center,
            style: context.textTheme.bodySmall?.copyWith(
              color: palette.muted,
              height: 1.55,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onCreate,
            style: FilledButton.styleFrom(
              backgroundColor: palette.limeFill,
              foregroundColor: palette.onLimeFill,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              textStyle: context.textTheme.labelLarge?.copyWith(fontSize: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(kRadiusMd),
              ),
            ),
            icon: const Icon(AppIcons.add, size: 17),
            label: const Text('创建房间'),
          ),
        ],
      ),
    );
  }
}

class _RoomAvatar extends StatelessWidget {
  const _RoomAvatar({required this.room});

  final RoomInfo room;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final members = room.members.take(4).toList();
    return Container(
      width: 42,
      height: 42,
      padding: EdgeInsets.all(members.isEmpty ? 0 : 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: members.isEmpty
          ? Icon(roomIconFor(room.emoji), size: 19, color: palette.muted)
          : members.length == 1
          ? PetFace(
              visual: resolvePet(
                members.first.avatar,
                emoji: members.first.emoji,
                name: members.first.name,
              ),
              size: 30,
              animate: false,
            )
          : members.length == 2
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final member in members)
                  PetFace(
                    visual: resolvePet(
                      member.avatar,
                      emoji: member.emoji,
                      name: member.name,
                    ),
                    size: 16,
                    animate: false,
                  ),
              ],
            )
          : Wrap(
              spacing: 1,
              runSpacing: 1,
              children: [
                for (final member in members)
                  PetFace(
                    visual: resolvePet(
                      member.avatar,
                      emoji: member.emoji,
                      name: member.name,
                    ),
                    size: 14,
                    animate: false,
                  ),
              ],
            ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({
    required this.room,
    required this.onTap,
    required this.onLongPress,
  });

  final RoomInfo room;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      onLongPress: onLongPress,
      scale: 0.985,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 12, 8, 12),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(kRadiusLg),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            _RoomAvatar(room: room),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    room.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '${room.members.length} 个 Agent · ${room.modeLabel}',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.faint,
                          fontSize: 10,
                        ),
                      ),
                      if (room.memoryCount > 0) ...[
                        const SizedBox(width: 8),
                        Icon(
                          AppIcons.psychologyAlt,
                          size: 11,
                          color: palette.faint,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '${room.memoryCount} 条记忆',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if ((room.lastMessage ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      room.lastMessage!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.muted,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 18, color: palette.faint),
          ],
        ),
      ),
    );
  }
}

class _RoomMessageTile extends StatelessWidget {
  const _RoomMessageTile({
    required this.message,
    this.previous,
    this.roundtable = false,
    this.highlighted = false,
  });

  final RoomMessage message;
  final RoomMessage? previous;
  final bool roundtable;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (message.isUser) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 320),
        curve: kAppCurve,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: highlighted
              ? palette.limeSoft.withValues(alpha: 0.55)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.78,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
              decoration: BoxDecoration(
                color: palette.userBubble,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(kRadiusMd),
                  topRight: Radius.circular(kRadiusMd),
                  bottomLeft: Radius.circular(kRadiusMd),
                  bottomRight: Radius.circular(4),
                ),
                border: Border.all(color: palette.border),
              ),
              child: SelectableText(
                message.text,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: palette.userText,
                  fontSize: 14.5,
                  height: 1.55,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final pending = message.pending;
    final handoff =
        roundtable &&
        previous != null &&
        !previous!.isUser &&
        previous!.botId != message.botId;
    final tile = AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: kAppCurve,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: highlighted
            ? palette.limeSoft.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.surfaceHigh,
              shape: BoxShape.circle,
              border: Border.all(color: palette.border),
            ),
            child: PetFace(
              visual: resolvePet(
                message.botAvatar,
                emoji: message.botEmoji,
                name: message.botName,
              ),
              size: 20,
              animate: false,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.botName.isEmpty ? 'Agent' : message.botName,
                  style: context.textTheme.labelSmall?.copyWith(
                    color: palette.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(kRadiusXs),
                      topRight: Radius.circular(kRadiusLg),
                      bottomLeft: Radius.circular(kRadiusLg),
                      bottomRight: Radius.circular(kRadiusLg),
                    ),
                    border: Border.all(color: palette.border),
                  ),
                  child: pending
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: TypingDots(color: palette.lime),
                        )
                      : SelectableText(
                          message.text,
                          style: context.textTheme.bodyMedium?.copyWith(
                            fontSize: 14.5,
                            height: 1.6,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!handoff) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HandoffStrip(
          name: message.botName.isEmpty ? 'Agent' : message.botName,
        ),
        tile,
      ],
    );
  }
}

class _HandoffStrip extends StatelessWidget {
  const _HandoffStrip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(left: 37, bottom: 7),
      child: Row(
        children: [
          Icon(AppIcons.altRoute, size: 12, color: palette.lime),
          const SizedBox(width: 5),
          Text(
            '$name 接过话头',
            style: context.textTheme.labelSmall?.copyWith(
              color: palette.muted,
              fontSize: 10.5,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 0.6, color: palette.border)),
        ],
      ),
    );
  }
}

class _RoomEmpty extends StatelessWidget {
  const _RoomEmpty({required this.members, required this.onMention});

  final List<RoomMember> members;
  final ValueChanged<String> onMention;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconBadge(icon: AppIcons.forum, size: 44, iconSize: 20),
            const SizedBox(height: 14),
            Text(
              '开始一场群聊',
              style: context.textTheme.titleMedium?.copyWith(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '说点什么，或 @ 成员 指定谁来回复。',
              textAlign: TextAlign.center,
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.muted,
                height: 1.6,
                fontSize: 12,
              ),
            ),
            if (members.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final member in members)
                    SoftChip(
                      label: '@${member.name}',
                      onTap: () => onMention(member.name),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RoomComposer extends StatefulWidget {
  const _RoomComposer({
    required this.controller,
    required this.pending,
    required this.sending,
    required this.onSend,
    required this.onMention,
  });

  final TextEditingController controller;
  final bool pending;
  final bool sending;
  final VoidCallback onSend;
  final VoidCallback onMention;

  @override
  State<_RoomComposer> createState() => _RoomComposerState();
}

class _RoomComposerState extends State<_RoomComposer> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  void _onFocusChange() => setState(() {});

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final focused = _focus.hasFocus;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.bg.withValues(alpha: 0), palette.bg],
          stops: const [0, 0.24],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 20, 14, 8),
          child: Column(
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: widget.controller,
                builder: (context, value, child) {
                  final ready =
                      value.text.trim().isNotEmpty &&
                      !widget.sending &&
                      !widget.pending;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: kAppCurve,
                    padding: const EdgeInsets.fromLTRB(15, 2, 7, 7),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(kRadiusLg),
                      border: Border.all(
                        color: focused
                            ? palette.lime.withValues(alpha: 0.38)
                            : palette.border,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: focused
                              ? palette.lime.withValues(alpha: 0.07)
                              : palette.cardShadow,
                          blurRadius: focused ? 24 : 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        TapScale(
                          onTap: widget.onMention,
                          haptic: false,
                          scale: 0.9,
                          child: SizedBox(
                            width: 30,
                            height: 34,
                            child: Center(
                              child: Text(
                                '@',
                                style: context.textTheme.titleMedium?.copyWith(
                                  color: palette.muted,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Expanded(
                          child: TextField(
                            controller: widget.controller,
                            focusNode: _focus,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => widget.onSend(),
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(2000),
                            ],
                            style: context.textTheme.bodyMedium?.copyWith(
                              fontSize: 15,
                            ),
                            decoration: InputDecoration(
                              hintText: widget.pending
                                  ? '上一条还在回复…'
                                  : '发消息，@成员 可指定回复',
                              hintStyle: context.textTheme.bodyMedium?.copyWith(
                                color: palette.faint,
                                fontSize: 14,
                              ),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 11,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        TapScale(
                          onTap: ready ? widget.onSend : null,
                          scale: 0.9,
                          haptic: false,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: kAppCurve,
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: ready
                                  ? palette.limeFill
                                  : palette.surfaceHigh,
                              shape: BoxShape.circle,
                              boxShadow: ready
                                  ? [
                                      BoxShadow(
                                        color: palette.limeFill.withValues(
                                          alpha: 0.25,
                                        ),
                                        blurRadius: 14,
                                        offset: const Offset(0, 3),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: widget.sending
                                ? Padding(
                                    padding: const EdgeInsets.all(9),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: palette.onLimeFill,
                                    ),
                                  )
                                : Icon(
                                    AppIcons.arrowUp,
                                    size: 19,
                                    color: ready
                                        ? palette.onLimeFill
                                        : palette.faint,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 5),
              Text(
                widget.pending ? '成员正在回复…' : 'AI 可能会出错，请核实关键信息',
                style: context.textTheme.labelSmall?.copyWith(
                  color: widget.pending ? palette.lime : palette.faint,
                  fontSize: 9.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MentionSheet extends StatelessWidget {
  const _MentionSheet({required this.members});

  final List<RoomMember> members;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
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
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
              child: Row(
                children: [
                  Icon(AppIcons.groups, size: 17, color: palette.lime),
                  const SizedBox(width: 9),
                  Text(
                    '让谁回复',
                    style: context.textTheme.titleMedium?.copyWith(
                      fontSize: 15.5,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '指定后默认由它发言',
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.faint,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            for (final member in members)
              TapScale(
                onTap: () {
                  AppHaptics.selection();
                  Navigator.of(context).pop(member.name);
                },
                haptic: false,
                scale: 0.99,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      PetFace(
                        visual: resolvePet(
                          member.avatar,
                          emoji: member.emoji,
                          name: member.name,
                        ),
                        size: 24,
                        animate: false,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          member.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodyMedium?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Icon(AppIcons.add, size: 16, color: palette.faint),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}

class _RoomSettingsSheet extends ConsumerStatefulWidget {
  const _RoomSettingsSheet({required this.room, required this.bots});

  final RoomInfo room;
  final List<BotInfo> bots;

  @override
  ConsumerState<_RoomSettingsSheet> createState() => _RoomSettingsSheetState();
}

class _RoomSettingsSheetState extends ConsumerState<_RoomSettingsSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _memoryInput = TextEditingController();
  final Set<String> _members = {};
  List<MemoryNote> _notes = const [];
  String _emoji = '👥';
  String _mode = 'single';
  bool _saving = false;
  bool _memoryLoading = true;
  bool _memoryBusy = false;
  String _notice = '';
  String _memoryNotice = '';

  @override
  void initState() {
    super.initState();
    _name.text = widget.room.name;
    _emoji = widget.room.emoji;
    _mode = widget.room.mode;
    _members.addAll(widget.room.memberIds);
    _loadMemory();
  }

  @override
  void dispose() {
    _name.dispose();
    _memoryInput.dispose();
    super.dispose();
  }

  Future<void> _loadMemory() async {
    try {
      final notes = await ref
          .read(apiClientProvider)
          .roomMemory(widget.room.id);
      if (!mounted) return;
      setState(() {
        _notes = notes;
        _memoryLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _memoryLoading = false;
        _memoryNotice = '记忆加载失败：$error';
      });
    }
  }

  Future<void> _addMemory() async {
    final text = _memoryInput.text.trim();
    if (text.isEmpty || _memoryBusy) return;
    setState(() {
      _memoryBusy = true;
      _memoryNotice = '';
    });
    try {
      final note = await ref
          .read(apiClientProvider)
          .addRoomMemory(widget.room.id, text);
      if (!mounted) return;
      AppHaptics.selection();
      _memoryInput.clear();
      setState(() {
        _notes = [note, ..._notes];
        _memoryBusy = false;
        _memoryNotice = '已记住';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _memoryBusy = false;
        _memoryNotice = '$error';
      });
    }
  }

  Future<void> _deleteMemory(MemoryNote note) async {
    if (_memoryBusy) return;
    setState(() {
      _memoryBusy = true;
      _memoryNotice = '';
    });
    try {
      await ref
          .read(apiClientProvider)
          .deleteRoomMemory(widget.room.id, note.id);
      if (!mounted) return;
      setState(() {
        _notes = _notes.where((item) => item.id != note.id).toList();
        _memoryBusy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _memoryBusy = false;
        _memoryNotice = '$error';
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _notice = '给房间起个名字');
      return;
    }
    if (_members.isEmpty) {
      setState(() => _notice = '至少留一个成员');
      return;
    }
    setState(() {
      _notice = '';
      _saving = true;
    });
    try {
      final room = await ref
          .read(apiClientProvider)
          .updateRoom(
            widget.room.id,
            name: name,
            emoji: _emoji,
            memberIds: _members.toList(),
            mode: _mode,
          );
      if (!mounted) return;
      AppHaptics.medium();
      Navigator.of(context).pop(room);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _notice = '$error';
        _saving = false;
      });
    }
  }

  void _toggleMember(String id) {
    AppHaptics.selection();
    setState(() {
      _notice = '';
      if (!_members.add(id)) _members.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final screen = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        constraints: BoxConstraints(maxHeight: screen * 0.9),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(kRadiusXl),
          ),
          border: Border.all(color: palette.border),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              const SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
                child: Row(
                  children: [
                    Text(
                      '房间设置',
                      style: context.textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                      ),
                    ),
                    const Spacer(),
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
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label(context, '房间名'),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        decoration: BoxDecoration(
                          color: palette.surfaceHigh,
                          borderRadius: BorderRadius.circular(kRadiusMd),
                          border: Border.all(color: palette.border),
                        ),
                        child: TextField(
                          controller: _name,
                          maxLength: 20,
                          onChanged: (_) => setState(() => _notice = ''),
                          style: context.textTheme.bodyMedium,
                          decoration: InputDecoration(
                            hintText: '例如：选题会',
                            hintStyle: context.textTheme.bodyMedium?.copyWith(
                              color: palette.faint,
                            ),
                            border: InputBorder.none,
                            counterText: '',
                          ),
                        ),
                      ),
                      _label(context, '图标'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final emoji in kRoomIcons)
                            TapScale(
                              onTap: () {
                                AppHaptics.selection();
                                setState(() => _emoji = emoji);
                              },
                              scale: 0.92,
                              child: AnimatedContainer(
                                duration: kAppDuration,
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _emoji == emoji
                                      ? palette.limeSoft
                                      : palette.surfaceHigh,
                                  borderRadius: BorderRadius.circular(
                                    kRadiusXs,
                                  ),
                                  border: Border.all(
                                    color: _emoji == emoji
                                        ? palette.lime.withValues(alpha: 0.55)
                                        : palette.border,
                                  ),
                                ),
                                child: Icon(
                                  roomIconFor(emoji),
                                  size: 19,
                                  color: _emoji == emoji
                                      ? palette.lime
                                      : palette.muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                      _label(context, '回复方式'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SoftChip(
                            label: '单聊 · @ 或轮转',
                            selected: _mode == 'single',
                            onTap: () {
                              AppHaptics.selection();
                              setState(() => _mode = 'single');
                            },
                          ),
                          SoftChip(
                            label: '圆桌 · 全体依次发言',
                            selected: _mode == 'roundtable',
                            onTap: () {
                              AppHaptics.selection();
                              setState(() => _mode = 'roundtable');
                            },
                          ),
                        ],
                      ),
                      _label(context, '成员'),
                      if (widget.bots.isEmpty)
                        Text(
                          '没有可选的 Agent',
                          style: context.textTheme.bodySmall?.copyWith(
                            color: palette.faint,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final bot in widget.bots)
                              TapScale(
                                onTap: () => _toggleMember(bot.id),
                                scale: 0.95,
                                child: AnimatedContainer(
                                  duration: kAppDuration,
                                  padding: const EdgeInsets.fromLTRB(
                                    10,
                                    7,
                                    12,
                                    7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _members.contains(bot.id)
                                        ? palette.limeSoft
                                        : palette.surfaceHigh,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: _members.contains(bot.id)
                                          ? palette.lime.withValues(alpha: 0.5)
                                          : palette.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      PetFace(
                                        visual: resolvePet(
                                          bot.avatar,
                                          emoji: bot.emoji,
                                          name: bot.name,
                                        ),
                                        size: 17,
                                        animate: false,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        bot.name,
                                        style: context.textTheme.labelSmall
                                            ?.copyWith(
                                              color: _members.contains(bot.id)
                                                  ? palette.text
                                                  : palette.muted,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      _label(context, '共享记忆'),
                      Text(
                        '每次回复时带进上下文，所有成员共享。',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.faint,
                          fontSize: 10.5,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 9),
                      Container(
                        padding: const EdgeInsets.fromLTRB(13, 2, 6, 2),
                        decoration: BoxDecoration(
                          color: palette.surfaceHigh,
                          borderRadius: BorderRadius.circular(kRadiusMd),
                          border: Border.all(color: palette.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _memoryInput,
                                maxLength: 140,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _addMemory(),
                                onChanged: (_) {
                                  if (_memoryNotice.isNotEmpty) {
                                    setState(() => _memoryNotice = '');
                                  }
                                },
                                style: context.textTheme.bodyMedium?.copyWith(
                                  fontSize: 13.5,
                                ),
                                decoration: InputDecoration(
                                  hintText: '例如：先给结论再展开',
                                  hintStyle: context.textTheme.bodyMedium
                                      ?.copyWith(
                                        color: palette.faint,
                                        fontSize: 13,
                                      ),
                                  border: InputBorder.none,
                                  counterText: '',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 11,
                                  ),
                                ),
                              ),
                            ),
                            TapScale(
                              onTap: _memoryBusy ? null : _addMemory,
                              scale: 0.9,
                              haptic: false,
                              child: Container(
                                width: 30,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: palette.limeFill,
                                  shape: BoxShape.circle,
                                ),
                                child: _memoryBusy
                                    ? SizedBox(
                                        width: 13,
                                        height: 13,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                          color: palette.onLimeFill,
                                        ),
                                      )
                                    : Icon(
                                        AppIcons.add,
                                        size: 17,
                                        color: palette.onLimeFill,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                      if (_memoryNotice.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 7, left: 2),
                          child: Text(
                            _memoryNotice,
                            style: context.textTheme.labelSmall?.copyWith(
                              color: palette.muted,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      if (_memoryLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      else if (_notes.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.surfaceHigh,
                            borderRadius: BorderRadius.circular(kRadiusMd),
                            border: Border.all(color: palette.border),
                          ),
                          child: Text(
                            '还没有共享记忆',
                            style: context.textTheme.labelSmall?.copyWith(
                              color: palette.faint,
                              fontSize: 10.5,
                            ),
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            color: palette.surfaceHigh,
                            borderRadius: BorderRadius.circular(kRadiusMd),
                            border: Border.all(color: palette.border),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < _notes.length; i++) ...[
                                if (i > 0)
                                  Container(
                                    height: 0.6,
                                    margin: const EdgeInsets.only(left: 12),
                                    color: palette.border,
                                  ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    9,
                                    4,
                                    9,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Icon(
                                          AppIcons.psychologyAlt,
                                          size: 13,
                                          color: palette.lime,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _notes[i].text,
                                          style: context.textTheme.bodySmall
                                              ?.copyWith(
                                                fontSize: 12,
                                                height: 1.5,
                                              ),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: _memoryBusy
                                            ? null
                                            : () => _deleteMemory(_notes[i]),
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 30,
                                          minHeight: 30,
                                        ),
                                        icon: Icon(
                                          AppIcons.close,
                                          size: 15,
                                          color: palette.faint,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: 22),
                      if (_notice.isNotEmpty) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _notice,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: palette.muted,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.limeFill,
                            foregroundColor: palette.onLimeFill,
                            disabledBackgroundColor: palette.surfaceHigh,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(kRadiusMd),
                            ),
                          ),
                          child: _saving
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.onLimeFill,
                                  ),
                                )
                              : Text(
                                  '保存',
                                  style: context.textTheme.labelLarge?.copyWith(
                                    color: palette.onLimeFill,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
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

class _CreateRoomSheet extends ConsumerStatefulWidget {
  const _CreateRoomSheet({required this.bots});

  final List<BotInfo> bots;

  @override
  ConsumerState<_CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends ConsumerState<_CreateRoomSheet> {
  final TextEditingController _name = TextEditingController();
  final Set<String> _members = {};
  String _emoji = '👥';
  String _mode = 'single';
  bool _busy = false;
  String _notice = '';

  @override
  void initState() {
    super.initState();
    for (final bot in widget.bots.take(2)) {
      _members.add(bot.id);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _showMessage(String text) {
    setState(() => _notice = text);
  }

  Future<void> _create() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    if (name.isEmpty) {
      _showMessage('给房间起个名字');
      return;
    }
    if (_members.isEmpty) {
      _showMessage('至少选一个成员');
      return;
    }
    setState(() {
      _notice = '';
      _busy = true;
    });
    try {
      final room = await ref
          .read(apiClientProvider)
          .createRoom(
            name: name,
            emoji: _emoji,
            memberIds: _members.toList(),
            mode: _mode,
          );
      if (!mounted) return;
      AppHaptics.medium();
      Navigator.of(context).pop(room);
    } catch (error) {
      if (!mounted) return;
      _showMessage('$error');
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final screen = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        constraints: BoxConstraints(maxHeight: screen * 0.9),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(kRadiusXl),
          ),
          border: Border.all(color: palette.border),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              const SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
                child: Row(
                  children: [
                    Text(
                      '创建房间',
                      style: context.textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                      ),
                    ),
                    const Spacer(),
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
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label(context, '房间名'),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13),
                        decoration: BoxDecoration(
                          color: palette.surfaceHigh,
                          borderRadius: BorderRadius.circular(kRadiusMd),
                          border: Border.all(color: palette.border),
                        ),
                        child: TextField(
                          controller: _name,
                          maxLength: 20,
                          onChanged: (_) => setState(() => _notice = ''),
                          style: context.textTheme.bodyMedium,
                          decoration: InputDecoration(
                            hintText: '例如：选题会',
                            hintStyle: context.textTheme.bodyMedium?.copyWith(
                              color: palette.faint,
                            ),
                            border: InputBorder.none,
                            counterText: '',
                          ),
                        ),
                      ),
                      _label(context, '图标'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final emoji in kRoomIcons)
                            TapScale(
                              onTap: () {
                                AppHaptics.selection();
                                setState(() => _emoji = emoji);
                              },
                              scale: 0.92,
                              child: AnimatedContainer(
                                duration: kAppDuration,
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _emoji == emoji
                                      ? palette.limeSoft
                                      : palette.surfaceHigh,
                                  borderRadius: BorderRadius.circular(
                                    kRadiusXs,
                                  ),
                                  border: Border.all(
                                    color: _emoji == emoji
                                        ? palette.lime.withValues(alpha: 0.55)
                                        : palette.border,
                                  ),
                                ),
                                child: Icon(
                                  roomIconFor(emoji),
                                  size: 19,
                                  color: _emoji == emoji
                                      ? palette.lime
                                      : palette.muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                      _label(context, '回复方式'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SoftChip(
                            label: '单聊 · @ 或轮转',
                            selected: _mode == 'single',
                            onTap: () {
                              AppHaptics.selection();
                              setState(() => _mode = 'single');
                            },
                          ),
                          SoftChip(
                            label: '圆桌 · 全体依次发言',
                            selected: _mode == 'roundtable',
                            onTap: () {
                              AppHaptics.selection();
                              setState(() => _mode = 'roundtable');
                            },
                          ),
                        ],
                      ),
                      _label(context, '成员'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final bot in widget.bots)
                            TapScale(
                              onTap: () {
                                AppHaptics.selection();
                                setState(() {
                                  _notice = '';
                                  if (!_members.add(bot.id)) {
                                    _members.remove(bot.id);
                                  }
                                });
                              },
                              scale: 0.95,
                              child: AnimatedContainer(
                                duration: kAppDuration,
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  7,
                                  12,
                                  7,
                                ),
                                decoration: BoxDecoration(
                                  color: _members.contains(bot.id)
                                      ? palette.limeSoft
                                      : palette.surfaceHigh,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: _members.contains(bot.id)
                                        ? palette.lime.withValues(alpha: 0.5)
                                        : palette.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    PetFace(
                                      visual: resolvePet(
                                        bot.avatar,
                                        emoji: bot.emoji,
                                        name: bot.name,
                                      ),
                                      size: 17,
                                      animate: false,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      bot.name,
                                      style: context.textTheme.labelSmall
                                          ?.copyWith(
                                            color: _members.contains(bot.id)
                                                ? palette.text
                                                : palette.muted,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      if (_notice.isNotEmpty) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _notice,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: palette.muted,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton(
                          onPressed: _busy ? null : _create,
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.limeFill,
                            foregroundColor: palette.onLimeFill,
                            disabledBackgroundColor: palette.surfaceHigh,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(kRadiusMd),
                            ),
                          ),
                          child: _busy
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.onLimeFill,
                                  ),
                                )
                              : Text(
                                  '创建房间',
                                  style: context.textTheme.labelLarge?.copyWith(
                                    color: palette.onLimeFill,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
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
