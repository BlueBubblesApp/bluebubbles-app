import 'package:bluebubbles/app/layouts/conversation_view/pages/handlers/message_animation_orchestrator.dart';
import 'package:bluebubbles/app/layouts/conversation_view/pages/handlers/message_list_animation_config.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/send_flight.dart';
import 'package:bluebubbles/services/ui/chat/message_list_gate.dart';
import 'package:bluebubbles/services/ui/chat/send_landing.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

double _seconds(Duration d) => d.inMicroseconds / Duration.microsecondsPerSecond;

void main() {
  group('SendFlight', () {
    test('the field keeps its width for a moment, then its leading edge sweeps in at a steady rate', () {
      expect(SendFlight.sweptWidth(0, 300), 300);
      expect(SendFlight.sweptWidth(0.025, 300), 300);
      expect(SendFlight.sweptWidth(0.18, 300), 0);
      expect(SendFlight.sweptWidth(0.5, 300), 0);

      final first = SendFlight.sweptWidth(0.05, 300) - SendFlight.sweptWidth(0.08, 300);
      final second = SendFlight.sweptWidth(0.12, 300) - SendFlight.sweptWidth(0.15, 300);
      expect(first, greaterThan(0));
      expect(first, moreOrLessEquals(second, epsilon: 1e-9));
    });

    test('the fill starts translucent and is opaque by the time the bubble leaves the field', () {
      expect(SendFlight.fillOpacity(0), SendFlight.startFillOpacity);
      expect(SendFlight.fillOpacity(0.1), inExclusiveRange(SendFlight.startFillOpacity, 1));
      expect(SendFlight.fillOpacity(0.19), 1);
      expect(SendFlight.fillOpacity(_seconds(SendFlight.duration)), 1);
    });

    test('the bubble travels to its row, passes it once by a few percent, and is at rest when the flight ends', () {
      expect(SendFlight.travel(0), 0);
      expect(SendFlight.travel(0.047), 0);

      var peak = 0.0;
      var crossings = 0;
      var previous = 0.0;
      for (var ms = 0; ms <= SendFlight.duration.inMilliseconds; ms++) {
        final value = SendFlight.travel(ms / 1000);
        if (value > peak) peak = value;
        if ((previous - 1) * (value - 1) < 0) crossings++;
        previous = value;
      }
      expect(peak, inExclusiveRange(1.02, 1.06));
      // Up past the row, and at most back down through it once more
      expect(crossings, inInclusiveRange(1, 2));
      expect(SendFlight.travel(_seconds(SendFlight.duration) - 0.001), moreOrLessEquals(1, epsilon: 0.005));
      expect(SendFlight.travel(_seconds(SendFlight.duration)), 1);
      // Most of the way there in under a third of a second
      expect(SendFlight.travel(0.3), greaterThan(0.9));
    });

    test('the bubble shrinks as it leaves the field and springs back to full size', () {
      expect(SendFlight.scale(0, 36), 1);
      expect(SendFlight.scale(0.085, 36), 1);
      expect(SendFlight.scale(0.187, 36), moreOrLessEquals(SendFlight.minScale, epsilon: 1e-9));
      expect(SendFlight.scale(0.13, 36), inExclusiveRange(SendFlight.minScale, 1));
      expect(SendFlight.scale(0.3, 36), inExclusiveRange(SendFlight.minScale, 1));
      expect(SendFlight.scale(_seconds(SendFlight.duration) - 0.001, 36), moreOrLessEquals(1, epsilon: 0.005));
      expect(SendFlight.scale(_seconds(SendFlight.duration), 36), 1);

      // Never smaller than its smallest, never much larger than full size
      for (var ms = 0; ms <= SendFlight.duration.inMilliseconds; ms++) {
        expect(SendFlight.scale(ms / 1000, 36), inInclusiveRange(SendFlight.minScale - 1e-9, 1.02));
      }
    });

    test('a taller bubble shrinks less', () {
      expect(SendFlight.minScaleFor(36), SendFlight.minScale);
      expect(SendFlight.minScaleFor(47), SendFlight.minScale);
      expect(SendFlight.minScaleFor(127), moreOrLessEquals(0.822, epsilon: 0.001));
      expect(SendFlight.minScaleFor(247), moreOrLessEquals(0.9, epsilon: 0.001));
      expect(SendFlight.minScaleFor(2000), 1);
      expect(SendFlight.scale(0.187, 247), greaterThan(SendFlight.scale(0.187, 47)));
    });
  });

  group('Sent row insertion', () {
    const rowKey = ValueKey('row');
    const rowHeight = 80.0;

    Future<AnimationController> pumpRow(
      WidgetTester tester,
      MessageInsertion insertion, {
      SendLanding? landing,
      String? guid,
    }) async {
      final animation = AnimationController(
        vsync: const TestVSync(),
        duration: MessageAnimationOrchestrator().insertionDuration(insertion),
      );
      addTearDown(animation.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.bottomLeft,
            child: KeyedSubtree(
              key: const ValueKey('room'),
              child: MessageAnimationOrchestrator().buildInsertion(
                insertion,
                animation: animation,
                landing: landing,
                guid: guid,
                child: const SizedBox(key: rowKey, height: rowHeight, width: 200),
              ),
            ),
          ),
        ),
      );
      return animation;
    }

    FadeTransition fadeOf(WidgetTester tester) => tester.widget<FadeTransition>(find.byType(FadeTransition));
    double opacityOf(WidgetTester tester) => fadeOf(tester).opacity.value;
    double roomOf(WidgetTester tester) => tester.getSize(find.byType(SizeTransition)).height;

    testWidgets('the list makes room for a flown row at once, and SendLanding reveals it when the bubble lands', (
      tester,
    ) async {
      final landing = SendLanding();
      addTearDown(landing.dispose);
      landing.start('temp-1');

      final animation = await pumpRow(tester, MessageInsertion.flownTo, landing: landing, guid: 'temp-1');
      expect(roomOf(tester), 0);
      expect(opacityOf(tester), 0);
      expect(fadeOf(tester).opacity.status, AnimationStatus.dismissed);

      final statuses = <AnimationStatus>[];
      fadeOf(tester).opacity.addStatusListener(statuses.add);

      // The room follows the curve, which differs on desktop, until the list has finished making all of it
      animation.value = 0.2;
      await tester.pump();
      final room = rowHeight * MessageListAnimationConfig.flownSizeCurve.transform(0.2);
      expect(room, inExclusiveRange(0, rowHeight));
      expect(roomOf(tester), moreOrLessEquals(room, epsilon: 0.01));
      expect(opacityOf(tester), 0);

      animation.value = 1;
      await tester.pump();
      expect(roomOf(tester), moreOrLessEquals(rowHeight, epsilon: 0.01));
      // Still hidden while the bubble hasn't landed yet
      expect(opacityOf(tester), 0);

      // Server confirms mid-flight: rename follows the active flight
      landing.renameGuid('temp-1', 'real-1');
      expect(landing.hides('temp-1'), isTrue);
      expect(landing.hides('real-1'), isTrue);

      // Bubble lands: row reveals immediately (and fires AnimationStatus.completed for ThreadLineAnchor)
      landing.markLanded('temp-1');
      expect(opacityOf(tester), 1);
      expect(statuses, [AnimationStatus.completed]);
      expect(landing.phase, SendLandingPhase.waitingForRow);

      // Next frame paints the visible row; post-frame callback finishes the handoff so the overlay tears down
      await tester.pump();
      expect(landing.phase, SendLandingPhase.idle);
      expect(opacityOf(tester), 1);
    });

    testWidgets('a row inserted after the bubble has already landed paints visible immediately and completes handoff', (
      tester,
    ) async {
      final landing = SendLanding();
      addTearDown(landing.dispose);
      landing.start('temp-late');
      landing.markLanded('temp-late');
      expect(landing.phase, SendLandingPhase.waitingForRow);

      await pumpRow(tester, MessageInsertion.flownTo, landing: landing, guid: 'temp-late');
      // Mounted already visible, and post-frame callback completed the handoff
      expect(opacityOf(tester), 1);
      expect(landing.phase, SendLandingPhase.idle);
    });

    testWidgets('a second send mid-flight immediately reveals the first row', (tester) async {
      final landing = SendLanding();
      addTearDown(landing.dispose);
      landing.start('temp-1');

      await pumpRow(tester, MessageInsertion.flownTo, landing: landing, guid: 'temp-1');
      expect(opacityOf(tester), 0);

      landing.start('temp-2');
      expect(opacityOf(tester), 1);
      expect(landing.hides('temp-1'), isFalse);
      expect(landing.hides('temp-2'), isTrue);
    });

    testWidgets('a sent row with no bubble flying to it fades in where it ends up while the list makes room', (
      tester,
    ) async {
      final animation = await pumpRow(tester, MessageInsertion.sentInPlace);
      final total = MessageListAnimationConfig.sentInsertionDuration.inMicroseconds;
      final room = find.byKey(const ValueKey('room'));

      animation.value = 100000 / total;
      await tester.pump();
      // Partly visible while there's only part of the room for it, and already where it will be at the end: its
      // bottom on the bottom of the room
      expect(opacityOf(tester), inExclusiveRange(0.4, 0.8));
      expect(roomOf(tester), lessThan(rowHeight));
      expect(tester.getRect(find.byKey(rowKey)).bottom, tester.getRect(room).bottom);

      animation.value = 300000 / total;
      await tester.pump();
      expect(opacityOf(tester), 1);

      animation.value = 1;
      await tester.pump();
      expect(roomOf(tester), rowHeight);
      expect(tester.getRect(find.byKey(rowKey)).bottom, tester.getRect(room).bottom);
    });
  });

  group('SendLanding & MessageListGate', () {
    setUpAll(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    });

    test('gate watchdog abandons SendLanding so no row can stay hidden', () async {
      final landing = SendLanding();
      addTearDown(landing.dispose);
      final gate = MessageListGate(maxHold: const Duration(milliseconds: 20), onForceRelease: landing.abandon);
      addTearDown(gate.dispose);

      gate.hold();
      landing.start('temp-stuck');
      expect(landing.hides('temp-stuck'), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(gate.isHeld, isFalse);
      expect(landing.phase, SendLandingPhase.idle);
      expect(landing.hides('temp-stuck'), isFalse);
    });

    test('deferred release opens the gate immediately and drains queued work in a microtask', () async {
      final gate = MessageListGate();
      addTearDown(gate.dispose);
      var ran = false;

      gate.hold();
      gate.run(() => ran = true);
      gate.release(deferred: true);

      expect(gate.isHeld, isFalse);
      expect(ran, isFalse);
      await Future<void>.microtask(() {});
      expect(ran, isTrue);
    });
  });
}
