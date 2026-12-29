import 'package:bluebubbles/models/models.dart' show AttachmentUploadProgress, PollPayload;
import 'package:bluebubbles/models/sticker_placement.dart';
import 'dart:async';
import 'dart:collection';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/interfaces/attachment_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/chat_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/message_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/send_message_interface.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/file_utils.dart';
import 'package:path/path.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:mime_type/mime_type.dart';
import 'package:universal_io/io.dart';

// ─── Singleton accessor ───────────────────────────────────────────────────────

const _tag = 'OutgoingMessageHandler';

/// Outgoing-prep retry policy: retry a transient prep failure up to
/// [_maxPrepAttempts] times, backing off [_retryBackoffMs] ms times the attempt.
const _maxPrepAttempts = 3;
const _retryBackoffMs = 250;

// ignore: non_constant_identifier_names
OutgoingMessageHandler get OutgoingMsgHandler => GetIt.I<OutgoingMessageHandler>();

// ─── Internal queue entry ─────────────────────────────────────────────────────

class _OutgoingEntry {
  final OutgoingQueueItem item;

  _OutgoingEntry(this.item);
}

/// Attachments of an in-flight send still uploading, and what to start once they're all up.
class _PendingUpload {
  final Set<String> remaining;
  final void Function() onUploaded;

  _PendingUpload(this.remaining, this.onUploaded);
}

// ─── Handler ─────────────────────────────────────────────────────────────────

/// Processes all outgoing message events — text, multipart, and attachments.
///
/// ## Responsibilities
///
/// 1. **Per-chat send queues** — each chat's sends are processed one at a time
///    so messages arrive in the order the user sent them, while different chats
///    send in parallel (a slow upload in one chat doesn't hold up another).
///
/// 2. **Pre-send preparation** — `_buildOutgoingMessages` / `_persistOutgoingMessages`
///    / `prepAttachments` write the temp message/attachment to the DB and the
///    MessagesService *before* the HTTP call is made, so the UI shows the
///    outgoing bubble immediately.
///
/// 3. **GUID replacement** — when the HTTP response arrives with the server's
///    real GUID, replaces the temp record in the DB and notifies [MessagesService]
///    so the bubble transitions from the temp ID to the permanent one.
///
/// 4. **Send-progress coordination** — exposes [completeSendProgressIfExists]
///    so [IncomingMessageHandler] can complete a send-progress tracker early
///    when a socket event for our own message arrives before the HTTP response.
///
/// 5. **Error marking** — failed sends update the message's GUID and error code
///    so the UI can show a retry/error badge.
class _SendProgressTracker {
  final Chat chat;
  final Completer<void> completer;

  _SendProgressTracker(this.chat, this.completer);
}

class OutgoingMessageHandler {
  OutgoingMessageHandler() {
    if (GetIt.I.isRegistered<GlobalIsolate>()) {
      GetIt.I<GlobalIsolate>().addEventListener(
        IsolateEvent.attachmentUploadProgress,
        _handleAttachmentUploadProgressEvent,
      );
    }
  }

  // ── Attachment upload progress ───────────────────────────────────────────

  /// Observable list of (attachmentGuid, uploadProgress) pairs.
  /// Read by [AttachmentsService] to drive progress indicators in the UI.
  final RxList<AttachmentUploadProgress> attachmentProgress = <AttachmentUploadProgress>[].obs;

  /// The active [CancelToken] for the most-recently-started attachment upload.
  /// The UI cancels this when the user presses the cancel button in the
  /// attachment bubble.
  CancelToken? latestCancelToken;

  void _handleAttachmentUploadProgressEvent(dynamic data) {
    if (data is! Map<String, dynamic>) return;

    final chatGuid = data['chatGuid'] as String?;
    final messageGuid = data['messageGuid'] as String?;
    // A single-attachment send shares the message's GUID; a multi-attachment one names each attachment
    final attachmentGuid = data['attachmentGuid'] as String? ?? messageGuid;
    final rawProgress = data['progress'];
    final progress = rawProgress is num ? rawProgress.toDouble().clamp(0.0, 1.0) : null;

    if (chatGuid == null || messageGuid == null || attachmentGuid == null || progress == null) {
      Logger.warn('Ignoring malformed attachment upload progress event: $data', tag: _tag);
      return;
    }

    final inFlight = attachmentProgress.firstWhereOrNull((entry) => entry.guid == attachmentGuid);
    if (inFlight != null) {
      inFlight.progress.value = progress;
    } else {
      attachmentProgress.add(AttachmentUploadProgress(attachmentGuid, progress.obs));
    }

    if (Get.isRegistered<MessagesService>(tag: chatGuid)) {
      MessagesSvc(chatGuid).notifyAttachmentUploadProgress(messageGuid, attachmentGuid, progress);
    }

    if (progress >= 1) {
      final pending = _pendingUploads[messageGuid];
      if (pending != null && pending.remaining.remove(attachmentGuid) && pending.remaining.isEmpty) {
        _pendingUploads.remove(messageGuid);
        pending.onUploaded();
      }
    }
  }

  /// tempGuid → attachments of that send still uploading; see [_sendWithRace]'s `uploads`.
  final Map<String, _PendingUpload> _pendingUploads = {};

  // ── Send-progress trackers ───────────────────────────────────────────────

  /// tempGuid → (Chat, Completer) for the in-flight send futures.
  ///
  /// Allows [IncomingMessageHandler] to complete a send early when a socket
  /// event echoing our own message arrives before the HTTP response.
  final Map<String, _SendProgressTracker> _sendProgressTrackers = {};

  /// Registers a tracker so that [completeSendProgressIfExists] can complete
  /// [completer] and update `ChatState.sendProgress` if the socket event wins the
  /// HTTP vs. socket race.
  void registerSendProgressTracker(String tempGuid, Chat chat, Completer<void> completer) {
    _sendProgressTrackers[tempGuid] = _SendProgressTracker(chat, completer);
  }

  /// Called by [IncomingMessageHandler] when it receives a socket event for a
  /// message we just sent (i.e. [tempGuid] is in the tracker map).
  ///
  /// Completes the registered completer early and drives the progress
  /// animation to its final state so the UI doesn't wait for the HTTP
  /// response.
  void completeSendProgressIfExists(String tempGuid, Origin origin, {Object? error, StackTrace? stack}) {
    final tracker = _sendProgressTrackers.remove(tempGuid);
    if (tracker == null) return;

    if (origin == Origin.incomingMessageHandler) {
    } else if (origin == Origin.outgoingMessageHandler) {
    } else {
      Logger.warn('Unknown origin $origin for send progress completion of $tempGuid', tag: _tag);
    }

    final chat = tracker.chat;
    final completer = tracker.completer;
    final chatState = ChatsSvc.getChatState(chat.guid);
    if (chatState != null && chatState.sendProgress.value != 0) {
      chatState.updateSendProgressInternal(1);
      Timer(const Duration(milliseconds: 500), () {
        ChatsSvc.getChatState(chat.guid)?.updateSendProgressInternal(0);
      });
    }
    if (!completer.isCompleted) {
      if (error != null) {
        completer.completeError(error, stack);
      } else {
        completer.complete();
      }
    }
  }

  // ── Per-chat outgoing queues ─────────────────────────────────────────────

  /// A chat's queue exists only while its drain loop runs.
  final Map<String, Queue<_OutgoingEntry>> _queues = {};

  Iterable<_OutgoingEntry> get _allEntries => _queues.values.expand((q) => q);

  /// Reactive set of chat GUIDs that currently have one or more items waiting
  /// in the queue.  Widgets can wrap reads of this inside [Obx] to show or
  /// hide UI controls (e.g. a "Cancel Outgoing Messages" action) only when
  /// there is actually something pending for a given chat.
  final pendingChatGuids = <String>{}.obs;

  /// tempGuid → what lets the chat's queue go on to the next item while this one's send is still unresolved.
  final Map<String, Completer<void>> _queueReleases = {};

