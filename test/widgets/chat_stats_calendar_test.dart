import 'package:bluebubbles/app/layouts/conversation_details/pages/chat_stats/chat_stats_controller.dart';
import 'package:bluebubbles/app/layouts/conversation_details/pages/chat_stats/tabs/chat_stats_activity_tab.dart';
import 'package:bluebubbles/app/layouts/conversation_details/pages/chat_stats/widgets/heatmap_grid.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_computer.dart';
import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';

/// Noon on [count] days in a row. A year of them has every clock change of the local time zone in it, so these tests
/// can only fail where there is one. Run them with e.g. `TZ=America/New_York` on a machine that is set to UTC.
List<DateTime> _days(DateTime first, int count) => [
  for (var i = 0; i < count; i++) DateTime(first.year, first.month, first.day + i, 12),
];

/// One to five messages a day, so that a day in the wrong week shows a different number.
int _messageCount(int day) => day % 5 + 1;

void main() {
  setUpAll(() {
    GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
  });

  for (final first in [DateTime(2026, 1, 1), DateTime(2026, 7, 1)]) {
    testWidgets('the calendar shows a year from ${DateFormat.yMMMd().format(first)} day by day', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final days = _days(first, 365);
      final millis = [
        for (final (i, day) in days.indexed)
          for (var m = 0; m < _messageCount(i); m++) day.millisecondsSinceEpoch + m,
      ];
      // Style 43 is a group; a chat with one person would need the contact to be resolved
      final controller = ChatStatsController(Chat(guid: 'chat', style: 43));
      controller.stats.value = ChatStats(
        activity: computeActivity(byParticipant: {kMeParticipantId: millis}),
        sourceMessageCount: millis.length,
        sourceLatestMillis: millis.last,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ChatStatsActivityTab(controller: controller)),
        ),
      );

      final calendar = tester.widget<HeatmapGrid>(find.byWidgetPredicate((w) => w is HeatmapGrid && w.scrollToEnd));
      final shown = <String>[], expected = <String>[];
      for (final (i, day) in days.indexed) {
        final row = day.weekday - 1;
        final col = (first.weekday - 1 + i) ~/ 7;
        shown.add(calendar.cellLabel!(row, col, calendar.values[row][col]));
        final count = _messageCount(i);
        expected.add('${DateFormat.MMMd().format(day)} · $count message${count == 1 ? '' : 's'}');
      }
      expect(shown, expected);
    });
  }

  test('a message a day is an average of one, in every week of the year', () {
    for (final first in _days(DateTime(2026, 1, 1), 365)) {
      final overview = computeOverview(
        byParticipant: {
          kMeParticipantId: [for (final day in _days(first, 7)) day.millisecondsSinceEpoch],
        },
        attachments: 0,
        unattributedCount: 0,
      );
      expect(overview.averagePerDay, 1, reason: 'week from $first');
    }
  });
}
