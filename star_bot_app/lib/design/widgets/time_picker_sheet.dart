import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// iOS-style wheel time picker in a bottom sheet, replacing the Material dial.
Future<TimeOfDay?> showStarTimePicker(
  BuildContext context, {
  required TimeOfDay initial,
  String title = '选择运行时间',
}) {
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (context) => _TimePickerSheet(initial: initial, title: title),
  );
}

class _TimePickerSheet extends StatefulWidget {
  const _TimePickerSheet({required this.initial, required this.title});

  final TimeOfDay initial;
  final String title;

  @override
  State<_TimePickerSheet> createState() => _TimePickerSheetState();
}

class _TimePickerSheetState extends State<_TimePickerSheet> {
  late DateTime _value = DateTime(
    2026,
    1,
    1,
    widget.initial.hour,
    widget.initial.minute,
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final textTheme = context.textTheme;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 34,
              height: 4,
              decoration: BoxDecoration(
                color: palette.faint.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 8, 0),
              child: Row(
                children: [
                  Text(
                    widget.title,
                    style: textTheme.titleLarge?.copyWith(fontSize: 19),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.muted,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Text('取消'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(
                      TimeOfDay(hour: _value.hour, minute: _value.minute),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.text,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Text(
                      '确定',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 224,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Drawn behind the wheel so the selected row stays fully legible;
                  // CupertinoPicker paints its overlay above the text.
                  Positioned(
                    left: 16,
                    right: 16,
                    height: 42,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.surfaceHigh,
                        border: Border.all(color: palette.border),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  CupertinoTheme(
                    data: CupertinoThemeData(
                      brightness: Theme.of(context).brightness,
                      textTheme: CupertinoTextThemeData(
                        pickerTextStyle: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w500,
                          color: palette.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.time,
                      use24hFormat: true,
                      initialDateTime: _value,
                      itemExtent: 44,
                      showTimeSeparator: false,
                      backgroundColor: Colors.transparent,
                      onDateTimeChanged: (value) => _value = value,
                      selectionOverlayBuilder:
                          (context, {required columnCount, required selectedIndex}) => null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}
