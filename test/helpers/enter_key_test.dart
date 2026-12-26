import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('both enter keys count as enter, and nothing else does', () {
    expect(LogicalKeyboardKey.enter.isEnter, isTrue);
    expect(LogicalKeyboardKey.numpadEnter.isEnter, isTrue);
    expect(LogicalKeyboardKey.tab.isEnter, isFalse);
    expect(LogicalKeyboardKey.space.isEnter, isFalse);
  });
}
