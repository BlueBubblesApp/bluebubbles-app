import 'dart:async';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/sync/send_later_reconciler.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

final _due = DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch + 86400000);

Map<String, dynamic> _pending({DateTime? date}) => {
  'guid': 'TEST-GUID-1',
  'text': 'hello',
  'isFromMe': true,
  'handleId': 0,
  'dateCreated': (date ?? _due).millisecondsSinceEpoch,
  'scheduleType': 2,
  'scheduleState': 2,
};

Response _response(int status, Object? data) => Response(
  requestOptions: RequestOptions(path: '/'),
  statusCode: status,
  data: data,
);

/// How a request fails when the server answered with an error status.
Future<Response> _refused(int status, [Object? data]) => Future.error(
  _response(
    status,
    data ??
        {
          'status': status,
          'message': 'Nope',
          'error': {'type': 'Test Error', 'message': 'Nope'},
        },
  ),
);

Future<IncomingPayload?> _lookUp(Future<Response> Function(String) fetch) =>
    SendLaterReconciler.lookUp(Message.fromMap(_pending()), Chat(guid: 'TEST-CHAT'), fetch: fetch);

void main() {
  setUpAll(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
  });

  test('404: the message was canceled', () async {
    final update = await _lookUp((_) => _refused(404));
    expect(update!.message.guid, 'TEST-GUID-1');
    expect(update.message.dateDeleted, isNotNull);
    expect(Message.fromMap(_pending()).scheduleUpdateFrom(update.message), ScheduleUpdate.apply);
  });

  test('a 404 that is not from the server says nothing', () async {
    expect(await _lookUp((_) => _refused(404, '<html>tunnel not found</html>')), isNull);
  });

  test('a network error, a timeout and any other status leave it alone', () async {
    final options = RequestOptions(path: '/');
    expect(
      await _lookUp((_) => Future.error(DioException.connectionError(requestOptions: options, reason: 'x'))),
      isNull,
    );
    expect(
      await _lookUp((_) => Future.error(DioException.receiveTimeout(timeout: Duration.zero, requestOptions: options))),
      isNull,
    );
    expect(await _lookUp((_) => Future.error(TimeoutException('x'))), isNull);
    for (final status in [400, 401, 402, 500, 502]) {
      expect(await _lookUp((_) => _refused(status)), isNull, reason: 'status $status');
    }
    expect(await _lookUp((_) async => _response(200, null)), isNull);
  });

  test('found without schedule fields: it was sent', () async {
    final sentAt = _due.subtract(const Duration(days: 1));
    final data = _pending(date: sentAt)
      ..remove('scheduleType')
      ..remove('scheduleState');
    final update = await _lookUp((_) async => _response(200, {'data': data}));
    expect(update!.message.isSendLater, isFalse);
    expect(update.message.dateCreated, sentAt);
  });

  test('found moved: applies the new time', () async {
    final moved = _due.subtract(const Duration(hours: 2));
    final update = await _lookUp((_) async => _response(200, {'data': _pending(date: moved)}));
    expect(update!.message.dateCreated, moved);
    expect(update.message.isPendingSendLater, isTrue);
  });

  test('found unchanged: nothing to do', () async {
    expect(await _lookUp((_) async => _response(200, {'data': _pending()})), isNull);
  });
}
