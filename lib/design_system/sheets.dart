import 'package:flutter/material.dart';

/// The app's modal bottom sheet. Use it instead of [showModalBottomSheet].
///
/// Android 15+ draws the app edge-to-edge, and Flutter's sheet only keeps
/// clear of the status bar ([useSafeArea] skips the bottom on purpose), so
/// a plain sheet puts its last button under the system nav bar. This one
/// lifts the content above it while the sheet colour still runs to the
/// screen edge.
///
/// Sheets with text fields keep adding `viewInsets.bottom` for the keyboard
/// themselves; the nav-bar padding drops to zero while the keyboard covers
/// it, so the two never stack.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  Color? backgroundColor,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: backgroundColor,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: builder(sheetContext),
    ),
  );
}
