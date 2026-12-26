import 'package:flutter/material.dart';

import '../../../../theme/app_theme.dart';
import '../../domain/chat_models.dart';
import 'common.dart';

class ApprovalCard extends StatefulWidget {
  const ApprovalCard({
    super.key,
    required this.approvals,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final List<UiApproval> approvals;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  State<ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<ApprovalCard> {
  bool _open = false;

  @override
  void didUpdateWidget(covariant ApprovalCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.approvals.isEmpty && widget.approvals.isNotEmpty) {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final first = widget.approvals.first;
    final highRisk = widget.approvals.any(
      (item) => item.risk.toLowerCase() == 'high',
    );
    final accent = highRisk ? palette.danger : palette.warning;

    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(kRadiusXl),
        border: Border.all(color: palette.border),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: 0.4),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    AppIcons.shield,
                    size: 18,
                    color: highRisk ? palette.danger : palette.text,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            widget.approvals.length > 1
                                ? '${widget.approvals.length} 个操作待确认'
                                : '操作待确认',
                            style: context.textTheme.titleMedium?.copyWith(
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SoftChip(
                            label: highRisk ? '高风险' : '需确认',
                            color: accent,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${first.toolName} · ${first.summary.isEmpty ? '准备执行操作' : first.summary}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: palette.muted,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _open = !_open),
                  icon: AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: kAppDuration,
                    child: Icon(
                      AppIcons.keyboardArrowDown,
                      size: 20,
                      color: palette.faint,
                    ),
                  ),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: kAppCurve,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    padding: const EdgeInsets.all(12),
                    constraints: const BoxConstraints(maxHeight: 240),
                    decoration: BoxDecoration(
                      color: palette.surfaceHigh,
                      borderRadius: BorderRadius.circular(kRadiusMd),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (
                            var index = 0;
                            index < widget.approvals.length;
                            index += 1
                          ) ...[
                            if (index > 0)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Divider(
                                  height: 1,
                                  color: palette.border,
                                ),
                              ),
                            Text(
                              widget.approvals[index].summary.isEmpty
                                  ? widget.approvals[index].toolName
                                  : widget.approvals[index].summary,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: palette.text,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (widget.approvals[index].thought.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                '思考：${widget.approvals[index].thought}',
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: palette.muted,
                                  height: 1.5,
                                ),
                              ),
                            ],
                            if (widget
                                .approvals[index]
                                .actionText
                                .isNotEmpty) ...[
                              const SizedBox(height: 6),
                              SelectableText(
                                widget.approvals[index].actionText,
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: palette.muted,
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: _Button(
                    label: '拒绝',
                    foreground: palette.text,
                    background: palette.surfaceHigh,
                    border: palette.border,
                    onTap: widget.busy ? null : widget.onReject,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: _Button(
                    label: widget.busy ? '处理中…' : '允许执行',
                    foreground: palette.onLimeFill,
                    background: palette.limeFill,
                    onTap: widget.busy ? null : widget.onApprove,
                    busy: widget.busy,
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

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.foreground,
    required this.background,
    required this.onTap,
    this.border,
    this.busy = false,
  });

  final String label;
  final Color foreground;
  final Color background;
  final Color? border;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return TapScale(
      onTap: onTap,
      scale: 0.97,
      haptic: false,
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(kRadiusPill),
          border: border == null ? null : Border.all(color: border!),
        ),
        child: Center(
          child: busy
              ? SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: foreground,
                  ),
                )
              : Text(
                  label,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }
}
