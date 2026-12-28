import 'package:socket_io_client/socket_io_client.dart';

/// Web stub for [WebsocketAdapter]. On Flutter Web, `socket_io_client` uses the
/// browser's native WebSocket implementation directly and does not install a
/// custom [HttpClientAdapter].
// ignore: deprecated_member_use
class WebsocketAdapter implements HttpClientAdapter {
  @override
  Future<dynamic> connect(String uri, {Map<String, dynamic>? headers}) async {
    throw UnsupportedError('WebsocketAdapter is only supported on native platforms');
  }
}
