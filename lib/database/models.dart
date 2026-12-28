// Unified plain-Dart domain entities (platform-agnostic — Android, Desktop, Web)
export 'package:bluebubbles/database/entities/entities.dart';
export 'package:bluebubbles/database/extensions/entity_extensions.dart';

// Platform-conditional non-entity helpers
export 'package:media_kit/media_kit.dart'
    if (dart.library.js_interop) 'package:bluebubbles/database/html/media_kit.dart';
export 'package:media_kit_video/media_kit_video.dart'
    if (dart.library.js_interop) 'package:bluebubbles/database/html/media_kit.dart';
export 'package:bluebubbles/database/io/launch_at_startup.dart'
    if (dart.library.js_interop) 'package:bluebubbles/database/html/launch_at_startup.dart';

// Shared platform-agnostic DTOs
export 'package:bluebubbles/database/global/platform_file.dart';
export 'package:bluebubbles/database/global/settings.dart';
export 'package:bluebubbles/database/global/attributed_body.dart';
export 'package:bluebubbles/database/global/queue_items.dart';
export 'package:bluebubbles/database/global/async_image_input.dart';
export 'package:bluebubbles/database/global/chat_messages.dart';
export 'package:bluebubbles/database/global/apple_location.dart';
export 'package:bluebubbles/database/global/isolate.dart';
export 'package:bluebubbles/database/global/theme_colors.dart';
export 'package:bluebubbles/database/global/payload_data.dart';
export 'package:bluebubbles/database/global/message_summary_info.dart';
export 'package:bluebubbles/database/global/message_part.dart';
export 'package:bluebubbles/database/global/scheduled_message.dart';
export 'package:bluebubbles/database/global/findmy_device.dart';
export 'package:bluebubbles/database/global/findmy_friend.dart';
export 'package:bluebubbles/database/global/server_payload.dart';
