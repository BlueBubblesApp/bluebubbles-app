import 'dart:async';
import 'dart:isolate';

import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:network_tools/network_tools.dart';

Future<void>? _configureNetworkToolsFuture;

/// Configures `network_tools`, resolves the current Wi-Fi IPv4 address, and
/// scans the `/24` subnet for hosts listening on [port].
///
/// Returns the list of discovered IP addresses, or `null` if no Wi-Fi IP was
/// available or the scan errored.
Future<List<String>?> scanLanForPort({
  required String appDocDirPath,
  required int port,
  required bool enableDebugging,
}) async {
  // configureNetworkTools is cached because it makes an external API call to
  // fetch MAC vendor data. We don't want that on first boot.
  _configureNetworkToolsFuture ??= configureNetworkTools(appDocDirPath, enableDebugging: enableDebugging);
  await _configureNetworkToolsFuture;

  final wifiIP = await _lanIPv4();
  if (wifiIP == null) return null;

  final subnet = wifiIP.substring(0, wifiIP.lastIndexOf('.'));
  final hosts = <ActiveHost>{};
  final completer = Completer<List<String>?>();
  HostScannerService.instance
      .scanDevicesForSinglePort(subnet, port)
      .listen(
        (host) => hosts.add(host),
        onDone: () {
          if (!completer.isCompleted) {
            completer.complete(hosts.map((h) => h.address).toList());
          }
        },
        onError: (_, _) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        },
      );
  return completer.future;
}

/// The Wi-Fi IPv4 whose /24 gets scanned. On Windows network_info_plus answers through synchronous WLAN API FFI,
/// which can take seconds while the network is changing; on the main isolate that blocks the merged UI/platform
/// thread and freezes typing, so it runs in a short-lived isolate there.
Future<String?> _lanIPv4() async {
  if (!Capabilities.isWindows) return NetworkInfo().getWifiIP();
  return Isolate.run(() async {
    final plugin = NetworkInfoPlusWindowsPlugin();
    try {
      return await plugin.getWifiIP();
    } finally {
      plugin.closeHandle();
    }
  });
}
