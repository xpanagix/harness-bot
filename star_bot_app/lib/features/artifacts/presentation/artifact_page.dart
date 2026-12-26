import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/markdown_media.dart';
import '../../../theme/app_theme.dart';
import '../../chat/presentation/widgets/image_viewer.dart';
import '../../chat/presentation/widgets/markdown_body.dart';
import '../../shared/presentation/page_nav.dart';
import 'package:star_bot_app/core/haptics.dart';

const _imageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'svg'};

class ArtifactPage extends ConsumerStatefulWidget {
  const ArtifactPage({super.key, required this.sessionId, required this.path});

  final String sessionId;
  final String path;

  @override
  ConsumerState<ArtifactPage> createState() => _ArtifactPageState();
}

class _ArtifactPageState extends ConsumerState<ArtifactPage> {
  String? _text;
  String? _error;
  bool _loading = true;
  bool _truncated = false;
  int? _size;

  String get _name => widget.path.split('/').last;

  String get _ext {
    final index = _name.lastIndexOf('.');
    if (index <= 0) return '';
    return _name.substring(index + 1).toLowerCase();
  }

  bool get _isMarkdown => const {'md', 'markdown', 'mdx'}.contains(_ext);

  bool get _isImage => _imageExts.contains(_ext);

  String get _url =>
      ref.read(apiClientProvider).artifactUrl(widget.sessionId, widget.path);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = ref.read(apiClientProvider);
    try {
      if (!_isImage) {
        final result = await api.artifactText(widget.sessionId, widget.path);
        if (!mounted) return;
        setState(() {
          _text = result.text;
          _truncated = result.truncated;
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
      }
      try {
        final list = await api.artifacts(widget.sessionId);
        if (!mounted) return;
        for (final item in list) {
          if (item.path == widget.path) {
            setState(() => _size = item.size);
            break;
          }
        }
      } catch (_) {}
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

  void _copyContent() {
    final text = _text;
    if (text == null || text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    AppHaptics.selection();
    _snack('内容已复制');
  }

  void _copyLink() {
    Clipboard.setData(ClipboardData(text: _url));
    AppHaptics.selection();
    _snack('链接已复制');
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.tryParse(_url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) _snack('无法打开该链接');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageNav(
              title: '产物预览',
              subtitle: _name,
              onBack: () => context.pop(),
              trailing: IconButton(
                onPressed: _loading ? null : _load,
                icon: Icon(AppIcons.refresh, size: 19, color: palette.muted),
              ),
            ),
            _Head(
              name: _name,
              path: widget.path,
              sizeLabel: _size == null ? '' : formatBytes(_size!),
              truncated: _truncated,
            ),
            Expanded(child: _buildBody(context)),
            _Actions(
              canCopy: (_text ?? '').isNotEmpty,
              onCopy: _copyContent,
              onLink: _copyLink,
              onOpen: _openInBrowser,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final palette = context.palette;
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: palette.lime,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '正在读取文件…',
              style: context.textTheme.bodySmall?.copyWith(
                color: palette.muted,
              ),
            ),
          ],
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
              Icon(AppIcons.errorOutline, size: 30, color: palette.danger),
              const SizedBox(height: 12),
              Text(
                '读取失败',
                style: context.textTheme.titleMedium?.copyWith(fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: context.textTheme.bodySmall?.copyWith(
                  color: palette.muted,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _load,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.surfaceHigh,
                  foregroundColor: palette.text,
                  minimumSize: const Size(0, 40),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                ),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_isImage) {
      return GestureDetector(
        onTap: () => showImageViewer(context, urls: [_url]),
        child: InteractiveViewer(
          minScale: 0.8,
          maxScale: 4,
          child: Center(
            child: CachedNetworkImage(
              imageUrl: _url,
              fit: BoxFit.contain,
              placeholder: (context, value) => const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              errorWidget: (context, value, error) =>
                  Icon(AppIcons.brokenImage, size: 34, color: palette.faint),
            ),
          ),
        ),
      );
    }
    final raw = _text ?? '';
    if (raw.isEmpty) {
      return Center(
        child: Text(
          '文件是空的',
          style: context.textTheme.bodySmall?.copyWith(color: palette.muted),
        ),
      );
    }
    if (_isMarkdown) {
      final images = extractMarkdownImages(raw);
      final body = stripMarkdownImages(raw).trim();
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (body.isNotEmpty) MarkdownBody(body),
          if (images.isNotEmpty) ...[
            const SizedBox(height: 12),
            _MarkdownMedia(images: images, sessionId: widget.sessionId),
          ],
        ],
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      child: SelectableText(
        raw,
        style: context.textTheme.bodySmall?.copyWith(
          color: palette.text,
          fontSize: 12.5,
          height: 1.65,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head({
    required this.name,
    required this.path,
    required this.sizeLabel,
    required this.truncated,
  });

  final String name;
  final String path;
  final String sizeLabel;
  final bool truncated;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusLg),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: palette.limeSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(AppIcons.description, size: 18, color: palette.lime),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (path != name) ...[
                  const SizedBox(height: 3),
                  Text(
                    path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.faint,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (sizeLabel.isNotEmpty)
            Text(
              sizeLabel,
              style: context.textTheme.labelSmall?.copyWith(
                color: palette.muted,
              ),
            ),
          if (truncated) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: palette.warningSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '已截断',
                style: context.textTheme.labelSmall?.copyWith(
                  color: palette.warning,
                  fontSize: 9,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.canCopy,
    required this.onCopy,
    required this.onLink,
    required this.onOpen,
  });

  final bool canCopy;
  final VoidCallback onCopy;
  final VoidCallback onLink;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.bg.withValues(alpha: 0), palette.bg],
          stops: const [0, 0.3],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: canCopy ? onCopy : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.text,
                  side: BorderSide(color: palette.border),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                ),
                icon: const Icon(AppIcons.contentCopy, size: 16),
                label: const Text('复制内容'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: onLink,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.limeFill,
                  foregroundColor: palette.onLimeFill,
                  elevation: 0,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                ),
                icon: const Icon(AppIcons.link, size: 16),
                label: const Text('复制链接'),
              ),
            ),
            const SizedBox(width: 10),
            IconButton(
              onPressed: onOpen,
              style: IconButton.styleFrom(
                backgroundColor: palette.surfaceHigh,
                minimumSize: const Size(44, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(kRadiusMd),
                ),
              ),
              icon: Icon(AppIcons.openInNew, size: 18, color: palette.text),
            ),
          ],
        ),
      ),
    );
  }
}

