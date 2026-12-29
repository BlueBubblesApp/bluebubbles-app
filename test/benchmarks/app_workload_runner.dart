import 'dart:async';
import 'dart:math';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';

/// Deterministic synthetic dataset profile modeling real BlueBubbles user archives.
class BenchmarkProfile {
  const BenchmarkProfile({
    required this.id,
    required this.label,
    required this.chatCount,
    required this.deletedChatCount,
    required this.pinnedChatCount,
    required this.handleCount,
    required this.contactCount,
    required this.messageCount,
    required this.attachmentCount,
    required this.heavyChatMessages,
    this.seed = 42,
    this.warmupScale = 1.0,
    this.iterationScale = 1.0,
  });

  final String id;
  final String label;
  final int chatCount;
  final int deletedChatCount;
  final int pinnedChatCount;
  final int handleCount;
  final int contactCount;
  final int messageCount;
  final int attachmentCount;
  final int heavyChatMessages;
  final int seed;
  final double warmupScale;
  final double iterationScale;

  /// Standard active user archive: 200 chats, 25,000 messages, 5,000 attachments.
  static const standard25k = BenchmarkProfile(
    id: 'standard_25k',
    label: 'Standard Archive (200 chats / 25k msgs)',
    chatCount: 200,
    deletedChatCount: 5,
    pinnedChatCount: 8,
    handleCount: 500,
    contactCount: 200,
    messageCount: 25000,
    attachmentCount: 5000,
    heavyChatMessages: 1000,
  );

  /// Heavy power-user archive: 500 chats, 100,000 messages, 15,000 attachments.
  static const heavy100k = BenchmarkProfile(
    id: 'heavy_100k',
    label: 'Heavy Archive (500 chats / 100k msgs)',
    chatCount: 500,
    deletedChatCount: 10,
    pinnedChatCount: 12,
    handleCount: 1000,
    contactCount: 400,
    messageCount: 100000,
    attachmentCount: 15000,
    heavyChatMessages: 4000,
    iterationScale: 0.6,
  );

  /// Multi-year power-user archive: 500 chats, 1,000,000 messages, 40,000 attachments.
  static const archive1m = BenchmarkProfile(
    id: 'archive_1m',
    label: '1M Archive (500 chats / 1,000,000 msgs)',
    chatCount: 500,
    deletedChatCount: 10,
    pinnedChatCount: 12,
    handleCount: 1000,
    contactCount: 400,
    messageCount: 1000000,
    attachmentCount: 40000,
    heavyChatMessages: 10000,
    warmupScale: 0.4,
    iterationScale: 0.35,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'chatCount': chatCount,
    'deletedChatCount': deletedChatCount,
    'pinnedChatCount': pinnedChatCount,
    'handleCount': handleCount,
    'contactCount': contactCount,
    'messageCount': messageCount,
    'attachmentCount': attachmentCount,
    'heavyChatMessages': heavyChatMessages,
    'seed': seed,
  };
}

const List<String> _messageTemplates = [
  'Hey, are we still on for dinner tonight around 7?',
  'Sounds good to me, I will head over after work.',
  'Did you see the photos from last weekend? They came out great.',
  'Running about ten minutes late, traffic is backed up on the highway.',
  'Can you send over the address when you get a chance?',
  'Just got back from the grocery store, picked up everything on the list.',
  'Let me double check my calendar and get back to you in a bit.',
  'That movie was way better than I expected, definitely worth watching.',
  'Happy birthday! Hope you have an amazing day celebrating.',
  'Do you want coffee on the way in? Stopping by the cafe now.',
  'Let me know when you land so I can come pick you up.',
  'Thanks again for helping out with the move this morning!',
  'Weather looks awesome for Saturday, should we plan a hike?',
  'Just finished reading that article you shared, really interesting take.',
  'Wait, did we forget to grab extra ice for the cooler?',
  'All set on my end, just ping me whenever you are ready.',
  'Totally forgot to reply earlier, crazy busy afternoon over here.',
  'I left the spare keys on the kitchen counter by the fruit bowl.',
  'Can we reschedule our call to tomorrow afternoon instead?',
  'Just wrapped up the workout, feeling great today.',
];

const List<String> _meetingTemplates = [
  'Quick reminder about the team meeting at 2pm tomorrow.',
  'Meeting notes are uploaded to the shared drive for everyone.',
  'Are we still meeting up before the concert starts?',
  'Just walked out of a long MEETING with the design group.',
  'Let us sync after the product meeting to finalize the timeline.',
];

const List<String> _reactionTypes = ['love', 'like', 'laugh', 'emphasize', 'question'];

const List<({String mime, String ext, String uti})> _attachmentTypes = [
  (mime: 'image/jpeg', ext: 'jpg', uti: 'public.jpeg'),
  (mime: 'image/png', ext: 'png', uti: 'public.png'),
  (mime: 'image/heic', ext: 'heic', uti: 'public.heic'),
  (mime: 'image/jpeg', ext: 'jpg', uti: 'public.jpeg'),
  (mime: 'image/heic', ext: 'heic', uti: 'public.heic'),
  (mime: 'image/png', ext: 'png', uti: 'public.png'),
  (mime: 'video/mp4', ext: 'mp4', uti: 'public.mpeg-4'),
  (mime: 'video/quicktime', ext: 'mov', uti: 'com.apple.quicktime-movie'),
  (mime: 'audio/m4a', ext: 'm4a', uti: 'public.mpeg-4-audio'),
  (mime: 'audio/caf', ext: 'caf', uti: 'com.apple.coreaudio-format'),
  (mime: 'application/pdf', ext: 'pdf', uti: 'com.adobe.pdf'),
];

