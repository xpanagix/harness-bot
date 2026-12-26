import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/network/api_models.dart';
import '../../../../core/providers.dart';
import '../../../../core/utils/format.dart';
import '../../../../theme/app_theme.dart';
import 'common.dart';
import 'image_viewer.dart';
import 'package:star_bot_app/core/haptics.dart';

const _imageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'svg'};

const _textExts = {
  'txt',
  'md',
  'markdown',
  'mdx',
  'csv',
  'json',
  'yaml',
  'yml',
  'log',
  'html',
  'htm',
  'xml',
  'dart',
  'py',
  'js',
  'ts',
  'tsx',
  'jsx',
  'java',
  'kt',
  'go',
  'rs',
  'c',
  'cpp',
  'h',
  'hpp',
  'sh',
  'toml',
  'ini',
  'cfg',
  'sql',
  'rb',
  'php',
  'swift',
  'patch',
  'diff',
};

String _extOf(String path) {
  final name = path.split('/').last;
  final index = name.lastIndexOf('.');
  if (index <= 0) return '';
  return name.substring(index + 1).toLowerCase();
}

bool isImageArtifact(String path) => _imageExts.contains(_extOf(path));

bool isTextArtifact(String path) => _textExts.contains(_extOf(path));

Future<void> showArtifactsSheet(
  BuildContext context, {
  required String sessionId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => _ArtifactsSheet(sessionId: sessionId),
  );
}

class _ArtifactsSheet extends ConsumerStatefulWidget {
  const _ArtifactsSheet({required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<_ArtifactsSheet> createState() => _ArtifactsSheetState();
}

class _ArtifactsSheetState extends ConsumerState<_ArtifactsSheet> {
  List<ArtifactInfo>? _items;
  String? _error;
  bool _loading = true;
  String? _toast;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  void _showToast(String text) {
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref
          .read(apiClientProvider)
          .artifacts(widget.sessionId);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  void _openText(ArtifactInfo item) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push(
      Uri(
        path: '/artifact',
        queryParameters: {'sessionId': widget.sessionId, 'path': item.path},
      ).toString(),
    );
  }

  void _openImage(ArtifactInfo item) {
    final images = (_items ?? const <ArtifactInfo>[])
        .where((one) => isImageArtifact(one.path))
        .toList();
    final index = images.indexWhere((one) => one.path == item.path);
    final urls = [
      for (final image in images)
        ref.read(apiClientProvider).artifactUrl(widget.sessionId, image.path),
    ];
    showImageViewer(context, urls: urls, initialIndex: index < 0 ? 0 : index);
  }

  void _openOther(ArtifactInfo item) {
    final palette = context.palette;
    final url = ref
        .read(apiClientProvider)
        .artifactUrl(widget.sessionId, item.path);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(kRadiusXl),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(child: SheetHandle()),
                const SizedBox(height: 16),
                Text(
                  item.path.split('/').last,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.titleMedium?.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.path} · ${formatBytes(item.size)}',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: palette.muted,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          final uri = Uri.tryParse(url);
                          if (uri == null) return;
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.limeFill,
                          foregroundColor: palette.onLimeFill,
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(kRadiusMd),
                          ),
                        ),
                        icon: const Icon(AppIcons.openInNew, size: 16),
                        label: const Text('用浏览器打开'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: url));
                          AppHaptics.selection();
                          Navigator.of(context).pop();
                          _showToast('链接已复制');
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

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final items = _items ?? const <ArtifactInfo>[];
    final empty = !_loading && _error == null && items.isEmpty;
    final height = MediaQuery.sizeOf(context).height * (empty ? 0.4 : 0.68);
    return SizedBox(
      height: height,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              const SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: palette.limeSoft,
                        borderRadius: BorderRadius.circular(kRadiusXs),
                      ),
                      child: Icon(
                        AppIcons.folderOpen,
                        size: 18,
                        color: palette.lime,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '产物',
                            style: context.textTheme.titleMedium?.copyWith(
                              fontSize: 17,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _loading
                                ? '正在读取工作区…'
                                : '当前会话工作区 · ${items.length} 个文件',
                            style: context.textTheme.labelSmall?.copyWith(
                              color: palette.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _loading ? null : _load,
                      icon: Icon(
                        AppIcons.refresh,
                        size: 19,
                        color: palette.muted,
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
              if (_toast != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _toast!,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: palette.lime,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                AppIcons.cloudOff,
                                size: 28,
                                color: palette.faint,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '读取产物失败',
                                style: context.textTheme.bodyMedium?.copyWith(
                                  color: palette.muted,
                                ),
                              ),
                              const SizedBox(height: 12),
                              SoftChip(
                                label: '重试',
                                icon: AppIcons.refresh,
                                onTap: _load,
                              ),
                            ],
                          ),
                        ),
                      )
                    : items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            '这个会话还没有产物。\nAgent 写出的报告、图片和文件会出现在这里。',
                            textAlign: TextAlign.center,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: palette.muted,
                              height: 1.7,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          return _ArtifactTile(
                            item: item,
                            imageUrl: isImageArtifact(item.path)
                                ? ref
                                      .read(apiClientProvider)
                                      .artifactUrl(widget.sessionId, item.path)
                                : null,
                            onTap: () {
                              AppHaptics.selection();
                              if (isImageArtifact(item.path)) {
                                _openImage(item);
                              } else if (isTextArtifact(item.path)) {
                                _openText(item);
                              } else {
                                _openOther(item);
                              }
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtifactTile extends StatelessWidget {
  const _ArtifactTile({
    required this.item,
    required this.imageUrl,
    required this.onTap,
  });

  final ArtifactInfo item;
  final String? imageUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final name = item.path.split('/').last;
    final ext = _extOf(item.path);
    return TapScale(
      onTap: onTap,
      scale: 0.99,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        decoration: BoxDecoration(
          color: palette.surfaceHigh.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(kRadiusXs),
              child: SizedBox(
                width: 40,
                height: 40,
                child: imageUrl != null
                    ? CachedNetworkImage(
                        imageUrl: imageUrl!,
                        fit: BoxFit.cover,
                        placeholder: (context, value) =>
                            Container(color: palette.surfaceHigh),
                        errorWidget: (context, value, error) =>
                            _icon(palette, AppIcons.brokenImage),
                      )
                    : _icon(palette, _iconFor(ext)),
              ),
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
                    style: context.textTheme.bodySmall?.copyWith(
                      color: palette.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$ext · ${formatBytes(item.size)}',
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.faint,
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

  Widget _icon(StarPalette palette, IconData icon) {
    return Container(
      color: palette.surfaceHigh,
      alignment: Alignment.center,
      child: Icon(icon, size: 18, color: palette.muted),
    );
  }

  static IconData _iconFor(String ext) {
    return switch (ext) {
      'md' ||
      'markdown' ||
      'mdx' ||
      'pdf' ||
      'doc' ||
      'docx' => AppIcons.description,
      'csv' || 'xls' || 'xlsx' => AppIcons.tableChart,
      'json' || 'yaml' || 'yml' || 'toml' => AppIcons.dataObject,
      'py' ||
      'js' ||
      'ts' ||
      'dart' ||
      'java' ||
      'go' ||
      'rs' ||
      'sh' => AppIcons.code,
      'png' || 'jpg' || 'jpeg' || 'gif' || 'webp' => AppIcons.image,
      _ => isTextArtifact(ext) ? AppIcons.article : AppIcons.insertDriveFile,
    };
  }
}
