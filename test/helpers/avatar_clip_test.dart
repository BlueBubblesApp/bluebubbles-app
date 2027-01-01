import 'dart:async';
import 'dart:typed_data';

import 'package:bluebubbles/helpers/ui/ui_helpers.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:image/image.dart' as img;

void main() {
  setUp(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
  });

  tearDown(() {
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  Uint8List solidPng(int size) {
    final image = img.Image(width: size, height: size, numChannels: 4);
    img.fill(image, color: img.ColorRgba8(200, 40, 40, 255));
    return img.encodePng(image);
  }

  testWidgets('clip draws the whole picture inside a circle and nothing outside it', (tester) async {
    final bytes = await tester.runAsync(() => clip(solidPng(64), size: 32, circle: true));

    final clipped = img.decodePng(bytes!)!;
    expect((clipped.width, clipped.height), (32, 32));
    final center = clipped.getPixel(16, 16);
    expect((center.r, center.g, center.b, center.a), (200, 40, 40, 255));
    expect(clipped.getPixel(0, 0).a, 0);
  });

  testWidgets('clip keeps the corners of a square', (tester) async {
    final bytes = await tester.runAsync(() => clip(solidPng(64), size: 32, circle: false));

    final corner = img.decodePng(bytes!)!.getPixel(0, 0);
    expect((corner.r, corner.g, corner.b, corner.a), (200, 40, 40, 255));
  });

  testWidgets('clip gives nothing for bytes that are not a picture', (tester) async {
    final notAPicture = Uint8List.fromList(List.generate(64, (i) => i));

    final bytes = await tester.runAsync(
      () => clip(notAPicture, size: 32, circle: true).timeout(const Duration(seconds: 5)),
    );

    expect(bytes, isNull);
  });

  testWidgets('loadImage fails for bytes that are not a picture', (tester) async {
    final notAPicture = Uint8List.fromList(List.generate(64, (i) => i));

    final error = await tester.runAsync<Object?>(() async {
      try {
        (await loadImage(notAPicture).timeout(const Duration(seconds: 5))).dispose();
        return null;
      } on Exception catch (e) {
        return e;
      }
    });

    expect(error, isNotNull);
    expect(error, isNot(isA<TimeoutException>()));
  });

  testWidgets('clip gives the same picture every time it is asked', (tester) async {
    final source = solidPng(64);
    final results = await tester.runAsync(() async {
      return [for (var i = 0; i < 3; i++) await clip(source, size: 32, circle: true)];
    });

    expect(results![1], results[0]);
    expect(results[2], results[0]);
  });
}
