import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/helpers/types/helpers/message_helper.dart';
import 'package:bluebubbles/helpers/ui/html_runs.dart';
import 'package:bluebubbles/helpers/ui/message_effect_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MessageEffectHelpers', () {
    final balloonsStyle = effectMap['balloons']!;
    final confettiStyle = effectMap['confetti']!;
    final slamStyle = effectMap['slam']!;

    test('effectNameOf and effectOf resolve known screen and bubble styles', () {
      expect(effectNameOf(Message(guid: 'm0')), isNull);
      expect(effectOf(Message(guid: 'm0')), MessageEffect.none);

      final balloons = Message(guid: 'm1', expressiveSendStyleId: balloonsStyle);
      expect(effectNameOf(balloons), 'balloons');
      expect(effectOf(balloons), MessageEffect.balloons);

      final slam = Message(guid: 'm2', expressiveSendStyleId: slamStyle);
      expect(effectOf(slam), MessageEffect.slam);
    });

    test('pendingScreenEffectMessage picks newest unplayed recent screen effect and ignores Send Later & bubble effects', () {
      final now = DateTime.now();
      final oldScreen = Message(
        guid: 'old-screen',
        expressiveSendStyleId: balloonsStyle,
        dateCreated: now.subtract(const Duration(hours: 100)),
      );
      final recentBubble = Message(
        guid: 'bubble',
        expressiveSendStyleId: slamStyle,
        dateCreated: now.subtract(const Duration(minutes: 1)),
      );
      final sendLaterScreen = Message(
        guid: 'scheduled',
        expressiveSendStyleId: confettiStyle,
        dateCreated: now.add(const Duration(hours: 2)),
        scheduleType: Message.sendLaterType,
        scheduleState: 1,
      );
      final recentScreen = Message(
        guid: 'recent-screen',
        expressiveSendStyleId: confettiStyle,
        dateCreated: now.subtract(const Duration(minutes: 5)),
      );

      expect(
        pendingScreenEffectMessage([oldScreen, recentBubble, sendLaterScreen, recentScreen])?.guid,
        'recent-screen',
      );

      // Once newest screen effect is played, older unplayed ones do not replay
      recentScreen.hasEffectPlayed = true;
      final olderUnplayed = Message(
        guid: 'older-unplayed',
        expressiveSendStyleId: balloonsStyle,
        dateCreated: now.subtract(const Duration(minutes: 10)),
      );
      expect(pendingScreenEffectMessage([olderUnplayed, recentScreen]), isNull);

      // Stale newest screen effect returns null without mutating hasEffectPlayed
      expect(pendingScreenEffectMessage([oldScreen]), isNull);
      expect(oldScreen.hasEffectPlayed, isFalse);
    });

    test('isEffectRecent uses later of dateCreated and dateDelivered', () {
      final msg = Message(
        guid: 'skewed',
        dateCreated: DateTime.now().subtract(const Duration(days: 5)),
        dateDelivered: DateTime.now().subtract(const Duration(minutes: 10)),
      );
      expect(isEffectRecent(msg), isTrue);
    });
  });

  group('MessageHelper', () {
    test('normalizedAssociatedMessages deduplicates tapbacks while keeping non-tapback associated messages', () {
      final messages = [
        Message(guid: 't1', associatedMessageType: 'love'),
        Message(guid: 't1', associatedMessageType: 'love'),
        Message(guid: 'other-1', associatedMessageType: '2'),
        Message(guid: 'other-1', associatedMessageType: '2'),
      ];
      final normalized = MessageHelper.normalizedAssociatedMessages(messages);
      expect(normalized.where((m) => m.guid == 't1').length, 1);
      expect(normalized.where((m) => m.guid == 'other-1').length, 2);
    });

    test('shouldShowBigEmoji allows 1-3 emojis only and rejects text or 4+ emojis', () {
      expect(MessageHelper.shouldShowBigEmoji('🔥'), isTrue);
      expect(MessageHelper.shouldShowBigEmoji('🔥🎉🚀'), isTrue);
      expect(MessageHelper.shouldShowBigEmoji('🔥🎉🚀😀'), isFalse);
      expect(MessageHelper.shouldShowBigEmoji('hello 🔥'), isFalse);
      expect(MessageHelper.shouldShowBigEmoji(''), isFalse);
    });
  });

  group('htmlRuns', () {
    test('extracts bold, italic, underline, strikethrough runs from CF_HTML fragments and CSS overrides', () {
      const html = '''
Version:0.9
<!--StartFragment-->
<b style="font-weight:normal">plain <strong>two words</strong> <span style="font-style:italic;text-decoration:underline line-through">fancy</span></b>
<!--EndFragment-->
''';
      const plain = 'plain two words fancy';
      final runs = htmlRuns(html, plain);
      expect(runs.length, 2);

      // "two words" is one bold run including internal space
      expect(plain.substring(runs[0].range[0], runs[0].range[0] + runs[0].range[1]), 'two words');
      expect(runs[0].attributes?.isBold, isTrue);
      expect(runs[0].attributes?.isItalic, isFalse);

      // "fancy" has italic + underline + strikethrough, not bold
      expect(plain.substring(runs[1].range[0], runs[1].range[0] + runs[1].range[1]), 'fancy');
      expect(runs[1].attributes?.isBold, isFalse);
      expect(runs[1].attributes?.isItalic, isTrue);
      expect(runs[1].attributes?.isUnderlined, isTrue);
      expect(runs[1].attributes?.isStrikethrough, isTrue);
    });

    test('returns empty runs for unstyled HTML and skips script/style tags', () {
      expect(htmlRuns('<p>just text<script><b>ignored</b></script></p>', 'just text'), isEmpty);
    });
  });
}
