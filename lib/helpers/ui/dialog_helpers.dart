import 'package:bluebubbles/app/components/custom/custom_cupertino_alert_dialog.dart';
import 'package:bluebubbles/database/global/platform_file.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/helpers/types/extensions/extensions.dart';
import 'package:bluebubbles/helpers/types/helpers/misc_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/cupertino.dart' hide CupertinoAlertDialog, CupertinoDialogAction;
import 'package:flutter/material.dart';

/// A single action button for use in [showBBDialog].
class BBDialogAction {
  final String text;
  final VoidCallback? onPressed;

  /// iOS skin only — renders the button text in red (destructive style).
  final bool isDestructive;

  /// iOS skin only — renders the button text bold (default/primary action).
  final bool isDefault;

  /// Material/Samsung skin only — overrides the button text color.
  final Color? color;

  const BBDialogAction({
    required this.text,
    this.onPressed,
    this.isDestructive = false,
    this.isDefault = false,
    this.color,
  });
}

/// Shows a skin-aware dialog.
///
/// On the iOS skin this renders a [CupertinoAlertDialog]; on Material and
/// Samsung skins it renders a standard [AlertDialog].
///
/// Supply either [content] (a Widget) or [body] (a plain string) for the
/// dialog body — [content] takes precedence if both are provided.
///
/// [bodyTextAlign] controls the text alignment of the dialog body. It applies
/// directly to [body] and is also made available to [content] via a
/// [DefaultTextStyle] so custom content can opt in by inheriting it.
Future<T?> showBBDialog<T>({
  required BuildContext context,
  String? title,
  Widget? content,
  String? body,
  List<BBDialogAction> actions = const [],
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  TextAlign? bodyTextAlign,
}) {
  final skin = SettingsSvc.settings.skin.value;
  final rawBodyWidget = content ?? (body != null ? Text(body, textAlign: bodyTextAlign) : null);
  final bodyWidget = bodyTextAlign != null && rawBodyWidget != null
      ? DefaultTextStyle.merge(textAlign: bodyTextAlign, child: rawBodyWidget)
      : rawBodyWidget;

  if (skin == Skins.iOS) {
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      builder: (ctx) => CupertinoTheme(
        // Bridge Material theme brightness into the Cupertino color system so
        // CupertinoDynamicColor.resolve picks the correct light/dark variants
        // for both the dialog background and the action-button backgrounds.
        data: CupertinoThemeData(brightness: Theme.of(ctx).brightness),
        child: CupertinoAlertDialog(
          backgroundColor: Theme.of(ctx).colorScheme.surfaceContainerHighest,
          title: title != null ? Text(title) : null,
          // Wrap in a transparent Material so that Material widgets (e.g.
          // TextField) embedded in custom content can find their ancestor.
          content: bodyWidget != null ? Material(type: MaterialType.transparency, child: bodyWidget) : null,
          actions: actions
              .map(
                (a) => CupertinoDialogAction(
                  isDestructiveAction: a.isDestructive,
                  isDefaultAction: a.isDefault,
                  onPressed: a.onPressed,
                  child: Text(a.text),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  // Material / Samsung
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    useRootNavigator: true,
    builder: (ctx) => AlertDialog(
      title: title != null ? Text(title, style: ctx.textTheme.titleLarge) : null,
      content: bodyWidget,
      backgroundColor: ctx.colorScheme.surfaceContainerHighest,
      // Default AlertDialog leaves a 24px gap below the content, right above
      // the action buttons — tighten just that, leave the rest as default.
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 6),
      actions: actions
          .map(
            (a) => TextButton(
              onPressed: a.onPressed,
              child: Text(
                a.text,
                style: ctx.textTheme.bodyLarge!.copyWith(
                  color: a.color ?? ctx.colorScheme.primary,
                ),
              ),
            ),
          )
          .toList(),
    ),
  );
}

/// Convenience wrapper around [showBBDialog] for simple yes/no confirmation dialogs.
///
/// Prefer this over the deprecated [areYouSure] helper.
Future<void> showAreYouSure(
  BuildContext context, {
  Widget? content,
  String? title = "Are you sure?",
  String? noText = "No",
  String? yesText = "Yes",
  Color? noColor,
  Color? yesColor,
  /// Marks the "Yes" action as destructive — renders red on the iOS skin
  /// (via [CupertinoDialogAction.isDestructiveAction]) in addition to any
  /// [yesColor] override on Material/Samsung.
  bool yesIsDestructive = false,
  TextAlign textAlign = TextAlign.center,
  required Function onNo,
  required Function onYes,
}) {
  return showBBDialog(
    context: context,
    title: title,
    content: content,
    bodyTextAlign: textAlign,
    actions: [
      BBDialogAction(
        text: noText ?? "No",
        color: noColor,
        onPressed: () => onNo.call(),
      ),
      BBDialogAction(
        text: yesText ?? "Yes",
        color: yesColor,
        isDestructive: yesIsDestructive,
        isDefault: true,
        onPressed: () => onYes.call(),
      ),
    ],
  );
}

/// Asks for one line of text, like a name. Returns it trimmed, or null when cancelled; empty text can't be submitted.
Future<String?> showBBTextInputDialog(
  BuildContext context, {
  required String title,
  required String label,
  String? initialText,
  String confirmText = "Save",
  TextCapitalization textCapitalization = TextCapitalization.sentences,
}) {
  // The field owns its controller, so nothing here outlives the dialog's closing animation
  var text = initialText ?? "";
  void submit() {
    final trimmed = text.trim();
    // showBBDialog pushes on the root navigator; from the caller's context, Navigator.of(context) can find a nested one
    if (trimmed.isNotEmpty) Navigator.of(context, rootNavigator: true).pop(trimmed);
  }

  return showBBDialog<String>(
    context: context,
    title: title,
    content: _BBTextInputField(
      initialText: initialText,
      label: label,
      textCapitalization: textCapitalization,
      onChanged: (value) => text = value,
      onSubmitted: submit,
    ),
    actions: [
      BBDialogAction(text: "Cancel", onPressed: () => Navigator.of(context, rootNavigator: true).pop()),
      BBDialogAction(text: confirmText, isDefault: true, onPressed: submit),
    ],
  );
}

/// [showBBTextInputDialog]'s field, in the skin's style: an iOS alert's field on the iOS skin, an outlined field
/// elsewhere. Owns its controller, so nothing outlives the dialog's closing animation.
class _BBTextInputField extends StatefulWidget {
  const _BBTextInputField({
    required this.initialText,
    required this.label,
    required this.textCapitalization,
    required this.onChanged,
    required this.onSubmitted,
  });

  final String? initialText;
  final String label;
  final TextCapitalization textCapitalization;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  State<_BBTextInputField> createState() => _BBTextInputFieldState();
}

class _BBTextInputFieldState extends State<_BBTextInputField> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (SettingsSvc.settings.skin.value == Skins.iOS) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: CupertinoTextField(
          controller: _controller,
          autofocus: true,
          placeholder: widget.label,
          style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: colors.onSurface),
          placeholderStyle: Theme.of(context).textTheme.bodyLarge!.copyWith(color: colors.outline),
          cursorColor: colors.primary,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(8)),
          textCapitalization: widget.textCapitalization,
          textInputAction: TextInputAction.done,
          onChanged: widget.onChanged,
          onSubmitted: (_) => widget.onSubmitted(),
        ),
      );
    }

    return TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: widget.textCapitalization,
      textInputAction: TextInputAction.done,
      onChanged: widget.onChanged,
      onSubmitted: (_) => widget.onSubmitted(),
      decoration: InputDecoration(
        labelText: widget.label,
        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: colors.outline)),
        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: colors.primary)),
      ),
    );
  }
}

