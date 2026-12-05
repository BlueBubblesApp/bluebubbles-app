# Native Find My map integration

This repository starts from BlueBubbles `058ad9a47c0e95605ecf6187fa1a1fa46ff3a3a2`.
The engine is the Git submodule `packages/iosmaps_native/native`, pinned to
`4f382b36e78408ede359a05fddbbde11ea36613a`. Initialize it with
`git submodule update --init`; builds do not download an unpinned engine.

The Android plugin compiles the existing CMake library and source/assets directly.
Its source set excludes the standalone Activity, navigation UI/service and ACRA
Application. Native decoding, tile loading, styling and graphics code stay in the
upstream repository. BlueBubbles retains its Apache-2.0 license; the native source
is retained as a separately identified upstream dependency.

Find My uses explicit hybrid composition because its engine is a GLSurfaceView.
The platform view and channel belong to one Flutter engine/view. Activity pause
retains the tile store; permanent disposal closes it and unregisters callbacks.
NativeMapView's existing detach code owns EGL cleanup. Each camera publication
projects the current marker coordinates using the engine's exact projection.
The Flutter view converts physical pixels using its actual device-pixel ratio.
Point revisions reject stale lists and a post-paint acknowledgment bounds the
channel to one outstanding frame. This synchronizes publication, not GPU-present
timestamps: actual overlay lag remains an explicit device acceptance criterion.

Existing marker child widgets, server location events, decoy coordinates, privacy
labels, lists, external directions and popup builders are reused. The selected
native-map popup is displayed in a top information card. Desktop keeps FlutterMap.
No new Apple login, Find My transport or navigation service is introduced.

## Bridge ownership and protocol

The package uses only core Flutter widgets. The host supplies `errorBuilder`, so
the plugin neither imports a deprecated design library nor introduces a second
theme type into BlueBubbles. The current theme styles both error cards.

Each platform view has `iosmaps_native/map/<view-id>` on its own engine messenger.
All native handlers run on the Android UI thread; network/decode work stays in the
existing renderer workers. Native event payloads contain the points already
selected/redacted by the host. They are never diagnostic uploads.

| Dart command | Payload | Native effect |
| --- | --- | --- |
| `set-points` | `revision`, `points: [{id, latitude, longitude}]` | Atomically validate/replace the current marker coordinates; project the latest camera. |
| `listen` | none | Start per-view callbacks and publish current projection/error status. |
| `move` | `latitude`, `longitude`, XYZ `zoom` | Reuse `setNavCamera` at the map center with scale `density * 2^(zoom-13)`. |
| `ack` | none | Release the outstanding projection frame and publish any newer pending camera. |

| Native event | Payload | Flutter effect |
| --- | --- | --- |
| `frame` | `revision`, `points: [[id, physicalX, physicalY]]` | Ignore superseded point lists, convert to logical pixels, position existing marker children, acknowledge after a scheduled Flutter frame. |
| `tap` | none | Dismiss the selected popup. |
| `error` | text | Preserve a visible graphics/platform error. |
| `status` | existing TileStore status text | Show tile-unavailable errors; a successful tile status clears only the tile error. |

Marker alignment preserves the pinned FlutterMap convention: `topCenter` places
the child above its geographic point. Readiness is per native view; a pending
camera command survives a native layout handover and the closing view can detach
only its own controller. The app controller never disposes the platform view.

The embedding removes the native View before invoking `PlatformView.dispose`
(verified in Flutter 3.50 `PlatformViewsController`). NativeMapView's existing
detach method joins its GL thread and abandons GPU resources; plugin disposal
then removes channel/camera listeners and closes its TileStore exactly once.

## Acceptance boundary

Android compilation is not authorized by the initial implementation request.
No APK build, emulator run or real Find My acceptance is claimed. Host tests check
projection message validation and units only; they do not simulate live records.

When Android compilation and UI testing are authorized, exercise the actual Find
My account: both layouts; friends, devices and items; avatar/popup selection; live
updates; current-location permission denial; redaction toggling; rapid pan/zoom,
tilt/rotation; panel drag/tap arbitration; pause/resume and Activity recreation;
repeated page entry/exit; memory and marker/map presentation timing. Verify every
marker against the displayed coordinates, including antimeridian locations when
available in real data. Inspect the host's existing error surface for load/GL
errors; no private location values are added to diagnostic uploads.

Inherited Android workflows run only on version tags/manual dispatch or master
cache/PR triggers. This fork publishes source to main without tags or a PR, so
source publication must not be used to authorize an Android build implicitly.
The inherited weekly cache-build schedule is removed in this new repository.
The shared setup action initializes the pinned submodule before dependencies.
