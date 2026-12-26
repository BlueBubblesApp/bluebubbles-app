import 'dart:typed_data';

import 'package:bluebubbles/app/layouts/fullscreen_media/fullscreen_image.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:photo_view/photo_view.dart';

void main() {
  for (final reverse in [false, true]) {
    testWidgets('pinch zooms before paging (reverse=$reverse)', (tester) async {
      GetIt.I.registerSingleton(SettingsService()..settings = Settings());
      addTearDown(() => GetIt.I.unregister<SettingsService>());

      // Keep decoding and file access out of the gesture test.
      final file = PlatformFile(name: 'photo.png', size: 0, bytes: Uint8List(0));
      final provider = MemoryImage(file.bytes!);
      final image = await tester.runAsync(() => createTestImage(width: 1600, height: 900));
      imageCache.putIfAbsent(provider, () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image!))));
      addTearDown(() => imageCache.evict(provider));

      final pages = PageController(initialPage: 1);
      addTearDown(pages.dispose);
      ScrollPhysics? physics;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) => PageView(
              controller: pages,
              reverse: reverse,
              physics: physics,
              children: [
                const SizedBox.expand(),
                FullscreenImage(
                  file: file,
                  attachment: Attachment(guid: 'photo', mimeType: 'image/png'),
                  showInteractions: true,
                  updatePhysics: (value) => setState(() => physics = value),
                ),
                const SizedBox.expand(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final photo = tester.widget<PhotoView>(find.byType(PhotoView)).controller!;
      final fit = photo.scale!;

      // One finger moves past horizontal drag slop before the other moves.
      final right = await tester.startGesture(const Offset(720, 300));
      final left = await tester.startGesture(const Offset(250, 300));
      await left.moveBy(const Offset(-20, 0));
      await tester.pump();
      await left.moveBy(const Offset(-160, 0));
      await tester.pump();
      await left.up();
      await right.up();
      await tester.pumpAndSettle();
      expect(pages.page, 1);
      expect(photo.scale, greaterThan(fit));

      await tester.dragFrom(const Offset(700, 300), const Offset(-550, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 1);

      final innerLeft = await tester.startGesture(const Offset(100, 300));
      final innerRight = await tester.startGesture(const Offset(700, 300));
      await innerLeft.moveTo(const Offset(350, 300));
      await innerRight.moveTo(const Offset(450, 300));
      await innerLeft.up();
      await innerRight.up();
      await tester.pumpAndSettle();
      expect(photo.scale, closeTo(fit, .001));
      await tester.dragFrom(const Offset(700, 300), const Offset(-550, 0));
      await tester.pumpAndSettle();
      expect(pages.page, reverse ? 0 : 2);
    });
  }
}
