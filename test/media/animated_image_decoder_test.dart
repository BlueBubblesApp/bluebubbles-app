import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decode transparent GIF frames after an opaque first frame across animation loops', () async {
    // A synthetic 2x1 GIF, with a red/blue palette and two frames. Frame 0 is
    // opaque red; frame 1 uses transparency index 0 and paints its right pixel
    // blue. Both frames use restore-to-background disposal. No external files,
    // network access, server configuration, or real message attachments are needed.
    // Regression: https://github.com/flutter/flutter/issues/85831
    // Engine fix: https://github.com/flutter/flutter/pull/193113
    final bytes = base64Decode(
      'R0lGODlhAgABAIAAAP8AAAAA/yH5BAgBAAAALAAAAAACAAEAAAICBAoAIfkECQEAAAAsAAAAAAIAAQAAAgJECgA7',
    );
    final codec = await ui.instantiateImageCodec(bytes);
    addTearDown(codec.dispose);
    expect(codec.frameCount, 2);

    for (var loop = 0; loop < 2; loop++) {
      for (var frameIndex = 0; frameIndex < codec.frameCount; frameIndex++) {
        final frame = await codec.getNextFrame();
        try {
          expect(frame.image.width, 2);
          expect(frame.image.height, 1);
          final pixels = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
          expect(pixels, isNotNull);
          final rgba = pixels!.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes);
          expect(rgba.sublist(4, 8), frameIndex == 0 ? [255, 0, 0, 255] : [0, 0, 255, 255]);
        } finally {
          frame.image.dispose();
        }
      }
    }
  });
}
