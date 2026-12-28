/// Web stub — FFmpegKit is unavailable on web.
Future<({bool success, int? returnCode, String? logs})> executeFfmpegCommand(String command) async {
  return (success: false, returnCode: null, logs: 'FFmpegKit is not supported on web');
}
