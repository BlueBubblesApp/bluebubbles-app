# settings/pages/misc/ — Miscellaneous Settings Panels

## Files

| File | Purpose |
|------|---------|
| `about_panel.dart` | App version, credits, links to GitHub and privacy policy |
| `logging_panel.dart` | View and export saved log files |
| `live_logging_panel.dart` | Real-time scrolling log output (debug mode) |
| `misc_panel.dart` | Miscellaneous tweaks: haptics, URL handling, Smart Reply, send-on-enter |
| `soft_deleted_chats_panel.dart` | View/restore chats that were soft-deleted locally |
| `troubleshoot_panel.dart` | Diagnostics: reset DB, clear cache, resync, force notification reregister |
| `cache_tuning_panel.dart` | `CacheService` tuning: automatic purge levels, per-cache opt-out, purge now, live memory + last purge report |
| `transcript_dynamics_tuning_panel.dart` | TEMPORARY: live sliders for the conversation list's scroll give (`TranscriptDynamicsTuning`); values aren't saved. Delete once the values are folded into `TranscriptDynamics` |

## Related
- Logger: `lib/utils/logger/logger.dart`
- Settings router: `../CLAUDE.md`
