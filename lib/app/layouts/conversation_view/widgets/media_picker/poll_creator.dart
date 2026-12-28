import 'dart:math';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/network/server_refusal.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Writes a new poll for [controller]'s chat and sends it (`MessagesService.createPoll`): a bottom sheet on mobile, a
/// dialog on desktop. It stays open while the poll sends, so one the server refuses keeps what was typed.
///
/// Polls on macOS 26 have no title (Messages neither sets nor shows one, and drops it from its own updates), so the
/// optional question goes out as a text message just before the poll.
Future<void> showPollCreator(BuildContext context, ConversationViewController controller) async {
  final service = ensureMessagesSvc(controller.chat.guid);
  final unavailable = service.pollsUnavailableReason;
  if (unavailable != null) {
    showSnackbar("Can't send a poll", unavailable, type: SnackbarType.error);
    return;
  }

  final background = context.theme.colorScheme.surfaceContainerHighest;
  if (AppLayout.usesDesktopUi(context)) {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => Dialog(
        backgroundColor: background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 600),
          child: _PollCreator(service: service),
        ),
      ),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheetContext) => Padding(
      // Above the keyboard, and no taller than the space left beside it
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85),
        child: _PollCreator(service: service),
      ),
    ),
  );
}

/// One choice being written, with its field's controller and focus.
class _PollChoice {
  _PollChoice(this.id);

  /// Keys the choice's row, so removing a choice doesn't move another's text into it
  final int id;
  final TextEditingController controller = TextEditingController();
  final FocusNode focus = FocusNode();

  String get text => controller.text.trim();
  bool get hasText => text.isNotEmpty;

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

class _PollCreator extends StatefulWidget {
  const _PollCreator({required this.service});

  final MessagesService service;

  @override
  State<_PollCreator> createState() => _PollCreatorState();
}

/// The choices always end in an empty one to type the next into, as in Messages. A choice emptied above it goes once
/// you leave it.
class _PollCreatorState extends State<_PollCreator> with ThemeHelpers {
  final RxList<_PollChoice> _choices = <_PollChoice>[].obs;

  /// Removed choices, disposed with the sheet: a removed row's field can still hold its controller for a frame
  final List<_PollChoice> _removed = [];

  /// How many choices have text; two can send
  final RxInt _filled = 0.obs;
  final RxBool _sending = false.obs;
  int _nextId = 0;

  /// Sent as a message ahead of the poll, when there is one
  final TextEditingController _question = TextEditingController();
  final FocusNode _questionFocus = FocusNode();

  static const int _minChoices = 2;

  bool get _canSend => _filled.value >= _minChoices && !_sending.value;

  @override
  void initState() {
    super.initState();
    _choices.addAll([_newChoice(), _newChoice()]);
  }

  @override
  void dispose() {
    for (final choice in [..._choices, ..._removed]) {
      choice.dispose();
    }
    _question.dispose();
    _questionFocus.dispose();
    super.dispose();
  }

