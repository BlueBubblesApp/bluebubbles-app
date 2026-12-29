import 'dart:io';

import 'package:bluebubbles/services/network/http_overrides.dart';
import 'package:bluebubbles/services/network/user_certificates.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Creates a native [IOHttpClientAdapter] with custom certificate validation:
/// 1. Self-signed server certs are accepted via [shouldAcceptCertificate].
/// 2. Device-level user-installed certificates (Android) are trusted by
///    loading them into the [SecurityContext] via [UserCertificates].
///
/// NativeAdapter was removed because it bypasses Dart's [HttpOverrides] and
/// therefore the [shouldAcceptCertificate] callback, breaking self-signed cert support.
Future<HttpClientAdapter> createHttpClientAdapter() async {
  // Pre-fetch user cert context (async; Android only — null on other platforms).
  final SecurityContext? userCertContext = await UserCertificates().getContext();
  return IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient(context: userCertContext);
      client.badCertificateCallback = shouldAcceptCertificate;
      return client;
    },
  );
}
