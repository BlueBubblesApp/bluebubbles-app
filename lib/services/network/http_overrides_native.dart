import 'dart:io';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/network/user_certificates.dart';

/// Shared certificate validation logic for both HTTP and WebSocket connections.
/// Returns true if the certificate should be accepted (override bad cert), false otherwise.
bool shouldAcceptCertificate(X509Certificate cert, String host, int port) {
  String serverUrl = sanitizeServerAddress() ?? "";

  // Extract hostname from the server URL
  Uri? uri = Uri.tryParse(serverUrl);
  if (uri == null) {
    return false;
  }

  String serverHost = uri.host;
  bool isValidCert = false;

  // Handle wildcard certificates
  if (host.startsWith("*")) {
    String domain = host.substring(2);
    isValidCert =
        serverHost == domain ||
        (serverHost.endsWith('.$domain') &&
            serverHost.substring(0, serverHost.length - domain.length - 1).split('.').length == 1);
  } else {
    isValidCert = serverHost == host;
  }

  return isValidCert;
}

class CustomHttpContext extends HttpOverrides {
  SecurityContext? _cachedContext;

  CustomHttpContext() {
    _initContext();
  }

  Future<void> _initContext() async {
    _cachedContext = await UserCertificates().getContext();
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(_cachedContext ?? context);
    client.badCertificateCallback = shouldAcceptCertificate;
    return client;
  }
}
