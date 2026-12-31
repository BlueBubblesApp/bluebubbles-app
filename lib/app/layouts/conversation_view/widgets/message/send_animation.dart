import 'dart:async';
import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:async_task/async_task_extension.dart';
import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:bluebubbles/app/components/custom_text_editing_controllers.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/tail_clipper.dart';
import 'package:bluebubbles/app/wrappers/stateful_boilerplate.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/send_data.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/send_flight.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/delivered_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:mime_type/mime_type.dart';

class SendAnimation extends CustomStateful<ConversationViewController> {
  const SendAnimation({super.key, required super.parentController});

  @override
  CustomState createState() => _SendAnimationState();
}

class _SendAnimationState extends CustomState<SendAnimation, SendData, ConversationViewController>
    with SingleTickerProviderStateMixin {
  /// The message whose bubble is in flight, or null when none is.
  Message? message;

  Duration get _duration => SendFlight.durationFor(desktop: kIsDesktop);

  /// Runs once per flight; [SendFlight] turns its elapsed time into the bubble's motion.
  late final AnimationController _flight = AnimationController(vsync: this, duration: _duration)
    ..addListener(_measureComposer)
    ..addStatusListener(_flightStatusChanged);

  /// The text field's height when the flight began. The bubble starts centred on it.
  double _startFieldHeight = 0;

  /// How far past the text field's trailing edge the landed bubble reaches.
  double get _landingOverhang => samsung ? 38 : 5;

  // The padding above the text field's row in ConversationTextField, between it and the bottom of the message list
  static const double _composerTopPadding = 10;

  // Fallback typing-indicator height when the row hasn't been laid out yet.
  static const double _typingIndicatorFallbackHeight = 50.0;

  /// The height the text field's row settles at. Read on every frame of the flight, as clearing the sent message starts
  /// the field shrinking after the flight has begun.
  double _composerHeight = 0;

  void _measureComposer() {
    final stack = context.findAncestorRenderObjectOfType<RenderStack>();
    final row = context.findAncestorRenderObjectOfType<RenderFlex>();
    if (stack == null || row == null || !row.hasSize) return;
    double height = 0;
    // The buttons beside the field can be taller than it
    row.visitChildren((child) {
      height = max(height, child == stack ? _settledFieldHeight : (child as RenderBox).size.height);
    });
    _composerHeight = height;
  }

  /// What the text field is animating its height to: the size of what's inside its AnimatedSize.
  double get _settledFieldHeight {
    final field = controller.textFieldKey.currentContext?.findRenderObject();
    RenderAnimatedSize? animated;
    void find(RenderObject object) {
      if (object is RenderAnimatedSize) {
        animated = object;
      } else if (animated == null) {
        object.visitChildren(find);
      }
    }

    if (field != null) find(field);
    return animated?.child?.size.height ?? (field as RenderBox?)?.size.height ?? 0;
  }

  /// The height the text field loses when the message being sent is cleared from it.
  double get _extraLinesHeight {
    double height = 0;
    void find(RenderObject object) {
      if (object is RenderEditable) {
        height += max(0, object.size.height - object.preferredLineHeight);
      } else {
        object.visitChildren(find);
      }
    }

    final field = controller.textFieldKey.currentContext?.findRenderObject();
    if (field != null) find(field);
    return height;
  }

  // Height of the focus-info widget (NotificationsSilencedBanner) above the text field.
  double get focusInfoSize =>
      (controller.focusInfoKey.currentContext?.findRenderObject() as RenderBox?)?.size.height ?? 0;

  // Offset for typing indicator when it is settled visible.
  //
  // Resolved from the observable rather than the RenderBox when the indicator is
  // hidden, because the row does not collapse the instant the flag flips: on
  // hide, TypingIndicator runs a 280ms ScaleTransition (paint-only, so the row
  // keeps its full layout height throughout) before removing the bubble from the
  // tree, and only then does its AnimatedSize collapse the height over 200ms.
  // Measuring during that ~480ms tail returns the *old* height and would freeze
  // the target ~55px too high. The flag is already the settled end state, so
  // trust it and skip the measurement entirely.
  double get _typingIndicatorOffset {
    if (!controller.showTypingIndicator.value) return 0;
    final measured = (controller.typingInfoKey.currentContext?.findRenderObject() as RenderBox?)?.size.height;
    if (measured != null && measured > 0) {
      return measured;
    }
    return _typingIndicatorFallbackHeight;
  }

  // Offset for the pill row (smart replies and quick actions) when it is visible.
  double get _pillRowOffset => controller.showPillRow.value ? controller.pillRowHeight.value : 0;

  // Snapshot of _liveListOffset taken when a send animation starts, and cleared
  // when the bubble is torn down. Null whenever no send is in flight.
  //
  // The typing indicator and the focus-info banner animate their height
  // (AnimatedSize). The message list gate keeps *new* events from starting such a
  // transition mid-flight, but it can't rewind one that was already running when
  // the user hit send, so what's below the newest bubble is frozen for the flight.
  double? _frozenListOffset;

  // How far above the bottom of the Stack the bottom of the animation bubble
  // lands at the end of its travel.
  double get _animationBottomOffset => _composerHeight + _composerTopPadding + (_frozenListOffset ?? _liveListOffset);

  // How far the sent bubble sits above the bottom of the list.
  double get _liveListOffset =>
      focusInfoSize +
      TranscriptMetrics.current.partSpacing +
      DeliveredIndicator.sendingHeight(context, isGroup: controller.chat.isGroup) +
      _typingIndicatorOffset +
      _pillRowOffset;

  @override
  void initState() {
    super.initState();
    controller.sendFunc = send;
    controller.sendLanding.addListener(_onLandingChanged);

    // If ChatCreator pre-queued a send before navigating here, fire it now.
    //
    // We wait on messagesViewReady instead of a bare addPostFrameCallback so
    // that the send only fires after MessagesView has *fully* initialized —
    // handlers registered AND _listKey recreated (async loadChunk path).
    // Without this wait the sendAnimation's addPostFrameCallback can fire
    // between the _listKey recreation and the following setState flush, so
    // handleNewMessage's insertItem call finds a null currentState and silently
    // no-ops, causing the sent message to never appear in the list.
    if (controller.pendingSend != null) {
      final pendingData = controller.pendingSend!;
      controller.pendingSend = null;
      controller.messagesViewReady.then((_) {
        if (!mounted) return;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          // Some extra time to ensure the list is fully ready and the insertItem
          // call in handleNewMessage doesn't find a null currentState and no-op,
          // causing the sent message to never appear in the list.
          await Future.delayed(const Duration(milliseconds: 250));
          if (!mounted) return;
          await send(pendingData);

          // Clear the text field and attachments now that the send has been queued,
          // mirroring what ConversationTextField.sendMessage() does for normal sends.
          controller.pickedAttachments.clear();
          controller.textController.clear();
          controller.subjectTextController.clear();
          controller.replyToMessage = null;
        });
      });
    }
  }

  @override
  void dispose() {
    controller.sendLanding.removeListener(_onLandingChanged);
    _flight.dispose();
    // The widget can be torn down mid-flight (user leaves the chat while the
    // bubble is traveling), in which case the flight never completes. Reveal
    // any hidden row and open the gate asynchronously so queued callbacks
    // don't mutate observables while the widget tree is locked during teardown.
    controller.sendLanding.abandon();
    controller.messageListGate.release(deferred: true);
    super.dispose();
  }

  /// Tells [SendLanding] the bubble has come to rest so the row underneath reveals and reports back after painting.
  void _flightStatusChanged(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    final guid = message?.guid;
    if (guid != null) {
      controller.sendLanding.markLanded(guid);
    } else {
      _clearFlight();
    }
  }

  /// Tears down the overlay bubble and opens the message list gate once [SendLanding] returns to idle (either because
  /// the row painted visible underneath it, or because the watchdog abandoned the handoff).
  void _onLandingChanged() {
    if (!mounted || message == null || controller.sendLanding.isActive) return;
    _clearFlight();
  }

  void _clearFlight() {
    if (_flight.isAnimating) _flight.stop();
    setState(() {
      _frozenListOffset = null;
      message = null;
    });
    // Released only once the animated bubble is gone, not when it lands, so
    // nothing shifts underneath it while it is still overlaid.
    controller.messageListGate.release();
  }

  Attachment _outgoingAttachment(PlatformFile file) => Attachment(
        isOutgoing: true,
        mimeType: mime(file.path) ?? mime(file.name),
        uti: "public.jpg",
        transferName: file.name,
        totalBytes: file.size,
        // Store the original source path in metadata so prepAttachments can copy it.
        // For bytes-only files (clipboard/GIF keyboard), store bytes in the transient field
        // so prepAttachments can write them to disk.
        metadata: file.path != null ? {'source_path': file.path} : null,
        bytes: file.path == null ? file.bytes : null,
      );

  Future<void> send(SendData data) async {
    // do not add anything above this line, the attachments must be extracted first
    final attachments = List<PlatformFile>.from(data.attachments);
    final text = data.text;
    // The pill row holds two kinds of pill. Smart replies are ML suggestions and
    // are cleared once the outgoing message is inserted; quick actions ("Attach
    // recent photo", "Jump to oldest unread") are the app's own and survive a
    // send.
    //
    // A row of only smart replies is about to disappear, so hide it now, before
    // the landing target is computed below. Otherwise it vanishes mid-flight,
    // shrinking _animationBottomOffset while the bubble is still heading for the
    // old, taller target, and the bubble lands too high and snaps down.
    //
    // A row with any quick action keeps its height through the send, so that
    // height has to stay in the target or the bubble lands a row too low and
    // hops up.
    if (controller.showPillRow.value && !controller.pillRowHasQuickActions) {
      controller.updatePillRowLayout(visible: false, height: 0);
    }
    if (SettingsSvc.settings.scrollToBottomOnSend.value) {
      await controller.scrollForSend();
    }
    if (SettingsSvc.settings.sendSoundPath.value != null &&
        !(isNullOrEmptyString(text) && isNullOrEmptyString(data.subject) && controller.pickedAttachments.isEmpty)) {
      if (kIsDesktop) {
        Player player = Player();
        await player.setVolume(SettingsSvc.settings.soundVolume.value.toDouble());
        await player.open(Media(SettingsSvc.settings.sendSoundPath.value!));
        player.stream.completed
            .firstWhere((completed) => completed)
            .then((_) async => Future.delayed(const Duration(milliseconds: 450), () async => await player.dispose()));
      } else {
        PlayerController controller = PlayerController();
        controller
            .preparePlayer(
                path: SettingsSvc.settings.sendSoundPath.value!, volume: SettingsSvc.settings.soundVolume.value / 100)
            .then((_) => controller.startPlayer());
      }
    }

    // Several files go as one message, as in Messages, when the server can
    final sendTogether = attachments.length > 1 &&
        !data.isAudioMessage &&
        attachments.every((f) => f.balloonBundleId == null) &&
        SettingsSvc.canSendAttachmentsTogether;
    if (sendTogether) {
      final message = Message(
        text: "",
        dateCreated: DateTime.now(),
        hasAttachments: true,
        isFromMe: true,
        handleId: 0,
        threadOriginatorGuid: data.replyGuid,
        threadOriginatorPart: "${data.replyPart ?? 0}:0:0",
        expressiveSendStyleId: data.effectId,
      );
      message.generateTempGuid();
      await OutgoingMsgHandler.queue(
        OutgoingMultiAttachment(
          chat: controller.chat,
          message: message,
          attachments: attachments.map(_outgoingAttachment).toList(),
        ),
      );
    }

    for (int i = 0; !sendTogether && i < attachments.length; i++) {
      final file = attachments[i];
      final attachment = _outgoingAttachment(file);

      final message = Message(
        text: "",
        dateCreated: DateTime.now(),
        hasAttachments: true,
        balloonBundleId: file.balloonBundleId,
        isFromMe: true,
        handleId: 0,
        threadOriginatorGuid: i == 0 ? data.replyGuid : null,
        threadOriginatorPart: i == 0 ? "${data.replyPart ?? 0}:0:0" : null,
        expressiveSendStyleId: data.effectId,
      );
      message.generateTempGuid();
      attachment.guid = message.guid;
      await OutgoingMsgHandler.queue(
        OutgoingAttachment(
          chat: controller.chat,
          message: message,
          attachment: attachment,
          isAudioMessage: data.isAudioMessage,
        ),
      );
    }

    if (text.isNotEmpty || data.subject.isNotEmpty) {
      final runs = MentionTextEditingController.attributedRuns(text, data.runs);
      final _message = Message(
        text: text.isEmpty && data.subject.isNotEmpty ? data.subject : text,
        subject: text.isEmpty && data.subject.isNotEmpty ? null : data.subject,
        threadOriginatorGuid: attachments.isEmpty ? data.replyGuid : null,
        threadOriginatorPart: attachments.isEmpty ? "${data.replyPart ?? 0}:0:0" : null,
        expressiveSendStyleId: data.effectId,
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
        hasDdResults: true,
        attributedBody: [if (runs.isNotEmpty) AttributedBody(string: text, runs: runs)],
      );
      // Close the message list gate before the outgoing message is queued, so
      // that a message arriving during the flight can't insert into the list or
      // toggle the rows below it and move the landing target computed by
      // _animationBottomOffset. Nothing waits on this — deferred work replays
      // as soon as the bubble is torn down (or on dispose, or via the gate's
      // watchdog if the flight never completes).
      //
      // The outgoing message this animation lands on is queued *after* the hold
      // but bypasses the gate in MessagesView.handleNewMessage, so the send is
      // never delayed by its own hold.
      //
      // Only fly a bubble when the list is resting at the newest message (no Send Later rows in view and not
      // scrolled up into older messages) and Reduce Motion is off. Otherwise the row animates in on its own.
      final reduceMotion = SettingsSvc.settings.reduceMotion.value ||
          (mounted && MediaQuery.disableAnimationsOf(context));
      final flies = controller.atNewestMessage && !reduceMotion;
      if (flies) {
        if (kIsDesktop) {
          // Set before the message is queued, as its row moves along with the bubble
          _measureComposer();
          SendFlight.desktopRise = _composerHeight - _extraLinesHeight + _composerTopPadding + _liveListOffset;
          _flight.duration = _duration;
        }
        _message.generateTempGuid();
        controller.messageListGate.hold();
        controller.sendLanding.start(_message.guid!);
      }
      OutgoingMsgHandler.queue(
        (_message.attributedBody.isNotEmpty)
            ? OutgoingMultipartMessage(
                chat: controller.chat,
                message: _message,
              )
            : OutgoingMessage(
                chat: controller.chat,
                message: _message,
              ),
      );
      if (flies) {
        final fieldBox = controller.textFieldKey.currentContext?.findRenderObject() as RenderBox?;
        setState(() {
          // Freeze what's below the newest bubble for the whole flight. Computed here rather
          // than in build() so it reflects the layout at the moment of the send —
          // notably after updatePillRowLayout() above has already zeroed a pill
          // row that won't survive the send.
          _frozenListOffset = _liveListOffset;
          _startFieldHeight = (fieldBox?.hasSize ?? false) ? fieldBox!.size.height : 0;
          message = _message;
        });
        _flight.forward(from: 0);
      }
    }
    super.updateWidget(data);
  }

  @override
  Widget build(BuildContext context) {
    final message = this.message;
    // Always positioned, so the Stack never sizes itself to this widget
    if (message == null) return const Positioned.fill(child: SizedBox.shrink());

    final bigEmoji = message.isBigEmoji;
    final iMessage = controller.chat.isIMessage;
    final fill = BubbleFill.sentColor(context, iMessage: iMessage, sending: true);
    final textColor = BubbleFill.defaultTextColor(context, isFromMe: true, iMessage: iMessage);
    // The same limits and padding as the bubble this lands on (TextBubble), so the text wraps the same way
    final padding = const EdgeInsets.symmetric(vertical: 8, horizontal: 15).add(
      EdgeInsets.only(right: bigEmoji ? 0 : TranscriptMetrics.current.tailGutter),
    );
    final typicalWidth =
        bigEmoji ? NavigationSvc.width(context) : TranscriptMetrics.current.maxBubbleWidth(context) - 40;
    final text = Padding(
      padding: message.fullText.length == 1 ? const EdgeInsets.only(left: 3, right: 3) : EdgeInsets.zero,
      child: RichText(
        textWidthBasis: TextWidthBasis.longestLine,
        text: TextSpan(
          children: buildMessageSpans(
            context,
            MessagePart(part: 0, text: message.text, subject: message.subject),
            message,
            colorOverride: textColor,
          ),
        ),
      ),
    );
    final clipper = TailClipper(BubbleStyle.current(isFromMe: true, hasTail: true));

    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fieldWidth = constraints.maxWidth;
            return AnimatedBuilder(
              animation: _flight,
              builder: (context, _) {
                final t = _flight.value * _duration.inMicroseconds / Duration.microsecondsPerSecond;
                final sweptWidth = SendFlight.sweptWidth(t, fieldWidth, desktop: kIsDesktop);
                return _FlightTransform(
                  time: t,
                  travel: SendFlight.travel(t, desktop: kIsDesktop),
                  startFieldHeight: _startFieldHeight,
                  landingBottom: _animationBottomOffset,
                  landingOverhang: _landingOverhang,
                  child: ClipPath(
                    clipper: clipper,
                    child: Container(
                      constraints: BoxConstraints(
                        minWidth: sweptWidth,
                        maxWidth: max(sweptWidth, typicalWidth),
                        minHeight: 36,
                      ),
                      color: bigEmoji ? null : fill.withValues(alpha: SendFlight.fillOpacity(t, desktop: kIsDesktop)),
                      padding: padding,
                      // The text keeps the bubble's wrapping while the box around it is still the field's width
                      child: Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: 1,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: typicalWidth - padding.horizontal),
                          child: text,
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Positions and scales the flying bubble in the text field's Stack using its exact laid-out size on the same frame.
///
/// Centred on the field with their trailing edges together when [travel] is 0, and with its bottom [landingBottom]
/// above the field's and its trailing edge [landingOverhang] past the field's when [travel] is 1. A bubble taller
/// than the field starts with their bottoms together instead.
class _FlightTransform extends SingleChildRenderObjectWidget {
  const _FlightTransform({
    required this.time,
    required this.travel,
    required this.startFieldHeight,
    required this.landingBottom,
    required this.landingOverhang,
    required super.child,
  });

  final double time;
  final double travel;
  final double startFieldHeight;
  final double landingBottom;
  final double landingOverhang;

  @override
  _RenderFlightTransform createRenderObject(BuildContext context) => _RenderFlightTransform(
        time: time,
        travel: travel,
        startFieldHeight: startFieldHeight,
        landingBottom: landingBottom,
        landingOverhang: landingOverhang,
      );

  @override
  void updateRenderObject(BuildContext context, _RenderFlightTransform renderObject) {
    renderObject
      ..time = time
      ..travel = travel
      ..startFieldHeight = startFieldHeight
      ..landingBottom = landingBottom
      ..landingOverhang = landingOverhang;
  }
}

class _RenderFlightTransform extends RenderShiftedBox {
  _RenderFlightTransform({
    required double time,
    required double travel,
    required double startFieldHeight,
    required double landingBottom,
    required double landingOverhang,
  })  : _time = time,
        _travel = travel,
        _startFieldHeight = startFieldHeight,
        _landingBottom = landingBottom,
        _landingOverhang = landingOverhang,
        super(null);

  double _time;
  set time(double value) {
    if (_time == value) return;
    _time = value;
    markNeedsPaint();
  }

  double _travel;
  set travel(double value) {
    if (_travel == value) return;
    _travel = value;
    markNeedsLayout();
  }

  double _startFieldHeight;
  set startFieldHeight(double value) {
    if (_startFieldHeight == value) return;
    _startFieldHeight = value;
    markNeedsLayout();
  }

  double _landingBottom;
  set landingBottom(double value) {
    if (_landingBottom == value) return;
    _landingBottom = value;
    markNeedsLayout();
  }

  double _landingOverhang;
  set landingOverhang(double value) {
    if (_landingOverhang == value) return;
    _landingOverhang = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final child = this.child;
    if (child == null) return;
    child.layout(const BoxConstraints(), parentUsesSize: true);
    final childSize = child.size;
    // The message is on the field's last line, so with a subject line above it, the middle of the field is too high
    final startBottom = kIsDesktop ? 0.0 : max(0.0, (_startFieldHeight - childSize.height) / 2);
    final bottom = lerpDouble(startBottom, _landingBottom, _travel)!;
    (child.parentData! as BoxParentData).offset = Offset(
      size.width + _landingOverhang * _travel - childSize.width,
      size.height - bottom - childSize.height,
    );
  }

  Matrix4? _scaleTransform(RenderBox child) {
    final scale = SendFlight.scale(_time, child.size.height, desktop: kIsDesktop);
    if (scale == 1.0) return null;
    final childOffset = (child.parentData! as BoxParentData).offset;
    // Scale about the middle of the child's trailing edge (Alignment.centerRight).
    final pivot = childOffset + Offset(child.size.width, child.size.height / 2);
    return Matrix4.identity()
      ..translateByDouble(pivot.dx, pivot.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final scaleTransform = _scaleTransform(child);
    if (scaleTransform != null) transform.multiply(scaleTransform);
    super.applyPaintTransform(child, transform);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final childOffset = (child.parentData! as BoxParentData).offset;
    final transform = _scaleTransform(child);
    if (transform == null) {
      layer = null;
      context.paintChild(child, offset + childOffset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      (context, offset) => context.paintChild(child, offset + childOffset),
      oldLayer: layer as TransformLayer?,
    );
  }
}