/// A single selectable option for [showBBListSelector].
class BBListSelectorOption<T> {
  final String label;
  final T value;

  /// iOS action-sheet style only — renders the option in red.
  final bool isDestructive;

  const BBListSelectorOption({
    required this.label,
    required this.value,
    this.isDestructive = false,
  });
}

/// Controls how [showBBListSelector] presents its options on the iOS skin.
/// Ignored on Material/Samsung, which always render as a scrollable list.
enum BBListSelectorIOSStyle {
  /// A bottom [CupertinoActionSheet] with one button per option — the
  /// standard iOS pattern for picking one of a short list of discrete
  /// choices (e.g. "Remind me in...").
  actionSheet,

  /// A scrolling [CupertinoPicker] wheel inside a modal with a Done/Cancel
  /// toolbar — the pattern iOS uses for date/time or continuous-value
  /// selection.
  wheel,
}

/// Shows a skin-aware single-selection list dialog.
///
/// On Material/Samsung this renders as a [showBBDialog] with [options] as a
/// scrollable list of tappable rows. On the iOS skin, [iosStyle] controls
/// whether it renders as a [CupertinoActionSheet] (default) or a scrolling
/// [CupertinoPicker] wheel.
Future<T?> showBBListSelector<T>({
  required BuildContext context,
  String? title,
  String? message,
  required List<BBListSelectorOption<T>> options,
  BBListSelectorIOSStyle iosStyle = BBListSelectorIOSStyle.actionSheet,
  String cancelText = "Cancel",
}) {
  final skin = SettingsSvc.settings.skin.value;

  if (skin == Skins.iOS) {
    return iosStyle == BBListSelectorIOSStyle.wheel
        ? _showCupertinoWheelSelector<T>(context, title: title, options: options, cancelText: cancelText)
        : _showCupertinoActionSheetSelector<T>(
            context,
            title: title,
            message: message,
            options: options,
            cancelText: cancelText,
          );
  }

  // Material / Samsung
  return showBBDialog<T>(
    context: context,
    title: title,
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(message)),
          ...options.map((option) {
            return ListTile(
              title: Text(
                option.label,
                style: context.textTheme.bodyLarge?.copyWith(
                  color: option.isDestructive ? context.colorScheme.error : null,
                ),
              ),
              // showBBDialog pushes with useRootNavigator: true, so popping must
              // target the root navigator too — otherwise Navigator.of(context)
              // (context here being the original caller's, not the dialog's own)
              // can resolve to a nested Navigator and pop the underlying page
              // instead of dismissing this dialog.
              onTap: () => Navigator.of(context, rootNavigator: true).pop(option.value),
            );
          }),
        ],
      ),
    ),
    actions: [
      BBDialogAction(text: cancelText, onPressed: () => Navigator.of(context, rootNavigator: true).pop()),
    ],
  );
}

