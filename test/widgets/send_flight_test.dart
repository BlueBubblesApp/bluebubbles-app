import 'package:bluebubbles/app/layouts/conversation_view/pages/handlers/message_animation_orchestrator.dart';
import 'package:bluebubbles/app/layouts/conversation_view/pages/handlers/message_list_animation_config.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/send_flight.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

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

    Future<AnimationController> pumpRow(WidgetTester tester, MessageInsertion insertion) async {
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
                child: const SizedBox(key: rowKey, height: rowHeight, width: 200),
              ),
            ),
          ),
        ),
      );
      return animation;
    }

    double opacityOf(WidgetTester tester) =>
        tester.widget<FadeTransition>(find.byType(FadeTransition)).opacity.value;
    double roomOf(WidgetTester tester) => tester.getSize(find.byType(SizeTransition)).height;

    testWidgets('the list makes room for a row the bubble flies to at once, and shows it only as the bubble settles', (
      tester,
    ) async {
      final animation = await pumpRow(tester, MessageInsertion.flownTo);
      expect(roomOf(tester), 0);
      expect(opacityOf(tester), 0);

      final total = MessageListAnimationConfig.sentInsertionDuration.inMicroseconds;
      // Over half the room in the first 80 ms, all of it once the list has finished making room
      animation.value = 80000 / total;
      await tester.pump();
      expect(roomOf(tester), inExclusiveRange(rowHeight * 0.5, rowHeight * 0.75));
      expect(opacityOf(tester), 0);

      animation.value = SendFlight.listShift.inMicroseconds / total;
      await tester.pump();
      expect(roomOf(tester), moreOrLessEquals(rowHeight, epsilon: 0.01));
      expect(opacityOf(tester), 0);

      animation.value = 0.93;
      await tester.pump();
      expect(opacityOf(tester), 0);

      animation.value = 1;
      await tester.pump();
      expect(opacityOf(tester), 1);
      // Visible before the landed bubble over it is taken down
      expect(MessageListAnimationConfig.sentInsertionDuration, lessThan(SendFlight.duration));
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
}
