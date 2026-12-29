import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/models/poll.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/isolate_actions.dart';
import 'package:bluebubbles/services/network/api/attachment_api.dart';
import 'package:bluebubbles/services/network/api/backup_api.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/network/api/contact_api.dart';
import 'package:bluebubbles/services/network/api/facetime_api.dart';
import 'package:bluebubbles/services/network/api/fcm_api.dart';
import 'package:bluebubbles/services/network/api/firebase_api.dart';
import 'package:bluebubbles/services/network/api/genmoji_api.dart';
import 'package:bluebubbles/services/network/api/handle_api.dart';
import 'package:bluebubbles/services/network/api/icloud_api.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/network/api/server_api.dart';
import 'package:bluebubbles/services/network/api/sticker_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:dio/dio.dart';

/// Snapshot of an HTTP request captured by [MockBlueBubblesServer].
class RecordedRequest {
  final String method;
  final String path;
  final Uri uri;
  final Map<String, dynamic> queryParameters;
  final Map<String, dynamic> headers;
  final dynamic data;
  final DateTime timestamp;
  final RequestOptions options;

  RecordedRequest({
    required this.method,
    required this.path,
    required this.uri,
    required this.queryParameters,
    required this.headers,
    required this.data,
    required this.timestamp,
    required this.options,
  });

  /// Convenience accessor for JSON map request bodies.
  Map<String, dynamic>? get jsonBody => data is Map ? Map<String, dynamic>.from(data as Map) : null;
}

/// Programmable HTTP response returned by a [MockRouteHandler].
class MockResponse {
  final int statusCode;
  final Object? body;
  final String bodyKind;
  final Map<String, List<String>> headers;

  const MockResponse({
    required this.statusCode,
    required this.body,
    this.bodyKind = 'json',
    this.headers = const {},
  });

  factory MockResponse.json(
    Object body, {
    int statusCode = 200,
    Map<String, List<String>> headers = const {},
  }) => MockResponse(
    statusCode: statusCode,
    body: body,
    bodyKind: 'json',
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      ...headers,
    },
  );

  factory MockResponse.text(
    String text, {
    int statusCode = 200,
    Map<String, List<String>> headers = const {},
  }) => MockResponse(
    statusCode: statusCode,
    body: text,
    bodyKind: 'text',
    headers: {
      Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      ...headers,
    },
  );

  factory MockResponse.bytes(
    List<int> bytes, {
    int statusCode = 200,
    String contentType = 'application/octet-stream',
    Map<String, List<String>> headers = const {},
  }) => MockResponse(
    statusCode: statusCode,
    body: bytes,
    bodyKind: 'bytes',
    headers: {
      Headers.contentTypeHeader: [contentType],
      ...headers,
    },
  );

  ResponseBody toResponseBody() {
    if (bodyKind == 'bytes' && body is List<int>) {
      return ResponseBody.fromBytes(
        body as List<int>,
        statusCode,
        headers: headers.isEmpty
            ? {
                Headers.contentTypeHeader: ['application/octet-stream'],
              }
            : headers,
      );
    }
    if (bodyKind == 'text') {
      return ResponseBody.fromString(
        body?.toString() ?? '',
        statusCode,
        headers: headers.isEmpty
            ? {
                Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
              }
            : headers,
      );
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: headers.isEmpty
          ? {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            }
          : headers,
    );
  }
}

typedef MockRouteHandler = FutureOr<MockResponse> Function(RecordedRequest request);

/// A deterministic hold-and-release gate for simulating HTTP-vs-socket races
/// without wall-clock sleeps.
class MockRequestGate {
  final Completer<RecordedRequest> _arrived = Completer<RecordedRequest>();
  final Completer<_GateResolution> _release = Completer<_GateResolution>();

  /// Completes as soon as the matching HTTP request hits [MockBlueBubblesServer].
  Future<RecordedRequest> get arrived => _arrived.future;

  bool get hasArrived => _arrived.isCompleted;
  bool get isReleased => _release.isCompleted;

  /// Releases the held request so it continues to the default fixture route.
  void release() {
    if (!_release.isCompleted) {
      _release.complete(const _GateResolution());
    }
  }

  /// Releases the held request with a custom [response].
  void releaseWith(MockResponse response) {
    if (!_release.isCompleted) {
      _release.complete(_GateResolution(response: response));
    }
  }

  /// Releases the held request by throwing a [DioException] built from [errorBuilder].
  void releaseError(DioException Function(RequestOptions options) errorBuilder) {
    if (!_release.isCompleted) {
      _release.complete(_GateResolution(errorBuilder: errorBuilder));
    }
  }
}

class _GateResolution {
  final MockResponse? response;
  final DioException Function(RequestOptions options)? errorBuilder;

