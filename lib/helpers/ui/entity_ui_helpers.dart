import 'dart:collection';
import 'dart:math';

import 'package:bluebubbles/helpers/types/constants.dart' show randomAvatarBackgroundColors;
import 'package:dice_bear/dice_bear.dart';
import 'package:flutter/widgets.dart';

/// Maximum number of cached fake avatar widgets retained per entity kind.
const int _kMaxFakeAvatarCacheEntries = 256;

final Random _random = Random();
final LinkedHashMap<String, Widget> _handleFakeAvatarCache = LinkedHashMap<String, Widget>();
final LinkedHashMap<String, Widget> _contactFakeAvatarCache = LinkedHashMap<String, Widget>();

/// Builds (or returns a cached) DiceBear avatar [Widget] for a handle [address].
///
/// Uses [DiceBearStyle.miniavs] with a random pastel/light background chosen from
/// [randomAvatarBackgroundColors] so redacted avatars remain distinct on light mode.
/// Cached in a bounded LRU map keyed by [address].
Widget buildFakeHandleAvatar(String address) {
  return _getOrPutLru(_handleFakeAvatarCache, address, () {
    final backgroundColor = randomAvatarBackgroundColors[_random.nextInt(randomAvatarBackgroundColors.length)];
    final avatar = DiceBearBuilder(
      seed: address,
      sprite: DiceBearStyle.miniavs,
      // Random light color scheme with a custom background color to prevent white backgrounds on light mode
      backgroundColor: _parseHexColor(backgroundColor),
    ).build();
    return avatar.toImage();
  });
}

/// Builds (or returns a cached) DiceBear avatar [Widget] for a contact [displayName].
///
/// Cached in a bounded LRU map keyed by [displayName].
Widget buildFakeContactAvatar(String displayName) {
  return _getOrPutLru(_contactFakeAvatarCache, displayName, () {
    final avatar = DiceBearBuilder(seed: displayName).build();
    return avatar.toImage();
  });
}

/// Clears all cached fake handle and contact avatar widgets.
void clearFakeAvatarCache() {
  _handleFakeAvatarCache.clear();
  _contactFakeAvatarCache.clear();
}

Widget _getOrPutLru(LinkedHashMap<String, Widget> cache, String key, Widget Function() build) {
  final existing = cache.remove(key);
  if (existing != null) {
    cache[key] = existing;
    return existing;
  }

  final widget = build();
  if (cache.length >= _kMaxFakeAvatarCacheEntries) {
    cache.remove(cache.keys.first);
  }
  cache[key] = widget;
  return widget;
}

Color _parseHexColor(String hexColor) {
  var hex = hexColor.toUpperCase().replaceAll('#', '');
  if (hex.length == 6) {
    hex = 'FF$hex';
  }
  return Color(int.parse(hex, radix: 16));
}
