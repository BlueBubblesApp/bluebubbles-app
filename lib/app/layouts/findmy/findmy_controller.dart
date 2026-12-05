import 'dart:async';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_popup/flutter_map_marker_popup.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart' hide Response;
import 'package:latlong2/latlong.dart';
import 'package:iosmaps_native/iosmaps_native.dart';
import 'package:sliding_up_panel2/sliding_up_panel2.dart';
import 'package:universal_io/io.dart';
import 'package:flutter/foundation.dart';
import 'package:bluebubbles/app/components/avatars/contact_avatar_widget.dart';
import 'package:bluebubbles/app/layouts/findmy/findmy_location_clipper.dart';
import 'package:bluebubbles/app/layouts/findmy/findmy_pin_clipper.dart';
import 'package:bluebubbles/helpers/helpers.dart';

class FindMyController extends GetxController {
  // Scroll Controllers
  final ScrollController devicesController = ScrollController();
  final ScrollController itemsController = ScrollController();
  final ScrollController friendsController = ScrollController();

  // Map & Panel Controllers
  final PopupController popupController = PopupController();
  final MapController mapController = MapController();
  final PanelController panelController = PanelController();
  final completer = Completer<void>();

  /// Purpose: route Find My camera/selection to the current map provider.
  /// Invocation: native map readiness, current-location stream and list/marker taps.
  /// Contract: native controller belongs to its widget; identity-checked detach
  /// prevents an old layout disposing the new layout's controller. Location data
  /// and redaction remain owned by the existing marker builders.
  /// Visual: selected person's/device's existing popup over the Android map.
  /// Verification: source and Dart checks; Android lifecycle/UI pending.
  IosMapController? nativeMapController;
  final Rxn<Marker> nativeMapPopup = Rxn<Marker>();
  final RxnString nativeMapError = RxnString();
  (LatLng, double)? _pendingNativeCamera;

  void attachNativeMap(IosMapController value) {
    nativeMapController = value;
    final pending = _pendingNativeCamera;
    _pendingNativeCamera = null;
    if (pending != null) moveMap(pending.$1, pending.$2);
    if (!completer.isCompleted) completer.complete();
  }

  void detachNativeMap(IosMapController value) {
    if (identical(nativeMapController, value)) nativeMapController = null;
  }

  void moveMap(LatLng point, double zoom) {
    // Purpose: retain the latest camera request through native layout recreation.
    // Invocation: list selection/current-location pan. Contract: never call the
    // unattached desktop MapController during an Android view handover; errors
    // are visible and only the active view may publish them.
    // Visual: requested center appears when the replacement map is ready.
    // Verification: source review; real Activity recreation pending.
    if (!_isAlive) return;
    final native = nativeMapController;
    if (defaultTargetPlatform == TargetPlatform.android) {
      if (native == null) {
        _pendingNativeCamera = (point, zoom);
        return;
      }
      unawaited(native.move(point.latitude, point.longitude, zoom).catchError((Object error) {
        if (_isAlive && identical(nativeMapController, native)) nativeMapError.value = error.toString();
      }));
    } else {
      mapController.move(point, zoom);
    }
  }