  _PollChoice _newChoice() {
    final choice = _PollChoice(_nextId++);
    choice.focus.addListener(() {
      if (choice.focus.hasFocus || choice.hasText) return;
      // After the frame: focus also moves while the sheet is closing, and the list mustn't change under that
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_sending.value && !choice.focus.hasFocus && !choice.hasText && _canRemove(choice)) {
          _remove(choice, refocus: false);
        }
      });
    });
    return choice;
  }

  void _onChanged(_PollChoice choice) {
    _filled.value = _choices.where((c) => c.hasText).length;
    if (identical(choice, _choices.last) && choice.hasText) _choices.add(_newChoice());
  }

  /// The two first rows stay, and so does the empty one at the end
  bool _canRemove(_PollChoice choice) => _choices.length > _minChoices && !identical(choice, _choices.last);

  void _remove(_PollChoice choice, {bool refocus = true}) {
    final i = _choices.indexOf(choice);
    if (i < 0) return;
    _choices.removeAt(i);
    _removed.add(choice);
    _filled.value = _choices.where((c) => c.hasText).length;
    if (refocus) _choices[min(i, _choices.length - 1)].focus.requestFocus();
  }

  /// The keyboard's action: on to the next choice, or send from the last
  void _onSubmitted(_PollChoice choice) {
    final i = _choices.indexOf(choice);
    if (i >= 0 && i < _choices.length - 1) {
      _choices[i + 1].focus.requestFocus();
    } else if (_canSend) {
      _send();
    }
  }

  Future<void> _send() async {
    if (!_canSend) return;
    final options = [
      for (final c in _choices)
        if (c.hasText) c.text,
    ];
    _sending.value = true;
    try {
      await widget.service.createPoll(options, question: _question.text.trim());
      if (mounted) Navigator.of(context).pop();
    } on PollQuestionNotSentException {
      // It's in the conversation as a failed message to retry, so sending again mustn't send it a second time
      _question.clear();
      showSnackbar(
        "Couldn't send the question",
        "The poll wasn't sent. Retry the question in the conversation, then send the poll.",
        type: SnackbarType.error,
      );
    } catch (e, s) {
      Logger.warn("Failed to send a poll", error: e, trace: s, tag: "PollCreator");
      showSnackbar(
        "Couldn't send the poll",
        ServerRefusal.from(e).message ?? "The server didn't send it",
        type: SnackbarType.error,
      );
    } finally {
      if (mounted) _sending.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colorScheme;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _questionField(context),
                  const SizedBox(height: 10),
                  DecoratedBox(
                    decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(20)),
                    child: Padding(padding: const EdgeInsets.all(12), child: _choiceList(context)),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "A question is sent as a message just before the poll. Everyone in the chat can vote and add "
                    "choices.",
                    textAlign: TextAlign.center,
                    style: context.theme.textTheme.bodySmall!.copyWith(color: scheme.outline),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final textTheme = context.theme.textTheme;
    final title = Text(
      "New Poll",
      textAlign: TextAlign.center,
      style: (iOS ? textTheme.titleMedium : textTheme.titleLarge)!.copyWith(fontWeight: FontWeight.w600),
    );
    void cancel() => Navigator.of(context).pop();

    if (iOS) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
        child: Row(
          children: [
            CupertinoButton(onPressed: cancel, child: const Text("Cancel")),
            Expanded(child: title),
            Obx(
              () => _sending.value
                  ? const Padding(padding: EdgeInsets.symmetric(horizontal: 28), child: CupertinoActivityIndicator())
                  : CupertinoButton(
                      onPressed: _canSend ? _send : null,
                      child: const Text("Send", style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
      child: Row(
        children: [
          IconButton(tooltip: "Cancel", onPressed: cancel, icon: const Icon(Icons.close)),
          const SizedBox(width: 4),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: title),
          ),
          Obx(
            () => _sending.value
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22),
                    child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : FilledButton(onPressed: _canSend ? _send : null, child: const Text("Send")),
          ),
        ],
      ),
    );
  }

  /// The optional question, in a box of its own above the poll, as it will be a message of its own
  Widget _questionField(BuildContext context) {
    final scheme = context.theme.colorScheme;
    final style = context.theme.textTheme.bodyLarge!.copyWith(color: scheme.onSurface);
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Obx(
          () => _SkinTextField(
            controller: _question,
            focus: _questionFocus,
            hint: "Question (optional)",
            style: style,
            hintStyle: style.copyWith(color: scheme.onSurface.withValues(alpha: 0.45)),
            iOS: iOS,
            enabled: !_sending.value,
            autofocus: true,
            maxLines: 4,
            action: TextInputAction.next,
            onSubmitted: () => _choices.first.focus.requestFocus(),
          ),
        ),
      ),
    );
  }

  /// The choices, drawn like the poll's own rows
  Widget _choiceList(BuildContext context) {
    final textColor = context.theme.colorScheme.onSurface;
    final subtle = textColor.withValues(alpha: 0.6);
    return Obx(() {
      final choices = _choices.toList();
      final sending = _sending.value;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(iOS ? CupertinoIcons.chart_bar_alt_fill : Icons.poll_outlined, size: 15, color: subtle),
              const SizedBox(width: 6),
              Text(
                "Poll",
                style: context.theme.textTheme.labelMedium!.copyWith(color: subtle, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final (i, choice) in choices.indexed)
            Padding(
              key: ValueKey(choice.id),
              padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
              child: _ChoiceRow(
                choice: choice,
                hint: i >= _minChoices && i == choices.length - 1 ? "Add a choice" : "Choice ${i + 1}",
                isLast: i == choices.length - 1,
                enabled: !sending,
                iOS: iOS,
                textColor: textColor,
                onChanged: () => _onChanged(choice),
                onSubmitted: () => _onSubmitted(choice),
                onRemove: _canRemove(choice) && !sending ? () => _remove(choice) : null,
              ),
            ),
        ],
      );
    });
  }
}