class SeedHandleSpec {
  const SeedHandleSpec({
    required this.index,
    required this.originalRowId,
    required this.address,
    required this.formattedAddress,
    required this.service,
  });

  final int index;
  final int originalRowId;
  final String address;
  final String formattedAddress;
  final String service;
  String get uniqueKey => '$address/$service';
}

class SeedContactSpec {
  const SeedContactSpec({
    required this.index,
    required this.nativeContactId,
    required this.displayName,
    required this.firstName,
    required this.lastName,
    required this.handleIndexes,
  });

  final int index;
  final String nativeContactId;
  final String displayName;
  final String firstName;
  final String lastName;
  final List<int> handleIndexes;
}

class SeedChatSpec {
  const SeedChatSpec({
    required this.index,
    required this.guid,
    required this.chatIdentifier,
    required this.displayName,
    required this.isPinned,
    required this.pinIndex,
    required this.hasUnreadMessage,
    required this.dateDeletedMs,
    required this.handleIndexes,
    required this.messageCount,
  });

  final int index;
  final String guid;
  final String chatIdentifier;
  final String? displayName;
  final bool isPinned;
  final int? pinIndex;
  final bool hasUnreadMessage;
  final int? dateDeletedMs;
  final List<int> handleIndexes;
  final int messageCount;
}

class SeedMessageSpec {
  const SeedMessageSpec({
    required this.index,
    required this.originalRowId,
    required this.guid,
    required this.chatIndex,
    required this.handleIndex,
    required this.handleOriginalRowId,
    required this.text,
    required this.dateCreatedMs,
    required this.dateDeliveredMs,
    required this.dateReadMs,
    required this.isFromMe,
    required this.associatedMessageGuid,
    required this.associatedMessageType,
    required this.associatedMessagePart,
    required this.hasReactions,
    required this.isBookmarked,
    required this.hasAttachments,
  });

  final int index;
  final int originalRowId;
  final String guid;
  final int chatIndex;
  final int? handleIndex;
  final int handleOriginalRowId;
  final String text;
  final int dateCreatedMs;
  final int? dateDeliveredMs;
  final int? dateReadMs;
  final bool isFromMe;
  final String? associatedMessageGuid;
  final String? associatedMessageType;
  final int? associatedMessagePart;
  final bool hasReactions;
  final bool isBookmarked;
  final bool hasAttachments;
}

class SeedAttachmentSpec {
  const SeedAttachmentSpec({
    required this.index,
    required this.originalRowId,
    required this.guid,
    required this.messageIndex,
    required this.mimeType,
    required this.uti,
    required this.transferName,
    required this.totalBytes,
    required this.width,
    required this.height,
  });

  final int index;
  final int originalRowId;
  final String guid;
  final int messageIndex;
  final String mimeType;
  final String uti;
  final String transferName;
  final int totalBytes;
  final int? width;
  final int? height;
}

class GeneratedDataset {
  const GeneratedDataset({
    required this.profile,
    required this.handles,
    required this.contacts,
    required this.chats,
    required this.messages,
    required this.attachments,
    required this.chatLatestMessageIndex,
    required this.expectedMeetingMatches,
  });

  final BenchmarkProfile profile;
  final List<SeedHandleSpec> handles;
  final List<SeedContactSpec> contacts;
  final List<SeedChatSpec> chats;
  final List<SeedMessageSpec> messages;
  final List<SeedAttachmentSpec> attachments;
  final List<int?> chatLatestMessageIndex;
  final int expectedMeetingMatches;

