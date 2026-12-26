import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/helpers/ui/message_run_spans.dart';
import 'package:bluebubbles/models/text_entity_match.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // flutter test runs on a desktop, where tapping a mention does nothing
  test('on desktop a link is clickable but a mention is not', () {
    final spans = buildMessageRunSpans(
      text: 'Sam see x.com',
      runs: [
        Run(range: const [0, 3], attributes: Attributes(mention: 'sam@example.com')),
      ],
      entities: [TextEntityMatch('link', 8, 13, null)],
      style: const TextStyle(),
      onTap: (_, _) {},
    ).cast<TextSpan>();

    final mention = spans.firstWhere((s) => s.text == 'Sam');
    final link = spans.firstWhere((s) => s.text == 'x.com');
    expect(mention.recognizer, isNull);
    expect(mention.style!.fontWeight, FontWeight.bold);
    expect(link.recognizer, isNotNull);
  });
}