  const _GateResolution({this.response, this.errorBuilder});
}

class _RouteOverride {
  final String method;
  final Pattern pathPattern;
  final bool exact;
  final bool once;
  final Future<ResponseBody> Function(RecordedRequest request) execute;

  _RouteOverride({
    required this.method,
    required this.pathPattern,
    required this.exact,
    required this.once,
    required this.execute,
  });

  bool matches(String reqMethod, String reqPath) {
    if (method != '*' && method.toUpperCase() != reqMethod.toUpperCase()) return false;
    if (exact && pathPattern is String) return reqPath == pathPattern;
    if (pathPattern is String) return reqPath.contains(pathPattern as String);
    return (pathPattern as RegExp).hasMatch(reqPath);
  }
}

/// Fixture-backed in-memory [HttpClientAdapter] simulating a BlueBubbles v2
/// (Swift) server with zero real network I/O.
///
/// Features:
/// - Loads curated canonical v2 JSON fixtures from `test/fixtures/server_v2/`.
/// - Validates authentication (`guid` / `password` / `token` query param, or
///   `Authorization: Bearer`/`Basic` header) per `docs/AUTH.md`.
/// - Routes `/api/v1/*` and `/api/v2/*` requests to realistic fixture responses.
/// - Records every request for contract assertions.
/// - Supports programmable per-route overrides, deterministic [MockRequestGate]s
///   for HTTP-vs-socket race testing, and error/status injection (401/402/500/502/504
///   and [DioException] network errors).
/// - Provides v2 Socket.IO event builders & emitters matching `docs/EVENTS.md`.
class MockBlueBubblesServer implements HttpClientAdapter {
  MockBlueBubblesServer({
    this.expectedPassword = 'test-password',
    this.enforceAuth = true,
    String? fixturesDir,
  }) : fixturesDir = fixturesDir ?? _resolveFixturesDir();

  /// Password accepted when [enforceAuth] is true.
  String expectedPassword;

  /// When true, requests without valid credentials receive the 401 fixture envelope.
  bool enforceAuth;

  /// Path to `test/fixtures/server_v2/`.
  final String fixturesDir;

  /// All captured HTTP requests in arrival order.
  final List<RecordedRequest> requests = [];

  final List<_RouteOverride> _overrides = [];
  final Map<String, Map<String, dynamic>> _fixtureCache = {};

  /// Optional custom handle/chat/message lists for sync pagination; when null,
  /// falls back to the recorded fixture JSON arrays.
  List<Map<String, dynamic>>? handlesDataset;
  List<Map<String, dynamic>>? chatsDataset;
  List<Map<String, dynamic>>? messagesDataset;

  static String _resolveFixturesDir() {
    final direct = Directory('test/fixtures/server_v2');
    if (direct.existsSync()) return direct.path;
    throw StateError(
      'Could not locate test/fixtures/server_v2 from ${Directory.current.path}. '
      'Run flutter test from the repository root or pass fixturesDir explicitly.',
    );
  }

  /// Loads and deep-clones a curated fixture file (e.g. `'server_info'` or `'server_info.json'`).
  Map<String, dynamic> loadFixture(String name) {
    final fileName = name.endsWith('.json') ? name : '$name.json';
    final cached = _fixtureCache.putIfAbsent(fileName, () {
      final file = File('$fixturesDir/$fileName');
      if (!file.existsSync()) {
        throw StateError('Fixture not found: ${file.path}');
      }
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    });
    return _deepCopyMap(cached);
  }

  /// Loads one of the curated error envelopes (`'400'`, `'402'`, `'404'`, `'404_json'`, `'500'`).
  Map<String, dynamic> loadErrorEnvelope(String key) {
    final all = loadFixture('error_envelopes');
    final entry = all[key];
    if (entry is! Map<String, dynamic>) {
      throw StateError('Unknown error envelope "$key" in error_envelopes.json');
    }
    return _deepCopyMap(entry);
  }

  /// Lists all curated `.json` fixture basenames in [fixturesDir].
  List<String> listFixtureNames() {
    final dir = Directory(fixturesDir);
    return dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .map((f) => f.uri.pathSegments.last)
        .toList()
      ..sort();
  }

