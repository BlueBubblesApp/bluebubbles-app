import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

/// A still map with a pin on [point], above the text of a location's card.
class LocationMap extends StatelessWidget {
  const LocationMap({super.key, required this.point});

  final LatLng point;

  @override
  Widget build(BuildContext context) {
    // The card itself is what opens Maps
    return IgnorePointer(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: FlutterMap(
          options: MapOptions(
            initialCenter: point,
            initialZoom: 15,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.bluebubbles.app',
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: point,
                  width: 40,
                  height: 40,
                  alignment: Alignment.topCenter,
                  child: Icon(Icons.location_on, size: 40, color: context.theme.colorScheme.error),
                ),
              ],
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                color: context.theme.colorScheme.surface.withValues(alpha: 0.7),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text("\u00a9 OpenStreetMap", style: context.theme.textTheme.labelSmall),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
