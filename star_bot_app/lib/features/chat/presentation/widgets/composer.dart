import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/config/config_store.dart';
import '../../../../core/network/api_models.dart';
import '../../../../core/providers.dart';
import '../../../../design/widgets/app_toast.dart';
import '../../../../theme/app_theme.dart';
import '../../../../theme/data_palette.dart';
import '../../domain/chat_models.dart';
import '../chat_providers.dart';
import 'common.dart';
import 'effort_slider.dart';
import 'image_viewer.dart';

import 'package:star_bot_app/core/haptics.dart';

const int kMaxAttachments = 6;
const int kMaxAttachmentBytes = 20 * 1024 * 1024;

class Composer extends ConsumerStatefulWidget {
  const Composer({
    super.key,
    required this.onSend,
    this.hint = '问问 Star Bot…',
    this.panelController,
    this.onPanelHeight,
  });

  final Future<bool> Function(String text) onSend;
  final String hint;
  final ComposerPanelController? panelController;

  /// Reports the open panel's height so the message list can make room for it.
  final ValueChanged<double>? onPanelHeight;

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

enum PanelRequest { none, effort, insert }

/// Lets the page open the composer panel from outside, e.g. the nav-bar title.
class ComposerPanelController extends ChangeNotifier {
  PanelRequest _request = PanelRequest.none;
  String _pendingText = '';

  void openEffort() {
    _request = PanelRequest.effort;
    notifyListeners();
  }

  /// Inserts text at the caret (used by quote and quick prompts).
  void insertText(String text) {
    _pendingText = text;
    _request = PanelRequest.insert;
    notifyListeners();
  }

  PanelRequest consumeRequest() {
    final request = _request;
    _request = PanelRequest.none;
    return request;
  }

  String consumeText() {
    final text = _pendingText;
    _pendingText = '';
    return text;
  }
}

enum _PanelMode { none, attachments, effort }

class _ComposerState extends ConsumerState<Composer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ImagePicker _picker = ImagePicker();
  final GlobalKey _panelKey = GlobalKey();
  final GlobalKey _contextKey = GlobalKey();
  bool _focused = false;
  bool _sending = false;
  bool _contextExpanded = false;
  _ContextSegment? _contextSegment;
  int? _lastContextTokens;
  bool _lastContextShown = false;
  _PanelMode _mode = _PanelMode.none;
  Timer? _draftTimer;
  String _draftSession = '';

