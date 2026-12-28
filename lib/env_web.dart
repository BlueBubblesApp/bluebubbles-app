bool isIsolateOverride = false;
String? isolateNameOverride;

/// Prefixes the log name (and so the log file) of this engine's isolates without changing [isIsolate]. Set for
/// Android bubble engines, whose root and spawned isolates would otherwise share names with the main engine's.
/// Every bubble shares the one prefix, so its files have several writers (see RotatingFileOutput).
String? logNamePrefix;

/// Web runs in a single JS/Wasm thread with no secondary Dart isolates.
String? get currentIsolateDebugName => null;

bool get isIsolate => false;