Future<T?> _showCupertinoActionSheetSelector<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<BBListSelectorOption<T>> options,
  required String cancelText,
}) {
  final brightness = Theme.of(context).brightness;
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (ctx) => CupertinoTheme(
      data: CupertinoThemeData(brightness: brightness),
      child: CupertinoActionSheet(
        title: title != null ? Text(title) : null,
        message: message != null ? Text(message) : null,
        actions: options.map((option) {
          return CupertinoActionSheetAction(
            isDestructiveAction: option.isDestructive,
            onPressed: () => Navigator.of(ctx).pop(option.value),
            child: Text(option.label),
          );
        }).toList(),
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(cancelText),
        ),
      ),
    ),
  );
}

/// The iOS bottom-modal shell shared by the wheel selector and the date/time
/// picker: a Cancel/[title]/Done toolbar above [child], themed to the app's
/// brightness rather than the system's.
///
/// Returns `onDone()` if the user taps Done, or `null` if they cancel or
/// dismiss.
Future<T?> _showWheelModal<T>({
  required BuildContext context,
  required Widget child,
  required T Function() onDone,
  String? title,
  String cancelText = "Cancel",
  double height = 260,
}) {
  // Bridge Material theme brightness into the Cupertino color system so
  // CupertinoDynamicColor.resolve (and CupertinoTheme.of() lookups below) pick
  // the correct light/dark variant instead of falling back to the system
  // platform brightness. Read from the caller's context — the popup builder's
  // context sits above the app theme.
  final cupertinoTheme = CupertinoThemeData(brightness: Theme.of(context).brightness);
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (ctx) => CupertinoTheme(
      data: cupertinoTheme,
      child: Container(
        height: height,
        color: cupertinoTheme.scaffoldBackgroundColor,
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                CupertinoButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(cancelText),
                ),
                if (title != null) Text(title, style: cupertinoTheme.textTheme.navTitleTextStyle),
                CupertinoButton(
                  onPressed: () => Navigator.of(ctx).pop(onDone()),
                  child: const Text("Done"),
                ),
              ],
            ),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

