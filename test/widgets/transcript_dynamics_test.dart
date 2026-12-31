import 'dart:math';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_dynamics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _buildList({
  required TranscriptDynamics dynamics,
  required int itemCount,
  double itemHeight = 80,
  double gapAbove = 12,
  bool Function(int index)? continuesAbove,
  ScrollController? controller,
  bool reverse = false,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 600,
        child: CustomScrollView(
          controller: controller,
          reverse: reverse,
          slivers: [
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => TranscriptDynamicsItem(
                  key: ValueKey('row-$index'),
                  dynamics: dynamics,
                  continuesAbove: continuesAbove?.call(index) ?? false,
                  gapAbove: gapAbove,
                  child: SizedBox(height: itemHeight, width: double.infinity),
                ),
                childCount: itemCount,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

RenderTranscriptDynamicsItem _renderOf(WidgetTester tester, int index) {
  return tester.renderObject<RenderTranscriptDynamicsItem>(find.byKey(ValueKey('row-$index')));
}

void main() {
  testWidgets('disabled by default and settles immediately when disabled', (tester) async {
    final dynamics = TranscriptDynamics(vsync: const TestVSync());
    addTearDown(dynamics.dispose);

    await tester.pumpWidget(_buildList(dynamics: dynamics, itemCount: 8));
    expect(dynamics.enabled, isFalse);
    expect(dynamics.isSettled, isTrue);

    // No-op when disabled
    dynamics.scrolled(20, anchorY: 40);
    await tester.pump(const Duration(milliseconds: 16));
    expect(dynamics.isSettled, isTrue);
    expect(_renderOf(tester, 5).offset, 0);

    // Enable, scroll to displace rows, then disable -> instant reset
    dynamics.enabled = true;
    for (var i = 0; i < 6; i++) {
      dynamics.scrolled(16, anchorY: 40);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(dynamics.isSettled, isFalse);
    expect(_renderOf(tester, 5).offset, isNot(0));

    dynamics.enabled = false;
    expect(dynamics.isSettled, isTrue);
    expect(_renderOf(tester, 5).offset, 0);
  });

  testWidgets('row under the finger tracks it while rows further away trail further', (tester) async {
    final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
    addTearDown(dynamics.dispose);

    await tester.pumpWidget(_buildList(dynamics: dynamics, itemCount: 8, itemHeight: 80, gapAbove: 12));

    // Anchor directly on row 0's center (y = 40); scroll content downward (delta > 0)
    for (var i = 0; i < 10; i++) {
      dynamics.scrolled(14, anchorY: 40);
      await tester.pump(const Duration(milliseconds: 16));
    }

    final near = _renderOf(tester, 0).offset;
    final mid = _renderOf(tester, 3).offset;
    final far = _renderOf(tester, 6).offset;

    expect(near, closeTo(0, 0.5));
    expect(mid, lessThan(-2.0));
    expect(far, lessThan(mid));
  });

  testWidgets('rows of one message move as a single block', (tester) async {
    final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
    addTearDown(dynamics.dispose);

    // Rows 2, 3, 4 are parts of one message
    await tester.pumpWidget(
      _buildList(
        dynamics: dynamics,
        itemCount: 8,
        itemHeight: 70,
        gapAbove: 12,
        continuesAbove: (i) => i == 3 || i == 4,
      ),
    );

    for (var i = 0; i < 10; i++) {
      dynamics.scrolled(-16, anchorY: 35);
      await tester.pump(const Duration(milliseconds: 16));
    }

    final r2 = _renderOf(tester, 2);
    final r3 = _renderOf(tester, 3);
    final r4 = _renderOf(tester, 4);
    expect(r2.offset, greaterThan(2.0));
    expect(r3.offset, equals(r2.offset));
    expect(r4.offset, equals(r2.offset));
  });

  testWidgets('gap protection prevents adjacent runs from closing past 2 px', (tester) async {
    final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
    addTearDown(dynamics.dispose);

    // Small gapAbove = 6 px -> at most 4 px of squeeze allowed between adjacent runs
    await tester.pumpWidget(_buildList(dynamics: dynamics, itemCount: 8, itemHeight: 80, gapAbove: 6));

    // Anchor at row 0 (y = 40); scroll down aggressively so rows below try to squeeze up toward row 0
    for (var i = 0; i < 15; i++) {
      dynamics.scrolled(25, anchorY: 40);
      await tester.pump(const Duration(milliseconds: 16));
    }

    for (var i = 1; i < 7; i++) {
      final above = _renderOf(tester, i - 1).offset;
      final below = _renderOf(tester, i).offset;
      // below may not move closer than 4 px (gapAbove 6 - minGap 2) toward above
      expect(below, greaterThanOrEqualTo(above - 4.0001));
    }
  });

  testWidgets('trails in proportion to the scroll speed and stays within the cache extent', (tester) async {
    Future<double> trailAt(double pxPerFrame, {int frames = 20}) async {
      final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
      final controller = ScrollController();
      addTearDown(() {
        dynamics.dispose();
        controller.dispose();
      });
      await tester.pumpWidget(
        _buildList(dynamics: dynamics, itemCount: 400, itemHeight: 80, gapAbove: 16, controller: controller),
      );
      // The anchor rides with the content, as a finger does, so each row keeps its distance from it
      var anchorY = 40.0;
      for (var i = 0; i < frames; i++) {
        controller.jumpTo(controller.offset + pxPerFrame);
        anchorY -= pxPerFrame;
        dynamics.scrolled(-pxPerFrame, anchorY: anchorY);
        await tester.pump(const Duration(microseconds: 16667));
      }
      var furthest = 0.0;
      for (final row in tester.renderObjectList<RenderTranscriptDynamicsItem>(find.byType(TranscriptDynamicsItem))) {
        furthest = max(furthest, row.offset);
      }
      return furthest;
    }

    // Rows at the far end of the viewport trail the most, and twice as far at twice the speed
    final slow = await trailAt(5);
    final fast = await trailAt(10);
    expect(slow, greaterThan(5.0));
    expect(fast, closeTo(slow * 2, 0.1));

    // A fling far faster than a finger moves still leaves rows where the list has built their neighbours
    final fling = await trailAt(400, frames: 8);
    expect(fling, greaterThan(fast));
    expect(fling, lessThanOrEqualTo(120.0));
  });

  testWidgets('a row 320 px behind the finger trails a 1000 px/s drag by 18.6 px', (tester) async {
    final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
    final controller = ScrollController();
    addTearDown(() {
      dynamics.dispose();
      controller.dispose();
    });
    await tester.pumpWidget(
      _buildList(dynamics: dynamics, itemCount: 40, itemHeight: 80, gapAbove: 16, controller: controller),
    );

    // The finger is on row 3's center and drags the content up; row 7's center is 320 px below it
    const perFrame = 1000 / 60;
    var fingerY = 280.0;
    for (var i = 0; i < 12; i++) {
      controller.jumpTo(controller.offset + perFrame);
      fingerY -= perFrame;
      dynamics.scrolled(-perFrame, anchorY: fingerY);
      await tester.pump(const Duration(microseconds: 16667));
    }

    expect(_renderOf(tester, 7).offset, closeTo(18.6, 0.3));
    expect(_renderOf(tester, 3).offset, closeTo(0, 0.3));
  });

  testWidgets('eases to exact rest without overshoot and stops the ticker', (tester) async {
    final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
    addTearDown(dynamics.dispose);

    await tester.pumpWidget(_buildList(dynamics: dynamics, itemCount: 8, itemHeight: 80, gapAbove: 16));

    for (var i = 0; i < 12; i++) {
      dynamics.scrolled(-16, anchorY: 40);
      await tester.pump(const Duration(milliseconds: 16));
    }

    final displaced = _renderOf(tester, 6).offset;
    expect(displaced, greaterThan(6.0));
    expect(dynamics.isSettled, isFalse);

    // Stop scrolling: the row closes on its place from one side and never passes it
    var minOffsetDuringSettle = displaced;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final cur = _renderOf(tester, 6).offset;
      if (cur < minOffsetDuringSettle) minOffsetDuringSettle = cur;
      if (dynamics.isSettled) break;
    }

    expect(dynamics.isSettled, isTrue);
    expect(minOffsetDuringSettle, greaterThanOrEqualTo(-0.01));
    expect(_renderOf(tester, 6).offset, 0.0);
  });

  testWidgets('refresh-rate independence: 60 Hz and 120 Hz produce matching trajectories', (tester) async {
    Future<double> runAtHz(int hz) async {
      final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
      addTearDown(dynamics.dispose);
      await tester.pumpWidget(_buildList(dynamics: dynamics, itemCount: 8, itemHeight: 80, gapAbove: 16));

      final stepMicros = (1000000 / hz).round();
      final frames = (0.35 * hz).round();
      final deltaPerFrame = -800.0 / hz;

      // Prime one frame so _lastDt locks onto the display cadence
      dynamics.scrolled(deltaPerFrame, anchorY: 40);
      await tester.pump(Duration(microseconds: stepMicros));

      for (var i = 1; i < frames; i++) {
        dynamics.scrolled(deltaPerFrame, anchorY: 40);
        await tester.pump(Duration(microseconds: stepMicros));
      }
      return _renderOf(tester, 5).offset;
    }

    final offset60 = await runAtHz(60);
    final offset120 = await runAtHz(120);

    expect(offset60, greaterThan(5.0));
    expect((offset60 - offset120).abs(), lessThan(0.75));
  });

  testWidgets('newly scrolled-in row takes its neighbour\'s offset on its first painted frame', (tester) async {
    final dynamics = TranscriptDynamics(vsync: const TestVSync())..enabled = true;
    final controller = ScrollController();
    addTearDown(() {
      dynamics.dispose();
      controller.dispose();
    });

    await tester.pumpWidget(
      _buildList(
        dynamics: dynamics,
        itemCount: 30,
        itemHeight: 100,
        gapAbove: 16,
        controller: controller,
      ),
    );

    // Row 15 is outside the initial viewport + cache extent
    expect(find.byKey(const ValueKey('row-15')), findsNothing);

    // Scroll continuously so rows build displacement and row 15 enters
    for (var i = 0; i < 12; i++) {
      controller.jumpTo(controller.offset + 80);
      dynamics.scrolled(-16, anchorY: 50);
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byKey(const ValueKey('row-15')).evaluate().isNotEmpty) {
        final newRow = _renderOf(tester, 15);
        final neighbor = _renderOf(tester, 14);
        // Should already be displaced close to its neighbor on the very first frame (no 0-offset pop!)
        expect(newRow.offset, greaterThan(1.0));
        expect((newRow.offset - neighbor.offset).abs(), lessThan(3.0));
        return;
      }
    }
    fail('Expected row-15 to scroll into view');
  });
}
