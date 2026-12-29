import 'dart:io';

import 'package:path/path.dart' as p;

const String _objectBoxDirName = 'objectbox';
const String _objectBoxBackupDirName = 'objectbox.bak';
const String _objectBoxDataFileName = 'data.mdb';

/// Returns `true` if a non-empty legacy ObjectBox store (`objectbox/data.mdb`) exists under [appDocDirPath].
Future<bool> hasLegacyObjectBoxStore(String appDocDirPath) async {
  final dataFile = File(p.join(appDocDirPath, _objectBoxDirName, _objectBoxDataFileName));
  if (!await dataFile.exists()) return false;
  try {
    return await dataFile.length() > 0;
  } on FileSystemException {
    return false;
  }
}

/// Returns the total recursive size in bytes of `objectbox.bak` under [appDocDirPath], or `0` if absent.
Future<int> getLegacyObjectBoxBackupSizeBytes(String appDocDirPath) async {
  final backupDir = Directory(p.join(appDocDirPath, _objectBoxBackupDirName));
  if (!await backupDir.exists()) return 0;

  var totalBytes = 0;
  try {
    await for (final entity in backupDir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          totalBytes += await entity.length();
        } on FileSystemException {
          // Ignore files that disappear or cannot be stat'd concurrently.
        }
      }
    }
  } on FileSystemException {
    return totalBytes;
  }
  return totalBytes;
}

/// Returns `true` if the archived `objectbox.bak` directory exists under [appDocDirPath].
Future<bool> hasLegacyObjectBoxBackup(String appDocDirPath) async {
  return Directory(p.join(appDocDirPath, _objectBoxBackupDirName)).exists();
}

/// Recursively deletes the archived `objectbox.bak` directory under [appDocDirPath] if present.
Future<void> deleteLegacyObjectBoxBackup(String appDocDirPath) async {
  final backupDir = Directory(p.join(appDocDirPath, _objectBoxBackupDirName));
  if (!await backupDir.exists()) return;
  try {
    await backupDir.delete(recursive: true);
  } on PathNotFoundException {
    // Already removed.
  }
}

/// Renames `objectbox/` to `objectbox.bak` under [appDocDirPath].
///
/// If an existing `objectbox.bak` directory is present, deletes it first; if removing the prior
/// backup fails (e.g. file lock), falls back to a timestamped `objectbox.bak.<epochMs>` name.
Future<void> archiveLegacyObjectBoxStore(String appDocDirPath) async {
  final obDir = Directory(p.join(appDocDirPath, _objectBoxDirName));
  if (!await obDir.exists()) return;

  final backupDir = Directory(p.join(appDocDirPath, _objectBoxBackupDirName));
  if (await backupDir.exists()) {
    try {
      await backupDir.delete(recursive: true);
    } on FileSystemException {
      final fallbackPath = p.join(appDocDirPath, '$_objectBoxBackupDirName.${DateTime.now().millisecondsSinceEpoch}');
      await obDir.rename(fallbackPath);
      return;
    }
  }

  await obDir.rename(backupDir.path);
}
