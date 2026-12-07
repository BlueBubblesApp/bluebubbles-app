import 'dart:convert';

import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/types/constants.dart' show PayloadType;
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:collection/collection.dart';
import 'package:faker/faker.dart';

/// One choice on a poll. [id] is the `optionIdentifier` UUID whoever added it minted: the only durable handle on it,
/// since its text can be edited.
class PollOption {
  PollOption({required this.id, required this.text});

  final String id;
  final String text;

  /// Stand-in words for [text] in redacted mode, the same for as long as this option is
  late final String fakeText = faker.lorem.words(text.split(" ").length).join(" ");
}

/// What one message of a poll says, decoded from its app payload. A poll and its votes are iMessage app messages
/// (`com.apple.messages.Polls`) whose payload URL is a `data:` URL of base64 JSON. See the server's `docs/POLLS.md`.
class PollPayload {
  /// The choices a poll state carries, in order: every state is a full copy of the poll. Null when [message] isn't a
  /// poll state or its payload didn't come with it (a push copy leaves it out).
  static List<PollOption>? optionsOf(Message message) {
    if (!AppSessionTypes.isPoll(message)) return null;
    final options = _itemOf(message)?["orderedPollOptions"];
    if (options is! List) return null;
    return [
      for (final o in options.whereType<Map>())
        if (o["optionIdentifier"] is String)
          PollOption(id: o["optionIdentifier"], text: (o["text"] ?? o["attributedText"] ?? "").toString().trim()),
    ];
  }

  /// The options a vote selects: the voter's whole selection, empty when they took their vote back. Null when
  /// [message] isn't a vote or its payload didn't come with it.
  static Set<String>? selectionOf(Message message) {
    if (!AppSessionTypes.isPollVote(message)) return null;
    final votes = _itemOf(message)?["votes"];
    if (votes is! List) return null;
    return {
      for (final v in votes.whereType<Map>())
        if (v["voteOptionIdentifier"] is String) v["voteOptionIdentifier"] as String,
    };
  }

  /// The payload a vote for [optionIds] carries, enough for the poll to count it while it sends; the server builds
  /// the one that goes out.
  static PayloadData votePayload(Iterable<String> optionIds) => PayloadData(
    type: PayloadType.app,
    appData: [
      iMessageAppData(
        appName: "Polls",
        url: encode({
          "version": 1,
          "item": {
            "votes": [
              for (final id in optionIds) {"voteOptionIdentifier": id},
            ],
          },
        }),
      ),
    ],
  );

  static Map? _itemOf(Message message) {
    final item = decode(message.payloadData?.appData?.firstOrNull?.url)?["item"];
    return item is Map ? item : null;
  }

