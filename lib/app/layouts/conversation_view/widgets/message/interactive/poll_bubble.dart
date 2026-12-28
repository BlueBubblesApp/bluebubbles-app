import 'dart:async';

import 'package:bluebubbles/app/components/avatars/contact_avatar_widget.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_bubble.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_clone_scope.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/state/poll_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show Poll, PollOption, PollVote;
import 'package:bluebubbles/services/network/server_refusal.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:get/get.dart';

/// A poll from Apple's Polls app (macOS 26 / iOS 26): its choices, how many voted for each and who, and your own
/// votes ticked. Drawn by the poll's newest state; the states it replaced are hidden (`AppSessionTypes.isEarlierTurn`).
///
/// The choices and votes come from the poll's [PollState], which the message flows keep current, reading each message's
/// payload (`PollPayload`) as it comes. Every server sends those payloads, so any server can show a poll. Voting and
/// adding a choice need `MessagesService.canSendPolls`; elsewhere the poll is read-only.
class PollBubble extends StatefulWidget {
  const PollBubble({super.key});

  @override
  State<PollBubble> createState() => _PollBubbleState();
}

class _PollBubbleState extends State<PollBubble> with ThemeHelpers {
  late final MessageState _ms;
  late final bool _inReply;
  late final bool _isClone;

  /// The poll across all its states, from the chat's MessagesService. Null where there's none (no conversation).
  PollState? _pollState;

  /// Your selection as you've tapped it, shown until its vote is queued. Taps in quick succession go out as one vote
  /// ([_voteDelay] after the last), since every vote carries the whole selection.
  final Rxn<Set<String>> _pending = Rxn();
  Timer? _voteTimer;

  /// Votes are queued one after another, so they go out in the order they were made
  Future<void> _voting = Future.value();

  final RxBool _addingChoice = false.obs;

  static const Duration _voteDelay = Duration(milliseconds: 600);

  /// Where the choices stop, as a quoted reply
  static const int _replyOptionLimit = 3;

  Chat? get _chat => _ms.cvController?.chat;

  @override
  void initState() {
    super.initState();
    _ms = MessageStateScope.readStateOnce(context);
    _inReply = context.getInheritedWidgetOfExactType<ReplyScope>() != null;
    _isClone = MessageCloneScope.of(context);
    final chat = _chat;
    if (chat != null && _ms.message.guid != null) {
      _pollState = maybeFindMessagesSvc(chat.guid)?.getOrCreatePollState(_ms.message);
    }
  }

  @override
  void dispose() {
    // A vote still waiting for more taps goes out now rather than being dropped
    if (_voteTimer?.isActive ?? false) {
      _voteTimer!.cancel();
      _vote();
    }
    super.dispose();
  }

  /// Whether you can vote and add choices here: not in a quoted reply or the popup's copy, not while selecting
  /// messages, and only where the server can send them. Reactive when read in an Obx.
  bool _interactive(Poll? poll) =>
      poll != null &&
      poll.options.isNotEmpty &&
      !_inReply &&
      !_isClone &&
      !_ms.isSending.value &&
      (_chat != null && (maybeFindMessagesSvc(_chat!.guid)?.canSendPolls ?? false)) &&
      !(_ms.cvController?.inSelectMode.value ?? true);

  /// The poll as it stands. Reactive when read in an Obx.
  Poll? get _poll => _pollState?.poll.value;

  void _toggle(String optionId) {
    final poll = _poll;
    if (poll == null) return;
    final selection = {...(_pending.value ?? poll.mySelection)};
    if (!selection.remove(optionId)) selection.add(optionId);
    HapticFeedback.selectionClick();
    _pending.value = selection;
    _voteTimer?.cancel();
    _voteTimer = Timer(_voteDelay, _vote);
  }

  void _vote() => _voting = _voting.then((_) => _queueVote());

  /// Queues [_pending] as your vote, unless it's the vote you already have. The send queue reports a vote that fails.
  Future<void> _queueVote() async {
    final selection = _pending.value;
    final poll = _poll;
    final chat = _chat;
    if (selection == null || poll == null || chat == null) return;
    if (!setEquals(selection, poll.mySelection)) {
      await OutgoingMsgHandler.queuePollVote(chat: chat, state: poll.latestState, optionIds: selection);
    }
    // Unless you've tapped since, the poll now shows this selection as your vote
    if (identical(_pending.value, selection)) _pending.value = null;
  }

  Future<void> _addChoice() async {
    final poll = _poll;
    final chat = _chat;
    if (poll == null || chat == null) return;
    final text = await showBBTextInputDialog(context, title: "Add Choice", label: "Choice", confirmText: "Add");
    if (text == null) return;
    _addingChoice.value = true;
    try {
      await MessagesSvc(chat.guid).addPollOption(poll.latestState, text);
    } catch (e, s) {
      Logger.warn("Failed to add a poll choice", error: e, trace: s, tag: "PollBubble");
      showSnackbar(
        "Couldn't add the choice",
        ServerRefusal.from(e).message ?? "The server didn't add it to the poll",
        type: SnackbarType.error,
      );
    } finally {
      _addingChoice.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = Obx(() {
      final poll = _poll;
      final pending = _pending.value;
      return _card(
        context,
        pending == null ? poll : poll?.withMySelection(pending),
        interactive: _interactive(poll),
        redact: SettingsSvc.settings.redactedMode.value && SettingsSvc.settings.hideMessageContent.value,
      );
    });
    if (_inReply) return card;
    // The full width offered, so the card doesn't change width as votes come and go
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.hasBoundedWidth ? SizedBox(width: constraints.maxWidth, child: card) : card,
    );
  }

