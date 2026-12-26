import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/providers.dart';
import '../../../../core/tts.dart';
import '../../../../core/utils/markdown_media.dart';
import '../../../../design/widgets/app_toast.dart';
import '../../../../design/widgets/bot_visuals.dart';
import '../../../../design/widgets/pet_face.dart';
import '../../../../theme/app_theme.dart';
import '../../../favorites/domain/starred_message.dart';
import '../../../favorites/presentation/starred_controller.dart';
import '../../domain/chat_models.dart';
import '../chat_providers.dart';
import 'common.dart';
import 'image_viewer.dart';
import 'markdown_body.dart';

import 'package:star_bot_app/core/haptics.dart';

class MessageTile extends ConsumerWidget {
  const MessageTile({
    super.key,
    required this.message,
    required this.sessionId,
    required this.assistantName,
    required this.statusText,
    required this.isRunning,
    required this.onToggleReasoning,
    required this.onToggleTool,
    required this.onToggleStep,
    this.onQuote,
    this.showHeader = true,
    this.assistantPet,
  });

  final UiMessage message;
  final String sessionId;
  final String assistantName;
  final PetVisual? assistantPet;
  final String statusText;
  final bool isRunning;
  final VoidCallback onToggleReasoning;
  final VoidCallback onToggleTool;
  final ValueChanged<String> onToggleStep;
  final ValueChanged<String>? onQuote;
  final bool showHeader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (message.role) {
      MessageRole.user => _UserMessage(
        message: message,
        sessionId: sessionId,
        onQuote: onQuote,
      ),
      MessageRole.system => _SystemMessage(message: message),
      MessageRole.tool => _ToolGroup(
        message: message,
        expanded: message.toolOpen,
        onToggle: onToggleTool,
        onToggleStep: onToggleStep,
      ),
      MessageRole.assistant => _AssistantMessage(
        message: message,
        sessionId: sessionId,
        assistantName: assistantName,
        statusText: statusText,
        isRunning: isRunning,
        onToggleReasoning: onToggleReasoning,
        onToggleTool: onToggleTool,
        onToggleStep: onToggleStep,
        onQuote: onQuote,
        showHeader: showHeader,
        assistantPet: assistantPet,
      ),
    };
  }
}

class _UserMessage extends ConsumerWidget {
  const _UserMessage({
    required this.message,
    required this.sessionId,
    this.onQuote,
  });

  final UiMessage message;
  final String sessionId;
  final ValueChanged<String>? onQuote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final api = ref.read(apiClientProvider);
    final width = MediaQuery.sizeOf(context).width;
    final images = [
      for (final attachment in message.attachments)
        if (attachment.isImage) attachment,
    ];
    final files = [
      for (final attachment in message.attachments)
        if (!attachment.isImage) attachment,
    ];
    final hasText = message.content.trim().isNotEmpty;
    final hasRefs = message.references.isNotEmpty;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: math.min(width * 0.8, 560)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (hasRefs)
              Padding(
                padding: EdgeInsets.only(
                  bottom: hasText || images.isNotEmpty || files.isNotEmpty
                      ? 7
                      : 0,
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final reference in message.references)
                      _ReferenceChip(reference: reference),
                  ],
                ),
              ),
            if (images.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(
                  bottom: hasText || files.isNotEmpty ? 7 : 0,
                ),
                child: _UserImageGrid(
                  images: images,
                  sessionId: sessionId,
                  api: api,
                ),
              ),
            if (files.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(bottom: hasText ? 7 : 0),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final attachment in files)
                      _AttachmentPreview(
                        attachment: attachment,
                        sessionId: sessionId,
                        api: api,
                        width: 132,
                        height: 100,
                      ),
                  ],
                ),
              ),
            if (hasText)
              TapScale(
                onLongPress: () => _showMessageActions(
                  context,
                  ref,
                  message: message,
                  text: message.content,
                  who: '我',
                  onQuote: onQuote,
                ),
                haptic: false,
                scale: 0.985,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(15, 11, 15, 12),
                  decoration: BoxDecoration(
                    color: palette.userBubble,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    message.content,
                    style: context.textTheme.bodyLarge?.copyWith(
                      color: palette.userText,
                      fontSize: 16,
                      height: 1.55,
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

class _ReferenceChip extends StatelessWidget {
  const _ReferenceChip({required this.reference});

  final UiReference reference;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusPill),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.link, size: 12, color: palette.muted),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              reference.title.isEmpty ? '会话' : reference.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.muted,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UserImageGrid extends StatelessWidget {
  const _UserImageGrid({
    required this.images,
    required this.sessionId,
    required this.api,
  });

  final List<UiAttachment> images;
  final String sessionId;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final single = images.length == 1;
        final columns = single ? 1 : (images.length == 2 ? 2 : 3);
        const gap = 6.0;
        final tileWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        final tileHeight = single
            ? math.min(tileWidth * 1.08, 320.0)
            : tileWidth;
        return Wrap(
          alignment: WrapAlignment.end,
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final image in images)
              _AttachmentPreview(
                attachment: image,
                sessionId: sessionId,
                api: api,
                width: tileWidth,
                height: tileHeight,
              ),
          ],
        );
      },
    );
  }
}

