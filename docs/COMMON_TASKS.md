# Common Development Tasks

Step-by-step recipes for the most frequent changes in this codebase. Each recipe lists the files to touch in order.

---

## 1. Add a New App Setting

**Files to touch (in order):**

1. **`lib/database/global/settings.dart`** — Add the field as an `Rx*` observable:
   ```dart
   final RxBool myNewSetting = false.obs;
   ```
   Also add it to `fromMap()` (deserialize) and `toMap()` (serialize).

2. **`lib/app/layouts/settings/pages/<category>/`** — Add a tile in the appropriate page using widgets from `lib/app/layouts/settings/widgets/tiles/`. For a boolean toggle:
   ```dart
   SettingsTile(
     title: "My New Setting",
     subtitle: "Description of what it does",
     onTap: () {
       SettingsSvc.settings.myNewSetting.toggle();
       saveSettings();
     },
     trailing: Obx(() => Switch(
       value: SettingsSvc.settings.myNewSetting.value,
       onChanged: (val) {
         SettingsSvc.settings.myNewSetting.value = val;
         saveSettings();
       },
     )),
   )
   ```

3. **Access anywhere** via `SettingsSvc.settings.myNewSetting.value`.

---

## 2. Add a New Persistence Query or Backend Pipeline

### Standard DB Read/Write (Preferred — Async Repositories)
For ordinary CRUD or queries, add a method to the repository contract instead of creating a new `GlobalIsolate` action:

1. **`lib/database/repositories/interfaces/<resource>_repository.dart`** — Add the async method returning plain Dart domain entities (`lib/database/entities/`).
2. **`lib/database/repositories/drift/drift_<resource>_repository.dart`** — Implement using Drift (`_db`) + mappers.
3. **`lib/database/repositories/objectbox/objectbox_<resource>_repository.dart`** — Implement the legacy ObjectBox adapter equivalent (offloading heavy reads via `runObxReadOffMain`).
4. **Call from the service layer** via the repository shorthand (`ChatRepo`, `MessageRepo`, `AttachmentRepo`, `HandleRepo`, `ContactRepo`, `CustomGroupRepo`, `ThemeRepo`, `FcmRepo`, `StatsRepo`). Wrap multi-repository writes in `Database.runInTransaction(() async { ... })`.

### Heavy Multi-Step Pipeline (GlobalIsolate / TaskRunner)
Use `GlobalIsolate` only for stateful multi-step orchestration (sync, contact matching, outgoing HTTP sends, image/EXIF processing, storage analysis):

1. **`lib/services/backend/actions/<resource>_actions.dart`** — Add the static method using repositories (`ChatRepo`, `MessageRepo`, etc.) and calling `TaskRunnerSvc.yieldIfNeeded()` inside tight loops.
2. **`lib/services/isolates/global_isolate_types.dart`** — Add to `IsolateRequestType` enum.
3. **`lib/services/isolates/isolate_actions.dart`** — Register in `IsolateActons.actions`.
4. **`lib/services/backend/interfaces/<resource>_interface.dart`** — Check `isIsolate` before dispatching to `GetIt.I<GlobalIsolate>().send(...)` (executes inline on Web via `global_isolate_web.dart`).

---

## 3. Add a New Socket Event Handler

**Files to touch (in order):**

1. **`lib/services/network/socket_service.dart`** — Find the `_handleSocketEvent` method (or equivalent dispatch). Add a case for the new event type string.

2. **Handler logic** — Either inline in the socket handler or delegate to a service method. If it triggers a DB write, call via an interface:
   ```dart
   case 'my-new-event':
     final chat = await ChatInterface.saveChat(guid: data['chatGuid'], ...);
     if (chat != null) ChatsSvc.updateChat(chat);
     break;
   ```

3. **If the event requires UI notification** — Emit via `EventDispatcherSvc`:
   ```dart
   EventDispatcherSvc.emit("my-new-event", data);
   ```

4. **Widget subscription** (if needed) — In `initState`:
   ```dart
   _sub = EventDispatcherSvc.stream.listen((e) {
     if (e.item1 == "my-new-event") setState(() { ... });
   });
   ```
   Cancel in `dispose`.

---

## 4. Add a New Chat or Message State Field

**Files to touch (in order):**

1. **`lib/database/entities/chat_entity.dart`** (or `message_entity.dart`) — Add the field to the plain Dart entity (`fromMap`, `toMap`, `copyWith`). Add the corresponding column in `lib/database/drift/tables/` + bump `AppDatabase.schemaVersion` + add an `onUpgrade` step in `app_database.dart` + update mappers in `lib/database/repositories/mappers/`. Run `dart run build_runner build --delete-conflicting-outputs`.

2. **`lib/app/state/chat_state.dart`** (or `message_state.dart`) — Add the `Rx*` field, initialize it in the constructor, and add an `updateXxxInternal()` method.

3. **`lib/services/ui/chat/chats_service.dart`** (or `messages_service.dart`) — Add the service method that persists via `ChatRepo` / `MessageRepo` and then calls `updateXxxInternal()`:
   ```dart
   Future<void> setMyField(Chat chat, bool value) async {
     chat.myField = value;
     await ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.myField});
     getChatState(chat.guid)?.updateMyFieldInternal(value);
   }
   ```

