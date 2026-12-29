import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/services/network/api/attachment_api.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/network/api/handle_api.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/network/api/server_api.dart';
import 'package:bluebubbles/services/network/server_refusal.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

/// Lightweight in-memory [HttpClientAdapter] that captures every outgoing
/// [RequestOptions] and delegates to a deterministic handler with zero I/O.
class _RecordingHttpAdapter implements HttpClientAdapter {
  _RecordingHttpAdapter(this._handler);

  _AdapterHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_AdapterHandler next) => _handler = next;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      ...?headers,
    },
  );
}

ResponseBody _textResponse(String body, {int statusCode = 500}) {
  return ResponseBody.fromString(
    body,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
    },
  );
}

ResponseBody _bytesResponse(
  List<int> bytes, {
  int statusCode = 200,
  String contentType = 'application/octet-stream',
}) {
  return ResponseBody.fromBytes(
    bytes,
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
    },
  );
}

ResponseBody _streamResponse(
  List<List<int>> chunks, {
  int statusCode = 200,
  String contentType = 'application/octet-stream',
}) {
  return ResponseBody(
    Stream<Uint8List>.fromIterable(chunks.map(Uint8List.fromList)),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
    },
  );
}

void main() {
  late SettingsService settingsSvc;
  late HttpService httpSvc;
  late _RecordingHttpAdapter adapter;
  Directory? tempDir;

  void configureHttpService({
    String serverAddress = 'https://bb.example.com:1234',
    String guidAuthKey = 'super-secret-password',
    Map<String, String> customHeaders = const {},
    int apiTimeout = 5000,
    ServerDetails? serverDetails,
  }) {
    settingsSvc.settings.serverAddress.value = serverAddress;
    settingsSvc.settings.guidAuthKey.value = guidAuthKey;
    settingsSvc.settings.customHeaders.value = Map<String, String>.from(customHeaders);
    settingsSvc.settings.apiTimeout.value = apiTimeout;
    if (serverDetails != null) {
      settingsSvc.serverDetailsChanges.value = serverDetails;
    }

    httpSvc.originOverride = null;
    httpSvc.dio = Dio(
      BaseOptions(
        connectTimeout: Duration(milliseconds: apiTimeout),
        receiveTimeout: Duration(milliseconds: apiTimeout),
        sendTimeout: Duration(milliseconds: apiTimeout),
        headers: httpSvc.headers,
      ),
    );
    httpSvc.dio.httpClientAdapter = adapter;
    httpSvc.dio.interceptors.add(ApiInterceptor());

    httpSvc.server = ServerApi(httpSvc);
    httpSvc.attachment = AttachmentApi(httpSvc);
    httpSvc.chat = ChatApi(httpSvc);
    httpSvc.message = MessageApi(httpSvc);
    httpSvc.handle = HandleApi(httpSvc);
  }

  setUp(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    adapter = _RecordingHttpAdapter((_) async => _jsonResponse({'status': 200, 'data': {}}));
    httpSvc = HttpService();
    if (GetIt.I.isRegistered<HttpService>()) {
      GetIt.I.unregister<HttpService>();
    }
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    configureHttpService();
  });

  tearDown(() async {
    if (tempDir != null && await tempDir!.exists()) {
      await tempDir!.delete(recursive: true);
    }
    tempDir = null;

    if (GetIt.I.isRegistered<SubscriptionService>()) {
      GetIt.I.unregister<SubscriptionService>();
    }
    if (GetIt.I.isRegistered<HttpService>()) {
      GetIt.I.unregister<HttpService>();
    }
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  group('HttpService core contracts', () {
    test('origin, apiRoot, apiRootV2 derive from serverAddress and honor originOverride', () {
      expect(httpSvc.origin, 'https://bb.example.com:1234');
      expect(httpSvc.apiRoot, 'https://bb.example.com:1234/api/v1');
      expect(httpSvc.apiRootV2, 'https://bb.example.com:1234/api/v2');

      // Trailing path on serverAddress is stripped by Uri.origin
      settingsSvc.settings.serverAddress.value = 'https://bb.example.com:8443/some/path?x=1';
      expect(httpSvc.origin, 'https://bb.example.com:8443');

      // originOverride takes precedence over serverAddress
      httpSvc.originOverride = 'http://192.168.1.50:1234';
      expect(httpSvc.origin, 'http://192.168.1.50:1234');
      expect(httpSvc.apiRoot, 'http://192.168.1.50:1234/api/v1');
      expect(httpSvc.apiRootV2, 'http://192.168.1.50:1234/api/v2');

      // Schemeless / empty address yields empty origin
      httpSvc.originOverride = null;
      settingsSvc.settings.serverAddress.value = 'bb.example.com';
      expect(httpSvc.origin, '');
      settingsSvc.settings.serverAddress.value = '';
      expect(httpSvc.origin, '');
    });

    test('headers merges customHeaders and injects ngrok/zrok interstitial bypass headers', () {
      settingsSvc.settings.customHeaders.value = {'X-Custom': 'abc'};
      settingsSvc.settings.serverAddress.value = 'https://bb.example.com';
      expect(httpSvc.headers, {'X-Custom': 'abc'});

      settingsSvc.settings.serverAddress.value = 'https://abc.ngrok-free.app';
      expect(httpSvc.headers, {
        'X-Custom': 'abc',
        'ngrok-skip-browser-warning': 'true',
      });

      settingsSvc.settings.serverAddress.value = 'https://abc.share.zrok.io';
      expect(httpSvc.headers, {
        'X-Custom': 'abc',
        'skip_zrok_interstitial': 'true',
      });

      httpSvc.updateHeaders();
      expect(httpSvc.dio.options.headers['skip_zrok_interstitial'], 'true');
      expect(httpSvc.dio.options.headers['X-Custom'], 'abc');
    });

    test('buildQueryParams handles default const map and injects guid auth key without clobbering caller params', () {
      final emptyParams = httpSvc.buildQueryParams();
      expect(emptyParams, {'guid': 'super-secret-password'});

      final withExtras = httpSvc.buildQueryParams({'limit': 50, 'offset': 10});
      expect(withExtras, {'limit': 50, 'offset': 10, 'guid': 'super-secret-password'});
    });

    test('runApiGuarded rejects when origin is empty unless checkOrigin is false', () async {
      settingsSvc.settings.serverAddress.value = '';

      await expectLater(
        httpSvc.runApiGuarded(() async => Response(requestOptions: RequestOptions(path: '/test'), statusCode: 200)),
        throwsA('No server URL!'),
      );

      final bypassed = await httpSvc.runApiGuarded(
        () async => Response(requestOptions: RequestOptions(path: '/test'), statusCode: 200),
        checkOrigin: false,
      );
      expect(bypassed.statusCode, 200);
    });

    test('returnSuccessOrError resolves 200 and rejects non-200 with Response', () async {
      final ok = Response(requestOptions: RequestOptions(path: '/ok'), statusCode: 200);
      expect(await httpSvc.returnSuccessOrError(ok), same(ok));

      final bad = Response(requestOptions: RequestOptions(path: '/bad'), statusCode: 400);
      await expectLater(httpSvc.returnSuccessOrError(bad), throwsA(same(bad)));
    });

    test('runApiGuarded retries 502 once on trycloudflare origins for both JSON and binary requests', () async {
      configureHttpService(serverAddress: 'https://random-tunnel.trycloudflare.com');

      // JSON request: first returns 502 (resolved to Response by ApiInterceptor), retry succeeds 200
      var jsonAttempts = 0;
      adapter.handler = (options) async {
        jsonAttempts++;
        if (jsonAttempts == 1) {
          return _jsonResponse({'status': 502, 'error': {'message': 'Bad Gateway'}}, statusCode: 502);
        }
        return _jsonResponse({'status': 200, 'data': {'ok': true}});
      };

      final jsonRes = await httpSvc.server.ping();
      expect(jsonRes.statusCode, 200);
      expect(jsonAttempts, 2);

      // Binary request: first returns 502 (surfaced as DioException), retry succeeds 200
      var binAttempts = 0;
      adapter.handler = (options) async {
        binAttempts++;
        if (binAttempts == 1) {
          return _bytesResponse(utf8.encode('Bad Gateway'), statusCode: 502);
        }
        return _bytesResponse([1, 2, 3, 4], statusCode: 200);
      };

      final binRes = await httpSvc.attachment.download('att-502');
      expect(binRes.statusCode, 200);
      expect(binRes.data, [1, 2, 3, 4]);
      expect(binAttempts, 2);

      // Non-502 (e.g. 500) on trycloudflare does NOT retry
      var serverErrAttempts = 0;
      adapter.handler = (_) async {
        serverErrAttempts++;
        return _jsonResponse({'status': 500, 'error': {'message': 'Boom'}}, statusCode: 500);
      };
      await expectLater(httpSvc.server.ping(), throwsA(isA<Response>().having((r) => r.statusCode, 'status', 500)));
      expect(serverErrAttempts, 1);
    });

    test('runApiGuarded does NOT retry 502 on non-trycloudflare origins', () async {
      configureHttpService(serverAddress: 'https://bb.example.com');
      var attempts = 0;
      adapter.handler = (_) async {
        attempts++;
        return _jsonResponse({'status': 502, 'error': {'message': 'Bad Gateway'}}, statusCode: 502);
      };

      await expectLater(httpSvc.server.ping(), throwsA(isA<Response>().having((r) => r.statusCode, 'status', 502)));
      expect(attempts, 1);
    });

    test('runApiGuarded notifies SubscriptionService on 402 for both JSON and binary routes', () async {
      final subSvc = SubscriptionService();
      GetIt.I.registerSingleton<SubscriptionService>(subSvc);

      // JSON route 402
      adapter.handler = (_) async => _jsonResponse(
            {
              'status': 402,
              'error': {
                'message': 'Pro subscription required',
                'data': {'reason': 'subscription_required', 'purchase_url': 'https://bluebubbles.app/pro'},
              },
            },
            statusCode: 402,
          );

      await expectLater(
        httpSvc.message.createPoll(chatGuid: 'iMessage;-;+1555', options: ['A', 'B']),
        throwsA(isA<Response>().having((r) => r.statusCode, 'statusCode', 402)),
      );
      expect(subSvc.hasPro, isFalse);
      expect(subSvc.locked, isTrue);
      expect(subSvc.offline, isFalse);
      expect(subSvc.purchaseUrl.value, 'https://bluebubbles.app/pro');

      // Binary route 402 with JSON body encoded as bytes
      adapter.handler = (_) async => _bytesResponse(
            utf8.encode(
              jsonEncode({
                'error': {'message': 'Upgrade needed'},
                'data': {'purchase_url': 'https://bluebubbles.app/upgrade'},
              }),
            ),
            statusCode: 402,
            contentType: 'application/json',
          );

      await expectLater(
        httpSvc.attachment.download('att-paid'),
        throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'statusCode', 402)),
      );
      expect(subSvc.purchaseUrl.value, 'https://bluebubbles.app/upgrade');
      expect(subSvc.locked, isTrue);
    });
  });

  group('ApiInterceptor normalization & secret masking', () {
    test('resolves non-200 JSON Map responses into Response preserving original error envelope', () async {
      adapter.handler = (_) async => _jsonResponse(
            {'status': 401, 'message': 'Unauthorized', 'error': {'type': 'Auth', 'message': 'Invalid password'}},
            statusCode: 401,
          );

      try {
        await httpSvc.server.ping();
        fail('Expected ping to reject with Response');
      } on Response catch (r) {
        expect(r.statusCode, 401);
        expect((r.data as Map)['error']['message'], 'Invalid password');
      }
    });

    test('synthesizes JSON error envelope when server returns plain text or empty body for JSON request', () async {
      adapter.handler = (_) async => _textResponse('<html>503 Unavailable</html>', statusCode: 503);

      try {
        await httpSvc.server.ping();
        fail('Expected rejection');
      } on Response catch (r) {
        expect(r.statusCode, 503);
        expect(r.data, {
          'status': 503,
          'error': {
            'type': 'Error',
            'error': '<html>503 Unavailable</html>',
            'message': '<html>503 Unavailable</html>',
          },
        });
      }

      // Empty body falls back to 'Server returned <code>'
      adapter.handler = (_) async => _textResponse('', statusCode: 500);

      try {
        await httpSvc.server.ping();
        fail('Expected rejection');
      } on Response catch (r) {
        expect(r.statusCode, 500);
        expect((r.data as Map)['error']['message'], 'Server returned 500');
      }
    });

    test('synthesizes 500 timeout envelope for JSON timeout DioExceptions and passes through connectionError', () async {
      adapter.handler = (options) async {
        throw DioException(requestOptions: options, type: DioExceptionType.receiveTimeout);
      };

      try {
        await httpSvc.server.ping();
        fail('Expected rejection');
      } on Response catch (r) {
        expect(r.statusCode, 500);
        expect(r.data, {
          'status': 500,
          'error': {
            'type': 'timeout',
            'error': 'Failed to receive response from server.',
            'message': 'Failed to receive response from server.',
          },
        });
      }

      // Connection error (non-timeout, no response) stays a DioException
      adapter.handler = (options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          error: 'SocketException: Connection refused',
        );
      };

      await expectLater(
        httpSvc.server.ping(),
        throwsA(isA<DioException>().having((e) => e.type, 'type', DioExceptionType.connectionError)),
      );
    });

    test('does NOT rewrite errors on non-JSON (bytes/stream) requests into Map envelopes', () async {
      adapter.handler = (options) async {
        throw DioException(requestOptions: options, type: DioExceptionType.receiveTimeout);
      };

      await expectLater(
        httpSvc.attachment.download('att-timeout'),
        throwsA(isA<DioException>().having((e) => e.type, 'type', DioExceptionType.receiveTimeout)),
      );

      adapter.handler = (_) async => _bytesResponse(utf8.encode('Not Found'), statusCode: 404);

      await expectLater(
        httpSvc.attachment.download('att-missing'),
        throwsA(
          isA<DioException>()
              .having((e) => e.response?.statusCode, 'statusCode', 404)
              .having((e) => e.response?.data, 'data', isA<List<int>>()),
        ),
      );
    });

    test('strips guid/password query params and masks secrets embedded in DioException message/error', () async {
      adapter.handler = (options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Failed https://bb.example.com/api/v1/ping?guid=super-secret-password&foo=1',
          error: Exception('HttpException at https://bb.example.com?password=topsecret&keep=yes'),
        );
      };

      try {
        await httpSvc.dio.get(
          '${httpSvc.apiRoot}/ping',
          queryParameters: {'guid': 'super-secret-password', 'password': 'p2', 'keep': '1'},
        );
        fail('Expected DioException');
      } on DioException catch (err) {
        expect(err.requestOptions.queryParameters.containsKey('guid'), isFalse);
        expect(err.requestOptions.queryParameters.containsKey('password'), isFalse);
        expect(err.requestOptions.queryParameters['keep'], '1');
        expect(err.message, isNot(contains('super-secret-password')));
        expect(err.message, contains('guid=***'));
        expect(err.error.toString(), isNot(contains('topsecret')));
        expect(err.error.toString(), contains('password=***'));
        expect(err.error.toString(), contains('keep=yes'));
      }
    });
  });

  group('MessageApi contracts', () {
    test('getCount builds path for default, updated, and onlyMe modes with epoch timestamps and guards conflicting flags', () async {
      final after = DateTime.utc(2025, 1, 1, 0, 0);
      final before = DateTime.utc(2025, 1, 2, 0, 0);

      await httpSvc.message.getCount(after: after, before: before);
      final req = adapter.requests.last;
      expect(req.method, 'GET');
      expect(req.path, 'https://bb.example.com:1234/api/v1/message/count');
      expect(req.queryParameters, {
        'after': after.millisecondsSinceEpoch,
        'before': before.millisecondsSinceEpoch,
        'guid': 'super-secret-password',
      });

      await httpSvc.message.getCount(updated: true);
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/count/updated');

      await httpSvc.message.getCount(onlyMe: true);
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/count/me');

      // Providing both updated and onlyMe violates the assertion
      await expectLater(
        () => httpSvc.message.getCount(updated: true, onlyMe: true),
        throwsAssertionError,
      );
    });

    test('query sends pagination, sort, filters, and conditionally includes dateField', () async {
      await httpSvc.message.query(
        withQuery: ['chat', 'attachment'],
        where: [
          {'statement': 'message.is_from_me = 1', 'args': {}},
        ],
        sort: 'ASC',
        before: 2000,
        after: 1000,
        chatGuid: 'iMessage;-;+15550001111',
        offset: 25,
        limit: 50,
        convertAttachments: false,
      );

      final req1 = adapter.requests.last;
      expect(req1.method, 'POST');
      expect(req1.path, 'https://bb.example.com:1234/api/v1/message/query');
      expect(req1.queryParameters['guid'], 'super-secret-password');
      final body1 = req1.data as Map<String, dynamic>;
      expect(body1['with'], ['chat', 'attachment']);
      expect(body1['sort'], 'ASC');
      expect(body1['before'], 2000);
      expect(body1['after'], 1000);
      expect(body1['chatGuid'], 'iMessage;-;+15550001111');
      expect(body1['offset'], 25);
      expect(body1['limit'], 50);
      expect(body1['convertAttachments'], isFalse);
      expect(body1.containsKey('dateField'), isFalse);

      await httpSvc.message.query(dateField: 'dateUpdated');
      final body2 = adapter.requests.last.data as Map<String, dynamic>;
      expect(body2['dateField'], 'dateUpdated');
    });

    test('fetchOne and downloadEmbeddedMedia build expected paths, params, and binary options', () async {
      await httpSvc.message.fetchOne('msg-guid-1', withQuery: 'chats,attachment');
      final req1 = adapter.requests.last;
      expect(req1.method, 'GET');
      expect(req1.path, 'https://bb.example.com:1234/api/v1/message/msg-guid-1');
      expect(req1.queryParameters, {'with': 'chats,attachment', 'guid': 'super-secret-password'});

      adapter.handler = (_) async => _bytesResponse([0x89, 0x50, 0x4E, 0x47]);
      final res = await httpSvc.message.downloadEmbeddedMedia('msg-dt-1');
      final req2 = adapter.requests.last;
      expect(req2.method, 'GET');
      expect(req2.path, 'https://bb.example.com:1234/api/v1/message/msg-dt-1/embedded-media');
      expect(req2.responseType, ResponseType.bytes);
      expect(req2.receiveTimeout, const Duration(milliseconds: 5000 * 12));
      expect(res.data, [0x89, 0x50, 0x4E, 0x47]);
    });

    test('sendText gates Private API fields and ddScan by settings/macOS version and pads empty body with subject', () async {
      // Private API disabled -> omits PAPI fields and ddScan
      settingsSvc.settings.enablePrivateAPI.value = false;
      settingsSvc.settings.privateAPISend.value = true;
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 14,
        macOSMinorVersion: 0,
        serverVersion: '1.9.0',
        serverVersionCode: 289,
      );

      await httpSvc.message.sendText(
        'iMessage;-;+15551112222',
        'temp-1',
        '',
        method: 'apple-script',
        effectId: 'com.apple.MobileSMS.expressivesend.impact',
        subject: 'Urgent',
        selectedMessageGuid: 'reply-to-1',
        partIndex: 0,
        ddScan: true,
      );

      final req1 = adapter.requests.last;
      expect(req1.method, 'POST');
      expect(req1.path, 'https://bb.example.com:1234/api/v1/message/text');
      expect(req1.receiveTimeout, MessageApi.awaitsIMessageTimeout);
      final body1 = req1.data as Map<String, dynamic>;
      expect(body1, {
        'chatGuid': 'iMessage;-;+15551112222',
        'tempGuid': 'temp-1',
        'message': ' ', // padded because message is empty and subject is non-empty
        'method': 'apple-script',
      });

      // Private API enabled on Monterey (macOS 12 < Ventura 13) -> includes PAPI fields, omits ddScan
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateAPISend.value = true;
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 12,
        macOSMinorVersion: 6,
        serverVersion: '1.9.0',
        serverVersionCode: 289,
      );

      await httpSvc.message.sendText(
        'iMessage;-;+15551112222',
        'temp-2',
        'Hello',
        method: 'private-api',
        effectId: 'eff-1',
        subject: 'Subj',
        selectedMessageGuid: 'reply-2',
        partIndex: 1,
        ddScan: true,
      );

      final body2 = adapter.requests.last.data as Map<String, dynamic>;
      expect(body2['effectId'], 'eff-1');
      expect(body2['subject'], 'Subj');
      expect(body2['selectedMessageGuid'], 'reply-2');
      expect(body2['partIndex'], 1);
      expect(body2.containsKey('ddScan'), isFalse);

      // Private API enabled on Ventura (macOS 13+) -> includes ddScan
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 13,
        macOSMinorVersion: 0,
        serverVersion: '1.9.0',
        serverVersionCode: 289,
      );

      await httpSvc.message.sendText('iMessage;-;+15551112222', 'temp-3', 'Check link', ddScan: false);
      final body3 = adapter.requests.last.data as Map<String, dynamic>;
      expect(body3.containsKey('ddScan'), isTrue);
      expect(body3['ddScan'], isFalse);
    });

    test('sendAttachment builds multipart FormData and only appends non-null Private API fields when enabled', () async {
      final file = PlatformFile(name: 'pic.jpg', size: 3, bytes: Uint8List.fromList([1, 2, 3]));

      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateAPIAttachmentSend.value = true;

      await httpSvc.message.sendAttachment(
        'iMessage;-;+15551112222',
        'temp-att-1',
        file,
        method: 'private-api',
        effectId: 'slam',
        subject: null,
        isAudioMessage: true,
      );

      final req = adapter.requests.last;
      expect(req.method, 'POST');
      expect(req.path, 'https://bb.example.com:1234/api/v1/message/attachment');
      expect(req.sendTimeout, const Duration(milliseconds: 5000 * 12));
      expect(req.receiveTimeout, MessageApi.awaitsIMessageTimeout);
      final form = req.data as FormData;
      expect(form.files.single.key, 'attachment');
      expect(form.files.single.value.filename, 'pic.jpg');
      final fields = Map.fromEntries(form.fields);
      expect(fields['chatGuid'], 'iMessage;-;+15551112222');
      expect(fields['tempGuid'], 'temp-att-1');
      expect(fields['name'], 'pic.jpg');
      expect(fields['method'], 'private-api');
      expect(fields['effectId'], 'slam');
      expect(fields['isAudioMessage'], 'true');
      expect(fields.containsKey('subject'), isFalse);
      expect(fields.containsKey('selectedMessageGuid'), isFalse);

      // With privateAPIAttachmentSend disabled, PAPI fields are omitted
      settingsSvc.settings.privateAPIAttachmentSend.value = false;
      await httpSvc.message.sendAttachment(
        'iMessage;-;+15551112222',
        'temp-att-2',
        file,
        effectId: 'slam',
        isAudioMessage: true,
      );
      final fields2 = Map.fromEntries((adapter.requests.last.data as FormData).fields);
      expect(fields2.containsKey('effectId'), isFalse);
      expect(fields2.containsKey('isAudioMessage'), isFalse);
    });

    test('sendMultipart posts parts payload and conditionally adds ddScan on Ventura+', () async {
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 12,
        macOSMinorVersion: 0,
        serverVersion: '1.9.0',
        serverVersionCode: 289,
      );

      final parts = [
        {'partIndex': 0, 'text': 'Look at this'},
        {'partIndex': 1, 'attachment': '/tmp/staged.png', 'name': 'staged.png'},
      ];

      await httpSvc.message.sendMultipart('chat-1', 'temp-mp-1', parts, ddScan: true);
      final body1 = adapter.requests.last.data as Map<String, dynamic>;
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/multipart');
      expect(body1['parts'], parts);
      expect(body1.containsKey('ddScan'), isFalse);

      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 0,
        serverVersion: '1.9.0',
        serverVersionCode: 289,
      );
      await httpSvc.message.sendMultipart('chat-1', 'temp-mp-2', parts, ddScan: true);
      expect((adapter.requests.last.data as Map<String, dynamic>)['ddScan'], isTrue);
    });

    test('v2 app message & poll routes use /api/v2, encode pollGuid, and omit null tempGuid', () async {
      await httpSvc.message.getAppMessage('app-guid-1');
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v2/message/app/app-guid-1');

      await httpSvc.message.sendAppMessage(
        'chat-1',
        balloonBundleId: 'com.apple.messages.MSMessageExtensionBalloonPlugin:123:GamePigeon',
        url: 'data:?turn=1',
        appName: 'GamePigeon',
        liveLayout: true,
        tempGuid: 'tmp-app',
      );
      final appReq = adapter.requests.last;
      expect(appReq.method, 'POST');
      expect(appReq.path, 'https://bb.example.com:1234/api/v2/message/app');
      expect(appReq.receiveTimeout, MessageApi.awaitsIMessageTimeout);
      expect((appReq.data as Map)['balloonBundleId'], contains('GamePigeon'));
      expect((appReq.data as Map)['liveLayout'], isTrue);

      // createPoll without and with tempGuid
      await httpSvc.message.createPoll(chatGuid: 'chat-1', options: ['Pizza', 'Tacos']);
      final poll1 = adapter.requests.last;
      expect(poll1.path, 'https://bb.example.com:1234/api/v2/message/poll');
      expect(poll1.data, {'chatGuid': 'chat-1', 'options': ['Pizza', 'Tacos']});

      await httpSvc.message.createPoll(chatGuid: 'chat-1', options: ['A', 'B'], tempGuid: 'tmp-poll');
      expect(adapter.requests.last.data, {'chatGuid': 'chat-1', 'options': ['A', 'B'], 'tempGuid': 'tmp-poll'});

      // votePoll encodes special chars in pollGuid and converts Iterable -> List
      const specialPollGuid = 'p:0/ABC+DEF;1';
      await httpSvc.message.votePoll(specialPollGuid, chatGuid: 'chat-1', optionIds: {'opt-1', 'opt-2'});
      final voteReq = adapter.requests.last;
      expect(
        voteReq.path,
        'https://bb.example.com:1234/api/v2/message/poll/${Uri.encodeComponent(specialPollGuid)}/vote',
      );
      expect(voteReq.data, {'chatGuid': 'chat-1', 'optionIds': ['opt-1', 'opt-2']});

      // addPollOption encodes pollGuid and includes optional tempGuid
      await httpSvc.message.addPollOption(specialPollGuid, chatGuid: 'chat-1', text: 'Sushi', tempGuid: 'tmp-opt');
      final optReq = adapter.requests.last;
      expect(
        optReq.path,
        'https://bb.example.com:1234/api/v2/message/poll/${Uri.encodeComponent(specialPollGuid)}/option',
      );
      expect(optReq.data, {'chatGuid': 'chat-1', 'text': 'Sushi', 'tempGuid': 'tmp-opt'});
    });

    test('sendTapback, unsend, edit, notify, and scheduled message CRUD match server contracts', () async {
      // Tapback without emoji omits key
      await httpSvc.message.sendTapback('chat-1', 'Hi', 'msg-1', 'love', partIndex: 0);
      final react1 = adapter.requests.last;
      expect(react1.path, 'https://bb.example.com:1234/api/v1/message/react');
      expect(react1.data, {
        'chatGuid': 'chat-1',
        'selectedMessageText': 'Hi',
        'selectedMessageGuid': 'msg-1',
        'reaction': 'love',
        'partIndex': 0,
      });
      expect((react1.data as Map).containsKey('emoji'), isFalse);

      // Emoji tapback includes emoji key
      await httpSvc.message.sendTapback('chat-1', 'Hi', 'msg-1', 'emoji', partIndex: 0, emoji: '🔥');
      expect((adapter.requests.last.data as Map)['emoji'], '🔥');

      // Unsend defaults partIndex to 0
      await httpSvc.message.unsend('msg-1');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/msg-1/unsend');
      expect(adapter.requests.last.data, {'partIndex': 0});

      await httpSvc.message.unsend('msg-1', partIndex: 2);
      expect(adapter.requests.last.data, {'partIndex': 2});

      // Edit defaults partIndex to 0
      await httpSvc.message.edit('msg-1', 'Updated text', 'Edited to "Updated text"');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/msg-1/edit');
      expect(adapter.requests.last.data, {
        'editedMessage': 'Updated text',
        'backwardsCompatibilityMessage': 'Edited to "Updated text"',
        'partIndex': 0,
      });

      // Notify
      await httpSvc.message.notify('msg-1');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/msg-1/notify');

      // Scheduled messages
      await httpSvc.message.getScheduled();
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/schedule');

      final when = DateTime.utc(2026, 5, 1, 12, 0);
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateAPISend.value = true;
      await httpSvc.message.createScheduled('chat-1', 'Happy birthday', when, {'type': 'once'});
      final schedCreate = adapter.requests.last;
      expect(schedCreate.method, 'POST');
      expect(schedCreate.data, {
        'type': 'send-message',
        'payload': {'chatGuid': 'chat-1', 'message': 'Happy birthday', 'method': 'private-api'},
        'scheduledFor': when.millisecondsSinceEpoch,
        'schedule': {'type': 'once'},
      });

      settingsSvc.settings.privateAPISend.value = false;
      await httpSvc.message.createScheduled('chat-1', 'Reminder', when, {'type': 'once'});
      expect((adapter.requests.last.data as Map)['payload']['method'], 'apple-script');

      await httpSvc.message.updateScheduled(42, 'chat-1', 'Edited reminder', when, {'type': 'recurring'});
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/schedule/42');

      await httpSvc.message.deleteScheduled(42);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/message/schedule/42');
    });
  });

  group('ChatApi contracts', () {
    test('query, getMessages, fetchOne, getCount build expected pagination and query params', () async {
      await httpSvc.chat.query(withQuery: ['lastmessage', 'participants'], offset: 10, limit: 25, sort: 'lastmessage');
      final qReq = adapter.requests.last;
      expect(qReq.method, 'POST');
      expect(qReq.path, 'https://bb.example.com:1234/api/v1/chat/query');
      expect(qReq.data, {'with': ['lastmessage', 'participants'], 'offset': 10, 'limit': 25, 'sort': 'lastmessage'});

      await httpSvc.chat.getMessages(
        'iMessage;-;+1555',
        withQuery: 'attachment,handle',
        sort: 'ASC',
        before: 9999,
        after: 1000,
        offset: 5,
        limit: 30,
      );
      final gmReq = adapter.requests.last;
      expect(gmReq.method, 'GET');
      expect(gmReq.path, 'https://bb.example.com:1234/api/v1/chat/iMessage;-;+1555/message');
      expect(gmReq.queryParameters, {
        'with': 'attachment,handle',
        'sort': 'ASC',
        'before': 9999,
        'after': 1000,
        'offset': 5,
        'limit': 30,
        'guid': 'super-secret-password',
      });

      await httpSvc.chat.fetchOne('iMessage;-;+1555', withQuery: 'participants');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/iMessage;-;+1555');
      expect(adapter.requests.last.queryParameters['with'], 'participants');

      await httpSvc.chat.getCount();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/count');
    });

    test('create switches method on enablePrivateAPI and uses awaitsIMessageTimeout', () async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      await httpSvc.chat.create(['+15551112222'], 'Hey!', 'iMessage');
      var req = adapter.requests.last;
      expect(req.method, 'POST');
      expect(req.path, 'https://bb.example.com:1234/api/v1/chat/new');
      expect(req.receiveTimeout, MessageApi.awaitsIMessageTimeout);
      expect(req.data, {
        'addresses': ['+15551112222'],
        'message': 'Hey!',
        'service': 'iMessage',
        'method': 'private-api',
      });

      settingsSvc.settings.enablePrivateAPI.value = false;
      await httpSvc.chat.create(['+15551112222'], 'Hey!', 'SMS');
      expect((adapter.requests.last.data as Map)['method'], 'apple-script');
    });

    test('participant, naming, read/unread, typing, contact sharing, and delete routes use exact verbs & paths', () async {
      const guid = 'iMessage;+;chat123';

      await httpSvc.chat.modifyParticipant('add', guid, '+15553334444');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/participant/add');
      expect(adapter.requests.last.data, {'address': '+15553334444'});

      await httpSvc.chat.leave(guid);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/leave');

      await httpSvc.chat.setDisplayName(guid, 'Weekend Trip');
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid');
      expect(adapter.requests.last.data, {'displayName': 'Weekend Trip'});

      await httpSvc.chat.markRead(guid);
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/read');

      await httpSvc.chat.markUnread(guid);
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/unread');

      await httpSvc.chat.startTyping(guid);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/typing');

      await httpSvc.chat.stopTyping(guid);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/typing');

      await httpSvc.chat.shouldShareContact(guid);
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/share/contact/status');

      await httpSvc.chat.shareContact(guid);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/share/contact');

      await httpSvc.chat.removeIcon(guid);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/icon');

      await httpSvc.chat.deleteMessage(guid, 'msg-99');
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid/msg-99');

      await httpSvc.chat.delete(guid);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/chat/$guid');
    });

    test('getIcon returns 404 directly without throwing, while still rejecting 500', () async {
      adapter.handler = (_) async => _bytesResponse([], statusCode: 404);
      final missing = await httpSvc.chat.getIcon('iMessage;+;chat123');
      expect(missing.statusCode, 404);
      expect(adapter.requests.last.responseType, ResponseType.bytes);

      adapter.handler = (_) async => _bytesResponse([1, 2, 3], statusCode: 200);
      final present = await httpSvc.chat.getIcon('iMessage;+;chat123');
      expect(present.statusCode, 200);
      expect(present.data, [1, 2, 3]);

      adapter.handler = (_) async => _bytesResponse(utf8.encode('err'), statusCode: 500);
      await expectLater(
        httpSvc.chat.getIcon('iMessage;+;chat123'),
        throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'statusCode', 500)),
      );
    });
  });

  group('AttachmentApi, HandleApi & ServerApi contracts', () {
    test('AttachmentApi download returns bytes when savePath is null and streams directly to disk when savePath is set', () async {
      adapter.handler = (_) async => _bytesResponse([10, 20, 30]);
      final memRes = await httpSvc.attachment.download('att-1', original: true);
      expect(memRes.data, [10, 20, 30]);
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/attachment/att-1/download');
      expect(adapter.requests.last.queryParameters, {'original': true, 'guid': 'super-secret-password'});
      expect(adapter.requests.last.responseType, ResponseType.bytes);

      // Stream to disk into a nested directory that does not yet exist
      tempDir = await Directory.systemTemp.createTemp('bb_att_test_');
      final savePath = p.join(tempDir!.path, 'nested', 'dir', 'saved.bin');
      adapter.handler = (_) async => _streamResponse([
            [1, 2, 3],
            [4, 5, 6, 7],
          ]);

      final diskRes = await httpSvc.attachment.download('att-2', savePath: savePath);
      expect(diskRes.statusCode, 200);
      expect(diskRes.data, isNull);
      expect(adapter.requests.last.responseType, ResponseType.stream);
      expect(await File(savePath).readAsBytes(), [1, 2, 3, 4, 5, 6, 7]);
    });

    test('AttachmentApi fetch, live, blurhash, upload (bytes), and getCount follow contracts', () async {
      await httpSvc.attachment.fetch('att-1');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/attachment/att-1');

      await httpSvc.attachment.getCount();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/attachment/count');

      adapter.handler = (_) async => _bytesResponse([7, 8]);
      await httpSvc.attachment.downloadLivePhoto('att-1');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/attachment/att-1/live');
      expect(adapter.requests.last.responseType, ResponseType.bytes);

      await httpSvc.attachment.downloadBlurhash('att-1');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/attachment/att-1/blurhash');

      adapter.handler = (_) async => _jsonResponse({'status': 200, 'data': {'path': '/tmp/up.png'}});
      await httpSvc.attachment.upload(null, 'up.png', bytes: Uint8List.fromList([9, 9, 9]));
      final upReq = adapter.requests.last;
      expect(upReq.method, 'POST');
      expect(upReq.path, 'https://bb.example.com:1234/api/v1/attachment/upload');
      expect(upReq.sendTimeout, const Duration(milliseconds: 5000 * 12));
      final form = upReq.data as FormData;
      expect(form.files.single.key, 'attachment');
      expect(form.files.single.value.filename, 'up.png');
    });

    test('HandleApi routes cover count, query, single fetch, focus, iMessage and FaceTime availability', () async {
      await httpSvc.handle.handleCount();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/handle/count');

      await httpSvc.handle.handles(withQuery: ['chats'], address: '+1555', offset: 2, limit: 20);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/handle/query');
      expect(adapter.requests.last.data, {'with': ['chats'], 'address': '+1555', 'offset': 2, 'limit': 20});

      await httpSvc.handle.handle('iMessage;-;+1555');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/handle/iMessage;-;+1555');

      await httpSvc.handle.handleFocusState('+1555');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/handle/+1555/focus');

      await httpSvc.handle.handleiMessageState('+1555');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/handle/availability/imessage');
      expect(adapter.requests.last.queryParameters['address'], '+1555');

      await httpSvc.handle.handleFaceTimeState('+1555');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/handle/availability/facetime');
      expect(adapter.requests.last.queryParameters['address'], '+1555');
    });

    test('ServerApi info caches 200 responses within TTL and does NOT cache failures', () async {
      var infoCalls = 0;
      adapter.handler = (_) async {
        infoCalls++;
        if (infoCalls == 1) {
          return _jsonResponse({'status': 500, 'error': {'message': 'transient'}}, statusCode: 500);
        }
        return _jsonResponse({'status': 200, 'data': {'server_version': '1.9.9', 'call': infoCalls}});
      };

      // First call fails -> must NOT be cached
      await expectLater(httpSvc.server.info(), throwsA(isA<Response>().having((r) => r.statusCode, 'status', 500)));
      expect(infoCalls, 1);

      // Second call succeeds -> cached
      final firstOk = await httpSvc.server.info();
      expect(infoCalls, 2);
      expect((firstOk.data as Map)['data']['call'], 2);

      // Third call within 1 minute hits cache without invoking adapter
      final cached = await httpSvc.server.info();
      expect(infoCalls, 2);
      expect(identical(cached, firstOk), isTrue);
    });

    test('ServerApi routes cover ping, customUrl ping, v2 subscription, stats, logs, restart, and updates', () async {
      await httpSvc.server.ping();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/ping');

      await httpSvc.server.ping(customUrl: 'https://local.lan:1234');
      expect(adapter.requests.last.path, 'https://local.lan:1234/api/v1/ping');

      // ping(customUrl: ...) works even before serverAddress is configured
      final savedAddr = settingsSvc.settings.serverAddress.value;
      settingsSvc.settings.serverAddress.value = '';
      await expectLater(httpSvc.server.ping(), throwsA('No server URL!'));
      final customPing = await httpSvc.server.ping(customUrl: 'https://192.168.1.9:1234');
      expect(customPing.statusCode, 200);
      expect(adapter.requests.last.path, 'https://192.168.1.9:1234/api/v1/ping');
      settingsSvc.settings.serverAddress.value = savedAddr;

      await httpSvc.server.subscription();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v2/server/subscription');

      await httpSvc.server.lockMac();
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/mac/lock');

      await httpSvc.server.restartImessage();
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/mac/imessage/restart');

      await httpSvc.server.softRestart();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/restart/soft');

      await httpSvc.server.hardRestart();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/restart/hard');

      await httpSvc.server.checkUpdate();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/update/check');

      await httpSvc.server.installUpdate();
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/update/install');

      await httpSvc.server.getTotalStats();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/statistics/totals');

      await httpSvc.server.getMediaStats();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/statistics/media');

      await httpSvc.server.getMediaStats(byChat: true);
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/statistics/media/chat');

      await httpSvc.server.getLogs(count: 250);
      expect(adapter.requests.last.path, 'https://bb.example.com:1234/api/v1/server/logs');
      expect(adapter.requests.last.queryParameters['count'], 250);

      await httpSvc.server.landingPage();
      expect(adapter.requests.last.path, 'https://bb.example.com:1234');
    });
  });

  group('ServerRefusal & SubscriptionService entitlement state machine', () {
    test('ServerRefusal.from extracts message, reason, purchaseUrl, statusCode across Response, DioException, and bytes', () {
      final fromResp = ServerRefusal.from(
        Response(
          requestOptions: RequestOptions(path: '/paid'),
          statusCode: 402,
          data: {
            'error': {
              'message': 'Subscription required',
              'data': {'reason': 'no_license', 'purchase_url': 'https://buy.example.com'},
            },
          },
        ),
      );
      expect(fromResp.statusCode, 402);
      expect(fromResp.message, 'Subscription required');
      expect(fromResp.reason, 'no_license');
      expect(fromResp.purchaseUrl, 'https://buy.example.com');

      // Bytes body from a binary endpoint inside a DioException
      final bytesPayload = utf8.encode(
        jsonEncode({
          'message': 'Top-level message',
          'data': {'reason': 'expired', 'purchase_url': 'https://renew.example.com'},
        }),
      );
      final fromDio = ServerRefusal.from(
        DioException(
          requestOptions: RequestOptions(path: '/img'),
          response: Response(requestOptions: RequestOptions(path: '/img'), statusCode: 402, data: bytesPayload),
        ),
      );
      expect(fromDio.statusCode, 402);
      expect(fromDio.message, 'Top-level message');
      expect(fromDio.reason, 'expired');
      expect(fromDio.purchaseUrl, 'https://renew.example.com');

      // Malformed bytes and non-map values degrade cleanly to all-null
      final malformed = ServerRefusal.from(utf8.encode('not json at all'));
      expect(malformed.message, isNull);
      expect(malformed.reason, isNull);
      expect(malformed.purchaseUrl, isNull);
      expect(malformed.statusCode, isNull);
    });

    test('SubscriptionService skips network for v1 servers and evaluates tier ranks on v2 servers', () async {
      final sub = SubscriptionService();

      // v1 server (apiVersions does not contain 2) -> no network call, not locked, not offline
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 15,
        macOSMinorVersion: 0,
        serverVersion: '1.9.9',
        serverVersionCode: 298,
        apiVersions: [1],
      );
      await sub.refresh();
      expect(adapter.requests, isEmpty);
      expect(sub.hasPro, isFalse);
      expect(sub.offline, isFalse);
      expect(sub.locked, isFalse);

      // Switch to v2 server
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 26,
        macOSMinorVersion: 0,
        serverVersion: '1.9.9',
        serverVersionCode: 298,
        apiVersions: [1, 2],
      );

      // Tier == pro (rank 2 >= pro rank 2) -> hasPro true
      adapter.handler = (_) async => _jsonResponse({
            'status': 200,
            'data': {
              'tier': 'pro',
              'available_tiers': [
                {'id': 'free', 'rank': 0},
                {'id': 'plus', 'rank': 1},
                {'id': 'pro', 'rank': 2, 'purchase_url': 'https://bb.app/pro'},
                {'id': 'ultra', 'rank': 3},
              ],
            },
          });
      await sub.refresh();
      expect(sub.hasPro, isTrue);
      expect(sub.locked, isFalse);
      expect(sub.offline, isFalse);
      expect(sub.purchaseUrl.value, 'https://bb.app/pro');

      // debugDisabled forces locked=true and hasPro=false without altering cached entitlement
      sub.debugDisabled.value = true;
      expect(sub.hasPro, isFalse);
      expect(sub.locked, isTrue);
      expect(sub.offline, isFalse);
      sub.debugDisabled.value = false;
      expect(sub.hasPro, isTrue);

      // Higher tier (ultra, rank 3) -> still hasPro
      adapter.handler = (_) async => _jsonResponse({
            'status': 200,
            'data': {
              'tier': 'ultra',
              'available_tiers': [
                {'id': 'pro', 'rank': 2},
                {'id': 'ultra', 'rank': 3},
              ],
            },
          });
      await sub.refresh();
      expect(sub.hasPro, isTrue);

      // Unknown newer tier not listed in available_tiers -> treated as allowed
      adapter.handler = (_) async => _jsonResponse({
            'status': 200,
            'data': {
              'tier': 'enterprise',
              'available_tiers': [
                {'id': 'pro', 'rank': 2},
              ],
            },
          });
      await sub.refresh();
      expect(sub.hasPro, isTrue);

      // Lower tier (plus, rank 1 < pro rank 2) -> locked
      adapter.handler = (_) async => _jsonResponse({
            'status': 200,
            'data': {
              'tier': 'plus',
              'available_tiers': [
                {'id': 'plus', 'rank': 1},
                {'id': 'pro', 'rank': 2},
              ],
            },
          });
      await sub.refresh();
      expect(sub.hasPro, isFalse);
      expect(sub.locked, isTrue);
      expect(sub.offline, isFalse);

      // Null tier -> locked
      adapter.handler = (_) async => _jsonResponse({
            'status': 200,
            'data': {
              'tier': null,
              'available_tiers': [
                {'id': 'pro', 'rank': 2},
              ],
            },
          });
      await sub.refresh();
      expect(sub.hasPro, isFalse);
      expect(sub.locked, isTrue);
    });

    test('SubscriptionService handles 401/403 (leave unknown), 400/404 (lock), 5xx/network (offline), and coalesces concurrent refreshes', () async {
      settingsSvc.serverDetailsChanges.value = const ServerDetails(
        macOSVersion: 26,
        macOSMinorVersion: 0,
        serverVersion: '1.9.9',
        serverVersionCode: 298,
        apiVersions: [1, 2],
      );

      final sub = SubscriptionService();

      // 403 -> token lacks server:admin, stays unknown (not locked, not offline)
      adapter.handler = (_) async => _jsonResponse({'status': 403, 'error': {'message': 'Forbidden'}}, statusCode: 403);
      await sub.refresh();
      expect(sub.hasPro, isFalse);
      expect(sub.locked, isFalse);
      expect(sub.offline, isFalse);

      // 404 -> server explicitly refused, locked = true, offline = false
      adapter.handler = (_) async => _jsonResponse({'status': 404, 'error': {'message': 'Not found'}}, statusCode: 404);
      await sub.refresh();
      expect(sub.locked, isTrue);
      expect(sub.offline, isFalse);

      // 503 -> unreachable -> offline = true, locked = true
      adapter.handler = (_) async => _jsonResponse({'status': 503, 'error': {'message': 'Unavailable'}}, statusCode: 503);
      await sub.refresh();
      expect(sub.offline, isTrue);
      expect(sub.locked, isTrue);
      expect(sub.hasPro, isFalse);

      // Overlapping refresh calls share a single in-flight request
      final gate = Completer<void>();
      var calls = 0;
      adapter.handler = (_) async {
        calls++;
        await gate.future;
        return _jsonResponse({
          'status': 200,
          'data': {
            'tier': 'pro',
            'available_tiers': [
              {'id': 'pro', 'rank': 2},
            ],
          },
        });
      };

      final f1 = sub.refresh();
      final f2 = sub.refresh();
      gate.complete();
      await Future.wait([f1, f2]);
      expect(calls, 1);
      expect(sub.hasPro, isTrue);
      expect(sub.offline, isFalse);
    });
  });
}