class _AttachmentPreview extends StatelessWidget {
  const _AttachmentPreview({
    required this.attachment,
    required this.sessionId,
    required this.api,
    required this.width,
    required this.height,
  });

  final UiAttachment attachment;
  final String sessionId;
  final ApiClient api;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (attachment.isImage) {
      final url = _imageUrl();
      return TapScale(
        onTap: url.isEmpty ? null : () => showImageViewer(context, urls: [url]),
        scale: 0.98,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: width,
            height: height,
            child: ColoredBox(
              color: palette.surfaceHigh,
              child: _image(palette),
            ),
          ),
        ),
      );
    }
    return TapScale(
      onTap: () => _showFileSheet(context),
      scale: 0.98,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
        decoration: BoxDecoration(
          color: palette.surfaceHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(AppIcons.description, size: 17, color: palette.muted),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    attachment.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodySmall?.copyWith(
                      color: palette.text,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${attachment.kindLabel} · ${attachment.sizeLabel}',
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.muted,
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

  String _imageUrl() {
    if (attachment.id.isNotEmpty && sessionId.isNotEmpty) {
      return api.uploadUrl(sessionId, attachment.id);
    }
    return attachment.localPath;
  }

  void _showFileSheet(BuildContext context) {
    final url = attachment.id.isNotEmpty && sessionId.isNotEmpty
        ? api.uploadUrl(sessionId, attachment.id)
        : '';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final palette = context.palette;
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.faint.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: palette.limeSoft,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        AppIcons.description,
                        size: 20,
                        color: palette.lime,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            attachment.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.textTheme.titleMedium?.copyWith(
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${attachment.kindLabel} · ${attachment.sizeLabel}',
                            style: context.textTheme.labelSmall?.copyWith(
                              color: palette.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (url.isNotEmpty) ...[
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            final uri = Uri.tryParse(url);
                            if (uri == null) return;
                            final ok = await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                            if (!ok && context.mounted) {
                              AppToast.show(context, '无法打开该文件');
                            }
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.lime,
                            foregroundColor: palette.onLime,
                            minimumSize: const Size(0, 44),
                          ),
                          icon: const Icon(AppIcons.openInNew, size: 16),
                          label: const Text('用浏览器打开'),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: url.isEmpty
                            ? null
                            : () {
                                Clipboard.setData(ClipboardData(text: url));
                                AppHaptics.selection();
                                final overlay = Overlay.of(
                                  context,
                                  rootOverlay: true,
                                );
                                Navigator.of(context).pop();
                                AppToast.showOn(overlay, '文件链接已复制');
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: palette.text,
                          side: BorderSide(color: palette.border),
                          minimumSize: const Size(0, 44),
                        ),
                        icon: const Icon(AppIcons.link, size: 16),
                        label: const Text('复制链接'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _image(StarPalette palette) {
    if (attachment.id.isNotEmpty && sessionId.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: api.uploadUrl(sessionId, attachment.id),
        fit: BoxFit.cover,
        placeholder: (context, url) => Container(color: palette.surfaceHigh),
        errorWidget: (context, url, error) => _localImage(palette),
      );
    }
    return _localImage(palette);
  }

  Widget _localImage(StarPalette palette) {
    if (attachment.localPath.isNotEmpty) {
      final file = File(attachment.localPath);
      if (file.existsSync()) {
        return Image.file(file, fit: BoxFit.cover);
      }
    }
    return Center(child: Icon(AppIcons.image, color: palette.muted, size: 24));
  }
}

class _AssistantMessage extends ConsumerWidget {
  const _AssistantMessage({
    required this.message,
    required this.sessionId,
    required this.assistantName,
    required this.statusText,
    required this.isRunning,
    required this.onToggleReasoning,
    required this.onToggleTool,
    required this.onToggleStep,
    required this.showHeader,
    this.onQuote,
    this.assistantPet,
  });

  final UiMessage message;
  final String sessionId;
  final String assistantName;
  final String statusText;
  final bool isRunning;
  final VoidCallback onToggleReasoning;
  final VoidCallback onToggleTool;
  final ValueChanged<String> onToggleStep;
  final bool showHeader;
  final ValueChanged<String>? onQuote;
  final PetVisual? assistantPet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final api = ref.read(apiClientProvider);
    final streamingLabel = statusText.trim().isEmpty ? '正在生成…' : statusText;
    final images = message.streaming
        ? const <MarkdownImage>[]
        : extractMarkdownImages(message.content);
    final links = message.streaming
        ? const <MarkdownLink>[]
        : extractMarkdownLinks(message.content);
    final body = stripMarkdownImages(message.content).trim();
    final hasBody = body.isNotEmpty;
    final hasTrace =
        showHeader && (message.hasReasoning || message.toolSteps.isNotEmpty);

    if (!showHeader &&
        !hasBody &&
        images.isEmpty &&
        links.isEmpty &&
        !message.streaming) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              if (assistantPet != null)
                PetFace(
                  visual: assistantPet!,
                  size: 19,
                  animate: false,
                  semanticLabel: assistantName,
                )
              else
                StarGlyph(size: 15, color: palette.muted),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  assistantName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: palette.muted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                  ),
                ),
              ),
              if (message.streaming) TypingDots(color: palette.faint),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (hasTrace) ...[
          _AssistantTrace(
            message: message,
            onToggleReasoning: onToggleReasoning,
            onToggleTool: onToggleTool,
            onToggleStep: onToggleStep,
          ),
          const SizedBox(height: 6),
        ],
        if (hasBody)
          GestureDetector(
            onLongPress: () => _showMessageActions(
              context,
              ref,
              message: message,
              text: body,
              who: assistantName,
              onQuote: onQuote,
              allowRead: true,
            ),
            child: _CollapsibleBody(body: body, streaming: message.streaming),
          )
        else if (message.streaming && message.toolSteps.isEmpty)
          Row(
            children: [
              TypingDots(color: palette.faint),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  streamingLabel,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: palette.muted,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        if (message.streaming && hasBody) ...[
          const SizedBox(height: 8),
          _StreamCursor(color: palette.faint),
        ],
        if (images.isNotEmpty) ...[
          const SizedBox(height: 12),
          _AssistantImageGrid(images: images, api: api, sessionId: sessionId),
        ],
        if (links.isNotEmpty) ...[
          const SizedBox(height: 10),
          _SourcesStrip(
            links: links,
            onTap: () => _showSourcesSheet(context, links),
          ),
        ],
        if (!message.streaming &&
            (message.durationMs != null || message.hasUsage) &&
            message.content.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          _MessageMeta(
            message: message,
            onOpen: () => _showMessageDetails(
              context,
              message,
              assistantName: assistantName,
            ),
          ),
        ],
      ],
    );
  }
}

class _TraceRow extends StatelessWidget {
  const _TraceRow({
    required this.label,
    required this.open,
    required this.onTap,
    this.detail = '',
    this.busy = false,
  });

  final String label;
  final String detail;
  final bool open;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TapScale(
      onTap: onTap,
      haptic: false,
      scale: 0.99,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.bodySmall?.copyWith(
                  color: palette.muted,
                  fontSize: 13.5,
                  height: 1.4,
                ),
              ),
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(width: 6),
              Text(
                detail,
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.faint,
                  fontSize: 12,
                ),
              ),
            ],
            const SizedBox(width: 2),
            AnimatedRotation(
              turns: open ? 0.25 : 0,
              duration: kAppDuration,
              curve: kAppCurve,
              child: Icon(
                AppIcons.chevronRight,
                size: 16,
                color: palette.faint,
              ),
            ),
            if (busy) ...[
              const SizedBox(width: 8),
              TypingDots(color: palette.faint),
            ],
          ],
        ),
      ),
    );
  }
}