4. **UI widget** — Wrap the reading widget in `Obx()`:
   ```dart
   Obx(() => Text(chatState.myField.value.toString()))
   ```

---

## 5. Add a New Message Renderer / Attachment Type

**Files to touch (in order):**

1. **`lib/app/layouts/conversation_view/widgets/message/attachment/`** or **`interactive/`** — Create a new small widget file for the renderer. Follow the single-responsibility rule; keep it under ~300 lines.

2. **`lib/app/layouts/conversation_view/widgets/message/misc/message_part_content.dart`** — If this is a new message part type, add dispatch logic in the part router to render your new widget.

3. **`lib/app/layouts/conversation_view/widgets/message/attachment/attachment_holder.dart`** (or equivalent attachment dispatcher) — Add a case to route to the new renderer based on MIME type or attachment type.

4. **Test** by running the app on the target platform and sending/receiving the new attachment type.

---

## 6. Add a New Screen / Page

Full component/theming reference: `docs/CUSTOM_COMPONENTS.md`.

**Files to touch (in order):**

1. **Create the page widget** in the appropriate `lib/app/layouts/<area>/pages/` directory.

2. **Build it on `BBScaffold` + `BBAppBar`, not raw `Scaffold`/`AppBar`.** This gets you, for
   free, correct behavior you would otherwise have to hand-roll per screen:
   ```dart
   @override
   Widget build(BuildContext context) {
     return BBScaffold(
       appBar: BBAppBar(titleText: 'My New Page'),
       body: YourContent(),
     );
   }
   ```
   - `BBScaffold` wraps the result in `BBAnnotatedRegion`, so status bar / nav bar styling
     (`context.systemUiOverlayStyle()`) is applied automatically — don't add your own
     `AnnotatedRegion`.
   - `BBScaffold` handles desktop window-effect transparency (Mica/Acrylic) and SafeArea
     placement (applied to `body`, not the `Scaffold` itself, so backgrounds still fill
     edge-to-edge). Only override `safeAreaTop`/`safeAreaBottom`/etc. if the default logic in
     `lib/app/wrappers/bb_scaffold.dart` doesn't fit your layout.
   - `BBAppBar` bakes in the app's `elevation: 0`, `toolbarHeight` (80 desktop / 50 mobile),
     `centerTitle` (iOS-only), and header background color conventions — use `titleText` for
     a plain string title, or `title` for a custom widget.

3. **If it needs a dialog, use the skin-aware helpers from `dialog_helpers.dart`** —
   `showBBDialog()`, `showAreYouSure()`, `showBBListSelector()`, or `BBProgressDialog` — rather
   than building `AlertDialog`/`CupertinoAlertDialog` directly. They already branch on skin.

4. **If it renders chips/tags**, use `BBChip` (`lib/app/components/bb_chip.dart`) instead of a
   raw `RawChip`/`Chip`.

5. **If the page's layout (not just colors) needs to differ per skin**, wrap the
   skin-divergent part in `ThemeSwitcher`:
   ```dart
   ThemeSwitcher(
     iOSSkin: CupertinoMyPage(parentController: controller),
     materialSkin: MaterialMyPage(parentController: controller),
   )
   ```
   Don't reach for `ThemeSwitcher` just to change colors — that should come from theme data
   instead (see next point).

6. **Never hardcode colors.** Pull everything from theme state:
   - `context.theme.colorScheme.*` / `context.theme.textTheme.*` for general color/type.
   - `context.headerColor` / `context.tileColor` for section headers vs. tile backgrounds
     (these already account for Material-dark-mode inversion and desktop window-effect
     translucency).
   - `context.theme.colorScheme.bubble(context, isIMessage)` / `.onBubble(...)` for any
     message-bubble-adjacent coloring — never `colorScheme.primary`/`secondary` directly.
   - `ThemeSvc.inDarkMode(context)` for light/dark branching — not
     `MediaQuery.platformBrightnessOf`, which ignores the user's in-app theme mode override.
   - `context.iOS` / `context.material` / `context.samsung` for skin-only boolean checks.

7. **Register navigation** — Add a route or use `NavigationSvc.push(context, MyNewPage())`
   from the calling widget.

8. **If it needs a controller** — Create a `StatefulController` subclass, use
   `CustomStateful<MyController>` + `CustomState<MyPage, MyController, MyController>` as base
   classes.

9. **If it has settings** — Follow recipe #1 for any new preference fields.

---

## 7. Add a New Keyboard Shortcut (Desktop)

**Files to touch (in order):**

1. **`lib/services/backend_ui_interop/intents.dart`** — Add an `Intent` subclass and an `Action` subclass that performs the operation.

2. **Register the binding** — In the widget that should handle the shortcut, add to the `Shortcuts` widget map:
   ```dart
   LogicalKeySet(LogicalKeyboardKey.keyN): const MyNewIntent(),
   ```
   And add the action to the `Actions` widget map:
   ```dart
   MyNewIntent: MyNewAction(context),
   ```

---

## 8. Run Lint / Code Generation

```bash
# Auto-fix common lint issues
bash scripts/dart-fix-common-issues.sh

# Regenerate Drift schema after editing tables or app_database.dart
dart run build_runner build --delete-conflicting-outputs
```
