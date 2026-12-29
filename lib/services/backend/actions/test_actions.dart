import 'package:bluebubbles/utils/logger/logger.dart';

class TestActions {
  static String executeTestReturnInput(String input) {
    return 'Test action executed with input: $input';
  }

  static void executeTestPrintInput(String input) {
    Logger.info('Test action executed with input: $input', tag: 'TestActions');
  }

  static void executeTestThrowError(String input) {
    throw Exception('Test action error with input: $input');
  }
}