class _AssistantTrace extends StatelessWidget {
  const _AssistantTrace({
    required this.message,
    required this.onToggleReasoning,
    required this.onToggleTool,
    required this.onToggleStep,
  });

  final UiMessage message;
  final VoidCallback onToggleReasoning;
  final VoidCallback onToggleTool;
  final ValueChanged<String> onToggleStep;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final steps = message.toolSteps;
    final running = steps.any((step) => step.status == ToolStatus.running);
    final failed = steps.any((step) => step.status == ToolStatus.error);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message.hasReasoning)
          _TraceRow(
            label: message.streaming ? '正在思考…' : '思考过程',
            open: message.reasoningOpen,
            busy: message.streaming && steps.isEmpty,
            onTap: onToggleReasoning,
          ),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          curve: kAppCurve,
          alignment: Alignment.topLeft,
          child: !message.hasReasoning || !message.reasoningOpen
              ? const SizedBox(width: double.infinity)
              : Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 300),
                  padding: const EdgeInsets.only(top: 4, bottom: 8, right: 8),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      message.reasoning,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: palette.muted,
                        fontSize: 13,
                        height: 1.65,
                      ),
                    ),
                  ),
                ),
        ),
        if (steps.isNotEmpty)
          _TraceRow(
            label: '工具步骤 ${steps.length}',
            detail: running
                ? '执行中'
                : failed
                ? '有异常'
                : '已完成',
            open: message.toolOpen,
            busy: running,
            onTap: onToggleTool,
          ),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          curve: kAppCurve,
          alignment: Alignment.topLeft,
          child: steps.isEmpty || !message.toolOpen
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 4, right: 4, bottom: 4),
                  child: Column(
                    children: [
                      for (var index = 0; index < steps.length; index += 1)
                        _ToolStepTile(
                          step: steps[index],
                          last: index == steps.length - 1,
                          onTap: () => onToggleStep(steps[index].id),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _AssistantImageGrid extends StatelessWidget {
  const _AssistantImageGrid({
    required this.images,
    required this.api,
    required this.sessionId,
  });

  final List<MarkdownImage> images;
  final ApiClient api;
  final String sessionId;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final urls = [
      for (final image in images) api.resolveImageUrl(sessionId, image.url),
    ].where((url) => url.isNotEmpty).toList();
    if (urls.isEmpty) return const SizedBox.shrink();
    final visible = math.min(urls.length, 6);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final single = urls.length == 1;
        final columns = single ? 1 : (urls.length == 2 ? 2 : 3);
        const gap = 6.0;
        final tileWidth = (width - gap * (columns - 1)) / columns;
        final tileHeight = single ? math.min(220.0, width * 0.62) : tileWidth;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var index = 0; index < visible; index += 1)
              _thumbnail(
                context,
                palette,
                url: urls[index],
                width: tileWidth,
                height: tileHeight,
                overflow: urls.length - visible,
                onTap: () =>
                    showImageViewer(context, urls: urls, initialIndex: index),
              ),
          ],
        );
      },
    );
  }

  Widget _thumbnail(
    BuildContext context,
    StarPalette palette, {
    required String url,
    required double width,
    required double height,
    required int overflow,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: overflow > 0 ? '查看图片，还有 $overflow 张' : '查看图片',
      child: TapScale(
        onTap: onTap,
        scale: 0.97,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(color: palette.surfaceHigh),
                CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 180),
                  placeholder: (context, value) => Container(
                    color: palette.surfaceHigh,
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: palette.faint,
                        ),
                      ),
                    ),
                  ),
                  errorWidget: (context, value, error) => Center(
                    child: Icon(
                      AppIcons.brokenImage,
                      color: palette.muted,
                      size: 22,
                    ),
                  ),
                ),
                if (overflow > 0)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.55),
                      child: Center(
                        child: Text(
                          '+$overflow',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SourcesStrip extends StatelessWidget {
  const _SourcesStrip({required this.links, required this.onTap});

  final List<MarkdownLink> links;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hosts = <String>[];
    for (final link in links) {
      final host = _hostOf(link.url);
      if (host.isEmpty || hosts.contains(host)) continue;
      hosts.add(host);
      if (hosts.length == 3) break;
    }
    return TapScale(
      onTap: onTap,
      scale: 0.98,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 5, 14, 5),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hosts.isNotEmpty) ...[
              SizedBox(
                width: 22 + (hosts.length - 1) * 14,
                height: 22,
                child: Stack(
                  children: [
                    for (var i = 0; i < hosts.length; i++)
                      Positioned(
                        left: i * 14,
                        child: Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.surfaceHigh,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.surface,
                              width: 2,
                            ),
                          ),
                          child: Text(
                            hosts[i].substring(0, 1).toUpperCase(),
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
            ],
            Text(
              '${links.length} 条引用',
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showMessageActions(
  BuildContext context,
  WidgetRef ref, {
  required UiMessage message,
  required String text,
  required String who,
  required ValueChanged<String>? onQuote,
  bool allowRead = false,
}) async {
  final content = text.trim();
  if (content.isEmpty) return;
  AppHaptics.medium();
  final starred = ref
      .read(starredMessagesProvider)
      .any((item) => item.id == message.id);
  final reading = TtsService.speakingId.value == message.id;
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final palette = sheetContext.palette;
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.faint.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 6),
              ListTile(
                leading: Icon(
                  AppIcons.contentCopy,
                  size: 20,
                  color: palette.muted,
                ),
                title: Text(
                  '复制',
                  style: sheetContext.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                  ),
                ),
                onTap: () => Navigator.pop(sheetContext, 'copy'),
              ),
              ListTile(
                leading: Icon(
                  AppIcons.star,
                  size: 20,
                  fill: starred ? 1 : 0,
                  color: starred ? palette.lime : palette.muted,
                ),
                title: Text(
                  starred ? '取消收藏' : '收藏',
                  style: sheetContext.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                  ),
                ),
                subtitle: Text(
                  starred ? '从收藏夹移除这条消息' : '保存到收藏夹，随时回看',
                  style: sheetContext.textTheme.labelSmall?.copyWith(
                    color: palette.muted,
                    fontSize: 11.5,
                  ),
                ),
                onTap: () => Navigator.pop(sheetContext, 'star'),
              ),
              if (allowRead)
                ListTile(
                  leading: Icon(
                    reading ? AppIcons.stopCircle : AppIcons.volumeUp,
                    size: 20,
                    color: palette.muted,
                  ),
                  title: Text(
                    reading ? '停止朗读' : '朗读',
                    style: sheetContext.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                    ),
                  ),
                  subtitle: Text(
                    reading ? '结束这次语音播放' : '用系统语音读出这段回答',
                    style: sheetContext.textTheme.labelSmall?.copyWith(
                      color: palette.muted,
                      fontSize: 11.5,
                    ),
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'read'),
                ),
              if (onQuote != null)
                ListTile(
                  leading: Icon(
                    AppIcons.formatQuote,
                    size: 20,
                    color: palette.muted,
                  ),
                  title: Text(
                    '引用到输入框',
                    style: sheetContext.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                    ),
                  ),
                  subtitle: Text(
                    '把这段内容带进下一条消息',
                    style: sheetContext.textTheme.labelSmall?.copyWith(
                      color: palette.muted,
                      fontSize: 11.5,
                    ),
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'quote'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
  if (!context.mounted) return;
  if (action == 'copy') {
    Clipboard.setData(ClipboardData(text: content));
    AppToast.show(context, '已复制');
  } else if (action == 'star') {
    final controller = ref.read(starredMessagesProvider.notifier);
    await controller.toggle(_starredFrom(ref, message, content));
    if (!context.mounted) return;
    final saved = controller.contains(message.id);
    AppHaptics.selection();
    AppToast.show(context, saved ? '已收藏' : '已取消收藏');
  } else if (action == 'read') {
    await _toggleRead(context, ref, message, content);
  } else if (action == 'quote' && onQuote != null) {
    final excerpt = content.length > 320
        ? '${content.substring(0, 320)}…'
        : content;
    final quoted = excerpt
        .split('\n')
        .map((line) => line.trim().isEmpty ? '>' : '> $line')
        .join('\n');
    onQuote('> 引用 $who：\n$quoted\n\n');
    AppHaptics.selection();
    AppToast.show(context, '已引用，写下你的问题');
  }
}

Future<void> _toggleRead(
  BuildContext context,
  WidgetRef ref,
  UiMessage message,
  String content,
) async {
  if (TtsService.speakingId.value == message.id) {
    AppHaptics.selection();
    await TtsService.stop();
    return;
  }
  AppHaptics.light();
  final rate = ref.read(appConfigProvider).ttsRate;
  final started = await TtsService.speak(content, rate: rate, id: message.id);
  if (!started) {
    if (!context.mounted) return;
    final hint = TtsService.failureHint ?? '没有可用的语音引擎，无法朗读';
    _showPlaybackError(context, hint);
    return;
  }
  TtsService.listenFailure((_) {
    if (!context.mounted) return;
    final hint = TtsService.failureHint;
    if (hint != null) _showPlaybackError(context, hint);
  });
}

void _showPlaybackError(BuildContext context, String hint) {
  AppToast.show(context, hint);
}

StarredMessage _starredFrom(WidgetRef ref, UiMessage message, String text) {
  final session = ref.read(chatControllerProvider).current;
  final match = RegExp(r'-(\d+)$').firstMatch(message.id);
  final seq = int.tryParse(match?.group(1) ?? '') ?? 0;
  return StarredMessage(
    id: message.id,
    sessionId: session?.id ?? '',
    sessionTitle: session?.title ?? '',
    role: message.role.name,
    text: text,
    savedAt: DateTime.now(),
    seq: seq,
    source: message.role == MessageRole.user ? 'user' : 'agent',
  );
}

Future<void> _showMessageDetails(
  BuildContext context,
  UiMessage message, {
  required String assistantName,
}) {
  final speed = message.tokensPerSecond;
  final clock = message.ts;
  final time =
      '${clock.hour.toString().padLeft(2, '0')}:${clock.minute.toString().padLeft(2, '0')}';
  final rows = <(String, String)>[
    ('模型', message.model.trim().isEmpty ? assistantName : message.model),
    (
      '本轮用时',
      message.durationMs == null ? '—' : formatDuration(message.durationMs!),
    ),
    if (message.promptTokens != null)
      ('输入 tokens', formatTokenCount(message.promptTokens!)),
    (
      message.completionTokens != null ? '输出 tokens' : '输出估算',
      '${message.completionTokens != null ? '' : '≈ '}'
          '${formatTokenCount(message.tokenEstimate)} tokens',
    ),
    (
      '生成速度',
      speed == null
          ? '—'
          : '${message.completionTokens != null ? '' : '≈ '}'
                '${speed.toStringAsFixed(1)} tok/s',
    ),
    if (message.cost != null) ('本轮费用', formatCost(message.cost!)),
    ('工具步骤', message.stepCount == 0 ? '未调用工具' : '${message.stepCount} 步'),
    ('完成时间', time),
  ];
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final sheetPalette = sheetContext.palette;
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
          ),
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          decoration: BoxDecoration(
            color: sheetPalette.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: sheetPalette.border),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: sheetPalette.faint.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '本轮请求详情',
                  style: sheetContext.textTheme.titleMedium?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: sheetPalette.text,
                  ),
                ),
                const SizedBox(height: 6),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            row.$1,
                            style: sheetContext.textTheme.bodySmall?.copyWith(
                              color: sheetPalette.muted,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            row.$2,
                            textAlign: TextAlign.right,
                            style: sheetContext.textTheme.bodyMedium?.copyWith(
                              color: sheetPalette.text,
                              fontSize: 13,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  message.hasUsage
                      ? 'tokens 与费用来自服务端统计；历史轮次或失败轮次可能缺失。'
                      : 'tokens 与速度按字符估算，用于不同回答之间横向对比。',
                  style: sheetContext.textTheme.labelSmall?.copyWith(
                    color: sheetPalette.faint,
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _MessageMeta extends ConsumerWidget {
  const _MessageMeta({required this.message, required this.onOpen});

  final UiMessage message;
  final VoidCallback onOpen;

  Future<void> _read(BuildContext context, WidgetRef ref) =>
      _toggleRead(context, ref, message, message.content);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final starred = ref.watch(
      starredMessagesProvider.select(
        (items) => items.any((item) => item.id == message.id),
      ),
    );
    final parts = <String>[
      if (message.durationMs != null) formatDuration(message.durationMs!),
      '${message.hasUsage ? '' : '≈'}'
          '${formatTokenCount(message.tokenEstimate)} tokens',
      if (message.cost != null) formatCost(message.cost!),
      if (message.stepCount > 0) '${message.stepCount} 步',
    ];
    return SizedBox(
      height: 44,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '本轮请求详情：${parts.join('，')}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          AppIcons.schedule,
                          size: 12.5,
                          color: palette.faint,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          parts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.labelSmall?.copyWith(
                            color: palette.faint,
                            fontSize: 11.5,
                            height: 1.25,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<String>(
            valueListenable: TtsService.speakingId,
            builder: (context, speakingId, _) {
              final active = speakingId == message.id;
              return _MetaAction(
                label: active ? '停止朗读' : '朗读这条回答',
                icon: active ? AppIcons.stopCircle : AppIcons.volumeUp,
                color: active ? palette.text : palette.faint,
                onTap: () => _read(context, ref),
              );
            },
          ),
          _MetaAction(
            label: starred ? '取消收藏' : '收藏这条回答',
            icon: AppIcons.star,
            fill: starred ? 1 : 0,
            color: starred ? palette.lime : palette.faint,
            onTap: () {
              AppHaptics.selection();
              ref
                  .read(starredMessagesProvider.notifier)
                  .toggle(_starredFrom(ref, message, message.content));
            },
          ),
        ],
      ),
    );
  }
}

class _MetaAction extends StatelessWidget {
  const _MetaAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.fill = 0,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final double fill;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: SizedBox(
        width: 44,
        height: 44,
        child: InkResponse(
          onTap: onTap,
          radius: 22,
          containedInkWell: true,
          highlightShape: BoxShape.circle,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Align(
              alignment: Alignment.topCenter,
              child: Icon(icon, size: 18, color: color, fill: fill),
            ),
          ),
        ),
      ),
    );
  }
}