/// Shows a skin-aware date + time picker.
///
/// On the iOS skin this is a [CupertinoDatePicker] wheel inside a
/// the shared wheel modal; on Material/Samsung it's the native date dialog
/// followed by the native time dialog.
///
/// Returns the picked [DateTime], or `null` if the user cancels (on
/// Material/Samsung, cancelling either step). [initialDate] is clamped into
/// `[firstDate, lastDate]`, which default to now and five years out.
Future<DateTime?> showBBDateTimePicker({
  required BuildContext context,
  DateTime? initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
}) async {
  final first = firstDate ?? DateTime.now();
  final last = lastDate ?? first.add(const Duration(days: 365 * 5));
  final initial = (initialDate?.isAfter(first) ?? false) ? initialDate! : first.add(const Duration(minutes: 1));

  if (SettingsSvc.settings.skin.value == Skins.iOS) {
    var picked = initial;
    return _showWheelModal<DateTime>(
      context: context,
      height: 300,
      onDone: () => picked,
      child: CupertinoDatePicker(
        initialDateTime: initial,
        minimumDate: first,
        maximumDate: last,
        mode: CupertinoDatePickerMode.dateAndTime,
        onDateTimeChanged: (dt) => picked = dt,
      ),
    );
  }

  final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      initialEntryMode: kIsDesktop ? DatePickerEntryMode.input : DatePickerEntryMode.calendar);
  if (date == null || !context.mounted) return null;

  final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      initialEntryMode: kIsDesktop ? TimePickerEntryMode.input : TimePickerEntryMode.dial);
  if (time == null) return null;

  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

Future<T?> _showCupertinoWheelSelector<T>(
  BuildContext context, {
  String? title,
  required List<BBListSelectorOption<T>> options,
  required String cancelText,
}) {
  var selectedIndex = 0;
  return _showWheelModal<T>(
    context: context,
    title: title,
    cancelText: cancelText,
    onDone: () => options[selectedIndex].value,
    child: CupertinoPicker(
      itemExtent: 36,
      onSelectedItemChanged: (index) => selectedIndex = index,
      children: options.map((o) => Center(child: Text(o.label))).toList(),
    ),
  );
}

/// A skin-aware dialog for showing the progress of a long-running operation.
///
/// Unlike [showBBDialog], this is a [Widget] rather than a one-shot show
/// function: callers typically rebuild it in place as progress advances
/// (e.g. inside an `Obx`, or after `setState`), so it needs to stay mounted
/// across content changes rather than being torn down and re-shown.
///
/// On iOS this renders as a [CupertinoAlertDialog] with an iOS-styled
/// progress indicator (a thin rounded bar when [progress] is non-null, or a
/// [CupertinoActivityIndicator] spinner when it's `null`/indeterminate). On
/// Material/Samsung it renders as a standard [AlertDialog] with a
/// [LinearProgressIndicator].
class BBProgressDialog extends StatelessWidget {
  const BBProgressDialog({
    super.key,
    required this.title,
    this.progress,
    this.body,
    this.actions = const [],
  });

  /// Dialog title. Update this as progress advances (e.g. "Syncing..." ->
  /// "Done syncing!").
  final String title;

  /// Progress value in `[0, 1]`, or `null` for an indeterminate state.
  /// Ignored when [body] is provided.
  final double? progress;

  /// Replaces the progress indicator entirely when non-null (e.g. to show
  /// an error message instead).
  final Widget? body;

  final List<BBDialogAction> actions;

