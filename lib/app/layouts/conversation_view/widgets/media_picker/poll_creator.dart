import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Asks for a new poll's choices and sends it to [controller]'s chat (`MessagesService.createPoll`). The dialog stays
/// open while the poll sends, so one the server refuses keeps what was typed.
Future<void> showPollCreator(BuildContext context, ConversationViewController controller) async {
  final service = ensureMessagesSvc(controller.chat.guid);
  final unavailable = service.pollsUnavailableReason;
  if (unavailable != null) {
    showSnackbar("Can't send a poll", unavailable, type: SnackbarType.error);
    return;
  }

  final draft = _PollDraft(service);
  await showBBDialog<void>(
    context: context,
    title: "New Poll",
    content: _PollCreatorForm(draft: draft),
    actions: [
      // Closing while it sends leaves the send running: the poll still arrives
      BBDialogAction(text: "Cancel", onPressed: () => Navigator.of(context, rootNavigator: true).pop()),
      BBDialogAction(text: "Send", isDefault: true, onPressed: () => draft.send(context)),
    ],
  );
  draft.closed = true;
}

class _PollChoice {
  _PollChoice(this.id);

  /// Keys the choice's field, so removing a choice doesn't move another's text into it
  final int id;
  String text = "";
}

/// The poll being written: its choices, always ending in an empty one to type the next into, as in Messages.
class _PollDraft {
  _PollDraft(this.service);

  final MessagesService service;
  int _nextId = 0;
  late final RxList<_PollChoice> choices = <_PollChoice>[_newChoice(), _newChoice()].obs;
  final RxBool sending = false.obs;

  /// Set once the dialog has gone, so a send that finishes after doesn't pop whatever is under it
  bool closed = false;

  _PollChoice _newChoice() => _PollChoice(_nextId++);

  void edit(_PollChoice choice, String text) {
    choice.text = text;
    if (identical(choice, choices.last) && text.trim().isNotEmpty) choices.add(_newChoice());
  }

  /// Two rows always stay, and so does the empty one at the end
  bool canRemove(_PollChoice choice) => choices.length > 2 && !identical(choice, choices.last);

  void remove(_PollChoice choice) => choices.remove(choice);

  Future<void> send(BuildContext context) async {
    if (sending.value) return;
    final options = [
      for (final c in choices)
        if (c.text.trim().isNotEmpty) c.text.trim(),
    ];
    if (options.length < 2) {
      showSnackbar("New Poll", "A poll needs at least two choices");
      return;
    }
    sending.value = true;
    try {
      await service.createPoll(options);
      // showBBDialog pushes on the root navigator; from the caller's context, Navigator.of(context) can find a nested one
      if (!closed && context.mounted) Navigator.of(context, rootNavigator: true).pop();
    } on DioException catch (e, s) {
      Logger.warn("Failed to send a poll", error: e, trace: s, tag: "PollCreator");
      showSnackbar("Couldn't send the poll", "The server didn't send it", type: SnackbarType.error);
    } finally {
      sending.value = false;
    }
  }
}

class _PollCreatorForm extends StatelessWidget {
  const _PollCreatorForm({required this.draft});

  final _PollDraft draft;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 320,
      child: Obx(() {
        final choices = draft.choices.toList();
        final sending = draft.sending.value;
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, choice) in choices.indexed)
                Padding(
                  key: ValueKey(choice.id),
                  padding: EdgeInsets.only(top: i == 0 ? 4 : 8),
                  child: TextFormField(
                    initialValue: choice.text,
                    enabled: !sending,
                    autofocus: i == 0,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: i == choices.length - 1 ? TextInputAction.done : TextInputAction.next,
                    onChanged: (text) => draft.edit(choice, text),
                    onFieldSubmitted: (_) => i == choices.length - 1 ? draft.send(context) : null,
                    decoration: InputDecoration(
                      labelText: "Choice ${i + 1}",
                      isDense: true,
                      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: colors.outline)),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: colors.primary)),
                      suffixIcon: draft.canRemove(choice)
                          ? IconButton(
                              tooltip: "Remove",
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: sending ? null : () => draft.remove(choice),
                            )
                          : null,
                    ),
                  ),
                ),
              if (sending)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator.adaptive())),
                ),
            ],
          ),
        );
      }),
    );
  }
}
