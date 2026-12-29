/// Web stub for [compressLogFiles]: browsers do not write rotating log files to disk.
Future<String> compressLogFiles({
  required String logDirPath,
  required String outputDirPath,
  required void Function(String message, {Object? error, StackTrace? trace}) onWarn,
}) async {
  throw UnsupportedError('Log file compression is not supported on web');
}