  ConfigStore get _store => ref.read(configStoreProvider);

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (!mounted) return;
      final hadPanel = _mode != _PanelMode.none;
      setState(() {
        _focused = _focusNode.hasFocus;
        if (_focused) _mode = _PanelMode.none;
      });
      if (hadPanel) _reportPanelHeight();
    });
    _controller.addListener(() {
      if (!mounted) return;
      setState(() {});
      _scheduleDraftSave();
    });
    widget.panelController?.addListener(_onPanelRequested);
    _draftSession = ref.read(chatControllerProvider).current?.id ?? '';
    if (_draftSession.isNotEmpty) {
      unawaited(_restoreDraft(_draftSession));
    }
  }

  void _scheduleDraftSave() {
    final session = _draftSession;
    if (session.isEmpty) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 550), () {
      unawaited(_store.saveDraft(session, _controller.text));
    });
  }

  Future<void> _restoreDraft(String session) async {
    final text = await _store.loadDraft(session);
    if (!mounted || _draftSession != session) return;
    if (text.isEmpty || _controller.text.isNotEmpty) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onSessionChanged(String? previous, String? next) {
    final oldId = previous ?? '';
    final newId = next ?? '';
    if (oldId == newId) return;
    _draftTimer?.cancel();
    if (oldId.isNotEmpty) unawaited(_store.saveDraft(oldId, _controller.text));
    _draftSession = '';
    if (_contextSegment != null || _contextExpanded) {
      setState(() {
        _contextSegment = null;
        _contextExpanded = false;
      });
      _reportPanelHeight();
    }
    if (_controller.text.isNotEmpty) _controller.clear();
    _draftSession = newId;
    if (newId.isNotEmpty) unawaited(_restoreDraft(newId));
  }

  @override
  void dispose() {
    widget.panelController?.removeListener(_onPanelRequested);
    _draftTimer?.cancel();
    if (_draftSession.isNotEmpty) {
      unawaited(_store.saveDraft(_draftSession, _controller.text));
    }
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onPanelRequested() {
    if (!mounted) return;
    switch (widget.panelController?.consumeRequest() ?? PanelRequest.none) {
      case PanelRequest.effort:
        _openEffort();
      case PanelRequest.insert:
        _insertText(widget.panelController?.consumeText() ?? '');
      case PanelRequest.none:
        break;
    }
  }

  void _insertText(String text) {
    if (text.isEmpty) return;
    final selection = _controller.selection;
    final value = _controller.text;
    final at = selection.isValid ? selection.start : value.length;
    final before = value.substring(0, at);
    final after = value.substring(at);
    final lead = before.isEmpty || before.endsWith('\n\n') ? '' : '\n\n';
    final tail = after.isEmpty || after.startsWith('\n') ? '' : '\n\n';
    final inserted = '$before$lead$text$tail$after';
    setState(() {
      _mode = _PanelMode.none;
      _controller.value = TextEditingValue(
        text: inserted,
        selection: TextSelection.collapsed(
          offset: (before + lead + text).length,
        ),
      );
    });
    _reportPanelHeight();
    _focusNode.requestFocus();
    AppHaptics.selection();
  }

  void _reportPanelHeight() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      double height = 0;
      if (_mode != _PanelMode.none) {
        final box = _panelKey.currentContext?.findRenderObject();
        if (box is RenderBox && box.hasSize) height += box.size.height + 18;
      }
      final contextBox = _contextKey.currentContext?.findRenderObject();
      if (contextBox is RenderBox && contextBox.hasSize) {
        height += contextBox.size.height + 6;
      }
      widget.onPanelHeight?.call(height);
    });
  }

  bool get _hasInput => _controller.text.trim().isNotEmpty;

  Future<void> _send() async {
    if (_sending) return;
    final composer = ref.read(chatControllerProvider);
    if (!_hasInput &&
        composer.composerAttachments.isEmpty &&
        composer.references.isEmpty) {
      return;
    }
    final text = _controller.text;
    AppHaptics.medium();
    setState(() {
      _sending = true;
      _mode = _PanelMode.none;
      _contextSegment = null;
      _contextExpanded = false;
    });
    _reportPanelHeight();
    _controller.clear();
    final ok = await widget.onSend(text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _focusNode.requestFocus();
    } else if (_controller.text.isEmpty) {
      _controller
        ..text = text
        ..selection = TextSelection.collapsed(offset: text.length);
    }
  }

  Future<void> _stop() async {
    AppHaptics.heavy();
    await ref.read(chatControllerProvider.notifier).interrupt();
  }

  void _toggleAttachments() {
    final state = ref.read(chatControllerProvider);
    if (state.isRunning) {
      _showMessage('正在执行中，请稍候');
      return;
    }
    if (_mode != _PanelMode.attachments &&
        state.composerAttachments.length >= kMaxAttachments) {
      _showMessage('最多 $kMaxAttachments 个附件');
      return;
    }
    AppHaptics.selection();
    setState(() {
      _mode = _mode == _PanelMode.attachments
          ? _PanelMode.none
          : _PanelMode.attachments;
    });
    _reportPanelHeight();
    if (_mode == _PanelMode.attachments) _focusNode.unfocus();
  }

  void _openEffort() {
    AppHaptics.selection();
    _focusNode.unfocus();
    setState(() => _mode = _PanelMode.effort);
    _reportPanelHeight();
  }

  void _closePanel() {
    if (_mode == _PanelMode.none) return;
    setState(() => _mode = _PanelMode.none);
    _reportPanelHeight();
  }

  int get _remaining =>
      kMaxAttachments -
      ref.read(chatControllerProvider).composerAttachments.length;

  Future<void> _pickReferences() async {
    _closePanel();
    final state = ref.read(chatControllerProvider);
    final currentId = state.current?.id ?? '';
    final sessions = state.sessions
        .where((item) => item.id != currentId)
        .toList();
    if (sessions.isEmpty) {
      _showMessage('还没有其他会话可以引用');
      return;
    }
    final picked = await showModalBottomSheet<List<UiReference>>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _ReferenceSheet(
        sessions: sessions,
        selected: {for (final item in state.references) item.sessionId},
      ),
    );
    if (!mounted || picked == null) return;
    ref.read(chatControllerProvider.notifier).setReferences(picked);
    AppHaptics.light();
  }

  Future<void> _pickCamera() async {
    _closePanel();
    if (_remaining <= 0) {
      _showMessage('最多 $kMaxAttachments 个附件');
      return;
    }
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 88,
        maxWidth: 2400,
      );
      if (!mounted || file == null) return;
      final size = await File(file.path).length().catchError((_) => 0);
      if (size > kMaxAttachmentBytes) {
        _showMessage('图片超过 20MB，请重新拍摄');
        return;
      }
      ref.read(chatControllerProvider.notifier).addComposerAttachments([
        UiAttachment(
          id: '',
          name: file.name.isEmpty ? '照片.jpg' : file.name,
          size: size,
          mime: 'image/jpeg',
          kind: 'image',
          localPath: file.path,
        ),
      ]);
      AppHaptics.light();
    } catch (error) {
      if (!mounted) return;
      _showMessage('拍照失败：$error');
    }
  }

  Future<void> _pickImages(int count) async {
    _closePanel();
    try {
      final files = await _picker.pickMultiImage(
        imageQuality: 88,
        maxWidth: 2400,
      );
      if (!mounted || files.isEmpty) return;
      final picked = <UiAttachment>[];
      var skipped = 0;
      for (
        var index = 0;
        index < files.length && picked.length < count;
        index += 1
      ) {
        final file = files[index];
        final path = file.path;
        final size = await File(path).length().catchError((_) => 0);
        if (size > kMaxAttachmentBytes) {
          skipped += 1;
          continue;
        }
        picked.add(
          UiAttachment(
            id: '',
            name: file.name.isEmpty ? '图片 ${index + 1}.jpg' : file.name,
            size: size,
            mime: 'image/jpeg',
            kind: 'image',
            localPath: path,
          ),
        );
      }
      if (picked.isNotEmpty) {
        ref
            .read(chatControllerProvider.notifier)
            .addComposerAttachments(picked);
        AppHaptics.light();
      }
      if (skipped > 0) _showMessage('已跳过 $skipped 张超过 20MB 的图片');
    } catch (error) {
      if (!mounted) return;
      _showMessage('选择图片失败：$error');
    }
  }

  Future<void> _pickFiles(int count) async {
    _closePanel();
    try {
      final files = await FilePicker.pickFiles();
      if (!mounted || files.isEmpty) return;
      final picked = <UiAttachment>[];
      var skipped = 0;
      for (final file in files) {
        if (picked.length >= count) break;
        final path = file.path;
        if (path == null || path.isEmpty) continue;
        final size = file.lengthSync() ?? 0;
        if (size > kMaxAttachmentBytes) {
          skipped += 1;
          continue;
        }
        picked.add(
          UiAttachment(
            id: '',
            name: file.name,
            size: size,
            mime: _mimeForName(file.name),
            kind: _kindForName(file.name),
            localPath: path,
          ),
        );
      }
      if (picked.isNotEmpty) {
        ref
            .read(chatControllerProvider.notifier)
            .addComposerAttachments(picked);
        AppHaptics.light();
      }
      if (skipped > 0) _showMessage('已跳过 $skipped 个超过 20MB 的文件');
    } catch (error) {
      if (!mounted) return;
      _showMessage('选择文件失败：$error');
    }
  }

  String _kindForName(String name) {
    final ext = name.toLowerCase().split('.').last;
    if (const [
      'png',
      'jpg',
      'jpeg',
      'gif',
      'webp',
      'heic',
      'bmp',
    ].contains(ext)) {
      return 'image';
    }
    if (const [
      'txt',
      'md',
      'csv',
      'json',
      'yaml',
      'yml',
      'log',
      'html',
      'xml',
      'dart',
      'py',
      'js',
      'ts',
      'java',
      'kt',
      'go',
      'rs',
      'c',
      'cpp',
      'sh',
    ].contains(ext)) {
      return 'text';
    }
    return 'document';
  }

  String _mimeForName(String name) {
    final ext = name.toLowerCase().split('.').last;
    return switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'pdf' => 'application/pdf',
      'doc' => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls' => 'application/vnd.ms-excel',
      'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'ppt' => 'application/vnd.ms-powerpoint',
      'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'txt' || 'md' || 'csv' || 'json' => 'text/plain',
      _ => 'application/octet-stream',
    };
  }

  void _editQueued(String id) {
    final text = ref
        .read(chatControllerProvider.notifier)
        .takeQueuedForEdit(id);
    if (text.isEmpty) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focusNode.requestFocus();
    AppHaptics.selection();
  }

  void _showMessage(String text) {
    if (!mounted) return;
    AppToast.show(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(chatControllerProvider);
    ref.listen<String?>(
      chatControllerProvider.select((value) => value.current?.id),
      _onSessionChanged,
    );
    final attachments = state.composerAttachments;
    // The latest turn's prompt_tokens is the real context size; the character
    // estimate only covers text we can see.
    var lastAssistant = -1;
    for (var index = state.messages.length - 1; index >= 0; index -= 1) {
      if (state.messages[index].role == MessageRole.assistant) {
        lastAssistant = index;
        break;
      }
    }
    int? measuredOutput;
    if (lastAssistant >= 0) {
      final completion = state.messages[lastAssistant].completionTokens;
      if (completion != null && completion > 0) measuredOutput = completion;
    }
    int? measuredTokens;
    for (final message in state.messages.reversed) {
      final value = message.promptTokens;
      if (value != null && value > 0) {
        measuredTokens = value;
        break;
      }
    }
    var estimatedInput = 0;
    var estimatedOutput = 0;
    var conversationTokens = 0;
    var toolTokens = 0;
    var systemTokens = 0;
    for (var index = 0; index < state.messages.length; index += 1) {
      final message = state.messages[index];
      final estimate =
          estimateTokens(message.content) + estimateTokens(message.reasoning);
      if (index == lastAssistant) {
        estimatedOutput = estimate;
        continue;
      }
      estimatedInput += estimate;
      switch (message.role) {
        case MessageRole.tool:
          toolTokens += estimate;
          for (final step in message.toolSteps) {
            toolTokens +=
                estimateTokens(step.summary) + estimateTokens(step.detail);
          }
        case MessageRole.system:
          systemTokens += estimate;
        case MessageRole.user:
        case MessageRole.assistant:
          conversationTokens += estimate;
      }
    }
    final inputTokens = measuredTokens ?? estimatedInput;
    final outputTokens = measuredOutput ?? estimatedOutput;
    final measured = measuredTokens != null;
    if (measuredTokens != null) {
      // prompt_tokens also covers the system prompt and tool schemas; give the
      // remainder to 系统 so the four segments add up to the real input.
      final visible = conversationTokens + toolTokens + systemTokens;
      if (visible <= measuredTokens) {
        systemTokens += measuredTokens - visible;
      } else if (visible > 0) {
        final scale = measuredTokens / visible;
        conversationTokens = (conversationTokens * scale).round();
        toolTokens = (toolTokens * scale).round();
        systemTokens = measuredTokens - conversationTokens - toolTokens;
        if (systemTokens < 0) {
          toolTokens = math.max(0, toolTokens + systemTokens);
          systemTokens = 0;
        }
      }
    }
    final contextTokens = inputTokens + outputTokens;
    final showContext = contextTokens > 0 && !state.isRunning;
    if (contextTokens != _lastContextTokens ||
        showContext != _lastContextShown) {
      _lastContextTokens = contextTokens;
      _lastContextShown = showContext;
      _reportPanelHeight();
    }
    final canSend =
        (_hasInput || attachments.isNotEmpty || state.references.isNotEmpty) &&
        !state.isRunning &&
        !state.isWaiting &&
        !state.compacting &&
        state.connected;
    return PopScope(
      canPop: _mode == _PanelMode.none,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _mode != _PanelMode.none) _closePanel();
      },
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    duration: kAppDuration,
                    curve: kAppCurve,
                    alignment: Alignment.bottomCenter,
                    child: state.queued.isEmpty
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _QueueStrip(
                              items: state.queued,
                              onEdit: _editQueued,
                              onRemove: (id) => ref
                                  .read(chatControllerProvider.notifier)
                                  .removeQueued(id),
                              onClear: () => ref
                                  .read(chatControllerProvider.notifier)
                                  .clearQueue(),
                            ),
                          ),
                  ),
                  AnimatedSize(
                    duration: kAppDuration,
                    curve: kAppCurve,
                    alignment: Alignment.bottomCenter,
                    child: state.references.isEmpty
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: SizedBox(
                              height: 30,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: state.references.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 6),
                                itemBuilder: (context, index) {
                                  final reference = state.references[index];
                                  return _ReferenceChip(
                                    reference: reference,
                                    onRemove: () => ref
                                        .read(chatControllerProvider.notifier)
                                        .removeReference(reference.sessionId),
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
                  AnimatedSize(
                    duration: kAppDuration,
                    curve: kAppCurve,
                    alignment: Alignment.bottomCenter,
                    child: attachments.isEmpty
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SizedBox(
                              height: 76,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: attachments.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (context, index) =>
                                    _AttachmentChip(
                                      attachment: attachments[index],
                                      onTap:
                                          attachments[index].isImage &&
                                              attachments[index]
                                                  .localPath
                                                  .isNotEmpty
                                          ? () => showImageViewer(
                                              context,
                                              urls: [
                                                attachments[index].localPath,
                                              ],
                                            )
                                          : null,
                                      onRemove: () => ref
                                          .read(chatControllerProvider.notifier)
                                          .removeComposerAttachment(
                                            attachments[index].key,
                                          ),
                                    ),
                              ),
                            ),
                          ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: kAppCurve,
                    alignment: Alignment.bottomCenter,
                    child: showContext
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: _ContextStrip(
                              key: _contextKey,
                              conversation: conversationTokens,
                              tools: toolTokens,
                              system: systemTokens,
                              reserved: outputTokens,
                              measured: measured,
                              expanded: _contextExpanded,
                              selected: _contextSegment,
                              onToggle: () {
                                AppHaptics.selection();
                                setState(() {
                                  _contextExpanded = !_contextExpanded;
                                  if (_contextExpanded) {
                                    _contextSegment ??= _largestContextSegment(
                                      conversationTokens,
                                      toolTokens,
                                      systemTokens,
                                      outputTokens,
                                    );
                                  }
                                });
                                _reportPanelHeight();
                                Future.delayed(
                                  kAppDuration,
                                  _reportPanelHeight,
                                );
                              },
                              onSelect: (segment) {
                                AppHaptics.selection();
                                setState(() => _contextSegment = segment);
                                _reportPanelHeight();
                              },
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      AnimatedSize(
                        duration: const Duration(milliseconds: 180),
                        curve: kAppCurve,
                        alignment: Alignment.centerRight,
                        child: _mode != _PanelMode.none
                            ? Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: _PanelCloseButton(onTap: _closePanel),
                              )
                            : const SizedBox(height: 44),
                      ),
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: kAppCurve,
                          constraints: const BoxConstraints(minHeight: 44),
                          padding: EdgeInsets.only(
                            left: _mode != _PanelMode.none ? 16 : 8,
                            right: 8,
                          ),
                          decoration: BoxDecoration(
                            color: palette.surfaceHigh,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: _focused ? palette.faint : palette.border,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x12000000),
                                blurRadius: 16,
                                spreadRadius: -2,
                                offset: Offset(0, 4),
                              ),
                              BoxShadow(
                                color: Color(0x0A000000),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              AnimatedSize(
                                duration: const Duration(milliseconds: 180),
                                curve: kAppCurve,
                                alignment: Alignment.centerLeft,
                                child: _mode != _PanelMode.none
                                    ? const SizedBox(height: 44)
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _AttachButton(
                                            onTap: state.isRunning
                                                ? null
                                                : _toggleAttachments,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                      ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 11,
                                  ),
                                  child: TextField(
                                    controller: _controller,
                                    focusNode: _focusNode,
                                    minLines: 1,
                                    maxLines: 8,
                                    textInputAction: TextInputAction.newline,
                                    cursorColor: palette.text,
                                    inputFormatters: [
                                      LengthLimitingTextInputFormatter(200000),
                                    ],
                                    style: context.textTheme.bodyLarge
                                        ?.copyWith(fontSize: 16, height: 1.35),
                                    decoration: InputDecoration(
                                      isCollapsed: true,
                                      border: InputBorder.none,
                                      hintText: state.isWaiting
                                          ? '请先处理待确认操作'
                                          : state.isRunning
                                          ? '正在执行中…'
                                          : state.compacting
                                          ? '正在压缩上下文…'
                                          : (state.connected
                                                ? widget.hint
                                                : '后端未连接，请到设置中检查'),
                                      hintStyle: context.textTheme.bodyLarge
                                          ?.copyWith(
                                            fontSize: 16,
                                            height: 1.35,
                                            color: palette.faint,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                              if (state.uploading)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    right: 6,
                                    bottom: 15,
                                  ),
                                  child: SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                      color: palette.muted,
                                    ),
                                  ),
                                ),
                              if (state.isRunning || state.isWaiting)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_hasInput)
                                      _QueueSendButton(
                                        onTap: _sending ? null : _send,
                                      ),
                                    _StopButton(onTap: _stop),
                                  ],
                                )
                              else
                                _SendButton(
                                  running: false,
                                  enabled: canSend,
                                  onTap: _sending ? null : _send,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            NotificationListener<SizeChangedLayoutNotification>(
              onNotification: (_) {
                _reportPanelHeight();
                return false;
              },
              child: AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: kAppCurve,
                alignment: Alignment.topCenter,
                child: _mode == _PanelMode.none
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: SizeChangedLayoutNotifier(
                          child: _PanelShell(
                            key: _panelKey,
                            child: _mode == _PanelMode.attachments
                                ? _AttachmentPanel(
                                    onFile: () => _pickFiles(_remaining),
                                    onPhoto: () => _pickImages(_remaining),
                                    onCamera: _pickCamera,
                                    onReference: _pickReferences,
                                  )
                                : const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: EffortPanel(),
                                  ),
                          ),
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

class _AttachmentChip extends StatelessWidget {
  const _AttachmentChip({
    required this.attachment,
    required this.onRemove,
    this.onTap,
  });

  final UiAttachment attachment;
  final VoidCallback onRemove;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isImage = attachment.isImage;
    return SizedBox(
      width: 76,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          TapScale(
            onTap: onTap,
            scale: 0.95,
            child: Container(
              width: 73,
              height: 73,
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(kRadiusMd),
                border: Border.all(color: palette.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: isImage
                  ? _thumb(palette)
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          attachment.kind == 'text'
                              ? AppIcons.article
                              : AppIcons.description,
                          size: 22,
                          color: palette.muted,
                        ),
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            attachment.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: context.textTheme.labelSmall?.copyWith(
                              color: palette.muted,
                              fontSize: 9.5,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          Positioned(
            top: -6,
            right: -6,
            child: TapScale(
              onTap: onRemove,
              scale: 0.9,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: palette.surfaceHigh,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.border),
                ),
                child: Icon(AppIcons.close, size: 13, color: palette.text),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumb(StarPalette palette) {
    if (attachment.localPath.isNotEmpty) {
      final file = File(attachment.localPath);
      if (file.existsSync()) {
        return Image.file(file, fit: BoxFit.cover);
      }
    }
    return Icon(AppIcons.image, size: 22, color: palette.muted);
  }
}

class _ReferenceChip extends StatelessWidget {
  const _ReferenceChip({required this.reference, required this.onRemove});

  final UiReference reference;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 30,
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.fromLTRB(10, 0, 4, 0),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusPill),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.link, size: 13, color: palette.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              reference.title.isEmpty ? '会话' : reference.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.text,
                fontSize: 11.5,
              ),
            ),
          ),
          const SizedBox(width: 2),
          TapScale(
            onTap: onRemove,
            scale: 0.85,
            haptic: false,
            child: SizedBox(
              width: 24,
              height: 24,
              child: Icon(AppIcons.close, size: 13, color: palette.faint),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReferenceSheet extends StatefulWidget {
  const _ReferenceSheet({required this.sessions, required this.selected});

  final List<SessionInfo> sessions;
  final Set<String> selected;

  @override
  State<_ReferenceSheet> createState() => _ReferenceSheetState();
}

class _ReferenceSheetState extends State<_ReferenceSheet> {
  late final Set<String> _selected = {...widget.selected};
  String _notice = '';

  void _toggle(SessionInfo item) {
    AppHaptics.selection();
    setState(() {
      if (_selected.contains(item.id)) {
        _selected.remove(item.id);
        _notice = '';
        return;
      }
      if (_selected.length >= 3) {
        _notice = '最多引用 3 个会话';
        return;
      }
      _selected.add(item.id);
      _notice = '';
    });
  }

  void _confirm() {
    AppHaptics.light();
    Navigator.of(context).pop([
      for (final item in widget.sessions)
        if (_selected.contains(item.id)) UiReference.fromSession(item),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(26),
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
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: palette.limeSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(AppIcons.link, size: 17, color: palette.lime),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '引用其他会话',
                          style: context.textTheme.titleMedium?.copyWith(
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '选中会话的最近对话会作为背景资料一起发送',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.muted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SoftChip(label: '${_selected.length}/3'),
                ],
              ),
            ),
            if (_notice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _notice,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.warning,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                itemCount: widget.sessions.length,
                separatorBuilder: (_, _) => const SizedBox(height: 2),
                itemBuilder: (context, index) {
                  final item = widget.sessions[index];
                  final selected = _selected.contains(item.id);
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _toggle(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: palette.surfaceHigh,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              AppIcons.forum,
                              size: 17,
                              color: palette.muted,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title.isEmpty ? '新会话' : item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.lastSeq > 0
                                      ? '${item.lastSeq} 条消息'
                                      : '空会话',
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: palette.faint,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            curve: kAppCurve,
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: selected
                                  ? palette.text
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? palette.text : palette.border,
                              ),
                            ),
                            child: selected
                                ? Icon(
                                    AppIcons.check,
                                    size: 14,
                                    color: palette.surface,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _selected.clear();
                        _notice = '';
                      }),
                      style: TextButton.styleFrom(
                        foregroundColor: palette.muted,
                        minimumSize: const Size(0, 44),
                      ),
                      child: const Text('清空'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _confirm,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.limeFill,
                        foregroundColor: palette.onLimeFill,
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                        ),
                        textStyle: context.textTheme.labelLarge?.copyWith(
                          fontSize: 13.5,
                        ),
                      ),
                      child: Text(
                        _selected.isEmpty ? '完成' : '引用 ${_selected.length} 个会话',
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

class _QueueStrip extends StatelessWidget {
  const _QueueStrip({
    required this.items,
    required this.onEdit,
    required this.onRemove,
    required this.onClear,
  });

  final List<UiQueuedPrompt> items;
  final ValueChanged<String> onEdit;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final visible = items.take(3).toList();
    final hidden = items.length - visible.length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 6),
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(AppIcons.schedule, size: 14, color: palette.muted),
              const SizedBox(width: 6),
              Text(
                '待发送 ${items.length}',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  AppHaptics.selection();
                  onClear();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    '清空',
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ],
          ),
          for (final item in visible)
            InkWell(
              onTap: () => onEdit(item.id),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.text.replaceAll('\n', ' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: palette.text,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '编辑后发送',
                      onPressed: () => onEdit(item.id),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 30,
                        height: 30,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(AppIcons.edit, size: 15, color: palette.muted),
                    ),
                    IconButton(
                      tooltip: '移出队列',
                      onPressed: () => onRemove(item.id),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 30,
                        height: 30,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        AppIcons.close,
                        size: 16,
                        color: palette.faint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (hidden > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 2, left: 2),
                child: Text(
                  '还有 $hidden 条',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: palette.faint,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _ContextSegment { conversation, tools, system, reserved }

_ContextSegment _largestContextSegment(
  int conversation,
  int tools,
  int system,
  int reserved,
) {
  final entries = <(_ContextSegment, int)>[
    (_ContextSegment.conversation, conversation),
    (_ContextSegment.tools, tools),
    (_ContextSegment.system, system),
    (_ContextSegment.reserved, reserved),
  ];
  entries.sort((a, b) => b.$2.compareTo(a.$2));
  return entries.first.$1;
}

class _ContextStrip extends StatelessWidget {
  const _ContextStrip({
    super.key,
    required this.conversation,
    required this.tools,
    required this.system,
    required this.reserved,
    required this.measured,
    required this.expanded,
    required this.selected,
    required this.onToggle,
    required this.onSelect,
  });

  static const int limit = 128000;

  final int conversation;
  final int tools;
  final int system;
  final int reserved;
  final bool measured;
  final bool expanded;
  final _ContextSegment? selected;
  final VoidCallback onToggle;
  final ValueChanged<_ContextSegment> onSelect;

  int get _used => conversation + tools + system + reserved;

  int _valueOf(_ContextSegment segment) => switch (segment) {
    _ContextSegment.conversation => conversation,
    _ContextSegment.tools => tools,
    _ContextSegment.system => system,
    _ContextSegment.reserved => reserved,
  };

  String _labelOf(_ContextSegment segment) => switch (segment) {
    _ContextSegment.conversation => '对话',
    _ContextSegment.tools => '工具',
    _ContextSegment.system => '系统',
    _ContextSegment.reserved => '预留输出',
  };

  String _readoutLabelOf(_ContextSegment segment) => switch (segment) {
    _ContextSegment.conversation => '对话内容',
    _ContextSegment.tools => '工具结果',
    _ContextSegment.system => '系统提示',
    _ContextSegment.reserved => '预留输出',
  };

  Color _colorOf(DataPalette data, _ContextSegment segment) =>
      switch (segment) {
        _ContextSegment.conversation => data.conversation,
        _ContextSegment.tools => data.tools,
        _ContextSegment.system => data.system,
        _ContextSegment.reserved => data.reserved,
      };

  String _share(int value) {
    if (_used <= 0) return '0%';
    final percent = value * 100 / _used;
    if (value > 0 && percent < 0.1) return '<0.1%';
    return '${percent.toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final data = DataPalette.of(context);
    final used = _used.clamp(0, limit);
    final fraction = used / limit;
    final warning = fraction >= 0.85;
    final percent = (fraction * 100).round();
    final percentLabel = percent == 0 && used > 0 ? '<1' : '$percent';
    final track = palette.border.withValues(alpha: 0.75);
    final active = selected;
    final activeValue = active == null ? 0 : _valueOf(active);
    return Semantics(
      container: true,
      label:
          '上下文占用 $percentLabel%，对话 ${formatTokenCount(conversation)}，'
          '工具 ${formatTokenCount(tools)}，系统 ${formatTokenCount(system)}，'
          '预留输出 ${formatTokenCount(reserved)} tokens',
      child: Container(
        width: double.infinity,
        padding: expanded
            ? const EdgeInsets.fromLTRB(12, 8, 8, 9)
            : const EdgeInsets.fromLTRB(2, 3, 8, 3),
        decoration: expanded
            ? BoxDecoration(
                color: warning
                    ? palette.danger.withValues(alpha: 0.045)
                    : palette.surface,
                borderRadius: BorderRadius.circular(kRadiusMd),
                border: Border.all(
                  color: warning
                      ? palette.danger.withValues(alpha: 0.32)
                      : palette.border,
                ),
              )
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(
                  children: [
                    if (!expanded) const Spacer(),
                    Text(
                      expanded ? '上下文' : 'Context',
                      style: context.textTheme.labelSmall?.copyWith(
                        color: expanded ? palette.muted : palette.faint,
                        fontSize: expanded ? 11 : 10.5,
                        letterSpacing: 0.2,
                      ),
                    ),
                    if (expanded) ...[
                      const SizedBox(width: 6),
                      Text(
                        measured ? '服务端实测' : '按字符估算',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: palette.faint,
                          fontSize: 10,
                        ),
                      ),
                      const Spacer(),
                    ] else
                      const SizedBox(width: 8),
                    Text(
                      '${formatTokenCount(used)} / ${formatTokenCount(limit)}',
                      style: TextStyle(
                        color: warning ? palette.danger : palette.faint,
                        fontSize: 10,
                        height: 1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _ContextRing(
                      conversation: conversation,
                      tools: tools,
                      system: system,
                      reserved: reserved,
                      fraction: fraction,
                      label: '$percentLabel%',
                      warning: warning,
                      track: track,
                    ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: kAppDuration,
                      curve: kAppCurve,
                      child: Icon(
                        AppIcons.keyboardArrowDown,
                        size: 16,
                        color: palette.faint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: kAppDuration,
              curve: kAppCurve,
              alignment: Alignment.topCenter,
              child: expanded
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 10),
                        _ContextCompositionBar(
                          conversation: conversation,
                          tools: tools,
                          system: system,
                          reserved: reserved,
                          data: data,
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Container(
                              width: 2,
                              height: 30,
                              decoration: BoxDecoration(
                                color: active == null
                                    ? palette.border
                                    : _colorOf(data, active),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    active == null
                                        ? '按分段查看上下文构成'
                                        : '${_readoutLabelOf(active)} '
                                              '${formatTokenCount(activeValue)} · '
                                              '占已用空间的 ${_share(activeValue)}',
                                    style: context.textTheme.labelSmall
                                        ?.copyWith(
                                          color: palette.text,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          height: 1.3,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '点按其他分段查看构成',
                                    style: context.textTheme.labelSmall
                                        ?.copyWith(
                                          color: palette.faint,
                                          fontSize: 10,
                                          height: 1.3,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 2,
                          runSpacing: 2,
                          children: [
                            for (final segment in _ContextSegment.values)
                              _ContextLegend(
                                label: _labelOf(segment),
                                dot: _colorOf(data, segment),
                                active: active == segment,
                                onTap: () => onSelect(segment),
                              ),
                          ],
                        ),
                        if (warning) ...[
                          const SizedBox(height: 6),
                          Text(
                            '接近上限，较早的历史会被自动压缩',
                            style: context.textTheme.labelSmall?.copyWith(
                              color: palette.danger,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContextRing extends StatelessWidget {
  const _ContextRing({
    required this.conversation,
    required this.tools,
    required this.system,
    required this.reserved,
    required this.fraction,
    required this.label,
    required this.warning,
    required this.track,
  });

  final int conversation;
  final int tools;
  final int system;
  final int reserved;
  final double fraction;
  final String label;
  final bool warning;
  final Color track;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final data = DataPalette.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
      duration: kAppDuration + const Duration(milliseconds: 260),
      curve: kAppCurve,
      builder: (context, sweep, child) => SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(
          painter: _ContextRingPainter(
            values: [conversation, tools, system, reserved],
            colors: [data.conversation, data.tools, data.system, data.reserved],
            sweep: sweep,
            track: track,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: warning ? palette.danger : palette.text,
                fontSize: label.length > 2 ? 6.5 : 8,
                height: 1,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ContextRingPainter extends CustomPainter {
  const _ContextRingPainter({
    required this.values,
    required this.colors,
    required this.sweep,
    required this.track,
  });

  final List<int> values;
  final List<Color> colors;
  final double sweep;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final stroke = size.width * 0.125;
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawCircle(center, radius, trackPaint);

    final total = values.fold<int>(0, (sum, value) => sum + value);
    if (total <= 0 || sweep <= 0) return;
    // Arc length follows the real context usage; the four colours only split it.
    final span = math.min(sweep, 1.0) * math.pi * 2;
    var start = -math.pi / 2;
    for (var index = 0; index < values.length; index += 1) {
      final value = values[index];
      if (value <= 0) continue;
      final arcSpan = span * value / total;
      final inset = arcSpan > 0.08 ? 0.024 : 0.0;
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = colors[index];
      canvas.drawArc(
        rect,
        start + inset,
        math.max(arcSpan - inset * 2, 0.004),
        false,
        arc,
      );
      start += arcSpan;
    }
  }

  @override
  bool shouldRepaint(_ContextRingPainter oldDelegate) =>
      oldDelegate.sweep != sweep ||
      oldDelegate.track != track ||
      !listEquals(oldDelegate.values, values) ||
      !listEquals(oldDelegate.colors, colors);
}

class _ContextCompositionBar extends StatelessWidget {
  const _ContextCompositionBar({
    required this.conversation,
    required this.tools,
    required this.system,
    required this.reserved,
    required this.data,
  });

  final int conversation;
  final int tools;
  final int system;
  final int reserved;
  final DataPalette data;

  @override
  Widget build(BuildContext context) {
    final parts = <(int, Color)>[
      (conversation, data.conversation),
      (tools, data.tools),
      (system, data.system),
      (reserved, data.reserved),
    ].where((part) => part.$1 > 0).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 9,
        child: parts.isEmpty
            ? SizedBox.expand(
                child: ColoredBox(color: data.ink.withValues(alpha: 0.08)),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final part in parts)
                    Expanded(
                      flex: math.max(1, part.$1),
                      child: ColoredBox(color: part.$2),
                    ),
                ],
              ),
      ),
    );
  }
}

class _ContextLegend extends StatelessWidget {
  const _ContextLegend({
    required this.label,
    required this.dot,
    required this.active,
    required this.onTap,
  });

  final String label;
  final Color dot;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: kAppDuration,
          curve: kAppCurve,
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: active ? palette.surfaceHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: active ? palette.border : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dot,
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: active ? palette.text : palette.faint,
                  fontSize: 10.5,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueSendButton extends StatelessWidget {
  const _QueueSendButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: '加入发送队列',
      child: TapScale(
        onTap: onTap,
        scale: 0.9,
        haptic: false,
        child: SizedBox(
          width: 38,
          height: 44,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: palette.surface,
                shape: BoxShape.circle,
                border: Border.all(color: palette.border),
              ),
              child: Icon(AppIcons.arrowUp, size: 17, color: palette.text),
            ),
          ),
        ),
      ),
    );
  }
}

class _StopButton extends StatelessWidget {
  const _StopButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: '停止生成',
      child: TapScale(
        onTap: onTap,
        scale: 0.9,
        haptic: false,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: palette.text,
                shape: BoxShape.circle,
              ),
              child: Icon(AppIcons.stop, size: 15, color: palette.surface),
            ),
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.running,
    required this.enabled,
    required this.onTap,
  });

  final bool running;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final active = running || enabled;
    return Semantics(
      button: true,
      label: running ? '停止生成' : '发送',
      child: TapScale(
        onTap: onTap,
        scale: 0.9,
        haptic: false,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: kAppCurve,
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: active ? palette.text : palette.border,
                shape: BoxShape.circle,
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: Icon(
                  running ? AppIcons.stop : AppIcons.arrowUp,
                  key: ValueKey(running),
                  size: running ? 16 : 20,
                  color: active ? palette.surface : palette.faint,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelCloseButton extends StatelessWidget {
  const _PanelCloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: '收起面板',
      child: TapScale(
        onTap: onTap,
        haptic: false,
        scale: 0.9,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: palette.surface,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
          ),
          child: Icon(AppIcons.close, size: 24, color: palette.text),
        ),
      ),
    );
  }
}

class _AttachButton extends StatelessWidget {
  const _AttachButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: '添加附件',
      child: TapScale(
        onTap: onTap,
        haptic: false,
        scale: 0.9,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Icon(
              AppIcons.add,
              size: 24,
              color: onTap == null ? palette.faint : palette.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// Inline attachment keyboard, ported from Conduit's
/// `ComposerAttachmentKeyboard`: a close affordance, one horizontally
/// scrolling strip of attachment actions, and command rows below it.
class _PanelShell extends StatelessWidget {
  const _PanelShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: palette.cardShadow.withValues(alpha: 0.14),
            blurRadius: 24,
            spreadRadius: -12,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _AttachmentPanel extends StatelessWidget {
  const _AttachmentPanel({
    required this.onFile,
    required this.onPhoto,
    required this.onCamera,
    required this.onReference,
  });

  final VoidCallback onFile;
  final VoidCallback onPhoto;
  final VoidCallback onCamera;
  final VoidCallback onReference;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 12),
      child: SizedBox(
        height: 76,
        child: ListView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            _PanelAction(
              icon: AppIcons.insertDriveFile,
              label: '文件',
              onTap: onFile,
            ),
            const SizedBox(width: 10),
            _PanelAction(icon: AppIcons.image, label: '相册', onTap: onPhoto),
            const SizedBox(width: 10),
            _PanelAction(icon: AppIcons.camera, label: '拍照', onTap: onCamera),
            const SizedBox(width: 10),
            _PanelAction(
              icon: AppIcons.link,
              label: '引用会话',
              onTap: onReference,
            ),
          ],
        ),
      ),
    );
  }
}

class _PanelAction extends StatelessWidget {
  const _PanelAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: TapScale(
        onTap: onTap,
        haptic: false,
        scale: 0.95,
        child: SizedBox(
          width: 68,
          child: Column(
            children: [
              Container(
                width: 68,
                height: 52,
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(icon, size: 22, color: palette.text),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.text,
                  fontSize: 12,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