  /// Attaches this mock server adapter to [httpSvc], configuring Dio,
  /// [ApiInterceptor], and every API sub-service without real I/O.
  void attachTo(
    HttpService httpSvc, {
    String serverAddress = 'https://bb-v2.test.local:1234',
    String? password,
    int apiTimeoutMs = 5000,
  }) {
    final pw = password ?? expectedPassword;
    expectedPassword = pw;
    SettingsSvc.settings.serverAddress.value = serverAddress;
    SettingsSvc.settings.guidAuthKey.value = pw;
    SettingsSvc.settings.apiTimeout.value = apiTimeoutMs;

    httpSvc.originOverride = null;
    httpSvc.dio = Dio(
      BaseOptions(
        connectTimeout: Duration(milliseconds: apiTimeoutMs),
        receiveTimeout: Duration(milliseconds: apiTimeoutMs),
        sendTimeout: Duration(milliseconds: apiTimeoutMs),
        headers: httpSvc.headers,
      ),
    );
    httpSvc.dio.httpClientAdapter = this;
    httpSvc.dio.interceptors.add(ApiInterceptor());

    httpSvc.server = ServerApi(httpSvc);
    httpSvc.fcm = FcmApi(httpSvc);
    httpSvc.attachment = AttachmentApi(httpSvc);
    httpSvc.chat = ChatApi(httpSvc);
    httpSvc.message = MessageApi(httpSvc);
    httpSvc.handle = HandleApi(httpSvc);
    httpSvc.contact = ContactApi(httpSvc);
    httpSvc.backup = BackupApi(httpSvc);
    httpSvc.faceTime = FaceTimeApi(httpSvc);
    httpSvc.icloud = iCloudApi(httpSvc);
    httpSvc.firebase = FirebaseApi(httpSvc);
    httpSvc.genmoji = GenmojiApi(httpSvc);
    httpSvc.sticker = StickerApi(httpSvc);
  }

  // ── Request inspection ───────────────────────────────────────────────────

  /// Returns all recorded requests matching [method] and [pathPattern].
  List<RecordedRequest> requestsFor(String method, Pattern pathPattern) {
    return requests.where((r) {
      if (method != '*' && r.method.toUpperCase() != method.toUpperCase()) return false;
      if (pathPattern is String) return r.path.contains(pathPattern);
      return (pathPattern as RegExp).hasMatch(r.path);
    }).toList();
  }

  void clearRequests() => requests.clear();

  void clearOverrides() => _overrides.clear();

  // ── Programmable overrides, error injection & race gates ─────────────────

  /// Registers a custom route override matching [method] and [pathPattern].
  /// Later overrides take precedence over earlier ones (LIFO).
  void on(String method, Pattern pathPattern, MockRouteHandler handler, {bool once = false}) {
    _overrides.insert(
      0,
      _RouteOverride(
        method: method,
        pathPattern: pathPattern,
        exact: false,
        once: once,
        execute: (req) async => (await handler(req)).toResponseBody(),
      ),
    );
  }

  /// Registers an exact-path override (e.g. `'/api/v1/message/text'`).
  void onExact(String method, String path, MockRouteHandler handler, {bool once = false}) {
    _overrides.insert(
      0,
      _RouteOverride(
        method: method,
        pathPattern: path,
        exact: true,
        once: once,
        execute: (req) async => (await handler(req)).toResponseBody(),
      ),
    );
  }

  /// Injects an HTTP status code (e.g. 401, 402, 404, 500, 502, 504) for a route.
  /// Uses the real curated v2 error envelope when [body] is omitted.
  void injectStatus(
    String method,
    Pattern pathPattern,
    int statusCode, {
    Object? body,
    bool once = false,
  }) {
    on(
      method,
      pathPattern,
      (_) {
        if (body != null) {
          return MockResponse.json(body, statusCode: statusCode);
        }
        return _defaultErrorForStatus(statusCode);
      },
      once: once,
    );
  }

  /// Injects a raw [DioException] (e.g. [DioExceptionType.connectionError] or timeout).
  void injectError(
    String method,
    Pattern pathPattern,
    DioException Function(RequestOptions options) errorBuilder, {
    bool once = false,
  }) {
    _overrides.insert(
      0,
      _RouteOverride(
        method: method,
        pathPattern: pathPattern,
        exact: false,
        once: once,
        execute: (req) async => throw errorBuilder(req.options),
      ),
    );
  }

  /// Installs a deterministic [MockRequestGate] on [method] + [pathPattern] that
  /// pauses the HTTP response until `gate.release()` (or `releaseWith` / `releaseError`)
  /// is called. Ideal for testing socket-before-HTTP race conditions.
  MockRequestGate gate(String method, Pattern pathPattern, {bool once = true}) {
    final requestGate = MockRequestGate();
    _overrides.insert(
      0,
      _RouteOverride(
        method: method,
        pathPattern: pathPattern,
        exact: false,
        once: once,
        execute: (req) async {
          if (!requestGate._arrived.isCompleted) {
            requestGate._arrived.complete(req);
          }
          final resolution = await requestGate._release.future;
          if (resolution.errorBuilder != null) {
            throw resolution.errorBuilder!(req.options);
          }
          if (resolution.response != null) {
            return resolution.response!.toResponseBody();
          }
          return (await _routeDefault(req)).toResponseBody();
        },
      ),
    );
    return requestGate;
  }