class _CollapsibleBody extends StatefulWidget {
  const _CollapsibleBody({required this.body, required this.streaming});

  final String body;
  final bool streaming;

  @override
  State<_CollapsibleBody> createState() => _CollapsibleBodyState();
}

class _CollapsibleBodyState extends State<_CollapsibleBody> {
  static const int _threshold = 1100;
  static const double _collapsedHeight = 380;
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _CollapsibleBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streaming && !widget.streaming) _expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isLong = widget.body.length > _threshold;
    final markdown = MarkdownBody(
      widget.body,
      streaming: widget.streaming,
      fontSize: 17,
    );
    if (!isLong || widget.streaming) return markdown;

    if (_expanded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [markdown, _toggle(context, palette, expand: false)],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: _collapsedHeight,
          child: ShaderMask(
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0, 0.76, 1],
            ).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: double.infinity,
                child: markdown,
              ),
            ),
          ),
        ),
        _toggle(context, palette, expand: true),
      ],
    );
  }

  Widget _toggle(
    BuildContext context,
    StarPalette palette, {
    required bool expand,
  }) {
    return Align(
      alignment: Alignment.center,
      child: TextButton.icon(
        onPressed: () {
          AppHaptics.selection();
          setState(() => _expanded = expand);
        },
        icon: Icon(
          expand ? AppIcons.keyboardArrowDown : AppIcons.arrowUp,
          size: 16,
          color: palette.muted,
        ),
        label: Text(
          expand ? '展开全文' : '收起',
          style: TextStyle(fontSize: 12.5, color: palette.muted),
        ),
        style: TextButton.styleFrom(minimumSize: const Size(0, 34)),
      ),
    );
  }
}