  void selectMapMarker(Marker marker, LatLng point, {bool move = true}) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      nativeMapPopup.value = marker;
    } else {
      popupController.showPopupsOnlyFor([marker]);
    }
    if (move) moveMap(point, 10);
  }

  // Tab Controller (needs to be created with vsync in the widget)
  TabController? tabController;

  // Observable state variables
  final RxInt tabIndex = 0.obs;
  final RxList<FindMyDevice> devices = <FindMyDevice>[].obs;
  final RxList<FindMyFriend> friends = <FindMyFriend>[].obs;
  final RxList<FindMyFriend> friendsWithLocation = <FindMyFriend>[].obs;
  final RxList<FindMyFriend> friendsWithoutLocation = <FindMyFriend>[].obs;
  final RxMap<String, Marker> markers = <String, Marker>{}.obs;
  final Rxn<Position> location = Rxn<Position>();
  final Rxn<bool> fetching = Rxn<bool>(true);
  final RxBool refreshing = false.obs;
  final Rxn<bool> fetching2 = Rxn<bool>(true);
  final RxBool refreshing2 = false.obs;
  final RxBool canRefresh = false.obs;
  final RxBool hasMovedToCurrentLocation = false.obs;

  /// Reverse-geocoded addresses for friends whose server payload carries none
  /// (the macOS 14.4+ decryption path can't persist address strings). Keyed by
  /// the friend's stable id; populated asynchronously by [resolveFriendAddress].
  final RxMap<String, String> friendAddresses = <String, String>{}.obs;

  /// ~100m location cells already attempted this controller lifetime, so the 30s
  /// poll doesn't re-hit the platform geocoder for the same spot.
  final Set<String> _geocodeAttempts = {};

  StreamSubscription? locationSub;
  Timer? _refreshTimer;
  StreamSubscription? _redactedModeListener;
  StreamSubscription? _hideContactInfoListener;
  StreamSubscription? _findMyLocationListener;

  @override
  void onInit() {
    super.onInit();
    getLocations();

    // Listen via the event dispatcher rather than the socket itself — the socket is
    // torn down and rebuilt on every restart (backgrounding, a server URL refresh),
    // and a listener bound to the old instance would just stop receiving updates.
    _findMyLocationListener = EventDispatcherSvc.stream.listen((event) {
      if (event.type == 'new-findmy-location') _handleNewFindMyLocation(event.data);
    });

    _scheduleRefreshGate();
    _setupRedactionListeners();
  }

  bool get _isAlive => !isClosed;

  void _scheduleRefreshGate() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(seconds: 30), () {
      if (!_isAlive) return;
      canRefresh.value = true;
    });
  }

  void _setupRedactionListeners() {
    _redactedModeListener?.cancel();
    _hideContactInfoListener?.cancel();
    _redactedModeListener = SettingsSvc.settings.redactedMode.listen((_) => _rebuildAllMarkers());
    _hideContactInfoListener = SettingsSvc.settings.hideContactInfo.listen((_) => _rebuildAllMarkers());
  }

  void _rebuildAllMarkers() {
    if (!_isAlive) return;
    for (final friend in friendsWithLocation) {
      buildFriendMarker(friend);
    }
    for (final device in devices.where((e) => e.location?.latitude != null && e.location?.longitude != null)) {
      buildDeviceMarker(device);
    }
    markers.refresh();
  }

  LatLng markerPointForFriend(FindMyFriend friend) => resolveFindMyMarkerPoint(
        stableKey: friend.stableId ?? friend.title ?? 'friend',
        latitude: friend.latitude!,
        longitude: friend.longitude!,
      );

  String _addressKeyForFriend(FindMyFriend friend) =>
      friend.stableId ?? friend.title ?? '${friend.latitude},${friend.longitude}';

  /// The friend's display address: the payload's own address when present, otherwise
  /// a reverse-geocoded one once [resolveFriendAddress] has populated it.
  String? addressForFriend(FindMyFriend friend, {bool preferLong = false}) {
    final own = preferLong
        ? friend.longAddress ?? friend.shortAddress
        : friend.shortAddress ?? friend.longAddress;
    return own ?? friendAddresses[_addressKeyForFriend(friend)];
  }

  /// Reverse-geocodes a friend's coordinates when the server sent no address.
  /// Best-effort: unsupported platforms and geocoder failures leave the map empty.
  Future<void> resolveFriendAddress(FindMyFriend friend) async {
    if (friend.shortAddress != null || friend.longAddress != null) return;
    if (shouldRedactFindMyContactInfo()) return;
    final lat = friend.latitude;
    final lng = friend.longitude;
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return;
    // The geocoding plugin implements Android/iOS/macOS only.
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) return;

    final key = _addressKeyForFriend(friend);
    if (friendAddresses.containsKey(key)) return;
    if (!_geocodeAttempts.add('${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)}')) return;

    try {
      final geocoding = Geocoding();
      if (!await geocoding.isPresent()) return;
      final placemarks = await geocoding.placemarkFromCoordinates(lat, lng);
      if (!_isAlive || placemarks.isEmpty) return;
      final address = formatPlacemarkAddress(placemarks.first);
      if (address.isNotEmpty) friendAddresses[key] = address;
    } catch (e, s) {
      Logger.warn("Failed to reverse-geocode Find My friend location", error: e, trace: s, tag: 'FindMyController');
    }
  }

  LatLng markerPointForDevice(FindMyDevice device) => resolveFindMyMarkerPoint(
        stableKey: device.id ?? device.name ?? 'device',
        latitude: device.location!.latitude!,
        longitude: device.location!.longitude!,
      );

  void _handleNewFindMyLocation(dynamic data) {
    if (!_isAlive) return;
    try {
      final friend = FindMyFriend.fromJson(data);
      Logger.info("Received new location for ${friend.handle?.address}");
      if ((friend.latitude ?? 0) == 0 && (friend.longitude ?? 0) == 0) return;

      final existingFriendIndex = friends.indexWhere((e) => e.stableId != null && e.stableId == friend.stableId);
      final existingFriend = existingFriendIndex == -1 ? null : friends[existingFriendIndex];

      final shouldUpdate = existingFriend == null ||
          existingFriend.status == null ||
          friend.locatingInProgress ||
          LocationStatus.values.indexOf(existingFriend.status!) <=
              LocationStatus.values.indexOf(friend.status ?? LocationStatus.legacy);

      if (shouldUpdate) {
        Logger.info("Updating map for ${friend.stableId}");
        if (existingFriendIndex == -1) {
          friends.add(friend);
        } else {
          friends[existingFriendIndex] = friend;
        }

        friendsWithLocation.value =
            friends.where((item) => (item.latitude ?? 0) != 0 && (item.longitude ?? 0) != 0).toList();
        friendsWithoutLocation.value =
            friends.where((item) => (item.latitude ?? 0) == 0 && (item.longitude ?? 0) == 0).toList();

        buildFriendMarker(friend);
        unawaited(resolveFriendAddress(friend));
      }
    } catch (e, s) {
      Logger.warn("Failed to fetch FindMy locations", error: e, trace: s, tag: 'FindMyController');
    }
  }

  /// Fetches the FindMy data from the server.
  /// The toggles for refresh friends & devices are separate due to an inconsistency in the server API.
  /// As of v1.9.7 (server), the refresh devices endpoint doesn't return the devices data,
  /// however, the refresh friends endpoint does. The way this was coded assumes that the server
  /// will return the data for both endpoints. A server update will fix this, but for now,
  /// we will "patch" it by only "refreshing" devices when the user manually refreshes the data.
  Future<void> getLocations({bool refreshFriends = true, bool refreshDevices = false}) async {
    if (!_isAlive) return;

    if (!(Platform.isLinux && !kIsWeb)) {
      LocationPermission granted = await Geolocator.checkPermission();
      if (!_isAlive) return;
      if (granted == LocationPermission.denied) {
        granted = await Geolocator.requestPermission();
        if (!_isAlive) return;
      }

      if (granted == LocationPermission.whileInUse || granted == LocationPermission.always) {
        Geolocator.getCurrentPosition().then((loc) {
          if (!_isAlive) return;
          location.value = loc;
          buildLocationMarker(location.value!);
          if (!kIsDesktop) {
            locationSub = Geolocator.getPositionStream().listen((event) {
              if (!_isAlive) return;
              buildLocationMarker(event);

              if (!hasMovedToCurrentLocation.value) {
                // Both providers must be ready before the first location pan.
                unawaited(completer.future.then((_) {
                  if (_isAlive) moveMap(LatLng(event.latitude, event.longitude), 10);
                }));
                hasMovedToCurrentLocation.value = true;
              }
            });
          }
        });
      }
    }

    // Fetch friends data
    final response2 = refreshFriends
        ? await HttpSvc.icloud.refreshFriends().catchError((_) async {
            if (!_isAlive) return Response(requestOptions: RequestOptions(path: ''));
            refreshing2.value = false;
            showSnackbar("Error", "Something went wrong refreshing FindMy Friends data!", type: SnackbarType.error);
            return Response(requestOptions: RequestOptions(path: ''));
          })
        : await HttpSvc.icloud.getFriends().catchError((_) async {
            if (!_isAlive) return Response(requestOptions: RequestOptions(path: ''));
            fetching2.value = null;
            return Response(requestOptions: RequestOptions(path: ''));
          });
    if (!_isAlive) return;

    if (response2.statusCode == 200 && response2.data['data'] != null) {
      try {
        friends.value =
            (response2.data['data'] as List).map((e) => FindMyFriend.fromJson(e)).toList().cast<FindMyFriend>();

        friendsWithLocation.value =
            friends.where((item) => (item.latitude ?? 0) != 0 && (item.longitude ?? 0) != 0).toList();
        friendsWithoutLocation.value =
            friends.where((item) => (item.latitude ?? 0) == 0 && (item.longitude ?? 0) == 0).toList();

        for (FindMyFriend e in friendsWithLocation) {
          buildFriendMarker(e);
          unawaited(resolveFriendAddress(e));
        }
        fetching2.value = false;
        refreshing2.value = false;
      } catch (e, s) {
        Logger.error("Failed to parse FindMy Friends location data!", error: e, trace: s);
        fetching2.value = null;
        refreshing2.value = false;
        return;
      }
    } else {
      fetching2.value = false;
      refreshing2.value = false;
    }

    // Fetch devices data
    final response = refreshDevices
        ? await HttpSvc.icloud.refreshDevices().catchError((_) async {
            if (!_isAlive) return Response(requestOptions: RequestOptions(path: ''));
            refreshing.value = false;
            showSnackbar("Error", "Something went wrong refreshing FindMy Devices data!", type: SnackbarType.error);
            return Response(requestOptions: RequestOptions(path: ''));
          })
        : await HttpSvc.icloud.getDevices().catchError((_) async {
            if (!_isAlive) return Response(requestOptions: RequestOptions(path: ''));
            fetching.value = null;
            return Response(requestOptions: RequestOptions(path: ''));
          });
    if (!_isAlive) return;

    if (response.statusCode == 200 && response.data['data'] != null) {
      try {
        devices.value =
            (response.data['data'] as List).map((e) => FindMyDevice.fromJson(e)).toList().cast<FindMyDevice>();

        // Apply safe location name as the display label once, here rather than during build.
        for (final device in devices) {
          if (device.safeLocations.isNotEmpty && device.safeLocations.first.name != null) {
            device.address?.label = device.safeLocations.first.name;
          }
        }

        for (FindMyDevice e in devices.where((e) => e.location?.latitude != null && e.location?.longitude != null)) {
          buildDeviceMarker(e);
        }
        fetching.value = false;
        refreshing.value = false;
      } catch (e, s) {
        Logger.error("Failed to parse FindMy Devices location data!", error: e, trace: s);
        fetching.value = null;
        refreshing.value = false;
        return;
      }
    } else {
      fetching.value = false;
      refreshing.value = false;
    }

    // Call the FindMy Friends refresh anyways so that new data comes through the socket
    if (!refreshFriends) {
      HttpSvc.icloud.refreshFriends();
    } else {
      canRefresh.value = false;
      _scheduleRefreshGate();
    }
  }

  void buildDeviceMarker(FindMyDevice e) {
    markers[e.id ?? randomString(6)] = Marker(
      key: ValueKey('device-${e.id ?? randomString(6)}'),
      point: markerPointForDevice(e),
      width: 30,
      height: 35,
      child: ClipShadowPath(
        clipper: const FindMyPinClipper(),
        shadow: const BoxShadow(
          color: Colors.black,
          blurRadius: 2,
        ),
        child: Container(
          color: Colors.white,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 5.0),
              child: e.role?['emoji'] != null
                  ? Text(e.role!['emoji'],
                      style: Get.context!.theme.textTheme.bodyLarge!.copyWith(fontFamily: 'Apple Color Emoji'))
                  : Icon(
                      (e.isMac ?? false)
                          ? Icons.computer
                          : e.isConsideredAccessory
                              ? Icons.headphones
                              : Icons.phone_iphone,
                      color: Colors.black,
                      size: 20,
                    ),
            ),
          ),
        ),
      ),
      alignment: Alignment.topCenter,
    );
  }

  void buildFriendMarker(FindMyFriend friend) {
    final markerKey = friend.stableId ?? randomString(6);
    markers[markerKey] = Marker(
      key: ValueKey('friend-$markerKey'),
      point: markerPointForFriend(friend),
      width: 35,
      height: 35,
      child: Container(
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: ContactAvatarWidget(
                editable: false, handle: friend.handle ?? Handle(address: friend.title ?? "Unknown")),
          ),
        ),
      ),
      alignment: Alignment.topCenter,
    );
  }

  void buildLocationMarker(Position pos) {
    markers['current'] = Marker(
      key: const ValueKey('current'),
      point: LatLng(pos.latitude, pos.longitude),
      width: 25,
      height: 55,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (pos.heading.isFinite)
            Transform.rotate(
              angle: pos.heading,
              child: ClipPath(
                clipper: const FindMyLocationClipper(),
                child: Container(
                  width: 25,
                  height: 55,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.center,
                      end: Alignment.topCenter,
                      colors: [
                        Get.context!.theme.colorScheme.primary,
                        Get.context!.theme.colorScheme.primary.withAlpha(50)
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Container(
            width: 25,
            height: 25,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
            padding: const EdgeInsets.all(5),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Get.context!.theme.colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
      alignment: Alignment.topCenter,
    );
  }

  @override
  void onClose() {
    _refreshTimer?.cancel();
    _redactedModeListener?.cancel();
    _hideContactInfoListener?.cancel();
    _findMyLocationListener?.cancel();
    locationSub?.cancel();
    mapController.dispose();
    popupController.dispose();
    tabController?.dispose();
    itemsController.dispose();
    devicesController.dispose();
    friendsController.dispose();
    super.onClose();
  }
}
