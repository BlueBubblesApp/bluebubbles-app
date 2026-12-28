import 'package:dio/browser.dart';
import 'package:dio/dio.dart';

/// Creates the browser [HttpClientAdapter] for Flutter Web.
Future<HttpClientAdapter> createHttpClientAdapter() async {
  return BrowserHttpClientAdapter();
}