String _hostOf(String url) {
  final uri = Uri.tryParse(url);
  final host = uri?.host ?? '';
  return host.startsWith('www.') ? host.substring(4) : host;
}

Future<void> _showSourcesSheet(BuildContext context, List<MarkdownLink> links) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) {
      final palette = context.palette;
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.66,
          ),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.faint.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                child: Row(
                  children: [
                    Icon(AppIcons.layers, size: 18, color: palette.lime),
                    const SizedBox(width: 9),
                    Text(
                      '引用来源',
                      style: context.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SoftChip(label: '${links.length}'),
                    const Spacer(),
                    Text(
                      '点击打开',
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.faint,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  itemCount: links.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 2),
                  itemBuilder: (context, index) {
                    final link = links[index];
                    final host = _hostOf(link.url);
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _openExternal(context, link.url),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: palette.surfaceHigh,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${index + 1}',
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: palette.muted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    link.label.isEmpty ? host : link.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textTheme.bodySmall
                                        ?.copyWith(
                                          color: palette.text,
                                          fontSize: 13,
                                          height: 1.35,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    host,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textTheme.labelSmall
                                        ?.copyWith(color: palette.faint),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: link.url),
                                );
                                AppHaptics.selection();
                                AppToast.show(context, '链接已复制');
                              },
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                AppIcons.contentCopy,
                                size: 16,
                                color: palette.faint,
                              ),
                            ),
                            Icon(
                              AppIcons.openInNew,
                              size: 15,
                              color: palette.faint,
                            ),
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _openExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    AppToast.show(context, '无法打开该链接');
  }
}