class _MarkdownMedia extends ConsumerWidget {
  const _MarkdownMedia({required this.images, required this.sessionId});

  final List<MarkdownImage> images;
  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final api = ref.read(apiClientProvider);
    final urls = [
      for (final image in images) api.resolveImageUrl(sessionId, image.url),
    ].where((url) => url.isNotEmpty).toList();
    if (urls.isEmpty) return const SizedBox.shrink();
    final visible = math.min(urls.length, 6);
    return LayoutBuilder(
      builder: (context, constraints) {
        final single = urls.length == 1;
        final columns = single ? 1 : (urls.length == 2 ? 2 : 3);
        const gap = 6.0;
        final tileWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        final tileHeight = single
            ? math.min(220.0, constraints.maxWidth * 0.62)
            : tileWidth;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var index = 0; index < visible; index += 1)
              GestureDetector(
                onTap: () =>
                    showImageViewer(context, urls: urls, initialIndex: index),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kRadiusMd),
                  child: SizedBox(
                    width: tileWidth,
                    height: tileHeight,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Container(color: palette.surfaceHigh),
                        CachedNetworkImage(
                          imageUrl: urls[index],
                          fit: BoxFit.cover,
                          errorWidget: (context, value, error) => Icon(
                            AppIcons.brokenImage,
                            color: palette.muted,
                            size: 20,
                          ),
                        ),
                        if (index == visible - 1 && urls.length > visible)
                          Container(
                            color: Colors.black.withValues(alpha: 0.55),
                            alignment: Alignment.center,
                            child: Text(
                              '+${urls.length - visible}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
