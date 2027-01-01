import 'dart:math';

import 'package:bluebubbles/app/animations/celebration_class.dart';
import 'package:bluebubbles/app/animations/celebration_rendering.dart';
import 'package:bluebubbles/app/animations/fireworks_classes.dart';
import 'package:bluebubbles/app/animations/fireworks_rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

class _Vsync implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

const _size = Size(400, 800);

/// Blend modes past [BlendMode.modulate] read the pixels under each draw.
bool _readsBackdrop(BlendMode mode) => mode.index > BlendMode.modulate.index;

/// The draws of [finder]'s render object that read the backdrop, by canvas method.
Map<Symbol, int> _backdropReads(WidgetTester tester, Finder finder) {
  final reads = <Symbol, int>{};
  expect(
    tester.renderObject(finder),
    paints
      ..everything((Symbol method, List<dynamic> arguments) {
        final paint = arguments.whereType<Paint>().firstOrNull;
        if (paint != null && _readsBackdrop(paint.blendMode)) reads[method] = (reads[method] ?? 0) + 1;
        return true;
      }),
  );
  return reads;
}

Future<void> _pump(WidgetTester tester, Widget effect) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: SizedBox.fromSize(size: _size, child: effect)),
      ),
    );

void main() {
  testWidgets('fireworks particles blend onto the screen as one layer', (tester) async {
    final controller = FireworkController(vsync: _Vsync(), windowSize: _size);
    for (var i = 0; i < 300; i++) {
      controller.particles.add(FireworkParticle(
        random: controller.random,
        position: const Point(200, 300),
        hueBaseValue: 120,
        size: controller.particleSize,
      ));
    }
    await _pump(tester, Fireworks(controller: controller));

    expect(_backdropReads(tester, find.byType(Fireworks)), {#saveLayer: 1});
  });

  testWidgets('celebration particles blend onto the screen as one layer', (tester) async {
    final controller = CelebrationController(vsync: _Vsync(), windowSize: _size);
    for (var i = 0; i < 300; i++) {
      controller.particles.add(FireworkParticle(
        random: controller.random,
        position: const Point(400, 0),
        hueBaseValue: 28,
        saturation: 0.5,
        isCelebration: true,
        size: 10,
      ));
    }
    await _pump(tester, Celebration(controller: controller));

    expect(_backdropReads(tester, find.byType(Celebration)), {#saveLayer: 1});
  });

  testWidgets('fireworks with no particles open no layer', (tester) async {
    final controller = FireworkController(vsync: _Vsync(), windowSize: _size);
    await _pump(tester, Fireworks(controller: controller));

    expect(_backdropReads(tester, find.byType(Fireworks)), isEmpty);
  });
}
