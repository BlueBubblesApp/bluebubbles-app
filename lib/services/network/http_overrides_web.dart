import 'package:universal_io/io.dart';

/// Web stub for custom HTTP certificate overrides (browsers enforce TLS validation natively).
bool shouldAcceptCertificate(dynamic cert, String host, int port) => false;

class CustomHttpContext extends HttpOverrides {}
