import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:collection/collection.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';

enum LocationStatus { legacy, shallow, live }

class FindMyFriend {
  FindMyFriend({
    required this.latitude,
    required this.longitude,
    required this.longAddress,
    required this.shortAddress,
    required this.title,
    required this.subtitle,
    required this.handle,
    required this.handleAddress,
    required this.lastUpdated,
    required this.status,
    required this.locatingInProgress,
  });

  final double? latitude;
  final double? longitude;
  final String? longAddress;
  final String? shortAddress;
  final String? title;
  final String? subtitle;
  final Handle? handle;
  // Raw address from the server — stable even when handle is not in the local DB.
  final String? handleAddress;
  final DateTime? lastUpdated;
  final LocationStatus? status;
  final bool locatingInProgress;

  /// Stable identifier for matching and map marker keys.
  /// Prefers the hydrated handle key; falls back to the raw server address.
  String? get stableId => handle?.uniqueAddressAndService ?? handleAddress;

  factory FindMyFriend.fromJson(Map<String, dynamic> json, {Handle? handle}) {
    final rawAddress = (json["handle"] is String ? json["handle"] : null) ?? (json["title"] as String?);
    final coords = json["coordinates"] is List ? json["coordinates"] as List : null;
    final rawLat = (coords != null && coords.isNotEmpty) ? coords[0] : null;
    final rawLng = (coords != null && coords.length > 1) ? coords[1] : null;
    final rawUpdated = json["last_updated"];
    return FindMyFriend(
      latitude: rawLat is num ? rawLat.toDouble() : null,
      longitude: rawLng is num ? rawLng.toDouble() : null,
      longAddress: json["long_address"],
      shortAddress: json["short_address"],
      title: json["title"],
      subtitle: json["subtitle"],
      handleAddress: rawAddress,
      handle: handle ?? _findCachedHandle(rawAddress),
      lastUpdated: (rawUpdated is int && rawUpdated != 0) ? DateTime.fromMillisecondsSinceEpoch(rawUpdated) : null,
      status: LocationStatus.values.firstWhereOrNull((e) => e.name == json["status"]),
      locatingInProgress: json["is_locating_in_progress"] ?? false,
    );
  }

  /// Async factory that resolves [handle] from Drift [HandleRepo] when not found in memory.
  static Future<FindMyFriend> fromJsonAsync(Map<String, dynamic> json) async {
    final rawAddress = (json["handle"] ?? json["title"]) as String?;
    Handle? resolved = _findCachedHandle(rawAddress);
    if (resolved == null && rawAddress != null && rawAddress.isNotEmpty) {
      resolved = await HandleRepo.findByUniqueKey("$rawAddress/iMessage") ?? await HandleRepo.findByAddress(rawAddress);
    }
    return FindMyFriend.fromJson(json, handle: resolved);
  }

  static Handle? _findCachedHandle(String? address) {
    if (address == null || address.isEmpty) return null;
    if (!GetIt.I.isRegistered<ChatsService>()) return null;
    final targetKey = "$address/iMessage";
    Handle? addressFallback;
    for (final chat in ChatsSvc.allChats) {
      for (final h in chat.handles) {
        if (h.uniqueAddressAndService == targetKey) return h;
        if (h.address == address) addressFallback ??= h;
      }
    }
    return addressFallback;
  }

  Map<String, dynamic> toJson() => {
    "coordinates": [latitude, longitude],
    "long_address": longAddress,
    "short_address": shortAddress,
    "title": title,
    "subtitle": subtitle,
    "handle": handle?.toMap(),
    "last_updated": lastUpdated == null ? null : DateFormat("MMMM d, yyyy h:mm:ss a").format(lastUpdated!),
    "status": status?.name,
    "locating_in_progress": locatingInProgress,
  };
}