  /// Generates an identical deterministic dataset for both Drift and ObjectBox.
  factory GeneratedDataset.build(BenchmarkProfile profile) {
    final rng = Random(profile.seed);

    // 1. Handles
    final handles = List<SeedHandleSpec>.generate(profile.handleCount, (i) {
      final isEmail = i % 5 == 0;
      final service = (i % 7 == 0) ? 'SMS' : 'iMessage';
      final address = isEmail ? 'user$i@example.com' : '+1555${(1000000 + i * 137).toString().substring(0, 7)}';
      return SeedHandleSpec(
        index: i,
        originalRowId: i + 1,
        address: address,
        formattedAddress: isEmail ? address : '(555) ${(100 + i % 900)}-${(1000 + i % 9000)}',
        service: service,
      );
    });

    // 2. Contacts linked to 1-3 handles each
    final contacts = List<SeedContactSpec>.generate(profile.contactCount, (i) {
      final linkCount = 1 + (i % 3);
      final linked = <int>[
        for (var k = 0; k < linkCount; k++) (i * 2 + k) % profile.handleCount,
      ];
      return SeedContactSpec(
        index: i,
        nativeContactId: 'native-contact-$i',
        displayName: 'Contact $i Last$i',
        firstName: 'Contact$i',
        lastName: 'Last$i',
        handleIndexes: linked.toSet().toList(),
      );
    });

    // 3. Message count distribution summing exactly to profile.messageCount
    final counts = List<int>.filled(profile.chatCount, 0);
    counts[0] = profile.heavyChatMessages;
    final remainingChats = profile.chatCount - 1;
    final remainingMsgs = profile.messageCount - profile.heavyChatMessages;
    final heavyTierCount = min(remainingChats ~/ 10, remainingChats);
    final medTierCount = min((remainingChats * 3) ~/ 10, remainingChats - heavyTierCount);
    final smallTierCount = remainingChats - heavyTierCount - medTierCount;

    final heavyTierPerChat = (remainingMsgs * 0.35 / max(1, heavyTierCount)).floor();
    final medTierPerChat = (remainingMsgs * 0.45 / max(1, medTierCount)).floor();
    var assigned = counts[0];
    for (var c = 1; c < profile.chatCount; c++) {
      if (c <= heavyTierCount) {
        counts[c] = heavyTierPerChat;
      } else if (c <= heavyTierCount + medTierCount) {
        counts[c] = medTierPerChat;
      } else {
        counts[c] = 0;
      }
      assigned += counts[c];
    }
    final leftover = profile.messageCount - assigned;
    final baseSmall = smallTierCount > 0 ? leftover ~/ smallTierCount : 0;
    var remainder = smallTierCount > 0 ? leftover % smallTierCount : 0;
    for (var c = 1 + heavyTierCount + medTierCount; c < profile.chatCount; c++) {
      counts[c] = baseSmall + (remainder > 0 ? 1 : 0);
      if (remainder > 0) remainder--;
    }

    // 4. Chats
    final baseEpochMs = DateTime.utc(2024, 1, 1).millisecondsSinceEpoch;
    final chats = List<SeedChatSpec>.generate(profile.chatCount, (c) {
      final isGroup = c == 0 || c % 6 == 0;
      final participantCount = c == 0 ? 6 : (isGroup ? 3 + (c % 4) : 1);
      final participants = <int>[
        for (var p = 0; p < participantCount; p++) (c * 3 + p) % profile.handleCount,
      ].toSet().toList();
      final isDeleted = c >= profile.chatCount - profile.deletedChatCount;
      final isPinned = !isDeleted && c < profile.pinnedChatCount;
      final service = handles[participants.first].service;
      final identifier = isGroup ? 'chat${100000 + c}' : handles[participants.first].address;
      return SeedChatSpec(
        index: c,
        guid: '$service;${isGroup ? '+' : '-'};$identifier',
        chatIdentifier: identifier,
        displayName: isGroup ? 'Group Chat $c' : null,
        isPinned: isPinned,
        pinIndex: isPinned ? c : null,
        hasUnreadMessage: !isDeleted && c % 8 == 0,
        dateDeletedMs: isDeleted ? baseEpochMs + c * 1000 : null,
        handleIndexes: participants,
        messageCount: counts[c],
      );
    });

    // 5. Messages & Attachments
    final messages = <SeedMessageSpec>[];
    final attachments = <SeedAttachmentSpec>[];
    final chatLatest = List<int?>.filled(profile.chatCount, null);
    var expectedMeetingMatches = 0;

    // Decide how many attachments per chat (heavy chat gets ~20% of its messages, rest distributed)
    final attStride = max(1, profile.messageCount ~/ max(1, profile.attachmentCount));

    var msgIdx = 0;
    var attIdx = 0;
    for (var c = 0; c < profile.chatCount; c++) {
      final chat = chats[c];
      final chatStartMs = baseEpochMs + (profile.chatCount - c) * 3600000;
      String? lastNormalGuid;
      final reactionTargets = <int>{};

      for (var m = 0; m < chat.messageCount; m++) {
        final isFromMe = rng.nextDouble() < 0.45;
        final isReaction = lastNormalGuid != null && m > 0 && rng.nextDouble() < 0.06;
        final isBookmarked = !isReaction && rng.nextDouble() < 0.02;
        final isMeeting = !isReaction && rng.nextDouble() < 0.036;
        final willAttach = !isReaction && attIdx < profile.attachmentCount && (msgIdx % attStride == 0);

        final text = isReaction
            ? ''
            : isMeeting
            ? _meetingTemplates[rng.nextInt(_meetingTemplates.length)]
            : _messageTemplates[rng.nextInt(_messageTemplates.length)];

        if (text.toLowerCase().contains('meeting')) {
          expectedMeetingMatches++;
        }

        final dateMs = chatStartMs + m * 60000;
        final senderHandleIdx = isFromMe ? null : chat.handleIndexes[m % chat.handleIndexes.length];
        final guid = 'bench-msg-${profile.id}-$msgIdx';

        final assocGuid = isReaction ? lastNormalGuid : null;
        final assocType = isReaction ? _reactionTypes[rng.nextInt(_reactionTypes.length)] : null;
        if (!isReaction) {
          lastNormalGuid = guid;
        } else if (messages.isNotEmpty) {
          reactionTargets.add(messages.length - 1);
        }

        messages.add(
          SeedMessageSpec(
            index: msgIdx,
            originalRowId: msgIdx + 1,
            guid: guid,
            chatIndex: c,
            handleIndex: senderHandleIdx,
            handleOriginalRowId: senderHandleIdx == null ? 0 : handles[senderHandleIdx].originalRowId,
            text: text,
            dateCreatedMs: dateMs,
            dateDeliveredMs: isFromMe ? dateMs + 1500 : null,
            dateReadMs: isFromMe && m % 2 == 0 ? dateMs + 15000 : null,
            isFromMe: isFromMe,
            associatedMessageGuid: assocGuid,
            associatedMessageType: assocType,
            associatedMessagePart: isReaction ? 0 : null,
            hasReactions: false,
            isBookmarked: isBookmarked,
            hasAttachments: willAttach,
          ),
        );

        if (willAttach) {
          final kind = _attachmentTypes[attIdx % _attachmentTypes.length];
          final isImg = kind.mime.startsWith('image/');
          attachments.add(
            SeedAttachmentSpec(
              index: attIdx,
              originalRowId: attIdx + 1,
              guid: 'bench-att-${profile.id}-$attIdx',
              messageIndex: msgIdx,
              mimeType: kind.mime,
              uti: kind.uti,
              transferName: 'file_$attIdx.${kind.ext}',
              totalBytes: 25000 + (attIdx % 40) * 12500,
              width: isImg ? 1920 : null,
              height: isImg ? 1080 : null,
            ),
          );
          attIdx++;
        }

        chatLatest[c] = msgIdx;
        msgIdx++;
      }

      // Mark reacted targets
      for (final targetIdx in reactionTargets) {
        final orig = messages[targetIdx];
        messages[targetIdx] = SeedMessageSpec(
          index: orig.index,
          originalRowId: orig.originalRowId,
          guid: orig.guid,
          chatIndex: orig.chatIndex,
          handleIndex: orig.handleIndex,
          handleOriginalRowId: orig.handleOriginalRowId,
          text: orig.text,
          dateCreatedMs: orig.dateCreatedMs,
          dateDeliveredMs: orig.dateDeliveredMs,
          dateReadMs: orig.dateReadMs,
          isFromMe: orig.isFromMe,
          associatedMessageGuid: orig.associatedMessageGuid,
          associatedMessageType: orig.associatedMessageType,
          associatedMessagePart: orig.associatedMessagePart,
          hasReactions: true,
          isBookmarked: orig.isBookmarked,
          hasAttachments: orig.hasAttachments,
        );
      }
    }

    return GeneratedDataset(
      profile: profile,
      handles: handles,
      contacts: contacts,
      chats: chats,
      messages: messages,
      attachments: attachments,
      chatLatestMessageIndex: chatLatest,
      expectedMeetingMatches: expectedMeetingMatches,
    );
  }
}