class _StreamCursor extends StatefulWidget {
  const _StreamCursor({required this.color});

  final Color color;

  @override
  State<_StreamCursor> createState() => _StreamCursorState();
}

class _StreamCursorState extends State<_StreamCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.25,
        end: 1,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: Container(
        width: 26,
        height: 2,
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _ToolGroup extends StatelessWidget {
  const _ToolGroup({
    required this.message,
    required this.expanded,
    required this.onToggle,
    required this.onToggleStep,
  });

  final UiMessage message;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<String> onToggleStep;

  @override
  Widget build(BuildContext context) {
    final steps = message.toolSteps;
    final failed = steps.any((step) => step.status == ToolStatus.error);
    final running = steps.any((step) => step.status == ToolStatus.running);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TraceRow(
          label: '工具步骤 ${steps.length}',
          detail: running
              ? '执行中'
              : failed
              ? '有异常'
              : '已完成',
          open: expanded,
          busy: running,
          onTap: onToggle,
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: kAppCurve,
          alignment: Alignment.topCenter,
          child: !expanded
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 4, right: 4, bottom: 4),
                  child: Column(
                    children: [
                      for (var index = 0; index < steps.length; index += 1)
                        _ToolStepTile(
                          step: steps[index],
                          last: index == steps.length - 1,
                          onTap: () => onToggleStep(steps[index].id),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _ToolStepTile extends StatelessWidget {
  const _ToolStepTile({
    required this.step,
    required this.last,
    required this.onTap,
  });

  final ToolStep step;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = switch (step.status) {
      ToolStatus.error => palette.danger,
      ToolStatus.rejected => palette.warning,
      ToolStatus.running => palette.text,
      ToolStatus.stopped => palette.faint,
      _ => palette.muted,
    };
    final hasDetail = step.detail.trim().isNotEmpty;
    final risk = _riskLabel(step.risk);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                SizedBox(
                  height: 22,
                  child: Center(
                    child: Icon(
                      toolGlyphFor(step.icon),
                      size: 17,
                      color: step.status == ToolStatus.error
                          ? palette.danger
                          : palette.muted,
                    ),
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: palette.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 2 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TapScale(
                    onTap: hasDetail ? onTap : null,
                    scale: 0.995,
                    haptic: false,
                    child: SizedBox(
                      height: 22,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              step.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.labelLarge?.copyWith(
                                color: palette.text,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                          if (risk != null) ...[
                            Text(
                              risk,
                              style: context.textTheme.labelSmall?.copyWith(
                                color: palette.warning,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (step.status == ToolStatus.running)
                            TypingDots(color: color)
                          else if (step.status == ToolStatus.error)
                            Icon(AppIcons.errorOutline, size: 15, color: color)
                          else if (step.status == ToolStatus.rejected)
                            Icon(AppIcons.block, size: 14, color: color)
                          else if (step.status == ToolStatus.stopped)
                            Icon(AppIcons.stop, size: 14, color: color)
                          else if (hasDetail)
                            AnimatedRotation(
                              turns: step.open ? 0.5 : 0,
                              duration: kAppDuration,
                              child: Icon(
                                AppIcons.chevronRight,
                                size: 17,
                                color: palette.faint,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (step.summary.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      step.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.muted,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ],
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: kAppCurve,
                    alignment: Alignment.topLeft,
                    child: !step.open || !hasDetail
                        ? const SizedBox(width: double.infinity)
                        : Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                            decoration: BoxDecoration(
                              color: palette.surfaceHigh,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: SelectableText(
                              step.detail,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: palette.muted,
                                height: 1.6,
                                fontFamily: 'monospace',
                                fontSize: 11.5,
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
    );
  }

  static String? _riskLabel(String risk) {
    final value = risk.trim().toLowerCase();
    if (value != 'high' && value != 'critical') return null;
    return '高风险';
  }
}

IconData toolGlyphFor(String icon) => switch (icon) {
  'search' => AppIcons.search,
  'world' => AppIcons.publicIcon,
  'report' => AppIcons.description,
  'brain' => AppIcons.psychologyAlt,
  'file' => AppIcons.folderOpen,
  'terminal' => AppIcons.terminal,
  'browser' => AppIcons.language,
  'list' => AppIcons.checklist,
  'users' => AppIcons.groups,
  _ => AppIcons.build,
};

class _SystemMessage extends StatelessWidget {
  const _SystemMessage({required this.message});

  final UiMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.compacted) return _CompactionCard(message: message);
    final palette = context.palette;
    final isError = message.content.startsWith('错误');
    final color = isError ? palette.danger : palette.faint;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.88,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isError ? AppIcons.errorOutline : AppIcons.infoOutline,
              size: 13,
              color: color,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                message.content,
                textAlign: TextAlign.center,
                style: context.textTheme.bodySmall?.copyWith(
                  color: color,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactionCard extends StatefulWidget {
  const _CompactionCard({required this.message});

  final UiMessage message;

  @override
  State<_CompactionCard> createState() => _CompactionCardState();
}

class _CompactionCardState extends State<_CompactionCard> {
  bool _open = false;

  void _toggle() {
    AppHaptics.selection();
    setState(() => _open = !_open);
  }

  void _copy() {
    final summary = widget.message.compactSummary.trim();
    if (summary.isEmpty) return;
    Clipboard.setData(ClipboardData(text: summary));
    AppHaptics.medium();
    AppToast.show(context, '摘要已复制');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final summary = widget.message.compactSummary.trim();
    final forgotten = widget.message.compactForgotten;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(13, 11, 9, 11),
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
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.limeSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(AppIcons.layers, size: 15, color: palette.lime),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '上下文已压缩',
                      style: context.textTheme.labelLarge?.copyWith(
                        color: palette.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      forgotten > 0
                          ? '已折叠 $forgotten 条历史消息，保留摘要继续对话'
                          : '历史消息已折叠为摘要',
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.muted,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              if (summary.isNotEmpty)
                TapScale(
                  onTap: _toggle,
                  haptic: false,
                  scale: 0.9,
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Center(
                      child: AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: kAppDuration,
                        curve: kAppCurve,
                        child: Icon(
                          AppIcons.keyboardArrowDown,
                          size: 18,
                          color: palette.muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (summary.isNotEmpty)
            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: kAppCurve,
              alignment: Alignment.topLeft,
              child: !_open
                  ? const SizedBox(width: double.infinity)
                  : Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 260),
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                      decoration: BoxDecoration(
                        color: palette.surfaceHigh,
                        borderRadius: BorderRadius.circular(kRadiusMd),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          summary,
                          style: context.textTheme.bodySmall?.copyWith(
                            color: palette.muted,
                            fontSize: 12.5,
                            height: 1.6,
                          ),
                        ),
                      ),
                    ),
            ),
          if (summary.isNotEmpty && _open)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _copy,
                style: TextButton.styleFrom(
                  foregroundColor: palette.muted,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(fontSize: 11.5),
                ),
                icon: const Icon(AppIcons.contentCopy, size: 13),
                label: const Text('复制摘要'),
              ),
            ),
        ],
      ),
    );
  }
}

class PendingReplyTile extends StatelessWidget {
  const PendingReplyTile({
    super.key,
    required this.assistantName,
    required this.statusText,
    this.showHeader = true,
    this.assistantPet,
  });

  final String assistantName;
  final String statusText;
  final bool showHeader;
  final PetVisual? assistantPet;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final label = statusText.trim().isEmpty ? '正在思考…' : statusText.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              if (assistantPet != null)
                PetFace(
                  visual: assistantPet!,
                  size: 19,
                  animate: false,
                  semanticLabel: assistantName,
                )
              else
                StarGlyph(size: 15, color: palette.muted),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  assistantName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: palette.muted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            TypingDots(color: palette.faint),
            const SizedBox(width: 10),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Align(
                  key: ValueKey(label),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.bodySmall?.copyWith(
                      color: palette.muted,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
