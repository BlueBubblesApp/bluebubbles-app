import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';
import 'package:bluebubbles/helpers/types/constants.dart' show PayloadType;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('JsonConverters defensive codecs', () {
    test('epochMillisToDateTime and dateTimeToEpochMillis handle null and values', () {
      expect(epochMillisToDateTime(null), isNull);
      expect(dateTimeToEpochMillis(null), isNull);
      final dt = DateTime.fromMillisecondsSinceEpoch(1700000123456);
      expect(epochMillisToDateTime(dateTimeToEpochMillis(dt)), dt);
    });

    test('encode/decodeStringList handles valid lists, mixed types, and malformed JSON', () {
      final encoded = encodeStringList(['a', 'b']);
      expect(decodeStringList(encoded), ['a', 'b']);
      expect(decodeStringList('["x", 42, null, "y"]'), ['x', 'y']);
      expect(decodeStringList('{"not":"a list"}'), isEmpty);
      expect(decodeStringList('not-json'), isEmpty);
      expect(decodeStringList(null), isEmpty);
    });

    test('encode/decodeJsonMap handles maps, nulls, and non-map JSON', () {
      expect(encodeJsonMap(null), isNull);
      final encoded = encodeJsonMap({'k': 'v', 'n': 3});
      expect(decodeJsonMap(encoded), {'k': 'v', 'n': 3});
      expect(decodeJsonMap('[1,2,3]'), isNull);
      expect(decodeJsonMap('{broken'), isNull);
    });

    test('encode/decodeAttributedBodies & MessageSummaryInfos tolerate malformed entries', () {
      expect(encodeAttributedBodies(const []), isNull);
      final bodies = [AttributedBody(string: 'hello', runs: const [])];
      expect(decodeAttributedBodies(encodeAttributedBodies(bodies)).first.string, 'hello');
      expect(decodeAttributedBodies('invalid'), isEmpty);

      expect(encodeMessageSummaryInfos(const []), isNull);
      final infos = [
        MessageSummaryInfo(retractedParts: [0], editedContent: {}, originalTextRange: {}, editedParts: [0]),
      ];
      expect(decodeMessageSummaryInfos(encodeMessageSummaryInfos(infos)).first.retractedParts, [0]);
      expect(decodeMessageSummaryInfos('not-json'), isEmpty);
    });

    test('encode/decodePayloadData and ContactPhone/ContactEmail round-trip cleanly', () {
      expect(encodePayloadData(null), isNull);
      final pd = PayloadData(
        type: PayloadType.app,
        appData: [iMessageAppData(appName: 'GamePigeon', url: 'https://example.com')],
      );
      final decodedPd = decodePayloadData(encodePayloadData(pd));
      expect(decodedPd?.appData?.first.appName, 'GamePigeon');
      expect(decodePayloadData('invalid'), isNull);

      final phones = [const ContactPhone(number: '+15551234567', label: 'mobile')];
      expect(decodeContactPhones(encodeContactPhones(phones)).first.number, '+15551234567');
      expect(decodeContactPhones('{"bad":true}'), isEmpty);

      final emails = [const ContactEmail(address: 'a@b.com', label: 'work')];
      expect(decodeContactEmails(encodeContactEmails(emails)).first.address, 'a@b.com');
      expect(decodeContactEmails('{bad'), isEmpty);
    });
  });
}