  @override
  Widget build(BuildContext context) {
    final skin = SettingsSvc.settings.skin.value;

    if (skin == Skins.iOS) {
      return CupertinoTheme(
        data: CupertinoThemeData(brightness: Theme.of(context).brightness),
        child: CupertinoAlertDialog(
          backgroundColor: context.colorScheme.surfaceContainerHighest,
          title: Text(title),
          content: Material(
            type: MaterialType.transparency,
            child: body ?? _CupertinoProgressIndicator(value: progress),
          ),
          actions: actions
              .map(
                (a) => CupertinoDialogAction(
                  isDestructiveAction: a.isDestructive,
                  isDefaultAction: a.isDefault,
                  onPressed: a.onPressed,
                  child: Text(a.text),
                ),
              )
              .toList(),
        ),
      );
    }

    // Material / Samsung
    return AlertDialog(
      title: Text(title, style: context.textTheme.titleLarge),
      backgroundColor: context.colorScheme.surfaceContainerHighest,
      content: body ??
          SizedBox(
            height: 5,
            child: Center(
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: context.colorScheme.outline,
                valueColor: AlwaysStoppedAnimation<Color>(context.colorScheme.primary),
              ),
            ),
          ),
      actions: actions
          .map(
            (a) => TextButton(
              onPressed: a.onPressed,
              child: Text(
                a.text,
                style: context.textTheme.bodyLarge!.copyWith(color: a.color ?? context.colorScheme.primary),
              ),
            ),
          )
          .toList(),
    );
  }
}

/// An iOS-styled progress indicator for [BBProgressDialog]: a thin rounded
/// bar using Cupertino colors when [value] is non-null, or a native spinner
/// when it's `null` (indeterminate).
class _CupertinoProgressIndicator extends StatelessWidget {
  const _CupertinoProgressIndicator({this.value});

  final double? value;

  @override
  Widget build(BuildContext context) {
    if (value == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: CupertinoActivityIndicator(),
      );
    }

    final activeColor = CupertinoTheme.of(context).primaryColor;
    final trackColor = CupertinoDynamicColor.resolve(CupertinoColors.systemFill, context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: LinearProgressIndicator(
            value: value,
            backgroundColor: trackColor,
            valueColor: AlwaysStoppedAnimation<Color>(activeColor),
          ),
        ),
      ),
    );
  }
}

// BuildContext extensions for convenient theme access inside this file
extension _ContextTheme on BuildContext {
  TextTheme get textTheme => Theme.of(this).textTheme;
  ColorScheme get colorScheme => Theme.of(this).colorScheme;
}

/// Attachments over this size get a warning before they're sent. Apple publishes no iMessage attachment limit: about
/// 100 MB is the commonly reported figure, and Messages on a Mac called a 119.5 MB file too large.
const int largeAttachmentWarningBytes = 100 * 1000 * 1000;

/// Before sending [files], warns when any is over [largeAttachmentWarningBytes]: iMessage may refuse it, and only
/// after the whole file has been uploaded to the server. Returns whether to go ahead with the send. A warning, not a
/// block, since the limit isn't published.
Future<bool> confirmLargeAttachments(BuildContext context, Iterable<PlatformFile> files) async {
  final large = files.where((f) => f.size > largeAttachmentWarningBytes).toList();
  if (large.isEmpty) return true;

  final list = large.map((f) => "${f.name} (${f.size.toDouble().getFriendlySize()})").join("\n");
  final send = await showBBDialog<bool>(
    context: context,
    title: large.length == 1 ? "Large Attachment" : "Large Attachments",
    body: "$list\n\niMessage may refuse attachments over about 100 MB, and you'd only find out once "
        "${large.length == 1 ? "it's" : "they're"} uploaded to your server. Send anyway?",
    actions: [
      BBDialogAction(text: "Cancel", onPressed: () => Navigator.of(context, rootNavigator: true).pop(false)),
      BBDialogAction(
        text: "Send Anyway",
        isDefault: true,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
      ),
    ],
  );
  return send ?? false;
}
