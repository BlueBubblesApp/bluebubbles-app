package com.iosmaps.renderer.demo;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.os.Bundle;
import android.view.View;
import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMessageCodec;
import io.flutter.plugin.platform.PlatformView;
import io.flutter.plugin.platform.PlatformViewFactory;

/**
 * Purpose: embed the existing map in Find My without another Activity or engine.
 * Invocation: Flutter plugin registrant, once for each BlueBubbles Flutter engine.
 * Contract: each instance owns its views/channels; Activity callbacks are filtered
 * to the attached Activity. No global Activity reference or location telemetry.
 * Visual: native map below the existing Flutter avatars, popups and sliding panel.
 * Verification: source/API review; Android compilation and real UI remain pending.
 */
public final class IosMapsPlugin implements FlutterPlugin, ActivityAware, Application.ActivityLifecycleCallbacks {
    private final Set<MapHost> views = new HashSet<>();
    private BinaryMessenger messenger;
    private Activity activity;
    private Application application;

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        messenger = binding.getBinaryMessenger();
        binding.getPlatformViewRegistry().registerViewFactory("iosmaps_native/map",
                new PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                    @Override public PlatformView create(Context context, int id, Object args) {
                        MapHost host = new MapHost(context, id, args);
                        views.add(host);
                        return host;
                    }
                });
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        for (MapHost host : new ArrayList<>(views)) host.dispose();
        detachActivity();
        messenger = null;
    }
    @Override public void onAttachedToActivity(ActivityPluginBinding binding) {
        activity = binding.getActivity();
        application = activity.getApplication();
        application.registerActivityLifecycleCallbacks(this);
        for (MapHost host : views) host.resume();
    }
    @Override public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
        onAttachedToActivity(binding);
    }
    @Override public void onDetachedFromActivityForConfigChanges() { detachActivity(); }
    @Override public void onDetachedFromActivity() { detachActivity(); }
    private void detachActivity() {
        for (MapHost host : views) host.pause();
        if (application != null) application.unregisterActivityLifecycleCallbacks(this);
        application = null;
        activity = null;
    }
    @Override public void onActivityPaused(Activity value) {
        if (value == activity) for (MapHost host : views) host.pause();
    }
    @Override public void onActivityResumed(Activity value) {
        if (value == activity) for (MapHost host : views) host.resume();
    }
    @Override public void onActivityCreated(Activity a, Bundle b) { }
    @Override public void onActivityStarted(Activity a) { }
    @Override public void onActivityStopped(Activity a) { }
    @Override public void onActivitySaveInstanceState(Activity a, Bundle b) { }
    @Override public void onActivityDestroyed(Activity a) { }

    /**
     * Purpose: one native viewport, tile owner and latest-only projection stream.
     * Invocation: Find My creates a platform view; Dart calls move/set-points/ack.
     * Contract: Android UI thread only. Projection reuses NativeMapView's bearing,
     * pitch, antimeridian and perspective calculations. One unacknowledged frame
     * bounds channel backlog; marker revisions reject superseded point lists.
     * Pause retains data; permanent disposal revokes callbacks before closing the
     * tile owner. GPU cleanup remains the native view's detach responsibility.
     * Visual: native map with Flutter overlays positioned in logical pixels.
     * Verification: host protocol checks; GPU-present/overlay timing unmeasured.
     */
    private final class MapHost implements PlatformView, MethodChannel.MethodCallHandler {
        private final NativeMapView map;
        private final TileStore tiles;
        private final MethodChannel channel;
        private List<Map<?, ?>> points = new ArrayList<>();
        private long revision;
        private boolean disposed, paused, listening, inFlight, pending;
        private String lastStatus;
        private double latitude, longitude, level;

        MapHost(Context context, int id, Object args) {
            Map<?, ?> params = object(args);
            latitude = number(params, "latitude");
            longitude = number(params, "longitude");
            level = number(params, "zoom");
            validateCamera(latitude, longitude, level);
            channel = new MethodChannel(messenger, "iosmaps_native/map/" + id);
            map = new NativeMapView(context);
            tiles = new TileStore(context.getAssets(), new File(context.getCacheDir(), "findmy-native-tiles"), status -> {
                if (disposed) return;
                map.refreshVisible();
                if (status != null) {
                    lastStatus = status;
                    if (listening) channel.invokeMethod("status", status);
                }
            });
            map.setRenderErrorListener(error -> {
                if (!disposed && listening) channel.invokeMethod("error", error);
            });
            map.setTileStore(tiles);
            map.setAppleColors(true);
            map.setCameraListener(this::project);
            map.setOnClickListener(view -> {
                if (!disposed && listening) channel.invokeMethod("tap", null);
            });
            map.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
                if (!disposed && ((r - l) != (or - ol) || (b - t) != (ob - ot))) project();
            });
            move(latitude, longitude, level);
            channel.setMethodCallHandler(this);
        }

        @Override public View getView() { return map; }
        @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
            if (disposed) { result.error("disposed", "Map view has closed", null); return; }
            try {
                switch (call.method) {
                    case "listen":
                        listening = true;
                        if (map.renderFailure() != null) channel.invokeMethod("error", map.renderFailure());
                        if (lastStatus != null) channel.invokeMethod("status", lastStatus);
                        project();
                        break;
                    case "move":
                        Map<?, ?> camera = object(call.arguments);
                        move(number(camera, "latitude"), number(camera, "longitude"), number(camera, "zoom"));
                        break;
                    case "set-points":
                        Map<?, ?> payload = object(call.arguments);
                        Object raw = payload.get("points");
                        if (!(raw instanceof List)) throw new IllegalArgumentException("points must be a list");
                        List<Map<?, ?>> incoming = new ArrayList<>();
                        Set<String> ids = new HashSet<>();
                        for (Object value : (List<?>) raw) {
                            Map<?, ?> p = object(value);
                            Object id = p.get("id");
                            if (!(id instanceof String) || !ids.add((String) id))
                                throw new IllegalArgumentException("point IDs must be unique strings");
                            validateCamera(number(p, "latitude"), number(p, "longitude"), level);
                            incoming.add(p);
                        }
                        points = incoming;
                        revision = (long) number(payload, "revision");
                        project();
                        break;
                    case "ack":
                        inFlight = false;
                        if (pending) project();
                        break;
                    default: result.notImplemented(); return;
                }
                result.success(null);
            } catch (IllegalArgumentException error) {
                result.error("invalid-arguments", error.getMessage(), null);
            }
        }

        private void move(double lat, double lng, double zoom) {
            validateCamera(lat, lng, zoom);
            latitude = lat; longitude = lng; level = zoom;
            // FlutterMap z uses 256 logical-pixel XYZ tiles; native z12 world uses
            // 512 physical pixels per unit. Thus nativeScale = density*2^(z-13).
            float scale = (float) (map.getResources().getDisplayMetrics().density * Math.pow(2, zoom - 13));
            map.setNavCamera(lat, lng, scale, map.bearingRad(), map.pitch(), 0.5f);
        }

        private void project() {
            pending = true;
            if (disposed || paused || !listening || inFlight || map.getWidth() <= 0 || map.getHeight() <= 0) return;
            pending = false;
            List<Object> projected = new ArrayList<>();
            float[] xy = new float[2];
            for (Map<?, ?> point : points) {
                if (!map.latLngToScreen(number(point, "latitude"), number(point, "longitude"), xy)) continue;
                if (!Float.isFinite(xy[0]) || !Float.isFinite(xy[1])) continue;
                List<Object> row = new ArrayList<>();
                row.add(point.get("id")); row.add((double) xy[0]); row.add((double) xy[1]);
                projected.add(row);
            }
            Map<String, Object> frame = new HashMap<>();
            frame.put("revision", revision);
            frame.put("points", projected);
            inFlight = true;
            channel.invokeMethod("frame", frame);
        }

        void pause() {
            if (disposed || paused) return;
            paused = true;
            if (map.isAttachedToWindow()) map.onPause();
        }
        void resume() {
            if (disposed || !paused) return;
            paused = false;
            if (map.isAttachedToWindow()) map.onResume();
            project();
        }

        @Override public void dispose() {
            if (disposed) return;
            disposed = true;
            channel.setMethodCallHandler(null);
            map.setCameraListener(null);
            map.setOnClickListener(null);
            map.setRenderErrorListener(null);
            tiles.close();
            views.remove(this);
            // Flutter 3.50 PlatformViewsController removes the native View before
            // dispose(); its detach path already joins GL and abandons resources.
            // Do not call onPause here and block the completed teardown twice.
        }
    }

    private static Map<?, ?> object(Object value) {
        if (!(value instanceof Map)) throw new IllegalArgumentException("expected map");
        return (Map<?, ?>) value;
    }
    private static double number(Map<?, ?> value, String key) {
        Object raw = value.get(key);
        if (!(raw instanceof Number) || !Double.isFinite(((Number) raw).doubleValue()))
            throw new IllegalArgumentException(key + " must be finite");
        return ((Number) raw).doubleValue();
    }
    private static void validateCamera(double lat, double lng, double zoom) {
        if (Math.abs(lat) > 90 || Math.abs(lng) > 180 || zoom < 1 || zoom > 21)
            throw new IllegalArgumentException("camera coordinates or zoom outside map range");
    }
}
