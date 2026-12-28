import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_part_content.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _payload() => {'type': 0, 'urlData': <dynamic>[]};

Map<String, dynamic> _urlPayload() => {
      'type': 0,
      'urlData': [
        {
          'title': 'Example',
          'URL': {'NS.relative': 'https://example.com'},
          'originalURL': {'NS.relative': 'https://example.com'},
        },
      ],
    };

Message _message({String guid = 'payload-flag-test', Map<String, dynamic>? payload, bool hasPayloadData = false}) {
  final map = <String, dynamic>{
    'guid': guid,
    'text': 'hello',
    if (hasPayloadData) 'hasPayloadData': true,
  };
  if (payload != null) map['payloadData'] = payload;
  return Message.fromMap(map);
}

void main() {
  test('accepts the server hasPayloadData flag', () {
    final message = _message(hasPayloadData: true);
    expect(message.payloadData, isNull);
    expect(message.hasApplePayloadData, isTrue);
  });

  test('payloadData marks hasApplePayloadData', () {
    final message = _message(payload: _payload());
    expect(message.payloadData, isNotNull);
    expect(message.hasApplePayloadData, isTrue);
  });

  test('Message.merge updates hasApplePayloadData when payloadData is filled in', () {
    final stored = _message();
    final incoming = _message(payload: _payload());

    final merged = Message.merge(stored, incoming);

    expect(merged.payloadData, isNotNull);
    expect(merged.hasApplePayloadData, isTrue);
  });

  test('Message.mergeOnto updates hasApplePayloadData when payloadData comes from the stored copy', () {
    final incoming = _message();
    final stored = _message(payload: _payload());

    final merged = Message.mergeOnto(incoming, stored);

    expect(merged.payloadData, isNotNull);
    expect(merged.hasApplePayloadData, isTrue);
  });

  test('takeOmittableFieldsFrom carries the payload flag with the payload', () {
    final stored = _message();
    final incoming = _message(payload: _payload());

    stored.takeOmittableFieldsFrom(incoming);

    expect(stored.payloadData, isNotNull);
    expect(stored.hasApplePayloadData, isTrue);
  });

  test('payload text + URL embeds the payload preview in the text bubble', () {
    final message = Message.fromMap({
      'guid': 'payload-text-url-test',
      'text': 'Check https://example.com',
      'payloadData': _urlPayload(),
    });
    final part = MessagePart(part: 0, text: 'Check https://example.com');

    expect(MessagePartContent.payloadUrlDataOf(message), isNotNull);
    expect(MessagePartContent.embedsPayloadTextPreview(message, part), isTrue);
  });

  test('payload bare URL stays a standalone card', () {
    final message = Message.fromMap({
      'guid': 'payload-bare-url-test',
      'text': 'https://example.com',
      'payloadData': _urlPayload(),
    });
    final part = MessagePart(part: 0, text: 'https://example.com');

    expect(part.isBareUrl, isTrue);
    expect(MessagePartContent.embedsPayloadTextPreview(message, part), isFalse);
  });
}
