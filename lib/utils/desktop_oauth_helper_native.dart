import 'package:desktop_webview_auth/desktop_webview_auth.dart';
import 'package:desktop_webview_auth/google.dart';

/// Runs desktop Google OAuth inside a native WebView window and returns the
/// resulting access token, or `null` if cancelled or unavailable.
Future<String?> desktopGoogleOAuthSignIn({
  required String clientId,
  required String redirectUri,
  required String scope,
  int? width,
  int? height,
}) async {
  final args = GoogleSignInArgs(clientId: clientId, redirectUri: redirectUri, scope: scope);
  final result = await DesktopWebviewAuth.signIn(args, width: width, height: height);
  return result?.accessToken;
}
