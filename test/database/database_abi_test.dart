import 'dart:ffi';

import 'package:bluebubbles/database/database_abi_ffi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Android database ABI guard', () {
    test('allows 64-bit Android ABIs', () {
      expect(is64BitAndroidAbi(Abi.androidArm64), isTrue);
      expect(is64BitAndroidAbi(Abi.androidX64), isTrue);
      expect(is64BitAndroidAbi(Abi.androidRiscv64), isTrue);
    });

    test('rejects 32-bit Android ABIs', () {
      expect(is64BitAndroidAbi(Abi.androidArm), isFalse);
      expect(is64BitAndroidAbi(Abi.androidIA32), isFalse);
    });
  });
}
