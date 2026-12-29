export 'global_isolate_types.dart';
export 'isolate_event.dart' show IsolateEventEmitter;
export 'global_isolate_native.dart' if (dart.library.js_interop) 'global_isolate_web.dart';
