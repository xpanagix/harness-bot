import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Transient hint shown at the top of the page. SnackBars sit above the
/// composer on mobile, so short confirmations and validation errors float
/// here instead of covering what the user is typing.
abstract final class AppToast {
  static OverlayEntry? _entry;

  static void show(BuildContext context, String text) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) showOn(overlay, text);
  }

  /// For callbacks that close their own route first; capture the overlay
  /// before popping so the toast outlives the disposed context.
  static void showOn(OverlayState overlay, String text) {
    final message = text.trim();
    if (message.isEmpty) return;
    final previous = _entry;
    _entry = null;
    previous?.remove();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) =>
          _ToastBubble(text: message, onClosed: () => _close(entry)),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  static void _close(OverlayEntry entry) {
    if (!identical(_entry, entry)) return;
    _entry = null;
    entry.remove();
  }
}

class _ToastBubble extends StatefulWidget {
  const _ToastBubble({required this.text, required this.onClosed});

  final String text;
  final VoidCallback onClosed;

  @override
  State<_ToastBubble> createState() => _ToastBubbleState();
}

class _ToastBubbleState extends State<_ToastBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    reverseDuration: const Duration(milliseconds: 150),
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, -0.35),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: kAppCurve));
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    final hold = (1600 + widget.text.length * 45).clamp(1800, 4200);
    _timer = Timer(Duration(milliseconds: hold), _hide);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _hide() {
    _timer?.cancel();
    _timer = null;
    if (!mounted) return;
    _controller.reverse().whenComplete(() {
      if (mounted) widget.onClosed();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final top = MediaQuery.paddingOf(context).top + 52;
    final card = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Semantics(
          liveRegion: true,
          container: true,
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
              decoration: BoxDecoration(
                color: palette.surfaceHigh,
                borderRadius: BorderRadius.circular(kRadiusLg),
                border: Border.all(color: palette.border),
                boxShadow: [
                  BoxShadow(
                    color: palette.shadow,
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.infoOutline, size: 16, color: palette.muted),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.text,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: palette.text,
                        fontSize: 13.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned(
      top: top,
      left: 16,
      right: 16,
      child: IgnorePointer(
        child: reduceMotion
            ? card
            : SlideTransition(
                position: _slide,
                child: FadeTransition(opacity: _controller, child: card),
              ),
      ),
    );
  }
}
