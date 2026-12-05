import 'package:bluebubbles/app/layouts/findmy/findmy_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:iosmaps_native/iosmaps_native.dart';

/// Purpose: adapt existing Find My markers and popup builders to the native map.
/// Invocation: FindMyMapWidget's Android branch, shared by both page layouts.
/// Contract: marker.point already applies BlueBubbles privacy redaction; preserve
/// child widgets instead of rebuilding native avatars. Popups remain ordinary
/// Flutter widgets. The controller never owns or disposes the platform view.
/// Visual: existing avatar/device/current-location markers and selected popup.
/// Verification: source/Dart checks; live Android map and panel gestures pending.
class FindMyNativeMapWidget extends StatelessWidget {
  const FindMyNativeMapWidget({super.key, required this.controller, required this.popupBuilder});
  final FindMyController controller;
  final Widget Function(BuildContext, Marker) popupBuilder;

  @override
  Widget build(BuildContext context) => Obx(() {
    final markers = controller.markers.values.toList();
    final selected = controller.nativeMapPopup.value;
    final location = controller.location.value;
    final cameraError = controller.nativeMapError.value;
    return Stack(
      children: [
        Positioned.fill(
          child: IosMapsView(
            latitude: location?.latitude ?? 0,
            longitude: location?.longitude ?? 0,
            markers: [
              for (final marker in markers)
                IosMapMarker(
                  id: (marker.key as ValueKey).value.toString(),
                  latitude: marker.point.latitude,
                  longitude: marker.point.longitude,
                  width: marker.width,
                  height: marker.height,
                  anchor: marker.alignment ?? Alignment.center,
                  child: GestureDetector(
                    onTap: () => controller.selectMapMarker(marker, marker.point, move: false),
                    child: marker.child,
                  ),
                ),
            ],
            onReady: controller.attachNativeMap,
            onClosed: controller.detachNativeMap,
            onMapTap: () => controller.nativeMapPopup.value = null,
            errorBuilder: _buildError,
          ),
        ),
        if (selected != null && markers.any((marker) => marker.key == selected.key))
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Align(
              alignment: Alignment.topCenter,
              child: popupBuilder(context, markers.firstWhere((marker) => marker.key == selected.key)),
            ),
          ),
        if (cameraError != null) Positioned(bottom: 12, left: 12, right: 12, child: _buildError(context, cameraError)),
      ],
    );
  });

  /// Purpose: reuse BlueBubbles' theme for both native and camera errors.
  /// Invocation: native plugin errorBuilder and the camera command error card.
  /// Contract: only core widgets cross the package boundary; the current app's
  /// theme owns colors/text contrast, with no second design-system ThemeData.
  /// Visual: error-colored rectangular map banner with padded readable text.
  /// Verification: Dart analysis; rendered Android appearance remains pending.
  Widget _buildError(BuildContext context, String error) => ColoredBox(
    color: context.theme.colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Text(error, style: TextStyle(color: context.theme.colorScheme.onErrorContainer)),
    ),
  );
}