  // ── HttpClientAdapter ────────────────────────────────────────────────────

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    final recorded = RecordedRequest(
      method: options.method.toUpperCase(),
      path: uri.path,
      uri: uri,
      queryParameters: Map<String, dynamic>.from(options.queryParameters),
      headers: Map<String, dynamic>.from(options.headers),
      data: options.data,
      timestamp: DateTime.now(),
      options: options,
    );
    requests.add(recorded);

    if (enforceAuth && !_isAuthenticated(recorded)) {
      return _fixtureToResponse(loadFixture('ping_401')).toResponseBody();
    }

    for (var i = 0; i < _overrides.length; i++) {
      final override = _overrides[i];
      if (override.matches(recorded.method, recorded.path)) {
        if (override.once) _overrides.removeAt(i);
        return override.execute(recorded);
      }
    }

    return (await _routeDefault(recorded)).toResponseBody();
  }

  @override
  void close({bool force = false}) {}

  // ── Auth validation (docs/AUTH.md PasswordQueryScheme) ───────────────────

  bool _isAuthenticated(RecordedRequest req) {
    final qp = req.uri.queryParameters;
    final candidate = qp['guid'] ?? qp['password'] ?? qp['token'] ?? _extractAuthHeaderPassword(req.headers);
    if (candidate == null) return false;
    return candidate.trim() == expectedPassword;
  }

  String? _extractAuthHeaderPassword(Map<String, dynamic> headers) {
    final raw = headers['authorization'] ?? headers['Authorization'];
    if (raw is! String || raw.isEmpty) return null;
    if (raw.startsWith('Bearer ')) return raw.substring(7);
    if (raw.startsWith('Basic ')) {
      try {
        final decoded = utf8.decode(base64Decode(raw.substring(6).trim()));
        final colon = decoded.indexOf(':');
        return colon == -1 ? decoded : decoded.substring(colon + 1);
      } catch (_) {
        return null;
      }
    }
    return raw;
  }

  // ── Default fixture router (/api/v1/* and /api/v2/*) ─────────────────────

  Future<MockResponse> _routeDefault(RecordedRequest req) async {
    final method = req.method;
    final path = req.path;

    // Server v1 & v2
    if (method == 'GET' && path == '/api/v1/server/info') {
      return _fixtureToResponse(loadFixture('server_info'));
    }
    if (method == 'GET' && path == '/api/v1/ping') {
      return _fixtureToResponse(loadFixture('ping_200'));
    }
    if (method == 'GET' && path == '/api/v2/server/subscription') {
      return _fixtureToResponse(loadFixture('server_subscription'));
    }
    if (method == 'GET' && path == '/api/v2/server/capabilities') {
      return _fixtureToResponse(loadFixture('server_capabilities'));
    }

    // Handles
    if (method == 'GET' && path == '/api/v1/handle/count') {
      final list = _handlesSource();
      return MockResponse.json({
        'status': 200,
        'message': 'Success',
        'data': {'total': list.length},
      });
    }
    if (method == 'POST' && path == '/api/v1/handle/query') {
      return _paginatedQueryResponse(req, _handlesSource());
    }

    // Chats
    if (method == 'GET' && path == '/api/v1/chat/count') {
      final list = _chatsSource();
      return MockResponse.json({
        'status': 200,
        'message': 'Success',
        'data': {
          'total': list.length,
          'breakdown': {'iMessage': list.length},
        },
      });
    }
    if (method == 'POST' && path == '/api/v1/chat/query') {
      return _paginatedQueryResponse(req, _chatsSource());
    }
    if (method == 'GET' && RegExp(r'^/api/v1/chat/[^/]+/message$').hasMatch(path)) {
      return _fixtureToResponse(loadFixture('chat_messages'));
    }
    if (method == 'GET' && RegExp(r'^/api/v1/chat/[^/]+/icon$').hasMatch(path)) {
      return _fixtureToResponse(loadErrorEnvelope('404_json'));
    }
    if ((method == 'POST' || method == 'DELETE') && RegExp(r'^/api/v1/chat/[^/]+/typing$').hasMatch(path)) {
      return _fixtureToResponse(loadFixture('chat_typing'));
    }
    if (method == 'POST' && RegExp(r'^/api/v1/chat/[^/]+/(read|unread)$').hasMatch(path)) {
      return MockResponse.json({'status': 200, 'message': 'Success'});
    }
    if (method == 'GET' && RegExp(r'^/api/v1/chat/[^/]+$').hasMatch(path)) {
      final encodedGuid = path.substring('/api/v1/chat/'.length);
      final chatGuid = Uri.decodeComponent(encodedGuid);
      final fixture = loadFixture('chat_one');
      final body = fixture['body'] as Map<String, dynamic>;
      final data = body['data'] as Map<String, dynamic>;
      data['guid'] = chatGuid;
      // The recorded chat_one fixture was captured without `?with=participants` so its
      // `participants` list is empty; populate it when the caller requests participants.
      final withParam = req.queryParameters['with']?.toString() ?? '';
      final currentParticipants = data['participants'] as List?;
      if (withParam.contains('participants') && (currentParticipants == null || currentParticipants.isEmpty)) {
        data['participants'] = [
          {
            'originalROWID': 4,
            'address': chatGuid.split(';').last,
            'service': 'iMessage',
            'uncanonicalizedId': null,
            'country': 'US',
          },
        ];
      }
      return _fixtureToResponse(fixture);
    }

    // Messages v1
    if (method == 'POST' && path == '/api/v1/message/query') {
      final body = req.jsonBody ?? const {};
      final dateField = body['dateField'] as String?;
      // In v2 IncrementalSyncManager, separate passes run for created (null),
      // updated, edited, and retracted. Return the dataset on the created pass
      // (or when a custom override handles it) and an empty page on secondary
      // change-date passes unless overridden.
      if (dateField != null && messagesDataset == null) {
        return MockResponse.json({
          'status': 200,
          'message': 'Success',
          'data': <dynamic>[],
          'metadata': {'offset': 0, 'limit': body['limit'] ?? 100, 'total': 0, 'count': 0},
        });
      }
      return _paginatedQueryResponse(req, _messagesSource());
    }
    if (method == 'POST' && path == '/api/v1/message/text') {
      final reqBody = req.jsonBody ?? const {};
      final sendMethod = reqBody['method'] as String?;
      final fixture = loadFixture(
        sendMethod == 'apple-script' ? 'message_text_applescript' : 'message_text_papi',
      );
      final data = (fixture['body'] as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      if (reqBody['message'] is String) {
        data['text'] = reqBody['message'];
        data['attributedBody'] = [
          {
            'string': reqBody['message'],
            'runs': [
              {
                'range': [0, (reqBody['message'] as String).length],
                'attributes': {'__kIMMessagePartAttributeName': 0},
              },
            ],
          },
        ];
      }
      if (reqBody['subject'] != null) data['subject'] = reqBody['subject'];
      if (reqBody['tempGuid'] != null) data['tempGuid'] = reqBody['tempGuid'];
      if (reqBody['chatGuid'] is String && data['chats'] is List && (data['chats'] as List).isNotEmpty) {
        ((data['chats'] as List).first as Map<String, dynamic>)['guid'] = reqBody['chatGuid'];
      }
      return _fixtureToResponse(fixture);
    }
    if (method == 'POST' && RegExp(r'^/api/v1/message/[^/]+/edit$').hasMatch(path)) {
      return _fixtureToResponse(loadFixture('message_edit'));
    }
    if (method == 'POST' && RegExp(r'^/api/v1/message/[^/]+/unsend$').hasMatch(path)) {
      return _fixtureToResponse(loadFixture('message_unsend'));
    }
    if (method == 'POST' && path == '/api/v1/message/react') {
      final reqBody = req.jsonBody ?? const {};
      final fixture = loadFixture('message_react');
      final data = (fixture['body'] as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      if (reqBody['selectedMessageGuid'] is String) {
        final part = reqBody['partIndex'] ?? 0;
        data['associatedMessageGuid'] = 'p:$part/${reqBody['selectedMessageGuid']}';
      }
      if (reqBody['reaction'] is String) {
        data['associatedMessageType'] = reqBody['reaction'];
      }
      if (reqBody['emoji'] is String) {
        data['associatedMessageEmoji'] = reqBody['emoji'];
      }
      return _fixtureToResponse(fixture);
    }
    if (method == 'POST' && path == '/api/v1/message/multipart') {
      final reqBody = req.jsonBody ?? const {};
      final fixture = loadFixture('message_multipart');
      final data = (fixture['body'] as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      if (reqBody['tempGuid'] != null) data['tempGuid'] = reqBody['tempGuid'];
      return _fixtureToResponse(fixture);
    }
    if (method == 'POST' && path == '/api/v1/message/attachment') {
      return _fixtureToResponse(loadFixture('message_attachment_200'));
    }

    // Messages v2 (Polls, App Messages, Send Later)
    if (method == 'GET' && RegExp(r'^/api/v2/message/poll/[^/]+$').hasMatch(path)) {
      return _fixtureToResponse(loadFixture('message_poll'));
    }
    if (method == 'POST' && RegExp(r'^/api/v2/message/poll/[^/]+/vote$').hasMatch(path)) {
      final reqBody = req.jsonBody ?? const {};
      final pollGuid = Uri.decodeComponent(path.split('/')[5]);
      final optionIds = ((reqBody['optionIds'] as List?) ?? const []).cast<String>();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      return MockResponse.json({
        'status': 200,
        'message': 'Vote sent!',
        'data': buildMessageEventMap(
          guid: 'VOTE-${nowMs.toRadixString(16)}',
          chatGuid: reqBody['chatGuid'] as String? ?? 'any;-;person@example.com',
          isFromMe: true,
          dateCreatedMs: nowMs,
          tempGuid: reqBody['tempGuid'] as String?,
          associatedMessageGuid: pollGuid,
          associatedMessageType: '4000',
          balloonBundleId: 'com.apple.messages.MSMessageExtensionBalloonPlugin:0000000000:com.apple.messages.Polls',
          appPayload: {
            'app_name': 'Polls',
            'url': PollPayload.encode({
              'version': 1,
              'item': {
                'votes': [
                  for (final id in optionIds) {'voteOptionIdentifier': id},
                ],
              },
            }),
          },
        ),
      });
    }
    if (method == 'GET' && RegExp(r'^/api/v2/message/app/[^/]+$').hasMatch(path)) {
      return _fixtureToResponse(loadFixture('message_app'));
    }
    if (method == 'GET' && path == '/api/v2/message/send-later') {
      return _fixtureToResponse(loadFixture('message_send_later'));
    }

    // Stickers v2
    if (method == 'GET' && path == '/api/v2/sticker') {
      return _fixtureToResponse(loadFixture('sticker_list'));
    }

    // Contacts v1
    if (method == 'GET' && path == '/api/v1/contact') {
      return _fixtureToResponse(loadFixture('contact_list'));
    }

    // Unknown route -> recorded 404 envelope
    return _fixtureToResponse(loadErrorEnvelope('404'));
  }

  List<Map<String, dynamic>> _handlesSource() {
    if (handlesDataset != null) {
      return handlesDataset!.map(_deepCopyMap).toList();
    }
    final raw = (loadFixture('handle_query')['body'] as Map<String, dynamic>)['data'] as List;
    return raw.map((e) => _deepCopyMap((e as Map).cast<String, dynamic>())).toList();
  }

  List<Map<String, dynamic>> _chatsSource() {
    if (chatsDataset != null) {
      return chatsDataset!.map(_deepCopyMap).toList();
    }
    final raw = (loadFixture('chat_query')['body'] as Map<String, dynamic>)['data'] as List;
    return raw.map((e) => _deepCopyMap((e as Map).cast<String, dynamic>())).toList();
  }

  List<Map<String, dynamic>> _messagesSource() {
    if (messagesDataset != null) {
      return messagesDataset!.map(_deepCopyMap).toList();
    }
    final raw = (loadFixture('message_query')['body'] as Map<String, dynamic>)['data'] as List;
    return raw.map((e) => _deepCopyMap((e as Map).cast<String, dynamic>())).toList();
  }

  MockResponse _paginatedQueryResponse(RecordedRequest req, List<Map<String, dynamic>> source) {
    final reqBody = req.jsonBody ?? const {};
    final offset = (reqBody['offset'] as num?)?.toInt() ?? 0;
    final limit = (reqBody['limit'] as num?)?.toInt() ?? 100;
    final page = offset >= source.length ? const <Map<String, dynamic>>[] : source.skip(offset).take(limit).toList();
    return MockResponse.json({
      'status': 200,
      'message': 'Success',
      'data': page,
      'metadata': {'total': source.length, 'offset': offset, 'limit': limit, 'count': page.length},
    });
  }

  MockResponse _fixtureToResponse(Map<String, dynamic> fixture) {
    final status = fixture['status'] as int;
    final bodyKind = fixture['bodyKind'] as String? ?? 'json';
    final rawHeaders = (fixture['headers'] as Map?)?.cast<String, dynamic>() ?? const {};
    final headers = <String, List<String>>{
      for (final entry in rawHeaders.entries) entry.key.toLowerCase(): [entry.value.toString()],
    };
    return MockResponse(
      statusCode: status,
      body: fixture['body'],
      bodyKind: bodyKind,
      headers: headers,
    );
  }

  MockResponse _defaultErrorForStatus(int statusCode) {
    switch (statusCode) {
      case 400:
        return _fixtureToResponse(loadErrorEnvelope('400'));
      case 401:
        return _fixtureToResponse(loadFixture('ping_401'));
      case 402:
        return _fixtureToResponse(loadErrorEnvelope('402'));
      case 404:
        return _fixtureToResponse(loadErrorEnvelope('404_json'));
      case 500:
        return _fixtureToResponse(loadErrorEnvelope('500'));
      case 502:
        return MockResponse.text('<html><body>502 Bad Gateway</body></html>', statusCode: 502);
      case 504:
        return _fixtureToResponse(loadFixture('message_attachment_504'));
      default:
        return MockResponse.json(
          {
            'status': statusCode,
            'message': 'Injected HTTP $statusCode',
            'error': {'type': 'Error', 'message': 'Injected HTTP $statusCode'},
          },
          statusCode: statusCode,
        );
    }
  }

  // ── v2 Socket.IO Event Builders & Emitters (docs/EVENTS.md) ──────────────

  /// Builds a realistic v2 full serialized message map matching
  /// `MessageAnnouncements.Kind.fullConfig` (`Sources/BBInterfaces/MessageAnnouncements.swift`).
  static Map<String, dynamic> buildMessageEventMap({
    required String guid,
    required String chatGuid,
    String? text,
    bool isFromMe = false,
    int? originalROWID,
    int? dateCreatedMs,
    int? dateDeliveredMs,
    int? dateReadMs,
    int? dateEditedMs,
    int? dateDeletedMs,
    int? datePlayedMs,
    int error = 0,
    int handleId = 4,
    String handleAddress = 'person@example.com',
    String? subject,
    String? tempGuid,
    String? associatedMessageGuid,
    String? associatedMessageType,
    String? associatedMessageEmoji,
    String? balloonBundleId,
    int? itemType,
    int? groupActionType,
    String? groupTitle,
    int? scheduleType,
    int? scheduleState,
    List<Map<String, dynamic>> attachments = const [],
    List<Map<String, dynamic>>? attributedBody,
    List<Map<String, dynamic>>? messageSummaryInfo,
    Map<String, dynamic>? appPayload,
    List<Map<String, dynamic>>? participants,
    String? chatDisplayName,
    int chatStyle = 45,
  }) {
    final created = dateCreatedMs ?? DateTime.now().millisecondsSinceEpoch;
    final resolvedParticipants = participants ??
        [
          {
            'originalROWID': handleId,
            'address': handleAddress,
            'service': 'iMessage',
            'uncanonicalizedId': null,
            'country': 'US',
          },
        ];

    return {
      'originalROWID': originalROWID ?? (created % 1000000),
      'guid': guid,
      'text': text,
      'attributedBody': attributedBody ??
          (text == null
              ? null
              : [
                  {
                    'string': text,
                    'runs': [
                      {
                        'range': [0, text.length],
                        'attributes': {'__kIMMessagePartAttributeName': 0},
                      },
                    ],
                  },
                ]),
      'handle': {
        'originalROWID': handleId,
        'address': handleAddress,
        'service': 'iMessage',
        'uncanonicalizedId': null,
        'country': 'US',
      },
      'handleId': handleId,
      'otherHandle': 0,
      'attachments': attachments,
      'subject': subject,
      'error': error,
      'dateCreated': created,
      'dateRead': dateReadMs,
      'dateDelivered': dateDeliveredMs,
      'isDelivered': dateDeliveredMs != null,
      'isFromMe': isFromMe,
      'hasDdResults': false,
      'isArchived': false,
      'itemType': itemType ?? 0,
      'groupTitle': groupTitle,
      'groupActionType': groupActionType ?? 0,
      'balloonBundleId': balloonBundleId,
      'associatedMessageGuid': associatedMessageGuid,
      'associatedMessageType': associatedMessageType,
      'associatedMessageEmoji': ?associatedMessageEmoji,
      'expressiveSendStyleId': null,
      'threadOriginatorGuid': null,
      'hasPayloadData': appPayload != null,
      'country': null,
      'isDelayed': false,
      'isAutoReply': false,
      'isSystemMessage': false,
      'isServiceMessage': false,
      'isForward': false,
      'threadOriginatorPart': null,
      'isCorrupt': false,
      'datePlayed': datePlayedMs,
      'cacheRoomnames': null,
      'isSpam': false,
      'isExpired': false,
      'timeExpressiveSendPlayed': null,
      'isAudioMessage': false,
      'wasDeliveredQuietly': false,
      'didNotifyRecipient': false,
      'messageSummaryInfo': messageSummaryInfo ?? const [],
      'payloadData': null,
      'appPayload': ?appPayload,
      'dateEdited': dateEditedMs,
      'dateRetracted': null,
      'dateDeleted': ?dateDeletedMs,
      'scheduleType': ?scheduleType,
      'scheduleState': ?scheduleState,
      'tempGuid': ?tempGuid,
      'chats': [
        {
          'originalROWID': 50,
          'guid': chatGuid,
          'style': chatStyle,
          'chatIdentifier': chatGuid.split(';').last,
          'isArchived': false,
          'displayName': chatDisplayName ?? '',
          'participants': resolvedParticipants,
          'isFiltered': false,
        },
      ],
    };
  }

  /// Builds an `appPayload` map for an iMessage Poll state message (`docs/POLLS.md`).
  static Map<String, dynamic> buildPollStateAppPayload(
    List<({String id, String text})> options, {
    String? sessionId,
  }) => {
    'app_name': 'Polls',
    'session_id': ?sessionId,
    'url': PollPayload.encode({
      'version': 1,
      'item': {
        'orderedPollOptions': [
          for (final o in options) {'optionIdentifier': o.id, 'text': o.text},
        ],
      },
    }),
  };

  /// Builds an `appPayload` map for an iMessage Poll vote message (`docs/POLLS.md`).
  static Map<String, dynamic> buildPollVoteAppPayload(Iterable<String> optionIds) => {
    'app_name': 'Polls',
    'url': PollPayload.encode({
      'version': 1,
      'item': {
        'votes': [
          for (final id in optionIds) {'voteOptionIdentifier': id},
        ],
      },
    }),
  };

  /// Emits any v2 socket event through [MessageHandlerSvc.handleEvent],
  /// matching the wiring in `SocketService.startSocket`.
  Future<void> emitSocketEvent(String eventName, Map<String, dynamic> data, {bool useQueue = false}) {
    return MessageHandlerSvc.handleEvent(eventName, data, 'DartSocket', useQueue: useQueue);
  }

  /// Emits a `new-message` socket event.
  Future<void> emitNewMessage(Map<String, dynamic> messageEventMap, {bool useQueue = false}) =>
      emitSocketEvent('new-message', messageEventMap, useQueue: useQueue);

  /// Emits an `updated-message` socket event.
  Future<void> emitUpdatedMessage(Map<String, dynamic> messageEventMap, {bool useQueue = false}) =>
      emitSocketEvent('updated-message', messageEventMap, useQueue: useQueue);

  /// Emits a `message-send-error` socket event.
  Future<void> emitMessageSendError(Map<String, dynamic> messageEventMap, {bool useQueue = false}) =>
      emitSocketEvent('message-send-error', messageEventMap, useQueue: useQueue);

  /// Emits a `typing-indicator` socket event (`{"guid": ..., "display": ...}`).
  Future<void> emitTypingIndicator({required String chatGuid, required bool display}) =>
      emitSocketEvent('typing-indicator', {'guid': chatGuid, 'display': display});

  /// Emits a `chat-read-status-changed` socket event (`ServerEvent.chatReadStatusChanged`).
  Future<void> emitChatReadStatusChanged({
    required String chatGuid,
    required bool read,
    int? lastReadMessageTimestamp,
  }) => emitSocketEvent('chat-read-status-changed', {
    'chatGuid': chatGuid,
    'read': read,
    'lastReadMessageTimestamp': lastReadMessageTimestamp,
  });

  /// Emits a `group-name-change` socket event carrying `chats: [...]`.
  Future<void> emitGroupNameChange({
    required String guid,
    required String chatGuid,
    required String newTitle,
    int? dateCreatedMs,
  }) => emitSocketEvent(
    'group-name-change',
    buildMessageEventMap(
      guid: guid,
      chatGuid: chatGuid,
      itemType: 2,
      groupTitle: newTitle,
      chatDisplayName: newTitle,
      chatStyle: 43,
      dateCreatedMs: dateCreatedMs,
    ),
  );

  static Map<String, dynamic> _deepCopyMap(Map<String, dynamic> map) =>
      jsonDecode(jsonEncode(map)) as Map<String, dynamic>;
}

/// In-process [GlobalIsolate] test double that executes isolate actions inline
/// against the test's in-memory Drift DB and [MockBlueBubblesServer] without
/// spawning background isolates, while leaving `isIsolate == false` so main-thread
/// UI reactivity in [IncomingMessageHandler] and [OutgoingMessageHandler] runs normally.
class InProcessGlobalIsolate extends GlobalIsolate {
  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    final action = IsolateActons.actions[type];
    if (action == null) {
      throw StateError('No isolate action registered for $type');
    }
    final result = await action(input);
    return result as T;
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {
    final action = IsolateActons.actions[type];
    if (action != null) {
      unawaited(action(input));
    }
  }

  @override
  void close() {}

  @override
  void stop({bool clearEventListeners = false, bool closeOutputStream = false}) {}
}