/// Result of seeding a dataset into a database engine, exposing real DB IDs for workloads.
class SeededIds {
  const SeededIds({
    required this.seedElapsedMs,
    required this.chatIds,
    required this.chatGuids,
    required this.handleIds,
    required this.handleUniqueKeys,
    required this.heavyChatId,
    required this.heavyChatGuid,
    required this.heavyChatHandleId,
    required this.heavyChatHandleRowId,
  });

  final double seedElapsedMs;
  final List<int> chatIds;
  final List<String> chatGuids;
  final List<int> handleIds;
  final List<String> handleUniqueKeys;
  final int heavyChatId;
  final String heavyChatGuid;
  final int heavyChatHandleId;
  final int heavyChatHandleRowId;
}

/// Backend-agnostic handle for running identical BlueBubbles app workloads on Drift or ObjectBox.
class AppDbBenchmarkHarness {
  const AppDbBenchmarkHarness({
    required this.engineId,
    required this.engineLabel,
    required this.executionModel,
    required this.chats,
    required this.messages,
    required this.attachments,
    required this.handles,
    required this.contacts,
    required this.stats,
    required this.tx,
    required this.seedDataset,
    required this.measureDiskBytes,
    required this.measureRssBytes,
    required this.measureMaxRssBytes,
    required this.dispose,
  });

  final String engineId;
  final String engineLabel;
  final String executionModel;
  final ChatRepository chats;
  final MessageRepository messages;
  final AttachmentRepository attachments;
  final HandleRepository handles;
  final ContactRepository contacts;
  final StatsRepository stats;
  final DatabaseTransactionRunner tx;
  final Future<SeededIds> Function(GeneratedDataset dataset) seedDataset;
  final Future<Map<String, int>> Function() measureDiskBytes;
  final int? Function() measureRssBytes;
  final int? Function() measureMaxRssBytes;
  final Future<void> Function() dispose;
}

class WorkloadStats {
  const WorkloadStats({
    required this.id,
    required this.label,
    required this.category,
    required this.appContext,
    required this.iterations,
    required this.samplesMs,
    this.itemsPerIteration = 1,
    this.unitLabel = 'ops',
    this.detail = '',
  });

  final String id;
  final String label;
  final String category;
  final String appContext;
  final int iterations;
  final List<double> samplesMs;
  final int itemsPerIteration;
  final String unitLabel;
  final String detail;

  double get avgMs => samplesMs.reduce((a, b) => a + b) / samplesMs.length;
  double get minMs => samplesMs.reduce(min);
  double get maxMs => samplesMs.reduce(max);
  double get p50Ms => _percentile(0.50);
  double get p95Ms => _percentile(0.95);
  double get p99Ms => _percentile(0.99);
  double get throughputPerSec => avgMs <= 0 ? 0 : (itemsPerIteration * 1000.0) / avgMs;

  double _percentile(double p) {
    final sorted = List<double>.of(samplesMs)..sort();
    final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'category': category,
    'appContext': appContext,
    'iterations': iterations,
    'itemsPerIteration': itemsPerIteration,
    'unitLabel': unitLabel,
    'detail': detail,
    'avgMs': _round3(avgMs),
    'p50Ms': _round3(p50Ms),
    'p95Ms': _round3(p95Ms),
    'p99Ms': _round3(p99Ms),
    'minMs': _round3(minMs),
    'maxMs': _round3(maxMs),
    'throughputPerSec': _round2(throughputPerSec),
  };
}

