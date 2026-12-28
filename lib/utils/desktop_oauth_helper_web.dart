/// Web stub — desktop WebView OAuth is unavailable on web (web uses GoogleSignIn).
Future<String?> desktopGoogleOAuthSignIn({
  required String clientId,
  required String redirectUri,
  required String scope,
  int? width,
  int? height,
}) async {
  throw UnsupportedError('Desktop WebView OAuth is not supported on web');
}
