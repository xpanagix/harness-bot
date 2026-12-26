import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

class PageNav extends StatelessWidget {
  const PageNav({
    super.key,
    required this.title,
    required this.onBack,
    this.leading,
    this.trailing,
    this.subtitle,
  });

  final String title;
  final VoidCallback onBack;
  final Widget? leading;
  final Widget? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          const SizedBox(width: 6),
          IconButton(
            onPressed: onBack,
            icon: Icon(AppIcons.back, size: 19, color: palette.text),
          ),
          ?leading,
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.titleMedium?.copyWith(fontSize: 17),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: palette.faint,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}