  /// The JSON in a poll's `data:,<base64>?src=p&c=3` URL. The query after the base64 isn't part of it.
  static Map? decode(String? url) {
    if (url == null || !url.startsWith("data:")) return null;
    final comma = url.indexOf(",");
    if (comma == -1) return null;
    var body = url.substring(comma + 1);
    final query = body.indexOf("?");
    if (query != -1) body = body.substring(0, query);
    try {
      body = Uri.decodeComponent(body).replaceAll("-", "+").replaceAll("_", "/").replaceAll(RegExp(r"\s"), "");
      body = body.padRight(body.length + (4 - body.length % 4) % 4, "=");
      final json = jsonDecode(utf8.decode(base64Decode(body)));
      return json is Map ? json : null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static String encode(Map json) => "data:,${base64Encode(utf8.encode(jsonEncode(json)))}";
}

/// A message of a poll, a state or a vote, with its payload read: once, as it comes in (`PollState`).
class PollMessage {
  const PollMessage._(this.message, {this.options, this.selection});

  PollMessage.read(Message message)
    : this._(message, options: PollPayload.optionsOf(message), selection: PollPayload.selectionOf(message));

  final Message message;

  /// A state's choices ([PollPayload.optionsOf])
  final List<PollOption>? options;

  /// A vote's choices ([PollPayload.selectionOf])
  final Set<String>? selection;

  bool get isState => AppSessionTypes.isPoll(message);

  /// [newer], a later copy of this message, keeping what this copy read from a payload [newer] came without
  PollMessage updatedBy(PollMessage newer) =>
      PollMessage._(newer.message, options: newer.options ?? options, selection: newer.selection ?? selection);
}

/// One participant's standing vote: their newest, which replaces any before it.
class PollVote {
  const PollVote(this.optionIds, {required this.isFromMe, this.message});

  final Set<String> optionIds;
  final bool isFromMe;

  /// The vote's message, whose sender is the voter. Null for a selection of yours whose vote hasn't been queued.
  final Message? message;
}

/// A poll as it stands: the options of its newest state and each participant's newest vote. Every message of a poll
/// links to its first message: a state re-sent with a new choice as [AppSessionTypes.UPDATE], and a vote names the
/// state that was newest when it was cast.
class Poll {
  Poll._({required this.latestState, required this.options, required this.votes});

  /// The newest state: what a new vote names
  final Message latestState;

  /// From the newest state whose payload came. Empty when none has.
  final List<PollOption> options;

  /// Each participant's newest vote, keyed by [voterKey]. Votes that select nothing (a vote taken back) are kept,
  /// so they still replace that participant's earlier vote.
  final Map<String, PollVote> votes;

  static const String _myKey = "me";

  /// A vote counts for whoever cast it: you, from any of your devices, or the sender's handle. The payload's
  /// `participantHandle` isn't used, since a vote taken back carries no entries to read it from.
  static String voterKey(Message vote) {
    if (vote.isFromMe ?? false) return _myKey;
    final handleId = vote.handleId;
    return handleId != null && handleId != 0 ? "handle:$handleId" : "address:${vote.handleRelation.target?.address}";
  }

  /// Your selection, empty if you haven't voted
  Set<String> get mySelection => votes[_myKey]?.optionIds ?? const {};

  /// The votes for [optionId], yours first
  List<PollVote> votesFor(String optionId) =>
      votes.values.where((v) => v.optionIds.contains(optionId)).sortedBy<num>((v) => v.isFromMe ? 0 : 1);

  /// How many participants voted for anything
  int get voterCount => votes.values.where((v) => v.optionIds.isNotEmpty).length;

  /// This poll with your vote replaced by [selection], to show a selection before its vote is queued
  Poll withMySelection(Set<String> selection) => Poll._(
    latestState: latestState,
    options: options,
    votes: {
      ...votes,
      _myKey: PollVote(selection, isFromMe: true, message: votes[_myKey]?.message),
    },
  );

  /// The poll that [messages], one copy of each, add up to. A vote that failed to send, or whose payload hasn't come,
  /// isn't counted. Null without a state.
  static Poll? assemble(Iterable<PollMessage> messages) {
    final states = messages.where((m) => m.isState).sorted(_newestFirst);
    if (states.isEmpty) return null;
    // A newer state whose payload hasn't come still names where votes go
    final options = states.map((s) => s.options).nonNulls.firstOrNull ?? const <PollOption>[];
    final known = {for (final o in options) o.id};

    final standing = <String, PollVote>{};
    for (final vote in messages.where((m) => !m.isState).sorted(_newestFirst)) {
      final selection = vote.selection;
      if (selection == null || vote.message.error > 0) continue;
      final key = voterKey(vote.message);
      // A vote for a choice this copy of the poll doesn't have yet (its state hasn't come) isn't shown
      standing.putIfAbsent(
        key,
        () => PollVote(selection.intersection(known), isFromMe: key == _myKey, message: vote.message),
      );
    }
    return Poll._(latestState: states.first.message, options: options, votes: standing);
  }

  static int _newestFirst(PollMessage a, PollMessage b) {
    final byDate = (b.message.dateCreated ?? DateTime(0)).compareTo(a.message.dateCreated ?? DateTime(0));
    if (byDate != 0) return byDate;
    return (b.message.originalROWID ?? 0).compareTo(a.message.originalROWID ?? 0);
  }
}
