import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/utils/crypto_utils.dart';
import 'package:bluebubbles/utils/file_utils.dart';
import 'package:bluebubbles/utils/gif_utils.dart';
import 'package:bluebubbles/utils/logger/log_entry_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('CryptoUtils (CryptoJS AES-CBC OpenSSL salted format)', () {
    test('encryptAESCryptoJS and decryptAESCryptoJS round-trip UTF-8 payloads with unique random salts', () {
      const secret = 'correct-horse-battery-staple';
      const payload = '{"event":"new-message","text":"Hello 🌍!"}';

      final cipher1 = encryptAESCryptoJS(payload, secret);
      final cipher2 = encryptAESCryptoJS(payload, secret);

      expect(cipher1, isNot(cipher2)); // Random 8-byte salt per encryption
      expect(decryptAESCryptoJS(cipher1, secret), payload);
      expect(decryptAESCryptoJS(cipher2, secret), payload);
    });

    test('decryptAESCryptoJS throws with wrong passphrase and genRandomWithNonZero has no zero bytes', () {
      final cipher = encryptAESCryptoJS('sensitive data', 'pass-A');
      expect(() => decryptAESCryptoJS(cipher, 'pass-B'), throwsA(anything));

      final bytes = genRandomWithNonZero(64);
      expect(bytes.length, 64);
      expect(bytes.every((b) => b > 0), isTrue);
    });

    test('deriveKeyAndIV is deterministic for same passphrase and salt', () {
      final salt = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      final a = deriveKeyAndIV('pw', salt);
      final b = deriveKeyAndIV('pw', salt);
      expect(a.key.length, 32);
      expect(a.iv.length, 16);
      expect(a.key, b.key);
      expect(a.iv, b.iv);
    });
  });

  group('GifUtils (rewriteZeroDelayGifFrames)', () {
    test('rewrites 0ms GCE frame delay to 0x0A while leaving non-zero delays and non-GIF buffers untouched', () {
      // Minimal valid GIF89a with two GCEs: first has 0 delay, second has 0x14 delay
      final gif = Uint8List.fromList([
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, // GIF89a
        0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, // LSD (no global color table)
        // GCE #1: delay = 0x0000
        0x21, 0xF9, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00,
        // GCE #2: delay = 0x0014
        0x21, 0xF9, 0x04, 0x00, 0x14, 0x00, 0x00, 0x00,
        0x3B, // Trailer
      ]);

      final fixed = rewriteZeroDelayGifFrames(gif);
      expect(fixed[17], 0x0A); // GCE #1 delay lo rewritten
      expect(fixed[18], 0x00);
      expect(fixed[25], 0x14); // GCE #2 delay untouched

      // Non-GIF payload is returned untouched even if it contains 21 F9 04
      final nonGif = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x21, 0xF9, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]);
      final copy = Uint8List.fromList(nonGif);
      rewriteZeroDelayGifFrames(copy);
      expect(copy, nonGif);
    });
  });

  group('LogEntryUtils', () {
    test('LogEntryJoiner merges multiline stack traces, strips ANSI & PrettyPrinter box borders, and parses timestamps', () {
      final joiner = LogEntryJoiner();
      joiner.add('┌────────────────────────');
      joiner.add('\x1B[31m│ 2025-05-01T12:00:00.000Z [ERROR] Boom\x1B[0m');
      joiner.add('│ #0 main (main.dart:10)');
      joiner.add('└────────────────────────');
      joiner.add('2025-05-01T12:00:01.000Z [INFO] Recovered');
      joiner.close();

      final entries = joiner.take();
      expect(entries.length, 2);
      expect(entries[0], '2025-05-01T12:00:00.000Z [ERROR] Boom\n#0 main (main.dart:10)');
      expect(entries[1], '2025-05-01T12:00:01.000Z [INFO] Recovered');
      expect(joiner.take(), isEmpty);

      expect(parseLogEntryTime(entries[0]), DateTime.utc(2025, 5, 1, 12, 0, 0));
      expect(parseLogEntryTime('invalid line'), DateTime(0));
    });
  });

  group('FileUtils (moveFile & loadPathAsFile)', () {
    test('moveFile relocates a file and loadPathAsFile loads bytes or returns null when missing', () async {
      final dir = await Directory.systemTemp.createTemp('bb_file_utils_');
      try {
        final src = File(p.join(dir.path, 'src.txt'));
        final dst = p.join(dir.path, 'dst.txt');
        await src.writeAsString('hello file');

        await moveFile(src, dst);
        expect(await src.exists(), isFalse);
        expect(await File(dst).exists(), isTrue);

        final loaded = await loadPathAsFile(dst);
        expect(loaded, isNotNull);
        expect(loaded!.name, 'dst.txt');
        expect(loaded.size, 10);
        expect(String.fromCharCodes(loaded.bytes!), 'hello file');

        expect(await loadPathAsFile(p.join(dir.path, 'missing.txt')), isNull);
      } finally {
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });
  });
}