class ResponsivenessMetrics {
  const ResponsivenessMetrics({
    required this.id,
    required this.label,
    required this.workloadElapsedMs,
    required this.ticksObserved,
    required this.maxStallMs,
    required this.p95TickMs,
    required this.p99TickMs,
    required this.dropped60HzFrames,
    required this.dropped120HzFrames,
  });

  final String id;
  final String label;
  final double workloadElapsedMs;
  final int ticksObserved;
  final double maxStallMs;
  final double p95TickMs;
  final double p99TickMs;
  final int dropped60HzFrames;
  final int dropped120HzFrames;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'workloadElapsedMs': _round3(workloadElapsedMs),
    'ticksObserved': ticksObserved,
    'maxStallMs': _round3(maxStallMs),
    'p95TickMs': _round3(p95TickMs),
    'p99TickMs': _round3(p99TickMs),
    'dropped60HzFrames': dropped60HzFrames,
    'dropped120HzFrames': dropped120HzFrames,
  };
}

double _round2(double v) => (v * 100).round() / 100.0;
double _round3(double v) => (v * 1000).round() / 1000.0;

/// Measures main/UI isolate event-loop responsiveness while [work] runs.
///
/// Schedules an 8ms (125Hz) periodic timer on the calling isolate and records
/// elapsed gaps between consecutive callbacks. Synchronous FFI calls (ObjectBox)
/// block the event loop and produce large stalls (>16.67ms = dropped 60Hz frames),
/// while background-isolate DB engines (Drift) keep the event loop ticking freely.
Future<ResponsivenessMetrics> measureUiResponsiveness({
  required String id,
  required String label,
  required Future<void> Function() work,
}) async {
  const tickIntervalMs = 8;
  final tickDeltasMs = <double>[];
  final tickSw = Stopwatch()..start();
  var lastUs = 0;

  final timer = Timer.periodic(const Duration(milliseconds: tickIntervalMs), (_) {
    final nowUs = tickSw.elapsedMicroseconds;
    final deltaMs = (nowUs - lastUs) / 1000.0;
    lastUs = nowUs;
    tickDeltasMs.add(deltaMs);
  });

  // Yield briefly so the timer is active before starting the DB workload.
  await Future<void>.delayed(const Duration(milliseconds: 16));
  tickDeltasMs.clear();
  lastUs = tickSw.elapsedMicroseconds;

  final workSw = Stopwatch()..start();
  await work();
  workSw.stop();

  // Capture the trailing stall right after synchronous work returns to the event loop.
  await Future<void>.delayed(const Duration(milliseconds: 24));
  timer.cancel();
  tickSw.stop();

  final deltas = tickDeltasMs.isEmpty ? [workSw.elapsedMicroseconds / 1000.0] : tickDeltasMs;
  final sorted = List<double>.of(deltas)..sort();
  final maxStall = sorted.last;
  final p95 = sorted[((sorted.length - 1) * 0.95).round()];
  final p99 = sorted[((sorted.length - 1) * 0.99).round()];
  var dropped60 = 0;
  var dropped120 = 0;
  for (final d in deltas) {
    if (d > 16.67) {
      dropped60 += (d / 16.67).floor();
    }
    if (d > 8.33) {
      dropped120 += (d / 8.33).floor();
    }
  }

  return ResponsivenessMetrics(
    id: id,
    label: label,
    workloadElapsedMs: workSw.elapsedMicroseconds / 1000.0,
    ticksObserved: deltas.length,
    maxStallMs: maxStall,
    p95TickMs: p95,
    p99TickMs: p99,
    dropped60HzFrames: dropped60,
    dropped120HzFrames: dropped120,
  );
}

Future<WorkloadStats> _measureWorkload({
  required String id,
  required String label,
  required String category,
  required String appContext,
  required int warmup,
  required int iterations,
  int itemsPerIteration = 1,
  String unitLabel = 'ops',
  String detail = '',
  required Future<void> Function(int iter) body,
}) async {
  for (var i = 0; i < warmup; i++) {
    await body(-warmup + i);
  }
  final samples = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < iterations; i++) {
    sw
      ..reset()
      ..start();
    await body(i);
    sw.stop();
    samples.add(sw.elapsedMicroseconds / 1000.0);
  }
  return WorkloadStats(
    id: id,
    label: label,
    category: category,
    appContext: appContext,
    iterations: iterations,
    samplesMs: samples,
    itemsPerIteration: itemsPerIteration,
    unitLabel: unitLabel,
    detail: detail,
  );
}

