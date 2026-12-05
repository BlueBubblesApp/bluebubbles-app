import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iosmaps_native/iosmaps_native.dart';

// Purpose: verify the channel contract, not simulated Find My or live UI behavior.
// Invocation: flutter test in this package. Contract: numeric boundary inputs only;
// these tests cannot establish native rendering, real records or presentation timing.
void main() {
  test('marker anchors preserve the pinned FlutterMap alignment contract', () {
    const point = Offset(100, 100);
    const size = Size(30, 40);
    expect(iosMapMarkerTopLeft(point, size, Alignment.center), const Offset(85, 80));
    expect(iosMapMarkerTopLeft(point, size, Alignment.topCenter), const Offset(85, 60));
    expect(iosMapMarkerTopLeft(point, size, Alignment.bottomCenter), const Offset(85, 100));
  });
  test('physical pixels become logical offsets with fractional density', () {
    expect(
      decodeIosMapProjection(
        {
          'revision': 3,
          'points': [
            ['a', 350, 175],
          ],
        },
        3,
        3.5,
      ),
      {'a': const Offset(100, 50)},
    );
  });
  test('stale marker revisions cannot move current markers', () {
    expect(
      decodeIosMapProjection(
        {
          'revision': 2,
          'points': [
            ['a', 1, 2],
          ],
        },
        3,
        1,
      ),
      isNull,
    );
  });
  test('empty native projection clears positions', () {
    expect(decodeIosMapProjection({'revision': 3, 'points': []}, 3, 1), isEmpty);
  });
  test('malformed rows and duplicate IDs are rejected atomically', () {
    for (final points in [
      [
        ['a', 1],
      ],
      [
        ['a', 'x', 2],
      ],
      [
        ['a', double.nan, 2],
      ],
      [
        ['a', 1, 2],
        ['a', 3, 4],
      ],
    ]) {
      expect(decodeIosMapProjection({'revision': 3, 'points': points}, 3, 1), isNull);
    }
  });
  test('invalid pixel ratios never create invalid layout offsets', () {
    for (final ratio in [0.0, -1.0, double.infinity, double.nan]) {
      expect(decodeIosMapProjection({'revision': 3, 'points': []}, 3, ratio), isNull);
    }
  });
}