/// One choice's row: the poll row's empty tick, a borderless field in the skin's style, and a remove button.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.choice,
    required this.hint,
    required this.isLast,
    required this.enabled,
    required this.iOS,
    required this.textColor,
    required this.onChanged,
    required this.onSubmitted,
    this.onRemove,
  });

  final _PollChoice choice;
  final String hint;
  final bool isLast;
  final bool enabled;
  final bool iOS;
  final Color textColor;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final subtle = textColor.withValues(alpha: 0.45);
    final style = context.theme.textTheme.bodyLarge!.copyWith(color: textColor);
    final hintStyle = style.copyWith(color: subtle);
    final field = _SkinTextField(
      controller: choice.controller,
      focus: choice.focus,
      hint: hint,
      style: style,
      hintStyle: hintStyle,
      iOS: iOS,
      enabled: enabled,
      action: isLast ? TextInputAction.done : TextInputAction.next,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(iOS ? 10 : 12),
      child: ColoredBox(
        color: textColor.withValues(alpha: 0.06),
        child: Padding(
          padding: EdgeInsets.only(left: 10, right: onRemove == null ? 10 : 0),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: textColor.withValues(alpha: 0.3), width: 1.5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: field),
              if (onRemove != null)
                IconButton(
                  tooltip: "Remove",
                  onPressed: onRemove,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(iOS ? CupertinoIcons.xmark_circle_fill : Icons.cancel, size: 18, color: subtle),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A borderless field in the skin's style: `CupertinoTextField` on the iOS skin, a collapsed `TextField` elsewhere, so
/// neither skin shows the other's chrome.
class _SkinTextField extends StatelessWidget {
  const _SkinTextField({
    required this.controller,
    required this.focus,
    required this.hint,
    required this.style,
    required this.hintStyle,
    required this.iOS,
    required this.enabled,
    required this.action,
    required this.onSubmitted,
    this.onChanged,
    this.autofocus = false,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final TextStyle style;
  final TextStyle hintStyle;
  final bool iOS;
  final bool enabled;
  final TextInputAction action;
  final VoidCallback onSubmitted;
  final VoidCallback? onChanged;
  final bool autofocus;
  final int maxLines;

  static const EdgeInsets _padding = EdgeInsets.symmetric(vertical: 11);

  @override
  Widget build(BuildContext context) {
    if (iOS) {
      return CupertinoTextField(
        controller: controller,
        focusNode: focus,
        enabled: enabled,
        autofocus: autofocus,
        minLines: 1,
        maxLines: maxLines,
        decoration: null,
        padding: _padding,
        placeholder: hint,
        placeholderStyle: hintStyle,
        style: style,
        cursorColor: context.theme.colorScheme.primary,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: action,
        onChanged: (_) => onChanged?.call(),
        onSubmitted: (_) => onSubmitted(),
      );
    }

    return Padding(
      padding: _padding,
      child: TextField(
        controller: controller,
        focusNode: focus,
        enabled: enabled,
        autofocus: autofocus,
        minLines: 1,
        maxLines: maxLines,
        decoration: InputDecoration.collapsed(hintText: hint, hintStyle: hintStyle),
        style: style,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: action,
        onChanged: (_) => onChanged?.call(),
        onSubmitted: (_) => onSubmitted(),
      ),
    );
  }
}
