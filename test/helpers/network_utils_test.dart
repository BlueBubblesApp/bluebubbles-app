import 'dart:convert';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/network/network_error_handler.dart';
import 'package:bluebubbles/helpers/network/network_helpers.dart';
import 'package:bluebubbles/helpers/network/url_utils.dart';
import 'package:bluebubbles/services/network/server_refusal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UrlUtils (maskUrlPassword)', () {
    test('redacts guid and password query parameters case-insensitively in URLs and error strings', () {
      expect(maskUrlPassword(''), '');
      expect(
        maskUrlPassword('https://server.example.com/api/v1/ping?guid=SuperSecret123&other=1'),
        'https://server.example.com/api/v1/ping?guid=***&other=1',
      );
      expect(
        maskUrlPassword('Failed GET https://host/file?foo=bar&PASSWORD=my_pw#frag'),
        'Failed GET https://host/file?foo=bar&PASSWORD=***#frag',
      );
    });
  });

  group('NetworkHelpers (sanitizeServerAddress & isValidServerAddress)', () {
    test('normalizes missing schemes (https for tunnel hosts, http otherwise) and strips quotes', () {
      expect(sanitizeServerAddress(address: '""'), isNull);
      expect(sanitizeServerAddress(address: '  "mybox.trycloudflare.com"  '), 'https://mybox.trycloudflare.com');
      expect(sanitizeServerAddress(address: 'abc.ngrok.io'), 'https://abc.ngrok.io');
      expect(sanitizeServerAddress(address: '192.168.1.5:1234'), 'http://192.168.1.5:1234');
      expect(sanitizeServerAddress(address: 'https://bb.example.com:8443'), 'https://bb.example.com:8443');

      expect(isValidServerAddress('https://bb.example.com'), isTrue);
      expect(isValidServerAddress('192.168.1.5:1234'), isTrue);
      expect(isValidServerAddress(''), isFalse);
      expect(isValidServerAddress('ftp://example.com'), isFalse);
    });
  });

  group('NetworkErrorHandler', () {
    final reqOptions = RequestOptions(path: '/api/v1/message/text');

    test('httpStatusCodeOf extracts status from both Response and DioException', () {
      final resp = Response(requestOptions: reqOptions, statusCode: 502);
      final dioErr = DioException(requestOptions: reqOptions, response: resp);
      expect(httpStatusCodeOf(resp), 502);
      expect(httpStatusCodeOf(dioErr), 502);
      expect(httpStatusCodeOf(Exception('other')), isNull);
    });

    test('handleSendError classifies HTTP status codes, Dio timeouts, and masks passwords without mutating GUID', () {
      final m502 = handleSendError(
        Response(requestOptions: reqOptions, statusCode: 502),
        Message(guid: 'temp-1'),
      );
      expect(m502.guid, 'temp-1');
      expect(m502.error, ClientMessageError.badGateway.code);

      final m404 = handleSendError(
        Response(requestOptions: reqOptions, statusCode: 404),
        Message(guid: 'temp-2'),
      );
      expect(m404.error, ClientMessageError.notFound.code);

      final m500 = handleSendError(
        Response(
          requestOptions: reqOptions,
          statusCode: 500,
          data: {
            'status': 500,
            'error': {'type': 'PrivateApiError', 'message': 'failed on https://x?guid=secret'},
          },
        ),
        Message(guid: 'temp-3'),
      );
      expect(m500.error, ClientMessageError.clientError.code);
      expect(m500.errorMessage, '[500] PrivateApiError: failed on https://x?guid=***');

      final mConn = handleSendError(
        DioException(requestOptions: reqOptions, type: DioExceptionType.connectionError),
        Message(guid: 'temp-4'),
      );
      expect(mConn.error, ClientMessageError.connectionRefused.code);

      final mTimeout = handleSendError(
        DioException(requestOptions: reqOptions, type: DioExceptionType.receiveTimeout),
        Message(guid: 'temp-5'),
      );
      expect(mTimeout.error, ClientMessageError.gatewayTimeout.code);
    });
  });

  group('ServerRefusal', () {
    final reqOptions = RequestOptions(path: '/api/v1/polls');

    test('parses Map and UTF-8 JSON byte envelopes from Response or DioException', () {
      final resp = Response(
        requestOptions: reqOptions,
        statusCode: 402,
        data: {
          'error': {
            'message': 'Upgrade required',
            'data': {'reason': 'tier_required', 'purchase_url': 'https://bluebubbles.app/pro'},
          },
        },
      );
      final refusal = ServerRefusal.from(resp);
      expect(refusal.statusCode, 402);
      expect(refusal.message, 'Upgrade required');
      expect(refusal.reason, 'tier_required');
      expect(refusal.purchaseUrl, 'https://bluebubbles.app/pro');

      final byteResp = Response(
        requestOptions: reqOptions,
        statusCode: 403,
        data: utf8.encode(jsonEncode({'message': 'Forbidden', 'data': {'reason': 'blocked'}})),
      );
      final fromBytes = ServerRefusal.from(DioException(requestOptions: reqOptions, response: byteResp));
      expect(fromBytes.statusCode, 403);
      expect(fromBytes.message, 'Forbidden');
      expect(fromBytes.reason, 'blocked');

      // Non-JSON bytes degrade cleanly
      final badBytes = ServerRefusal.from(Response(requestOptions: reqOptions, statusCode: 500, data: [0xFF, 0xFE]));
      expect(badBytes.statusCode, 500);
      expect(badBytes.message, isNull);
    });
  });
}