  /// Waits until all per-chat outgoing send queues are idle (or [timeout] elapses).
  Future<void> waitForIdle({Duration timeout = const Duration(seconds: 15)}) async {
    final deadline = DateTime.now().add(timeout);
    while (_queues.isNotEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Reacts to [part] of [selected] with the sticker in [bytes], or with [remove] takes your sticker tapback back.
  /// Shown while sending like any tapback: the temp reaction carries the sticker.
  Future<void> queueStickerTapback({
    required Chat chat,
    required Message selected,
    required int part,
    required Uint8List bytes,
    required String fileName,
    bool remove = false,
  }) {
    final type = remove ? ReactionTypes.REMOVED_STICKER : ReactionTypes.STICKER;
    return queue(
      OutgoingReaction(
        chat: chat,
        message: Message(
          associatedMessageGuid: selected.guid,
          associatedMessageType: type,
          associatedMessagePart: part,
          dateCreated: DateTime.now(),
          hasAttachments: true,
          isFromMe: true,
          handleId: 0,
        ),
        selectedMessage: selected,
        reaction: type,
        sticker: Attachment(
          isOutgoing: true,
          mimeType: mime(fileName) ?? 'image/png',
          transferName: fileName,
          totalBytes: bytes.length,
          bytes: bytes,
        ),
      ),
    );
  }

  /// Votes in the poll whose newest state is [state] with [optionIds], your whole selection (empty takes your vote
  /// back). The vote is a reaction on [state], as Messages links it, and carries the selection in its payload so the
  /// poll counts it while it sends. Completes once it's queued, by which time the poll shows it.
  Future<void> queuePollVote({required Chat chat, required Message state, required Set<String> optionIds}) {
    return queue(
      OutgoingReaction(
        chat: chat,
        message: Message(
          associatedMessageGuid: state.guid,
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          payloadData: PollPayload.votePayload(optionIds),
          dateCreated: DateTime.now(),
          hasAttachments: false,
          isFromMe: true,
          handleId: 0,
        ),
        selectedMessage: state,
        reaction: AppSessionTypes.POLL_VOTE,
      ),
    );
  }

  /// Places the sticker in [bytes] on [part] of [selected] at [placement], shown there while sending.
  Future<void> queuePlacedSticker({
    required Chat chat,
    required Message selected,
    required int part,
    required Uint8List bytes,
    required String fileName,
    required StickerPlacement placement,
  }) {
    return queue(
      OutgoingReaction(
        chat: chat,
        message: Message(
          associatedMessageGuid: selected.guid,
          associatedMessageType: ReactionTypes.PLACED_STICKER,
          associatedMessagePart: part,
          dateCreated: DateTime.now(),
          hasAttachments: true,
          isFromMe: true,
          handleId: 0,
        ),
        selectedMessage: selected,
        reaction: ReactionTypes.PLACED_STICKER,
        sticker: Attachment(
          isOutgoing: true,
          mimeType: mime(fileName) ?? 'image/png',
          transferName: fileName,
          totalBytes: bytes.length,
          bytes: bytes,
          stickerPlacement: placement.toMap(),
        ),
      ),
    );
  }

  /// Enqueues [item] for sending.  Preparation (DB write / file copy) is
  /// performed before the item enters the queue, so the outgoing bubble
  /// appears in the UI immediately.  The actual HTTP call happens when the
  /// queue reaches this item.
  ///
  /// The returned [Future] completes once the item is queued (or was refused
  /// or failed prep), not when it's sent. For the outcome, await
  /// [OutgoingQueueItem.completer]: it completes once the server's response or
  /// the socket echo settles the send, even when the queue has moved on to the
  /// next item first. It completes normally on a send failure (the failure is
  /// persisted on the message), and with an error only when the item was
  /// refused, failed prep, or the handler was disposed.
  Future<void> queue(OutgoingQueueItem item) async {
    // Every item must have a stable temp GUID before prep/retry begins — see
    // [_ensureTempGuid]. Centralized here so individual UI call sites can't
    // forget it (several did, historically — that's what caused this to be
    // centralized rather than left to convention).
    _ensureTempGuid(item);

    // Refused before prep writes a temp message, so it can't become a failed bubble whose retry fails the same way
    final unsendable = item.reaction == null ? null : _unsendableTapbackReason(item.reaction!, item.message);
    if (unsendable != null) {
      Logger.warn("Not sending tapback: $unsendable", tag: _tag);
      item.completer?.completeError(StateError(unsendable));
      return;
    }

    // Prep the item (writes temp messages / copies attachment files to disk),
    // retrying a transient failure and surfacing a terminal one as a failed
    // message so it is never silently dropped. See [_prepItemWithRetry].
    final prep = await _prepItemWithRetry(item);
    if (!prep.ok) return;
    final returned = prep.result;

    final chatGuid = item.chat.guid;
    final isNew = !_queues.containsKey(chatGuid);
    final q = _queues.putIfAbsent(chatGuid, Queue.new);
    if (returned is List<Message>) {
      // _persistOutgoingMessages already saved each message to the DB; create a queue
      // entry for each one with the message that was actually saved.
      for (final m in returned) {
        q.add(_OutgoingEntry(_copyWithMessage(item, m)));
      }
    } else {
      // Attachment: prepAttachments already saved it; keep the original item.
      q.add(_OutgoingEntry(item));
    }

    pendingChatGuids.add(chatGuid);
    if (isNew) unawaited(_processChat(chatGuid, q));
  }

  /// Ensures [item.message] has a stable temp GUID before prep/retry begins.
  ///
  /// A no-op if the caller (or a retry-flow like `retryFailedMessage`, which
  /// reuses the original failed message's GUID) already set one. Centralizing
  /// this here — rather than trusting every UI call site to call
  /// `generateTempGuid()` itself — is deliberate: several call sites forgot to,
  /// which crashed [_prepItemWithRetry]'s old null-check assertion.
  void _ensureTempGuid(OutgoingQueueItem item) {
    if (item.message.guid == null) item.message.generateTempGuid();
    if (item is OutgoingAttachment) item.attachment.guid = item.message.guid;
    if (item is OutgoingAppMessage) item.attachment?.guid = item.message.guid;
    if (item is OutgoingReaction) item.sticker?.guid = item.message.guid;
    if (item is OutgoingMultiAttachment) {
      item.attachments.forEachIndexed((i, a) => a.guid = OutgoingMultiAttachment.tempGuidFor(item.message.guid!, i));
    }
  }

  /// Prep [item] with a bounded retry on transient failure.
  ///
  /// The prep phase writes the temp record via the GlobalIsolate, which can
  /// throw if the isolate is mid-restart. If that escaped [queue] (usually a
  /// fire-and-forget call) the message would be *silently dropped* — never
  /// queued, sent, nor marked failed. So retry a transient failure, then surface
  /// a terminal one as a failed message that is visible + retryable.
  ///
  /// The message object(s) this item resolves to are built exactly ONCE (via
  /// [_buildOutgoingMessages]) before any retry attempt, so every attempt
  /// retries persistence of the *same* GUID(s) — this is what makes the
  /// "already saved?" dedup check below sound (previously, `prepMessage`
  /// regenerated the GUID on every attempt, which desynced it from the GUID
  /// this loop was checking, so retries could silently duplicate a message).
  ///
  /// Returns `(ok: true, result: <prep output>)` on success — result is a
  /// `List<Message>` for messages and `null` for attachments — or
  /// `(ok: false, ...)` once a terminal failure has been finalized (the caller
  /// should stop).
  Future<({bool ok, dynamic result})> _prepItemWithRetry(OutgoingQueueItem item) async {
    // An app balloon is saved like an attachment, picture or not, so it's drawn at once
    final isAttachment = item is OutgoingAttachment || item is OutgoingMultiAttachment || item is OutgoingAppMessage;

    List<Message>? built;
    if (!isAttachment) {
      built = _buildOutgoingMessages(item.chat, item.message, item.reaction, isRetry: item.isRetry);
      if (built.isEmpty) return (ok: true, result: <Message>[]);
    }

    Object? lastError;
    StackTrace? lastStack;
    int attempts = 0;
    for (int attempt = 1; attempt <= _maxPrepAttempts; attempt++) {
      attempts = attempt;
      try {
        if (isAttachment) {
          await prepAttachments(item.chat, item.message, switch (item) {
            OutgoingMultiAttachment() => item.attachments,
            OutgoingAppMessage(:final attachment) => [?attachment],
            _ => [(item as OutgoingAttachment).attachment],
          });
          return (ok: true, result: null);
        } else {
          return (
            ok: true,
            result: await _persistOutgoingMessages(
              item.chat,
              built!,
              item.reaction,
              clearNotificationsIfFromMe: item.clearNotificationsIfFromMe,
              sticker: item is OutgoingReaction ? item.sticker : null,
            ),
          );
        }
      } catch (ex, st) {
        lastError = ex;
        lastStack = st;
        // Only retry while at least one unit of work (the single message, the
        // attachment, or one of the up-to-2 split messages) is still unsaved.
        final bool stillUnsaved;
        if (isAttachment) {
          stillUnsaved = item.message.guid == null || await MessageRepo.findByGuid(item.message.guid!) == null;
        } else {
          final guids = [for (final m in built!) ?m.guid];
          final existing = await MessageRepo.findExistingGuids(guids);
          stillUnsaved = built.any((m) => m.guid == null || !existing.contains(m.guid));
        }
        if (!stillUnsaved || attempt >= _maxPrepAttempts) break;
        Logger.warn('Outgoing prep attempt $attempt failed; retrying', error: ex, trace: st, tag: _tag);
        await Future.delayed(Duration(milliseconds: _retryBackoffMs * attempt));
      }
    }

    // Retries exhausted (or nothing left unsaved to retry): surface the
    // failure(s) as failed messages so they're visible + retryable rather than
    // silently dropped. For a split send, both halves are failed together —
    // it's one logical send, so a half-sent result would be confusing and
    // would strand the successful half in "sending" state forever (queue()
    // only enqueues what this function returns).
    final toFail = isAttachment ? [item.message] : built!;
    for (final m in toFail) {
      await _finalizeOutgoingFailure(
        item.chat,
        m,
        m.guid!,
        logMessage: 'Failed to prepare outgoing message after $attempts attempt(s)',
        error: lastError,
        stack: lastStack,
      );
    }
    item.completer?.completeError(lastError ?? StateError('Outgoing prep failed'));
    return (ok: false, result: null);
  }

  OutgoingQueueItem _copyWithMessage(OutgoingQueueItem item, Message message) {
    if (item is OutgoingReaction) {
      return OutgoingReaction(
        chat: item.chat,
        message: message,
        selectedMessage: item.selectedMessage,
        reaction: item.reaction,
        isRetry: item.isRetry,
        clearNotificationsIfFromMe: item.clearNotificationsIfFromMe,
        completer: item.completer,
        sticker: item.sticker,
      );
    }
    if (item is OutgoingMultipartMessage) {
      return OutgoingMultipartMessage(
        chat: item.chat,
        message: message,
        isRetry: item.isRetry,
        clearNotificationsIfFromMe: item.clearNotificationsIfFromMe,
        completer: item.completer,
      );
    }
    if (item is OutgoingMessage) {
      return OutgoingMessage(
        chat: item.chat,
        message: message,
        isRetry: item.isRetry,
        clearNotificationsIfFromMe: item.clearNotificationsIfFromMe,
        completer: item.completer,
      );
    }
    if (item is OutgoingAttachment) {
      return OutgoingAttachment(
        chat: item.chat,
        message: message,
        attachment: item.attachment,
        isAudioMessage: item.isAudioMessage,
        isRetry: item.isRetry,
        completer: item.completer,
      );
    }
    throw StateError('Unsupported outgoing item type: ${item.runtimeType}');
  }

  Future<void> _processChat(String chatGuid, Queue<_OutgoingEntry> q) async {
    while (q.isNotEmpty) {
      final entry = q.removeFirst();
      final item = entry.item;

      // The queue goes on when the send is settled, or earlier when _sendWithRace releases it for a send stuck
      // waiting on iMessage; the item's completer still waits for the outcome
      final release = Completer<void>();
      _queueReleases[item.message.guid!] = release;
      await Future.any([_settleItem(chatGuid, q, item), release.future]);
      if (identical(_queueReleases[item.message.guid!], release)) _queueReleases.remove(item.message.guid!);

      if (q.isEmpty) pendingChatGuids.remove(chatGuid);
    }

    // dispose() may have replaced the map entry; only remove our own queue
    if (identical(_queues[chatGuid], q)) _queues.remove(chatGuid);
  }

  /// Sends [item], taken from [q], and completes its completer once the send is settled. Never throws.
  Future<void> _settleItem(String chatGuid, Queue<_OutgoingEntry> q, OutgoingQueueItem item) async {
    try {
      await _handleSend(() => _dispatchItem(item), item.chat).catchError((err) async {
        if (!SettingsSvc.settings.cancelQueuedMessages.value) return;
        // Cancel what is still waiting behind this send. The queue may have moved on before it failed, so a later
        // item can already be in flight; only those not dispatched yet are canceled. A queue that has drained is
        // replaced by the chat's next send, and what waits in that one isn't behind this send.
        final toCancel = q.map((e) => e.item).toList();
        for (final pending in toCancel) {
          q.removeWhere((e) => e.item == pending);
          final m = pending.message;
          m.error = MessageError.BAD_REQUEST.code;
          m.errorMessage = 'Canceled due to previous failure';
          await _finalizeOutgoingFailure(pending.chat, m, m.guid!);
          // A shared completer (a split send's halves) may already be done
          if (pending.completer?.isCompleted == false) pending.completer!.complete();
        }
        if (_queues[chatGuid]?.isEmpty ?? true) pendingChatGuids.remove(chatGuid);
      });
      if (item.completer?.isCompleted == false) item.completer!.complete();
    } catch (ex, st) {
      Logger.error('Failed to handle outgoing queue item', error: ex, trace: st, tag: _tag);
      if (item.completer?.isCompleted == false) item.completer!.completeError(ex);
    }
  }

  /// Returns `true` if the message with [tempGuid] is currently waiting in the
  /// queue and has not yet been handed off to the HTTP dispatch layer.
  bool hasPendingMessage(String tempGuid) => _allEntries.any((e) => e.item.message.guid == tempGuid);

  /// Removes [entries] from the queue, marks each message with
  /// [ClientMessageError.userCanceled], finalizes them via
  /// [_finalizeOutgoingFailure], and recomputes [pendingChatGuids].
  ///
  /// Callers must snapshot the relevant entries *before* passing them in,
  /// since the iterable is evaluated lazily against the live queue.
  Future<void> _cancelEntries(Iterable<_OutgoingEntry> entries) async {
    final toCancel = entries.map((e) => e.item).toList();
    for (final pending in toCancel) {
      _queues[pending.chat.guid]?.removeWhere((e) => e.item == pending);
      final m = pending.message;
      m.error = ClientMessageError.userCanceled.code;
      m.errorMessage = 'Canceled by user';
      await _finalizeOutgoingFailure(pending.chat, m, m.guid!);
      if (pending.completer?.isCompleted == false) pending.completer!.complete();
    }
    if (toCancel.isNotEmpty) {
      pendingChatGuids.assignAll(_queues.entries.where((e) => e.value.isNotEmpty).map((e) => e.key));
    }
  }

  /// Cancels the single queued message identified by [tempGuid].
  ///
  /// If the message has already been dequeued for dispatch this is a no-op.
  Future<void> cancelMessage(String tempGuid) =>
      _cancelEntries(_allEntries.where((e) => e.item.message.guid == tempGuid));

  /// Cancels all pending (not-yet-dispatched) outgoing messages for [chatGuid].
  ///
  /// The currently-dispatching item (if any) is left to complete on its own —
  /// only items still waiting in the queue are affected.
  Future<void> cancelPendingForChat(String chatGuid) => _cancelEntries(_queues[chatGuid] ?? const []);

  /// Wraps a send [process] with the send-progress animation:
  ///
  /// * A 5-second timer sets `ChatState.sendProgress` to 0.9 to signal a long
  ///   send.
  /// * When [process] completes (success or error), the timer is cancelled
  ///   and progress is driven to 1 → 0 (unless an early socket event already
  ///   did so via [completeSendProgressIfExists]).
  Future<T> _handleSend<T>(Future<T> Function() process, Chat chat) {
    final timer = Timer(const Duration(seconds: 5), () {
      ChatsSvc.getChatState(chat.guid)?.updateSendProgressInternal(.9);
    });
    final t = process();
    void _finalize(dynamic _) {
      timer.cancel();
      final chatState = ChatsSvc.getChatState(chat.guid);
      if (chatState != null && chatState.sendProgress.value != 0 && chatState.sendProgress.value != 1) {
        chatState.updateSendProgressInternal(1);
        Timer(const Duration(milliseconds: 500), () {
          ChatsSvc.getChatState(chat.guid)?.updateSendProgressInternal(0);
        });
      }
    }

    t.then(_finalize, onError: _finalize);
    return t;
  }

  /// Fires [httpCall] and returns a future that settles with the send: after
  /// [onSuccess] or [onError] has run for the HTTP result, or as soon as the
  /// socket echo for [tempGuid] shows it was sent. It errors only on an HTTP
  /// failure that no echo preceded.
  ///
  /// The server holds a send's response until iMessage has acted, which can
  /// take minutes, so after the usual request timeout (`apiTimeout`) this also
  /// releases the chat's queue (see [_processChat]) to send what is queued
  /// after it, while this one keeps waiting for its result. For [uploads]
  /// (attachment GUIDs whose bytes this send uploads, as named in upload
  /// progress events) that timer starts once they are all uploaded, because
  /// a large upload can outlast the timeout, and moving on mid-upload would
  /// send what follows ahead of it.
  ///
  /// [onSuccess] receives the decoded server response body (the full response
  /// map, i.e. `response.data`). Callers extract a [Message] via
  /// `Message.fromMap(data['data'])`.
  /// [onError] receives the original error and stack-trace so the caller can
  /// mark the message as failed and persist the error state.
  /// Both callbacks are wrapped in a try/catch so an internal failure (e.g.,
  /// a transient DB write error) never leaves the queue permanently blocked.
  Future<void> _sendWithRace({
    required String tempGuid,
    required Chat chat,
    required Future<Map<String, dynamic>> Function() httpCall,
    required Future<void> Function(Map<String, dynamic> data) onSuccess,
    required Future<void> Function(Object error, StackTrace stack) onError,
    Set<String> uploads = const {},
  }) {
    final outcome = Completer<void>();
    var httpSettled = false;

    // Completed by the socket echo, or by the HTTP result below
    final race = Completer<void>();
    registerSendProgressTracker(tempGuid, chat, race);
    race.future.then((_) {
      if (!httpSettled && !outcome.isCompleted) outcome.complete();
    }, onError: (_) {});

    Timer? moveOn;
    void armMoveOn() {
      if (outcome.isCompleted) return;
      moveOn = Timer(Duration(milliseconds: SettingsSvc.settings.apiTimeout.value), () {
        final release = _queueReleases.remove(tempGuid);
        if (outcome.isCompleted || release == null) return;
        Logger.info('Send $tempGuid is still waiting on the server; sending what is queued after it', tag: _tag);
        release.complete();
      });
    }

    if (uploads.isEmpty) {
      armMoveOn();
    } else {
      _pendingUploads[tempGuid] = _PendingUpload({...uploads}, armMoveOn);
    }

    void settleHttp() {
      httpSettled = true;
      moveOn?.cancel();
      _pendingUploads.remove(tempGuid);
    }

    httpCall().then(
      (data) async {
        settleHttp();
        completeSendProgressIfExists(tempGuid, Origin.outgoingMessageHandler);
        try {
          await onSuccess(data);
        } catch (ex, st) {
          Logger.warn('Send success handler threw for $tempGuid', error: ex, trace: st, tag: _tag);
        }
        if (!outcome.isCompleted) outcome.complete();
      },
      onError: (Object error, StackTrace stack) async {
        settleHttp();
        completeSendProgressIfExists(tempGuid, Origin.outgoingMessageHandler, error: error, stack: stack);
        try {
          await onError(error, stack);
        } catch (ex, st) {
          Logger.warn('Send error handler threw for $tempGuid', error: ex, trace: st, tag: _tag);
        }
        if (!outcome.isCompleted) outcome.completeError(error, stack);
      },
    );

    return outcome.future;
  }

  Future<void> _dispatchItem(OutgoingQueueItem item) {
    switch (item.type) {
      case QueueType.sendMessage:
        final typed = item as OutgoingMessage;
        return sendMessage(typed.chat, typed.message, null, null);
      case QueueType.sendReaction:
        final typed = item as OutgoingReaction;
        return sendMessage(typed.chat, typed.message, typed.selectedMessage, typed.reaction, sticker: typed.sticker);
      case QueueType.sendMultipart:
        final typed = item as OutgoingMultipartMessage;
        return sendMultipart(typed.chat, typed.message, null, null);
      case QueueType.sendAttachment:
        final typed = item as OutgoingAttachment;
        return sendAttachment(typed.chat, typed.message, typed.isAudioMessage, typed.attachment);
      case QueueType.sendMultiAttachment:
        final typed = item as OutgoingMultiAttachment;
        return sendMultiAttachment(typed.chat, typed.message, typed.attachments);
      case QueueType.sendAppMessage:
        final typed = item as OutgoingAppMessage;
        return sendAppMessage(typed.chat, typed.message, typed.attachment);
    }
  }

  // ── Preparation ──────────────────────────────────────────────────────────

  /// Determines the [Message] object(s) that a text/multipart/reaction send
  /// resolves to, assigning a temp GUID to any newly-constructed message.
  ///
  /// On macOS < Big Sur, long messages containing a URL are split into two
  /// separate messages to prevent server-side matching glitches — this is the
  /// only case that produces more than one message.
  ///
  /// Pure and synchronous: no DB or file I/O happens here, so it can't itself
  /// throw a transient error that needs retrying. Must be called exactly ONCE
  /// per [queue] invocation, never inside a retry loop — it mutates `m.text`
  /// in place on the split path and hands out a fresh GUID for the secondary
  /// message, so re-running it would desync message identity from whatever a
  /// prior attempt already persisted (see [_persistOutgoingMessages]).
  List<Message> _buildOutgoingMessages(Chat c, Message m, String? r, {required bool isRetry}) {
    // If it's a retry, the message should already be in the correct format
    // and already carries the GUID of the DB row the caller re-persists.
    if (isRetry) return [m];
    if ((m.text?.isEmpty ?? true) && (m.subject?.isEmpty ?? true) && r == null) return [];

    if (!SettingsSvc.serverDetails.isMinBigSur && r == null) {
      // Split URL messages on OS X to prevent message matching glitches.
      final sourceText = m.text ?? '';
      String mainText = sourceText;
      String? secondaryText;
      final match = parseLinks(sourceText.replaceAll('\n', ' ')).firstOrNull;
      if (match != null) {
        if (match.start == 0) {
          mainText = sourceText.substring(0, match.end).trimRight();
          secondaryText = sourceText.substring(match.end).trimLeft();
        } else if (match.end == sourceText.length) {
          mainText = sourceText.substring(0, match.start).trimRight();
          secondaryText = sourceText.substring(match.start).trimLeft();
        }
      }

      // m already has a stable GUID, assigned by _ensureTempGuid before prep began.
      final messages = <Message>[m..text = mainText];
      if (!isNullOrEmpty(secondaryText)) {
        final secondary = Message(
          text: secondaryText,
          threadOriginatorGuid: m.threadOriginatorGuid,
          threadOriginatorPart: '${m.threadOriginatorPart ?? 0}:0:0',
          expressiveSendStyleId: m.expressiveSendStyleId,
          dateCreated: DateTime.now(),
          hasAttachments: false,
          isFromMe: true,
          handleId: 0,
        );
        secondary.generateTempGuid();
        messages.add(secondary);
      }
      return messages;
    }

    // m already has a stable GUID, assigned by _ensureTempGuid before prep began.
    return [m];
  }

  /// Persists [messages] (already built by [_buildOutgoingMessages], GUIDs
  /// stable) to the DB and wires them into [MessagesService]/[ChatState].
  ///
  /// Safe to call repeatedly across retry attempts against the same
  /// [messages] list: each message's DB write is skipped if a row with its
  /// GUID already exists (a prior attempt saved it), but the UI-wiring calls
  /// are always (re-)run — they're idempotent (`addNewMessage` no-ops if the
  /// struct already has the GUID; `addAssociatedMessageInternal` updates an
  /// existing entry in place rather than duplicating it).
  Future<List<Message>> _persistOutgoingMessages(
    Chat c,
    List<Message> messages,
    String? r, {
    required bool clearNotificationsIfFromMe,
    Attachment? sticker,
  }) async {
    final List<Message> saved = [];
    for (final message in messages) {
      final existing = message.guid != null ? await MessageRepo.findByGuid(message.guid!) : null;
      // A sticker tapback's image is on disk before its reaction is saved, so the reaction draws it at once
      if (existing == null && sticker?.bytes != null && Capabilities.hasLocalFileSystem) {
        await (await File(sticker!.path).create(recursive: true)).writeAsBytes(sticker.bytes!);
      }
      final Message hydrated =
          existing ??
          (await ChatInterface.addMessageToChatFull(
            c,
            message,
            clearNotificationsIfFromMe: clearNotificationsIfFromMe,
            attachments: [?sticker],
          )).message;
      // Preserve in-memory sticker bytes on platforms without local disk storage (Web),
      // since SQLite hydration drops Attachment.bytes.
      if (!Capabilities.hasLocalFileSystem && sticker?.bytes != null && hydrated.attachments.isNotEmpty) {
        hydrated.attachments.first.bytes ??= sticker!.bytes;
      }
      saved.add(hydrated);

      final msgSvcRegistered = Get.isRegistered<MessagesService>(tag: c.guid);
      if (r != null && message.isReaction && msgSvcRegistered) {
        // Add temp reaction to UI immediately during prep so it appears without
        // waiting for the chat's send queue (fixes back-to-back text+reaction send delay).
        final parentState = MessagesSvc(c.guid).getMessageStateIfExists(message.associatedMessageGuid!);
        parentState?.addAssociatedMessageInternal(hydrated);
        // A vote counts in its poll while it sends
        MessagesSvc(c.guid).updatePollStateFor(hydrated);
      } else if (!message.isReaction && msgSvcRegistered) {
        await MessagesSvc(c.guid).addNewMessage(hydrated);
      }
    }
    // Update ChatState immediately so the tile reflects the outgoing message(s)
    // before the queue dispatches the HTTP call.
    if (saved.isNotEmpty) {
      ChatsSvc.updateChatLatestMessage(c.guid, saved.last);
    }
    return saved;
  }

  /// Copies each attachment file to the local storage directory and saves the
  /// message, with all of [attachments], to the DB.
  ///
  /// Attachment metadata carries the original source path so the file can be
  /// copied without loading it into memory (except GIFs, which need
  /// optimization).
  Future<void> prepAttachments(Chat c, Message m, List<Attachment> attachments) async {
    for (final attachment in attachments) {
      await _stageAttachment(m, attachment);
    }

    // ChatInterface.addMessageToChat returns a DB-hydrated Message loaded from
    // the main isolate's Store (Database.messages.get(id)) after the
    // GlobalIsolate transaction commits.  This object has its id set and its
    // dbAttachments ToMany linked to the main Store, so _handleNewMessage can
    // reload attachments from DB without racing against cross-isolate write timing.
    final savedMessage = (await ChatInterface.addMessageToChatFull(c, m, attachments: attachments)).message;

    // The DB write goes through the GlobalIsolate, so the main-isolate OB watch
    // subscription won't fire for it.  Explicitly push the message into the view
    // using the Store-hydrated object so _handleNewMessage can load dbAttachments.
    if (Get.isRegistered<MessagesService>(tag: c.guid)) {
      await MessagesSvc(c.guid).addNewMessage(savedMessage);
      // Register upload-in-progress state.  Must come after addNewMessage so the
      // MessageState already exists.
      for (final attachment in attachments) {
        MessagesSvc(c.guid).notifyAttachmentUploadStarted(savedMessage, attachment);
      }
    }
    // Update ChatState immediately so the tile reflects the outgoing attachment
    // before the queue dispatches the HTTP call.
    ChatsSvc.updateChatLatestMessage(c.guid, savedMessage);
  }

  Future<void> _stageAttachment(Message m, Attachment attachment) async {
    final progress = AttachmentUploadProgress(attachment.guid!, 0.0.obs);
    attachmentProgress.add(progress);

    if (Capabilities.hasLocalFileSystem) {
      final sourcePath = attachment.metadata?['source_path'] as String?;
      if (sourcePath == null && attachment.bytes == null) {
        throw Exception('Attachment has no source_path in metadata or bytes');
      }

      final destinationPath = attachment.path;
      final destinationFile = await File(destinationPath).create(recursive: true);

      if (sourcePath != null) {
        if (attachment.mimeType == 'image/gif') {
          final bytes = await File(sourcePath).readAsBytes();
          final optimizedBytes = await fixSpeedyGifs(bytes);
          await destinationFile.writeAsBytes(optimizedBytes);
        } else {
          await File(sourcePath).copy(destinationPath);
        }
        // For interactive messages (any balloonBundleId), also stage the media
        // at interactiveMediaPath so EmbeddedMedia can display it on first
        // render without waiting for a server download.
        if (m.balloonBundleId != null) {
          final mediaPath = m.interactiveMediaPath;
          if (mediaPath != null) {
            await File(mediaPath).create(recursive: true);
            await File(destinationPath).copy(mediaPath);
          }
        }
      } else {
        Uint8List bytesToWrite = attachment.bytes!;
        if (attachment.mimeType == 'image/gif') {
          bytesToWrite = await fixSpeedyGifs(bytesToWrite);
        }
        await destinationFile.writeAsBytes(bytesToWrite);

        // For interactive messages (any balloonBundleId), also stage the media
        // at interactiveMediaPath so EmbeddedMedia can display it on first
        // render without waiting for a server download.
        if (m.balloonBundleId != null) {
          final mediaPath = m.interactiveMediaPath;
          if (mediaPath != null) {
            await File(mediaPath).create(recursive: true);
            await File(mediaPath).writeAsBytes(bytesToWrite);
          }
        }

        attachment.bytes = null;
      }

      if (attachment.mimeStart == 'image') {
        try {
          await AttachmentsSvc.loadImageProperties(attachment, actualPath: destinationPath);
        } catch (ex) {
          Logger.warn('Failed to load image properties for outgoing attachment', error: ex, tag: _tag);
        }
      }

      attachment.isDownloaded = true;
    } else if (attachment.bytes != null && attachment.mimeType == 'image/gif') {
      attachment.bytes = await fixSpeedyGifs(attachment.bytes!);
    }
  }

  // ── Send methods ─────────────────────────────────────────────────────────

  /// Returns `'private-api'` if [m] must be sent via the Private API,
  /// `'apple-script'` otherwise.
  ///
  /// Private API is required when:
  /// - the user has it globally enabled AND the per-type setting is on, OR
  /// - the message uses a feature only pAPI supports (subject, thread
  ///   originator, or expressive effect).
  String _resolveMethod(Message m, {bool forAttachment = false}) {
    final papiEnabled = SettingsSvc.settings.enablePrivateAPI.value;
    final papiSend = forAttachment
        ? SettingsSvc.settings.privateAPIAttachmentSend.value
        : SettingsSvc.settings.privateAPISend.value;
    if ((papiEnabled && papiSend) ||
        (m.subject?.isNotEmpty ?? false) ||
        m.threadOriginatorGuid != null ||
        m.expressiveSendStyleId != null) {
      return 'private-api';
    }
    return 'apple-script';
  }

  /// Sends a text message (or a reaction/tapback) to [c].
  Future<void> sendMessage(Chat c, Message m, Message? selected, String? r, {Attachment? sticker}) {
    ChatsSvc.updateChat(c);

    // Only update latest message if the failed message is the current latest message.
    // Prep message should have already updated the latest message.
    if (ChatsSvc.getChatState(c.guid)?.latestMessage.value?.guid == m.guid) {
      ChatsSvc.updateChatLatestMessage(c.guid, m);
    }

    final tempGuid = m.guid!;
    final unsendable = r == null ? null : _unsendableTapbackReason(r, m);

    return _sendWithRace(
      tempGuid: tempGuid,
      chat: c,
      httpCall: () => unsendable != null
          ? Future.error(Exception(unsendable))
          : r == null
          ? SendMessageInterface.sendTextMessage(
              chatGuid: c.guid,
              tempGuid: tempGuid,
              message: m.text ?? '',
              method: _resolveMethod(m),
              selectedMessageGuid: m.threadOriginatorGuid,
              effectId: m.expressiveSendStyleId,
              subject: m.subject,
              partIndex: int.tryParse(m.threadOriginatorPart?.split(':').firstOrNull ?? ''),
              ddScan: SettingsSvc.serverDetails.supportsLinkScan && (m.text ?? '').hasUrl,
            )
          : ReactionTypes.sendsSticker(r)
          ? _sendSticker(c, m, selected!, r, fallbackSticker: sticker)
          : r == AppSessionTypes.POLL_VOTE
          ? _sendPollVote(c, m, selected!)
          : SendMessageInterface.sendTapback(
              chatGuid: c.guid,
              selectedMessageText: selected!.text ?? '',
              selectedMessageGuid: selected.guid!,
              reaction: ReactionTypes.wireReaction(r),
              partIndex: m.associatedMessagePart,
              emoji: ReactionTypes.isEmojiTapback(r) ? m.associatedMessageEmoji : null,
            ),
      onSuccess: (data) async {
        // A sticker's attachment takes its real GUID too
        if (ReactionTypes.sendsSticker(r)) {
          final attachments = ((data['data']?['attachments'] as List?) ?? const []).whereType<Map>().map(
            (e) => Attachment.fromMap(e.cast<String, dynamic>()),
          );
          for (final a in attachments) {
            await _matchAttachmentWithExisting(c, tempGuid, a);
          }
        }
        await _finalizeOutgoingSuccess(
          c,
          tempGuid,
          data,
          // updateMessage updates a reaction's parent, but not when the socket won the race and removed the temp
          // record first, and its copy has no sticker image; swap the temp reaction in the parent here too.
          onExtra: r != null
              ? (confirmed) async {
                  if (confirmed.isReaction) {
                    // The saved sticker links its image; the server's copy has no dbAttachments. A saved vote
                    // keeps the selection it was sent with when the server's copy leaves its payload out
                    if (ReactionTypes.sendsSticker(r) || r == AppSessionTypes.POLL_VOTE) {
                      confirmed =
                          (confirmed.guid != null ? await MessageRepo.findByGuid(confirmed.guid!) : null) ?? confirmed;
                    }
                    if (r == AppSessionTypes.POLL_VOTE) {
                      maybeFindMessagesSvc(c.guid)?.updatePollStateFor(confirmed, oldGuid: tempGuid);
                    }
                    final parentState = maybeFindMessagesSvc(
                      c.guid,
                    )?.getMessageStateIfExists(confirmed.associatedMessageGuid!);
                    if (parentState != null) {
                      parentState.updateAssociatedMessageInternal(confirmed, tempGuid: tempGuid);
                    } else {
                      Logger.warn(
                        'Parent MessageState not found for ${confirmed.associatedMessageGuid} when updating reaction',
                        tag: _tag,
                      );
                    }
                  }
                }
              : null,
        );
      },
      onError: (error, stack) => _finalizeOutgoingFailure(
        c,
        m,
        tempGuid,
        logMessage: r == null ? 'Failed to send message' : 'Failed to send reaction',
        error: error,
        stack: stack,
        // The error reaction reaches its parent through MessagesService.updateMessage(errorMsg, oldGuid: tempGuid)
      ),
    );
  }

  /// A failed vote has nowhere to show its error, unlike a tapback's badge, and nothing to retry from: it's deleted,
  /// so the poll shows your vote before it again, and you're told.
  Future<void> _dropFailedPollVote(Chat c, Message vote) async {
    final service = maybeFindMessagesSvc(c.guid);
    if (service != null) {
      await service.deleteMessage(vote);
      service.getMessageStateIfExists(vote.associatedMessageGuid!)?.removeAssociatedMessageInternal(vote);
    } else {
      await MessageRepo.deleteByGuid(vote.guid!);
    }
    showSnackbar("Couldn't vote", vote.errorMessage ?? "Your vote didn't send", type: SnackbarType.error);
  }

  /// A sticker tapback, its removal, or a placed sticker sends the sticker image itself: the temp reaction's
  /// attachment, which also carries a placed sticker's placement.
  Future<Map<String, dynamic>> _sendSticker(
    Chat c,
    Message m,
    Message selected,
    String r, {
    Attachment? fallbackSticker,
  }) async {
    final sticker = m.attachments.firstOrNull ?? fallbackSticker;
    Uint8List? bytes = sticker?.bytes ?? fallbackSticker?.bytes;
    if (bytes == null && sticker != null && Capabilities.hasLocalFileSystem) {
      final file = File(sticker.path);
      if (await file.exists()) {
        bytes = await file.readAsBytes();
      }
    }
    if (bytes == null) throw Exception('This sticker has no image to send');
    final response = await HttpSvc.sticker.send(
      chatGuid: c.guid,
      tempGuid: m.guid!,
      messageGuid: selected.guid!,
      partIndex: m.associatedMessagePart ?? 0,
      bytes: bytes,
      fileName: sticker!.transferName ?? 'sticker.png',
      tapback: ReactionTypes.isStickerTapback(r),
      remove: r == ReactionTypes.REMOVED_STICKER,
      placement: StickerPlacement.tryParse(sticker.stickerPlacement),
    );
    return (response.data as Map).cast<String, dynamic>();
  }

  /// A poll vote names any message of the poll; the server associates it with the newest state.
  Future<Map<String, dynamic>> _sendPollVote(Chat c, Message m, Message state) async {
    final response = await HttpSvc.message.votePoll(
      state.guid!,
      chatGuid: c.guid,
      optionIds: PollPayload.selectionOf(m) ?? const {},
      tempGuid: m.guid,
    );
    return (response.data as Map).cast<String, dynamic>();
  }

  /// Sends a multipart (mention / mixed-content) message.
  Future<void> sendMultipart(Chat c, Message m, Message? selected, String? r) {
    ChatsSvc.updateChat(c);

    // Only update latest message if the failed message is the current latest message.
    // Prep message should have already updated the latest message.
    if (ChatsSvc.getChatState(c.guid)?.latestMessage.value?.guid == m.guid) {
      ChatsSvc.updateChatLatestMessage(c.guid, m);
    }

    final tempGuid = m.guid!;
    final parts = m.attributedBody.first.runs.map((e) {
      final text = m.attributedBody.first.string.substring(e.range.first, e.range.first + e.range.last);
      final styles = e.attributes!.styleNames;
      final effect = e.attributes!.textEffectName;
      return {
        'text': text,
        'mention': e.attributes!.mention,
        'partIndex': e.attributes!.messagePart,
        if (styles.isNotEmpty || effect != null)
          'textFormatting': [
            {'start': 0, 'length': text.length, 'styles': styles, 'effect': ?effect},
          ],
      };
    }).toList();

    return _sendWithRace(
      tempGuid: tempGuid,
      chat: c,
      httpCall: () => SendMessageInterface.sendMultipartMessage(
        chatGuid: c.guid,
        tempGuid: tempGuid,
        parts: parts,
        subject: m.subject,
        selectedMessageGuid: m.threadOriginatorGuid,
        effectId: m.expressiveSendStyleId,
        partIndex: int.tryParse(m.threadOriginatorPart?.split(':').firstOrNull ?? ''),
        ddScan: SettingsSvc.serverDetails.supportsLinkScan && parts.any((e) => e['text'].toString().hasUrl),
      ),
      onSuccess: (data) => _finalizeOutgoingSuccess(c, tempGuid, data),
      onError: (error, stack) => _finalizeOutgoingFailure(
        c,
        m,
        tempGuid,
        logMessage: 'Failed to send multipart message',
        error: error,
        stack: stack,
      ),
    );
  }

  /// Sends an attachment message.
  Future<void> sendAttachment(Chat c, Message m, bool isAudioMessage, Attachment? attachment) async {
    if (attachment == null) {
      throw StateError('Missing attachment for sendAttachment on message ${m.guid}');
    }

    // Save both GUIDs before any mutation — attachment.guid == m.guid by design
    // (set in send_animation.dart: attachment.guid = message.guid).
    final tempGuid = m.guid!;
    // The temp message was already saved to DB in prepAttachments; update ChatState
    // subtitle immediately so the tile reflects the outgoing attachment.

    // Only update latest message if the attachment message is the current latest message.
    // Prep attachment should have already updated the latest message.
    if (ChatsSvc.getChatState(c.guid)?.latestMessage.value?.guid == m.guid) {
      ChatsSvc.updateChatLatestMessage(c.guid, m);
    }

    // A file prepAttachments didn't stage fails the send through the race, so the bubble shows the error and a retry
    // instead of staying "sending"
    final Uint8List? webBytes = !Capabilities.hasLocalFileSystem ? attachment.bytes : null;
    final bool staged;
    final int fileSize;
    if (Capabilities.hasLocalFileSystem) {
      final file = File(attachment.path);
      staged = file.existsSync();
      fileSize = staged ? file.lengthSync() : 0;
    } else {
      staged = webBytes != null && webBytes.isNotEmpty;
      fileSize = webBytes?.length ?? 0;
    }

    return _sendWithRace(
      tempGuid: tempGuid,
      chat: c,
      httpCall: () => !staged
          ? Future.error(Exception('Attachment file not found at ${attachment.path}'))
          : SendMessageInterface.sendAttachmentMessage(
              chatGuid: c.guid,
              tempGuid: attachment.guid!,
              filePath: Capabilities.hasLocalFileSystem ? attachment.path : null,
              fileBytes: webBytes,
              fileName: attachment.transferName!,
              fileSize: fileSize,
              method: _resolveMethod(m, forAttachment: true),
              selectedMessageGuid: m.threadOriginatorGuid,
              effectId: m.expressiveSendStyleId,
              partIndex: int.tryParse(m.threadOriginatorPart?.split(':').firstOrNull ?? ''),
              isAudioMessage: isAudioMessage,
              chunked: SettingsSvc.serverDetails.isV2Server && fileSize > MessageApi.attachmentChunkSize,
            ),
      uploads: staged ? {attachment.guid!} : const {},
      onSuccess: (Map<String, dynamic> data) async {
        final newMessage = Message.fromMap(data['data']);
        final responseAttachments = ((data['data']?['attachments'] as List?) ?? <dynamic>[])
            .whereType<Map>()
            .map((e) => Attachment.fromMap(e.cast<String, dynamic>()))
            .toList();
        // Swap attachment GUIDs first, then swap the message GUID.
        for (final a in responseAttachments) {
          try {
            await _matchAttachmentWithExisting(c, tempGuid, a);
            // Complete the attachment state.  We pass both the temp and real
            // message GUIDs because the socket event may have already moved
            // the MessageState to the real key before the HTTP response arrived.
            // The state key is intentionally left at the temp attachment GUID
            // so the Obx can still find it; _syncAttachmentStates promotes it
            // to the real key when updateMessage delivers the updated struct.
            if (Get.isRegistered<MessagesService>(tag: c.guid)) {
              MessagesSvc(c.guid).notifyAttachmentSendComplete(tempGuid, newMessage.guid!, tempGuid, a);
              MessagesSvc(c.guid).updateMessage(newMessage);
            }
          } catch (e, st) {
            Logger.warn('Failed to replace attachment ${a.guid}', error: e, trace: st, tag: _tag);
          }
        }
        await _matchMessageWithExisting(c, tempGuid, newMessage);
        attachmentProgress.removeWhere((e) => e.guid == tempGuid);
      },
      onError: (error, stack) => _finalizeOutgoingFailure(
        c,
        m,
        tempGuid,
        logMessage: 'Failed to send attachment',
        error: error,
        stack: stack,
        onExtra: (errorMsg) async {
          // updateMessage (inside _finalizeOutgoingFailure) has already
          // re-keyed MessageState to errorMsg.guid, so notifyAttachmentTransferError
          // can use that key directly.
          if (Get.isRegistered<MessagesService>(tag: c.guid)) {
            MessagesSvc(c.guid).notifyAttachmentTransferError(errorMsg.guid!, attachment.guid!);
          }
          attachmentProgress.removeWhere((e) => e.guid == tempGuid);
        },
      ),
    );
  }

  /// Sends [m] as an iMessage app balloon from its app payload, with [image] (already staged) as its picture.
  Future<void> sendAppMessage(Chat c, Message m, Attachment? image) async {
    final tempGuid = m.guid!;
    final app = m.payloadData?.appData?.firstOrNull;
    void clearProgress() => attachmentProgress.removeWhere((e) => e.guid == tempGuid);

    return _sendWithRace(
      tempGuid: tempGuid,
      chat: c,
      // A queued turn or retry may outlive the connection to the v2 server it was created on.
      httpCall: () => !SettingsSvc.serverDetails.isV2Server
          ? Future.error(Exception('Sending iMessage app messages needs a v2 server'))
          : app?.url == null || m.balloonBundleId == null
          ? Future.error(Exception('Message $tempGuid has no app payload to send'))
          : SendMessageInterface.sendAppMessage(
              chatGuid: c.guid,
              tempGuid: tempGuid,
              balloonBundleId: m.balloonBundleId!,
              url: app!.url!,
              sessionId: app.sessionId,
              appName: app.appName,
              appId: AppSessionTypes.isGame(m) ? AppSessionTypes.gamePigeonAppId : null,
              summary: app.ldText,
              caption: app.userInfo?.caption,
              imagePath: Capabilities.hasLocalFileSystem && image != null && File(image.path).existsSync()
                  ? image.path
                  : null,
              imageBytes: !Capabilities.hasLocalFileSystem ? image?.bytes : null,
              // Every message a current GamePigeon sends is live; without it the recipient sees the caption and icon
              liveLayout: AppSessionTypes.isGame(m),
            ),
      onSuccess: (Map<String, dynamic> data) async {
        final newMessage = Message.fromMap(data['data']);
        final responseAttachments = ((data['data']?['attachments'] as List?) ?? <dynamic>[])
            .whereType<Map>()
            .map((e) => Attachment.fromMap(e.cast<String, dynamic>()))
            .toList();
        for (final a in responseAttachments) {
          try {
            await _matchAttachmentWithExisting(c, tempGuid, a);
            if (Get.isRegistered<MessagesService>(tag: c.guid)) {
              MessagesSvc(c.guid).notifyAttachmentSendComplete(tempGuid, newMessage.guid!, tempGuid, a);
            }
          } catch (e, st) {
            Logger.warn('Failed to replace attachment ${a.guid}', error: e, trace: st, tag: _tag);
          }
        }
        await _matchMessageWithExisting(c, tempGuid, newMessage);
        clearProgress();
      },
      onError: (error, stack) => _finalizeOutgoingFailure(
        c,
        m,
        tempGuid,
        logMessage: 'Failed to send app message',
        error: error,
        stack: stack,
        onExtra: (_) async => clearProgress(),
      ),
    );
  }

  /// Sends [attachments] as one message: each file is uploaded, then a single multipart message names them all.
  Future<void> sendMultiAttachment(Chat c, Message m, List<Attachment> attachments) async {
    final tempGuid = m.guid!;

    // Only update latest message if the attachment message is the current latest message.
    if (ChatsSvc.getChatState(c.guid)?.latestMessage.value?.guid == m.guid) {
      ChatsSvc.updateChatLatestMessage(c.guid, m);
    }

    final missing = Capabilities.hasLocalFileSystem
        ? attachments.where((a) => !File(a.path).existsSync()).map((a) => a.path).toList()
        : attachments
              .where((a) => a.bytes == null || a.bytes!.isEmpty)
              .map((a) => a.transferName ?? a.guid ?? 'attachment')
              .toList();
    // A retry can come after the server or the Private API setting changed
    final unsendable = missing.isNotEmpty
        ? 'Attachment files not found: ${missing.join(', ')}'
        : !SettingsSvc.canSendAttachmentsTogether
        ? 'Sending several attachments as one message needs server v1.7.0 or newer and Private API attachment sending'
        : null;

    void clearProgress() => attachmentProgress.removeWhere((e) => attachments.any((a) => a.guid == e.guid));

    return _sendWithRace(
      tempGuid: tempGuid,
      chat: c,
      httpCall: () => unsendable != null
          ? Future.error(Exception(unsendable))
          : SendMessageInterface.sendMultiAttachmentMessage(
              chatGuid: c.guid,
              tempGuid: tempGuid,
              files: attachments
                  .map(
                    (a) => {
                      'guid': a.guid,
                      'path': Capabilities.hasLocalFileSystem ? a.path : null,
                      'bytes': !Capabilities.hasLocalFileSystem ? a.bytes : null,
                      'name': a.transferName,
                    },
                  )
                  .toList(),
              subject: m.subject,
              selectedMessageGuid: m.threadOriginatorGuid,
              effectId: m.expressiveSendStyleId,
              partIndex: int.tryParse(m.threadOriginatorPart?.split(':').firstOrNull ?? ''),
            ),
      uploads: unsendable != null ? const {} : attachments.map((a) => a.guid!).toSet(),
      onSuccess: (Map<String, dynamic> data) async {
        final newMessage = Message.fromMap(data['data']);
        final responseAttachments = ((data['data']?['attachments'] as List?) ?? <dynamic>[])
            .whereType<Map>()
            .map((e) => Attachment.fromMap(e.cast<String, dynamic>()))
            .toList();
        // By message part; the server doesn't promise the attachments' order, so name, then position, are fallbacks
        final unmatched = [...attachments];
        for (final a in responseAttachments) {
          final partGuid = OutgoingMultiAttachment.sentTempGuid(tempGuid, newMessage, a);
          final temp =
              unmatched.firstWhereOrNull((t) => partGuid != null && t.guid == partGuid) ??
              unmatched.firstWhereOrNull((t) => t.transferName == a.transferName) ??
              unmatched.firstOrNull;
          if (temp == null) break;
          unmatched.remove(temp);
          final tempAttachmentGuid = temp.guid!;
          try {
            await _matchAttachmentWithExisting(c, tempAttachmentGuid, a);
            if (Get.isRegistered<MessagesService>(tag: c.guid)) {
              MessagesSvc(c.guid).notifyAttachmentSendComplete(tempGuid, newMessage.guid!, tempAttachmentGuid, a);
            }
          } catch (e, st) {
            Logger.warn('Failed to replace attachment $tempAttachmentGuid', error: e, trace: st, tag: _tag);
          }
        }
        // The socket's copy can still match these; until then they'd show as sending forever. A reply without
        // attachments (the server stopped waiting for the row) says nothing about them, so the update matches them
        if (responseAttachments.isNotEmpty && Get.isRegistered<MessagesService>(tag: c.guid)) {
          for (final a in unmatched) {
            MessagesSvc(c.guid).notifyAttachmentTransferError(tempGuid, a.guid!);
          }
        }
        await _matchMessageWithExisting(c, tempGuid, newMessage);
        clearProgress();
      },
      onError: (error, stack) => _finalizeOutgoingFailure(
        c,
        m,
        tempGuid,
        logMessage: 'Failed to send attachments',
        error: error,
        stack: stack,
        onExtra: (errorMsg) async {
          if (Get.isRegistered<MessagesService>(tag: c.guid)) {
            for (final a in attachments) {
              MessagesSvc(c.guid).notifyAttachmentTransferError(errorMsg.guid!, a.guid!);
            }
          }
          clearProgress();
        },
      ),
    );
  }

  // ── Finalization helpers ─────────────────────────────────────────────────

  /// Centralises the post-success steps shared by text and multipart send paths:
  ///
  /// 1. Parses the server-confirmed [Message] from [data].
  /// 2. Calls [_matchMessageWithExisting] to swap the temp DB record and update
  ///    [ChatState] with the confirmed message.
  /// 3. Calls [onExtra] with the confirmed message for type-specific
  ///    side-effects (e.g. updating a reaction parent's UI state).
  ///
  /// Note: [sendAttachment] success is intentionally handled inline because
  /// attachment GUID swaps must complete *before* the message GUID swap — an
  /// ordering constraint that doesn't fit the [onExtra] model.
  Future<void> _finalizeOutgoingSuccess(
    Chat c,
    String tempGuid,
    Map<String, dynamic> data, {
    Future<void> Function(Message confirmed)? onExtra,
  }) async {
    final serverMessage = Message.fromMap(data['data']);
    await _matchMessageWithExisting(c, tempGuid, serverMessage);
    await onExtra?.call(serverMessage);
  }

  /// Centralises the post-failure steps shared by every outgoing send path:
  ///
  /// 1. Logs at error level when [logMessage] is non-null.
  /// 2. When [error] is non-null: classifies it via [handleSendError] and
  ///    posts a "failed to send" notification unless the chat is open and in view.
  /// 3. Replaces the temp DB record with the error-state message.
  /// 4. Propagates the update to [MessagesService] and [ChatState].
  /// 5. Calls [onExtra] for type-specific side-effects (e.g. attachment
  ///    progress cleanup).
  /// 6. Takes a poll vote away again, however it failed (sending, preparing, canceled while queued).
  ///
  /// Returns the DB-hydrated error [Message] for callers that need it.
  Future<Message> _finalizeOutgoingFailure(
    Chat c,
    Message m,
    String tempGuid, {
    String? logMessage,
    Object? error,
    StackTrace? stack,
    Future<void> Function(Message errorMsg)? onExtra,
  }) async {
    if (logMessage != null) {
      Logger.error(logMessage, error: error, trace: stack, tag: _tag);
    }
    if (error != null) {
      m = handleSendError(error, m);
    }

    try {
      // Replace may fail, meaning it's already been replaced (likely by a socket event)
      final errorMsg = await MessageInterface.replaceMessage(oldGuid: tempGuid, newMessage: m);
      if (error != null && (!LifecycleSvc.isAlive || !ChatsSvc.isChatActive(c.guid))) {
        await NotificationsSvc.createFailedToSend(c);
      }
      if (Get.isRegistered<MessagesService>(tag: c.guid)) {
        MessagesSvc(c.guid).updateMessage(errorMsg, oldGuid: tempGuid);
      }

      // Only update latest message if the failed message is the current latest message.
      if (ChatsSvc.getChatState(c.guid)?.latestMessage.value?.guid == tempGuid) {
        ChatsSvc.updateChatLatestMessage(c.guid, errorMsg);
      }

      await onExtra?.call(errorMsg);
      if (AppSessionTypes.isPollVote(errorMsg)) await _dropFailedPollVote(c, errorMsg);
      return errorMsg;
    } catch (ex, st) {
      Logger.warn(ex.toString(), error: ex, trace: st, tag: _tag);
      return m;
    }
  }

  // ── DB helpers ──────────────────────────────────────────────────────────

  /// Replaces the temp message record ([existingGuid]) with [replacement] in
  /// the DB and notifies [MessagesService] so the UI bubble transitions.
  ///
  /// Handles the parallel-delivery race where [IncomingMessageHandler] may
  /// have already processed the socket echo:
  ///
  /// * If [replacement.guid] is already in the DB (socket beat HTTP): update
  ///   the existing record if [replacement] is newer, clean up the stale temp,
  ///   and update the controller.
  /// * Otherwise: call [Message.replaceMessage] to rename the temp record to
  ///   the real GUID.
  Future<void> _matchMessageWithExisting(Chat chat, String existingGuid, Message replacement) async {
    final alreadyPresent = replacement.guid != null ? await MessageRepo.findByGuid(replacement.guid!) : null;

    // Track the DB-hydrated confirmed message so we can update ChatState after the swap.
    late Message _confirmedMessage;

    if (alreadyPresent != null) {
      // Socket event won the race — real GUID is already in the DB.
      _confirmedMessage = alreadyPresent;
      final isNewer = replacement.isNewerThan(alreadyPresent);
      if (isNewer) {
        try {
          _confirmedMessage = await MessageInterface.replaceMessage(
            oldGuid: replacement.guid,
            newMessage: replacement,
          );
        } catch (ex, st) {
          Logger.warn(
            'Unable to replace message with GUID, "${replacement.guid}". The socket likely confirmed the message first.',
            error: ex,
            trace: st,
            tag: _tag,
          );
        }
      }

      // Clean up the stale temp record if it's distinct from the real one.
      if (existingGuid != replacement.guid) {
        final stale = await MessageRepo.findByGuid(existingGuid);
        if (stale != null) {
          await MessageRepo.deleteByGuid(stale.guid!);
          if (Get.isRegistered<MessagesService>(tag: chat.guid)) {
            // The socket's copy is already on screen under the real GUID, so the placeholder is removed rather than
            // renamed into a second bubble
            MessagesSvc(chat.guid).removeMessage(stale);
            MessagesSvc(chat.guid).updateMessage(_confirmedMessage);
          }
        }
      }
    } else {
      // Normal path: rename the temp record to the real GUID.
      try {
        // Capture the return value — it is fetched from the DB and has a valid id.
        final saved = await MessageInterface.replaceMessage(oldGuid: existingGuid, newMessage: replacement);
        _confirmedMessage = saved;
        if (Get.isRegistered<MessagesService>(tag: chat.guid)) {
          MessagesSvc(chat.guid).updateMessage(saved, oldGuid: existingGuid);
        }
      } catch (ex, st) {
        // If the temp message isn't found in the DB, the socket may have raced and
        // already inserted/replaced it under the real GUID. Re-check before upserting
        // so we don't clobber newer socket fields (e.g. dateDelivered/dateRead).
        Logger.warn(
          'Unable to replace message with GUID "$existingGuid". Socket likely confirmed the message first.',
          error: ex,
          trace: st,
          tag: _tag,
        );

        final raced = replacement.guid != null ? await MessageRepo.findByGuid(replacement.guid!) : null;
        if (raced != null) {
          if (raced.shouldTake(replacement)) {
            _confirmedMessage = await MessageInterface.replaceMessage(
              oldGuid: replacement.guid,
              newMessage: replacement,
            );
          } else {
            _confirmedMessage = raced;
          }
        } else {
          replacement.chatId ??= chat.id;
          _confirmedMessage = await MessageRepo.upsertMessage(replacement);
        }
        if (Get.isRegistered<MessagesService>(tag: chat.guid)) {
          // Update the UI, treating this as transitioning from temp to real GUID
          MessagesSvc(chat.guid).updateMessage(_confirmedMessage, oldGuid: existingGuid);
        }
      }
    }

    // Only update latest message if the failed message is the current latest message.
    if (ChatsSvc.getChatState(chat.guid)?.latestMessage.value?.guid == existingGuid) {
      ChatsSvc.updateChatLatestMessage(chat.guid, _confirmedMessage);
    }

    // Move the interactive media directory (for handwriten / digital-touch
    // messages) from the temp-GUID path to the real-GUID path so that
    // EmbeddedMedia.getContent finds the pre-staged local file immediately
    // instead of falling back to a server download.
    if (Capabilities.hasLocalFileSystem && existingGuid != replacement.guid && existingGuid.startsWith('temp')) {
      try {
        final oldMessageDir = Directory(join(FilesystemSvc.messagesPath, existingGuid));
        final newMessageDir = Directory(join(FilesystemSvc.messagesPath, replacement.guid!));
        if (oldMessageDir.existsSync() && !newMessageDir.existsSync()) {
          oldMessageDir.renameSync(newMessageDir.path);
        }
      } catch (ex) {
        Logger.warn(
          '[_matchMessageWithExisting] failed to move message media dir $existingGuid → ${replacement.guid}',
          error: ex,
          tag: _tag,
        );
      }
    }
  }

  /// Swaps a temp attachment GUID for the real one after the server confirms
  /// the upload.
  Future<void> _matchAttachmentWithExisting(Chat chat, String existingGuid, Attachment replacement) async {
    final alreadyPresent = await AttachmentRepo.findByGuid(replacement.guid!);
    if (alreadyPresent != null) {
      await AttachmentInterface.replaceAttachmentWithDiskRename(replacement.guid!, replacement);
      if (existingGuid != replacement.guid) {
        final stale = await AttachmentRepo.findByGuid(existingGuid);
        if (stale?.guid != null) {
          await AttachmentRepo.deleteByGuid(stale!.guid!);
        }
      } else {}
    } else {
      try {
        await AttachmentInterface.replaceAttachmentWithDiskRename(existingGuid, replacement);
      } catch (ex) {
        Logger.warn(
          '[_matchAttachmentWithExisting] FAILED: Unable to find & replace attachment with GUID $existingGuid',
          error: ex,
          tag: _tag,
        );
      }
    }

    // Move the file directory from the temp-GUID path to the real-GUID path so that
    // getContent finds the local file immediately without triggering a server download.
    if (Capabilities.hasLocalFileSystem && existingGuid != replacement.guid && existingGuid.startsWith('temp')) {
      try {
        final oldDir = Directory('${FilesystemSvc.attachmentsPath}/$existingGuid');
        final newDir = Directory(replacement.directory);
        if (oldDir.existsSync() && !newDir.existsSync()) {
          oldDir.renameSync(newDir.path);
        }
      } catch (ex) {
        Logger.warn(
          '[_matchAttachmentWithExisting] failed to move attachment dir $existingGuid → ${replacement.guid}',
          error: ex,
          tag: _tag,
        );
      }
    }
  }

  // ── Service lifecycle ────────────────────────────────────────────────────

  /// Cancels pending progress timers and fails any queued items.
  ///
  /// Called by GetIt when the singleton is unregistered.
  void dispose() {
    if (GetIt.I.isRegistered<GlobalIsolate>()) {
      GetIt.I<GlobalIsolate>().removeEventListener(
        IsolateEvent.attachmentUploadProgress,
        _handleAttachmentUploadProgressEvent,
      );
    }

    latestCancelToken?.cancel('OutgoingMessageHandler disposed');
    latestCancelToken = null;
    _sendProgressTrackers.clear();
    _pendingUploads.clear();
    // In-flight sends still settle their items' completers when their HTTP calls end
    for (final release in _queueReleases.values) {
      if (!release.isCompleted) release.complete();
    }
    _queueReleases.clear();

    for (final entry in _allEntries) {
      final completer = entry.item.completer;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(StateError('OutgoingMessageHandler disposed before item was processed'));
      }
    }
    for (final q in _queues.values) {
      q.clear();
    }
    _queues.clear();
  }

  /// Why tapback [type] on [m] can't be sent, or null if it can.
  static String? _unsendableTapbackReason(String type, Message m) {
    if (type == AppSessionTypes.POLL_VOTE) {
      if (!SettingsSvc.serverDetails.supportsPolls) return "Voting in polls needs a v2 server on macOS 26 or newer";
      if (!SettingsSvc.settings.enablePrivateAPI.value) return "Voting in polls needs the Private API";
      return PollPayload.selectionOf(m) == null ? "This vote has no choices" : null;
    }
    if (type == ReactionTypes.PLACED_STICKER) {
      return SettingsSvc.serverDetails.supportsStickers ? null : "Stickers need a v2 server";
    }
    if (ReactionTypes.isStickerTapback(type)) {
      return SettingsSvc.serverDetails.supportsStickerTapbacks
          ? null
          : "Sticker tapbacks need a v2 server on macOS 15 or newer";
    }
    if (!ReactionTypes.isEmojiTapback(type)) return null;
    if (isNullOrEmpty(m.associatedMessageEmoji)) return "This emoji tapback has no emoji";
    if (!SettingsSvc.serverDetails.supportsEmojiTapbacks) return "Emoji tapbacks need a v2 server on macOS 15 or newer";
    return null;
  }
}