/// Runs the full standardized BlueBubbles app-workload benchmark suite against [harness].
Future<Map<String, dynamic>> runAppBenchmarkSuite({
  required AppDbBenchmarkHarness harness,
  required GeneratedDataset dataset,
  void Function(String msg)? onProgress,
}) async {
  final profile = dataset.profile;
  int scaledIters(int base) => max(3, (base * profile.iterationScale).round());
  int scaledWarmup(int base) => max(1, (base * profile.warmupScale).round());

  final rssBeforeSeed = harness.measureRssBytes();
  onProgress?.call('[${harness.engineId}/${profile.id}] Seeding ${profile.messageCount} messages...');
  final seeded = await harness.seedDataset(dataset);
  final rssAfterSeed = harness.measureRssBytes();
  var rssPeak = rssAfterSeed ?? 0;

  void sampleRss() {
    final cur = harness.measureRssBytes();
    if (cur != null && cur > rssPeak) rssPeak = cur;
  }

  final workloads = <WorkloadStats>[];

  // W1: Cold-start Chat List Boot (ChatsService.init)
  onProgress?.call('[${harness.engineId}/${profile.id}] W1: chat_list_boot');
  workloads.add(
    await _measureWorkload(
      id: 'chat_list_boot',
      label: 'Chat List Boot (100 chats + counts)',
      category: 'Startup & Navigation',
      appContext: 'ChatsService.init(): getActiveChats(limit: 100) + countActiveChats + getGlobalCounts',
      warmup: scaledWarmup(3),
      iterations: scaledIters(25),
      itemsPerIteration: 100,
      unitLabel: 'chats',
      body: (_) async {
        final active = await harness.chats.getActiveChats(limit: 100);
        final count = await harness.chats.countActiveChats();
        final global = await harness.stats.getGlobalCounts();
        if (active.length != 100 || count < 100 || global.messages < profile.messageCount) {
          throw StateError('Unexpected W1 counts: ${active.length}, $count, ${global.messages}');
        }
      },
    ),
  );
  sampleRss();

  // W2: Conversation Open — Head Page (MessagesService open)
  onProgress?.call('[${harness.engineId}/${profile.id}] W2: conversation_open_head');
  workloads.add(
    await _measureWorkload(
      id: 'conversation_open_head',
      label: 'Conversation Open (50 msgs + reactions)',
      category: 'Conversation View',
      appContext: 'MessagesService open: getMessagesForChat(limit: 50) + findAssociatedMessagesForGuids',
      warmup: scaledWarmup(5),
      iterations: scaledIters(40),
      itemsPerIteration: 50,
      unitLabel: 'msgs',
      body: (_) async {
        final page = await harness.messages.getMessagesForChat(seeded.heavyChatId, limit: 50);
        final guids = page.map((m) => m.guid).whereType<String>().toList();
        await harness.messages.findAssociatedMessagesForGuids(guids);
        if (page.length != 50) {
          throw StateError('Expected 50 messages, got ${page.length}');
        }
      },
    ),
  );
  sampleRss();

  // W3: Deep Scroll Pagination
  onProgress?.call('[${harness.engineId}/${profile.id}] W3: conversation_scroll_deep');
  workloads.add(
    await _measureWorkload(
      id: 'conversation_scroll_deep',
      label: 'Deep Scroll Page (offset 400, 50 msgs)',
      category: 'Conversation View',
      appContext: 'MessagesService scroll-back: getMessagesForChat(offset: 400, limit: 50) + reactions',
      warmup: scaledWarmup(5),
      iterations: scaledIters(40),
      itemsPerIteration: 50,
      unitLabel: 'msgs',
      body: (_) async {
        final page = await harness.messages.getMessagesForChat(seeded.heavyChatId, offset: 400, limit: 50);
        final guids = page.map((m) => m.guid).whereType<String>().toList();
        await harness.messages.findAssociatedMessagesForGuids(guids);
        if (page.length != 50) {
          throw StateError('Expected 50 deep-scroll messages, got ${page.length}');
        }
      },
    ),
  );
  sampleRss();

  // W4: Live Incoming Message Burst (IncomingMessageHandler / ChatActions)
  onProgress?.call('[${harness.engineId}/${profile.id}] W4: live_incoming_burst');
  var liveSeq = 0;
  final baseLiveMs = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;
  workloads.add(
    await _measureWorkload(
      id: 'live_incoming_burst',
      label: 'Live Incoming Msg Write (tx + latestMsg)',
      category: 'Real-Time Ingestion',
      appContext: 'IncomingMessageHandler: findByGuid + handle lookup + upsertMessage + updateLatestMessage',
      warmup: scaledWarmup(5),
      iterations: scaledIters(40),
      itemsPerIteration: 1,
      unitLabel: 'msgs',
      body: (_) async {
        final seq = liveSeq++;
        final guid = 'live-${profile.id}-${harness.engineId}-$seq';
        final now = DateTime.fromMillisecondsSinceEpoch(baseLiveMs + seq * 1000, isUtc: true);
        await harness.tx.runInTransaction(() async {
          final existing = await harness.messages.findByGuid(guid);
          if (existing != null) return;
          final handle = await harness.handles.findByOriginalRowId(seeded.heavyChatHandleRowId);
          final saved = await harness.messages.upsertMessage(
            Message(
              guid: guid,
              originalROWID: 5000000 + seq,
              chatId: seeded.heavyChatId,
              handleFk: handle?.id ?? seeded.heavyChatHandleId,
              handleId: seeded.heavyChatHandleRowId,
              text: 'Live socket burst message #$seq about meeting plans',
              dateCreated: now,
              isFromMe: false,
            ),
          );
          await harness.chats.updateLatestMessage(seeded.heavyChatId, saved.id, now);
        });
      },
    ),
  );
  sampleRss();

  // W5: Incremental Sync Batch (200 msgs + 40 attachments in one tx)
  onProgress?.call('[${harness.engineId}/${profile.id}] W5: incremental_sync_batch');
  var syncBatchSeq = 0;
  workloads.add(
    await _measureWorkload(
      id: 'incremental_sync_batch',
      label: 'Incremental Sync Page (200 msgs + 40 atts)',
      category: 'Sync Pipeline',
      appContext: 'IncrementalSyncManager / SyncActions.bulkSyncData: transactional batch upsert + chat update',
      warmup: 1,
      iterations: scaledIters(6),
      itemsPerIteration: 200,
      unitLabel: 'msgs',
      body: (_) async {
        final batchId = syncBatchSeq++;
        final msgs = <Message>[];
        final baseTime = baseLiveMs + 10000000 + batchId * 250000;
        for (var i = 0; i < 200; i++) {
          final rowId = 6000000 + batchId * 200 + i;
          msgs.add(
            Message(
              guid: 'sync-${profile.id}-${harness.engineId}-$batchId-$i',
              originalROWID: rowId,
              chatId: seeded.chatIds[i % min(10, seeded.chatIds.length)],
              handleFk: seeded.heavyChatHandleId,
              handleId: seeded.heavyChatHandleRowId,
              text: i % 10 == 0
                  ? 'Synced meeting agenda item $batchId-$i'
                  : 'Synced conversation message $batchId-$i',
              dateCreated: DateTime.fromMillisecondsSinceEpoch(baseTime + i * 1000, isUtc: true),
              isFromMe: i.isEven,
              hasAttachments: i % 5 == 0,
            ),
          );
        }
        await harness.tx.runInTransaction(() async {
          final saved = await harness.messages.bulkUpsertMessages(msgs);
          final atts = <Attachment>[];
          for (var i = 0; i < saved.length; i += 5) {
            atts.add(
              Attachment(
                guid: 'sync-att-${profile.id}-${harness.engineId}-$batchId-$i',
                originalROWID: 7000000 + batchId * 40 + (i ~/ 5),
                messageId: saved[i].id,
                mimeType: 'image/jpeg',
                uti: 'public.jpeg',
                transferName: 'photo_${batchId}_$i.jpg',
                totalBytes: 42000,
                width: 1280,
                height: 960,
              ),
            );
          }
          await harness.attachments.bulkUpsertAttachments(atts);
          await harness.chats.updateLatestMessage(
            seeded.heavyChatId,
            saved.last.id,
            saved.last.dateCreated,
          );
        });
      },
    ),
  );
  sampleRss();

  // W6: Full-Text Message Search UI Page (SearchView: 'meeting', limit 50)
  onProgress?.call('[${harness.engineId}/${profile.id}] W6: search_fts_ui_page');
  workloads.add(
    await _measureWorkload(
      id: 'search_fts_ui_page',
      label: 'Search UI Page ("meeting", 50 hydrated)',
      category: 'Search',
      appContext: 'SearchView: MessageRepo.searchMessages("meeting", limit: 50) with full chat/handle hydration',
      warmup: scaledWarmup(3),
      iterations: scaledIters(25),
      itemsPerIteration: 50,
      unitLabel: 'results',
      body: (_) async {
        final hits = await harness.messages.searchMessages('meeting', limit: 50);
        if (hits.length != 50) {
          throw StateError('Expected 50 search results, got ${hits.length}');
        }
      },
    ),
  );
  sampleRss();

  // W7: Mid-Word Substring Search Fallback (SearchView: 'eetin', limit 50)
  onProgress?.call('[${harness.engineId}/${profile.id}] W7: search_substring_fallback');
  workloads.add(
    await _measureWorkload(
      id: 'search_substring_fallback',
      label: 'Mid-Word Substring Search ("eetin", 50)',
      category: 'Search',
      appContext: 'SearchView fallback: MessageRepo.searchMessages("eetin", limit: 50) (LIKE vs linear scan)',
      warmup: scaledWarmup(2),
      iterations: scaledIters(15),
      itemsPerIteration: 50,
      unitLabel: 'results',
      body: (_) async {
        final hits = await harness.messages.searchMessages('eetin', limit: 50);
        if (hits.length != 50) {
          throw StateError('Expected 50 substring results, got ${hits.length}');
        }
      },
    ),
  );
  sampleRss();

  // W8: Chat Details -> Stats Screen (ChatStatsQueries / StatsRepo)
  onProgress?.call('[${harness.engineId}/${profile.id}] W8: chat_stats_screen');
  workloads.add(
    await _measureWorkload(
      id: 'chat_stats_screen',
      label: 'Chat Stats Screen (${profile.heavyChatMessages}-msg group)',
      category: 'Analytics',
      appContext: 'ChatStatsQueries: sender counts + MIME stats + hourly buckets + timestamps + reactions',
      warmup: scaledWarmup(3),
      iterations: scaledIters(25),
      itemsPerIteration: profile.heavyChatMessages,
      unitLabel: 'msgs analyzed',
      body: (_) async {
        final senders = await harness.stats.getChatMessageCountsBySender(seeded.heavyChatId);
        final media = await harness.stats.getChatAttachmentStats(seeded.heavyChatId);
        final hourly = await harness.stats.getChatHourlyActivity(seeded.heavyChatId);
        final timestamps = await harness.stats.getRealMessageTimestamps(seeded.heavyChatId);
        final reactions = await harness.stats.getRawReactionRows(seeded.heavyChatId);
        if (senders.isEmpty || timestamps.isEmpty || hourly.isEmpty || media.totalCount < 0 || reactions.length < 0) {
          throw StateError('Unexpected empty stats');
        }
      },
    ),
  );
  sampleRss();

  // W9: Contacts & Handle Resolution (ContactServiceV2 / HandleService)
  onProgress?.call('[${harness.engineId}/${profile.id}] W9: contacts_and_handles');
  final lookupKeys = seeded.handleUniqueKeys.take(50).toList();
  workloads.add(
    await _measureWorkload(
      id: 'contacts_and_handles',
      label: 'Contacts Hydrate + 50× Handle Lookups',
      category: 'Contacts & Handles',
      appContext: 'ContactServiceV2 + HandleService: ContactRepo.getAll(hydrateHandles: true) + 50× findByUniqueKey',
      warmup: scaledWarmup(3),
      iterations: scaledIters(20),
      itemsPerIteration: 50,
      unitLabel: 'lookups',
      body: (_) async {
        final allContacts = await harness.contacts.getAll(hydrateHandles: true);
        var found = 0;
        for (final k in lookupKeys) {
          if (await harness.handles.findByUniqueKey(k) != null) found++;
        }
        if (allContacts.length < profile.contactCount || found != lookupKeys.length) {
          throw StateError('Expected ${profile.contactCount} contacts & ${lookupKeys.length} handles');
        }
      },
    ),
  );
  sampleRss();

  // Responsiveness / UI Event-Loop Jitter Probes
  onProgress?.call('[${harness.engineId}/${profile.id}] Responsiveness probes...');
  final responsiveness = <ResponsivenessMetrics>[];

  // R1: Frame jitter during 500-message incremental sync batch
  responsiveness.add(
    await measureUiResponsiveness(
      id: 'ui_jitter_bulk_sync_500',
      label: '500-Msg Incremental Sync Batch',
      work: () async {
        final msgs = List<Message>.generate(500, (i) {
          final rowId = 8500000 + i;
          return Message(
            guid: 'resp-sync-${profile.id}-${harness.engineId}-$i',
            originalROWID: rowId,
            chatId: seeded.chatIds[i % min(10, seeded.chatIds.length)],
            handleFk: seeded.heavyChatHandleId,
            handleId: seeded.heavyChatHandleRowId,
            text: 'Responsiveness sync payload #$i about weekend meeting',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(baseLiveMs + 50000000 + i * 1000, isUtc: true),
            isFromMe: i.isEven,
          );
        });
        await harness.tx.runInTransaction(() async {
          await harness.messages.bulkUpsertMessages(msgs);
        });
      },
    ),
  );

  // R2: Frame jitter during repeated Search + Chat Stats burst
  responsiveness.add(
    await measureUiResponsiveness(
      id: 'ui_jitter_search_and_stats',
      label: '5× Search + 5× Chat Stats Burst',
      work: () async {
        for (var i = 0; i < 5; i++) {
          await harness.messages.searchMessages('meeting', limit: 50);
          await harness.stats.getChatMessageCountsBySender(seeded.heavyChatId);
          await harness.stats.getChatAttachmentStats(seeded.heavyChatId);
        }
      },
    ),
  );

  // R3: Frame jitter during 20-message live incoming burst
  responsiveness.add(
    await measureUiResponsiveness(
      id: 'ui_jitter_live_burst_20',
      label: '20-Msg Live Socket Burst',
      work: () async {
        for (var i = 0; i < 20; i++) {
          final guid = 'resp-live-${profile.id}-${harness.engineId}-$i';
          final now = DateTime.fromMillisecondsSinceEpoch(baseLiveMs + 60000000 + i * 1000, isUtc: true);
          await harness.tx.runInTransaction(() async {
            final saved = await harness.messages.upsertMessage(
              Message(
                guid: guid,
                originalROWID: 9000000 + i,
                chatId: seeded.heavyChatId,
                handleFk: seeded.heavyChatHandleId,
                handleId: seeded.heavyChatHandleRowId,
                text: 'Incoming burst message #$i',
                dateCreated: now,
                isFromMe: false,
              ),
            );
            await harness.chats.updateLatestMessage(seeded.heavyChatId, saved.id, now);
          });
        }
      },
    ),
  );
  sampleRss();

  final diskBytes = await harness.measureDiskBytes();
  final totalDiskBytes = diskBytes.values.fold<int>(0, (a, b) => a + b);
  final maxRss = harness.measureMaxRssBytes();

  return {
    'engineId': harness.engineId,
    'engineLabel': harness.engineLabel,
    'executionModel': harness.executionModel,
    'profile': profile.toJson(),
    'seed': {
      'elapsedMs': _round3(seeded.seedElapsedMs),
      'msgsPerSec': _round2(seeded.seedElapsedMs <= 0 ? 0 : (profile.messageCount * 1000.0) / seeded.seedElapsedMs),
    },
    'memory': {
      'rssBeforeSeedBytes': rssBeforeSeed,
      'rssAfterSeedBytes': rssAfterSeed,
      'rssPeakBytes': rssPeak > 0 ? rssPeak : null,
      'rssDeltaBytes': (rssBeforeSeed != null && rssAfterSeed != null) ? (rssAfterSeed - rssBeforeSeed) : null,
      'maxRssBytes': maxRss,
    },
    'disk': {
      'totalBytes': totalDiskBytes,
      'bytesPerMessage': _round2(totalDiskBytes / profile.messageCount),
      'breakdownBytes': diskBytes,
    },
    'workloads': [for (final w in workloads) w.toJson()],
    'responsiveness': [for (final r in responsiveness) r.toJson()],
  };
}