  Widget _card(BuildContext context, Poll? poll, {required bool interactive, required bool redact}) {
    final textColor = BubbleFill.defaultTextColor(context, isFromMe: false, iMessage: true);
    final subtle = textColor.withValues(alpha: 0.65);
    final options = poll?.options ?? const <PollOption>[];
    final shown = _inReply ? options.take(_replyOptionLimit).toList() : options;
    final voters = poll?.voterCount ?? 0;
    final labelStyle = context.theme.textTheme.labelMedium!.copyWith(color: subtle);
    final bodyStyle = context.theme.textTheme.bodyMedium!.copyWith(color: textColor);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: _inReply ? 8 : 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(iOS ? CupertinoIcons.chart_bar_alt_fill : Icons.poll_outlined, size: 15, color: subtle),
              const SizedBox(width: 6),
              Text("Poll", style: labelStyle.copyWith(fontWeight: FontWeight.w600)),
              const Spacer(),
              if (voters > 0 && !_inReply) Text(voters == 1 ? "1 vote" : "$voters votes", style: labelStyle),
            ],
          ),
          SizedBox(height: _inReply ? 4 : 10),
          if (options.isEmpty)
            Text(
              (redact ? null : _ms.message.payloadData?.appData?.firstOrNull?.ldText) ?? "Sent a poll",
              style: bodyStyle,
            ),
          for (final (i, option) in shown.indexed) ...[
            if (i > 0) SizedBox(height: _inReply ? 2 : 6),
            _inReply
                ? Text(
                    _optionText(option, redact: redact),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle,
                  )
                : _PollOptionRow(
                    text: _optionText(option, redact: redact),
                    votes: poll!.votesFor(option.id),
                    voterCount: voters,
                    selected: poll.mySelection.contains(option.id),
                    textColor: textColor,
                    iOS: iOS,
                    onTap: interactive ? () => _toggle(option.id) : null,
                  ),
          ],
          if (_inReply && options.length > shown.length)
            Text("${options.length - shown.length} more", style: labelStyle),
          if (interactive) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addingChoice.value ? null : _addChoice,
                style: TextButton.styleFrom(
                  foregroundColor: context.theme.colorScheme.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  visualDensity: VisualDensity.compact,
                ),
                icon: _addingChoice.value
                    ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(iOS ? CupertinoIcons.add : Icons.add, size: 18),
                label: const Text("Add Choice"),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// A choice's text as shown: stand-in words while redacted mode hides message content
  static String _optionText(PollOption option, {required bool redact}) =>
      redact ? option.fakeText : option.text.withoutInvisibleFormatting;
}

/// One choice: a tick for your vote, its text, the voters' avatars (yours first) and their count, over a bar as wide as
/// its share of the voters. Tapping it ticks or unticks it when [onTap] is set.
class _PollOptionRow extends StatelessWidget {
  const _PollOptionRow({
    required this.text,
    required this.votes,
    required this.voterCount,
    required this.selected,
    required this.textColor,
    required this.iOS,
    this.onTap,
  });

  final String text;
  final List<PollVote> votes;
  final int voterCount;
  final bool selected;
  final Color textColor;
  final bool iOS;
  final VoidCallback? onTap;

  static const double _avatarSize = 20;
  static const int _maxAvatars = 3;

  @override
  Widget build(BuildContext context) {
    final accent = context.theme.colorScheme.primary;
    final share = voterCount == 0 ? 0.0 : votes.length / voterCount;
    final radius = BorderRadius.circular(iOS ? 10 : 12);
    // Yours first, so the avatars agree with the count
    final shown = [...votes.where((v) => v.isFromMe), ...votes.where((v) => !v.isFromMe)].take(_maxAvatars).toList();

    return Semantics(
      button: onTap != null,
      selected: selected,
      label: "$text, ${votes.length == 1 ? "1 vote" : "${votes.length} votes"}",
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: textColor.withValues(alpha: 0.06),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                      widthFactor: share,
                      heightFactor: 1,
                      child: ColoredBox(color: accent.withValues(alpha: selected ? 0.22 : 0.12)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  child: Row(
                    children: [
                      _tick(context, accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: context.theme.textTheme.bodyMedium!.copyWith(color: textColor),
                        ),
                      ),
                      if (shown.isNotEmpty) ...[const SizedBox(width: 6), _avatars(shown)],
                      if (votes.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          "${votes.length}",
                          style: context.theme.textTheme.labelLarge!.copyWith(
                            color: textColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tick(BuildContext context, Color accent) => AnimatedContainer(
    duration: const Duration(milliseconds: 150),
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: selected ? accent : Colors.transparent,
      border: Border.all(color: selected ? accent : textColor.withValues(alpha: 0.4), width: 1.5),
    ),
    child: selected
        ? Icon(iOS ? CupertinoIcons.checkmark : Icons.check, size: 13, color: context.theme.colorScheme.onPrimary)
        : null,
  );

  /// The voters' avatars, overlapping. With no handle, the avatar is your own
  Widget _avatars(List<PollVote> voters) {
    const overlap = _avatarSize * 0.35;
    return SizedBox(
      width: _avatarSize + (voters.length - 1) * (_avatarSize - overlap),
      height: _avatarSize,
      child: Stack(
        children: [
          for (final (i, vote) in voters.indexed)
            Positioned(
              left: i * (_avatarSize - overlap),
              child: ContactAvatarWidget(
                handle: vote.isFromMe ? null : vote.message?.handleRelation.target,
                size: _avatarSize,
                fontSize: 9,
                borderThickness: 1,
                editable: false,
              ),
            ),
        ],
      ),
    );
  }
}
