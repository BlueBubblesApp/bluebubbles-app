import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';

/// Executes an FFmpeg command via `ffmpeg_kit_flutter_new_min` on native
/// platforms.
///
/// Returns whether the command succeeded, its numeric return code (if any),
/// and full session logs when the command fails.
Future<({bool success, int? returnCode, String? logs})> executeFfmpegCommand(String command) async {
  final session = await FFmpegKit.execute(command);
  final returnCode = await session.getReturnCode();
  final success = ReturnCode.isSuccess(returnCode);
  final logs = success ? null : await session.getAllLogsAsString();
  return (success: success, returnCode: returnCode?.getValue(), logs: logs);
}
