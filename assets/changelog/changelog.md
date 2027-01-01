# What's new?

Below are the last few BlueBubbles App release changelogs

## v2.2.0

This update brings polls, text effects, hover actions on Desktop, better bubbles on Android, and lots of fixes. The last few hotfixes were Desktop only, so this also brings their fixes to Android.

### New Features

#### Android & Desktop

- **View Polls** - Polls now show in conversations with their choices and votes
- **View Text Effects & Formatting** - Bold, italic, underline, strikethrough, and animated text effects now show in messages
- **New Look for Photo Groups** - Groups of photos and videos can show as a collage, stack, or grid, with a page to see them all (@DeveloperBlue)

#### Android Only

- **Update Contacts from Chats** - When someone shares their name and photo, a banner in the chat lets you add them to contacts or update their photo. Requires the Private API and macOS 11+
- **Update the App from Settings** - Get notified about new versions and install them from the app, with a choice of Stable or Beta updates. Not for Play Store installs

#### Desktop Only

- **Hover Actions** - Hover over a message for quick tapbacks, Reply, Copy, Save, Forward and more. The order can be changed in settings

#### Requires BlueBubbles Server v2

- **Create & Vote in Polls** - Also add choices to existing polls (macOS 26+)
- **Send Text Effects & Formatting** - Use bold, italic, underline, strikethrough, and animated effects in your messages (macOS 15+)
- **React with Any Emoji** - Also set any emoji as the quick tapback, or add them to notification buttons on Desktop (macOS 15+)
- **Send Stickers** - Drag stickers from the Mac's library onto a message, or use them as tapbacks (macOS 15+). Requires Pro
- **See Stickers Where They Were Placed** - Stickers on messages now show where the sender put them
- **Create & Send Genmoji** - Requires Pro, and Apple Intelligence on the Mac
- [Android] **Play GamePigeon Games** - Uses the OpenPigeon app. Requires Pro
- **Start FaceTime Calls** - Call someone from chat details
- **See Scheduled Messages** - Messages scheduled with Apple's Send Later show as scheduled until they're sent (macOS 15+)
- **More Reliable Large Attachments** - Attachments over 20 MB are uploaded in chunks, so they're less likely to fail
- **Catch Up After Being Offline** - Edits, unsends, and read receipts from while the app was offline are now synced
- **Smarter Notification Clearing** - Reading a chat on another device no longer clears notifications for newer messages
- **Cleaner Contact Sync** - Contacts renamed or deleted on an Android device are updated on the server, instead of leaving old copies behind

### Improvements

#### Android & Desktop

- Pin, unpin, and reorder chats by dragging them in the chat list, instead of from a settings page. Pins also use the same grid on every skin
- Conversations look closer to Apple's Messages, with redesigned reply lines and spacing
- Send effects from the last 3 days play automatically when opening a chat, and older ones no longer do
- Classic tapbacks (love, like, laugh, etc.) now use Apple-style icons instead of emoji on the Material and Samsung skins
- Reactions are now called tapbacks throughout the app
- Long press or right click a message, then select part of its text to copy or share just that part (iOS skin only)
- Smoother scrolling and faster loading in conversations
- A slow attachment upload no longer holds up messages in other chats
- Attachments that take more than a few seconds to send show a progress bar under the message (iOS skin only)
- The send animation is smoother and closer to Apple's Messages
- New chats match the recipient's service (iMessage or SMS)
- Emoji and mention suggestions show up without a delay
- Folding, unfolding, or rotating a device, or resizing the window, keeps the current chat and any page open over it
- Opening Settings or Find My in the split view no longer closes the current chat
- Screen readers can now reach the chat list in the split view
- The error for a message that failed to send can be selected and copied
- Clearing the logs asks for confirmation first (@4o4R)

#### Android Only

- Bubbles open faster and use less memory (@turtlesoupy)
- Bubbles stay up to date while they're collapsed, and stay open when their chat is read
- Messages have some give while scrolling, like Apple's Messages (iOS skin only)
- The chat background stays full screen when the keyboard opens
- The attachment picker loads faster and shows all photos, not just the newest 24 (@usaidbinshafqat)
- A save button shows next to received photos and videos (iOS skin only) (@usaidbinshafqat)

#### Desktop Only

- Arrange the text field buttons by dragging them, and choose which ones go in the + menu
- Easier editing of notification buttons, with a live preview on Windows
- Voice messages show their transcript
- Escape now goes back on every page
- [Windows] Pictures copied from a message can be pasted into apps that only take images, like Paint (@Snake98bm)
- [Linux] Unread badge on the dock and launcher icons (@chapelsoftware)
- [Linux] `imessage://` links now open in the app
- [Linux] Newer graphics drivers in the Snap
- [Linux] Snap updates no longer copy every attachment, so they're faster and take up less space

### Bug Fixes

#### Android & Desktop

- Fixes sent messages sometimes showing twice
- Fixes some conversations opening blank after a fresh install
- Fixes messages being marked as failed while the server was still sending them
- Fixes received photos showing "iMessage Error (Code 35)" even though they arrived
- Fixes failed sends not showing a notification while settings are open over the chat
- Fixes new messages being marked as read while a photo or video is open in fullscreen
- Fixes chats with both iMessage and SMS counting the same person twice and showing as a group
- Fixes "Unknown group event" showing in group chats when the group photo is resent
- Fixes quoted replies sometimes showing the wrong message
- Fixes voice message times missing the seconds at whole minutes, like 1:00
- Fixes a large gap above the message menu that hid some of its actions (iOS skin only)
- Fixes the app holding on to a local server address after leaving that network
- Fixes the first sync's progress not reaching 100%
- Fixes slow database upgrades from v1.15
- Fixes invisible ink messages slowing down the chat
- Fixes the scroll speed setting being applied more than once per scroll
- Fixes double tapping a word while editing a message sending a tapback instead of selecting the word
- Fixes contact photos looking stretched (@gi-os)
- Fixes image previews losing their transparency
- Fixes attachments saved while still downloading sometimes being cut off
- Fixes Hide Message Content turning off after a restart
- Fixes the send and receive sound volume resetting after a restart (@4o4R)
- Fixes an open chat being marked as read over and over (@usaidbinshafqat)
- Fixes texts from short codes showing an unrelated contact's name (@NelsonScott)
- Fixes the server password showing in error messages and logs (@hippi345)

#### Android Only

- Fixes incoming messages going missing until the app was restarted
- Fixes some messages not showing up until the next sync (@blue-archon)
- Fixes a crash when a message arrives while a conversation is still loading (@blue-archon)
- Fixes chats missing from the chat list until a restart
- Fixes half of the screen staying blank after returning to the app
- Fixes the fireworks and celebration effects stuttering on some devices
- Fixes the back gesture leaving the app instead of going back a page
- Fixes Reset App skipping setup and showing no chats
- Fixes restoring a settings backup overwriting settings specific to this device, such as the server address and sync progress
- Fixes the Private API prompt never showing after setup (@SirTrek)
- Fixes notifications and shares sometimes opening the wrong chat or the chat list
- Fixes tapping a FaceTime notification sometimes opening the chat list or an older call (@franklinho)
- Fixes files and contact cards not opening from bubbles after the first bubble is closed
- Fixes missing video thumbnails in the photo picker
- Fixes `.mov` videos and Live Photos not saving or not showing in the gallery (@brndn-do)
- Fixes the message box losing focus after sending with a physical keyboard's Enter key
- Fixes website icons shrinking in link previews
- Fixes contact photos not showing for some contacts
- Fixes newer emoji not showing large when sent on their own
- Fixes videos and HEIC photos not showing a check mark when picked in the attachment picker (@usaidbinshafqat)

#### Desktop Only

- Fixes contacts deleted from the server staying in the app
- Fixes the message box not accepting text after resizing the window between the single and split view
- Fixes FaceTime notifications ringing forever (@nickwolf)
- Fixes videos not showing a preview in chat details
- Fixes reactions showing full names instead of first names
- Fixes contact nicknames not showing
- Fixes Enter adding a new line instead of sending in a new chat (@4o4R)
- Fixes the number pad's Enter not sending messages (@4o4R)
- Fixes pasting in the subject field going into the message field
- Fixes the arrow keys and Escape not working in the fullscreen viewer (@omeyz)
- Fixes mentions showing a click cursor when clicking them does nothing (@4o4R)
- Fixes some menus staying open after clicking the other side of the split view
- [Windows] Fixes window effect changes not applying to the chat list until a restart
- [Windows] Fixes the window turning white or freezing after sleep
- [Windows] Fixes the app staying open when Windows shuts down or an update is installed
- [Linux] Fixes "Quit" in the dock not closing the app (@NelsonScott)
- [Linux] Fixes notifications losing their line breaks on GNOME
- [Linux] Fixes portrait videos and Live Photos playing sideways
- [Linux] Fixes group photos disappearing after Snap updates

Plus tons of other fixes & small improvements!

## v2.1.6 (Desktop)

This is a Desktop hotfix that fixes messages with links disappearing from their conversations, along with a few smaller fixes.

### Fixes

- Fixes messages with links disappearing from their conversation once the link preview loads. Messages that already disappeared are restored the next time the app starts
- Fixes an error when a message arrives while a conversation is still loading
- Fixes pasting text into the message box when starting a new conversation
- Shows an error when pasting attachments before a new conversation has been started
- Fixes exporting logs freezing or failing when there are lots of logs, and keeps older logs from being lost when the log files rotate

## v2.1.5

This update fixes a security issue in secure (TLS) connections on Android and Desktop, along with a fix for restoring settings backups and a few Windows fixes on Desktop.

### Fixes

- Fixes a security issue in secure (TLS) connections by updating Flutter to 3.47.8

### Desktop Specific

- When BlueBubbles crashes on Windows, a crash report is now saved on your computer and included when you choose Download Logs, so you can attach it to a bug report (EXE installer only)
- Restoring a settings backup no longer overwrites settings specific to this device, such as the server address and sync progress
- Fixes deleted text coming back when inserting an emoji from the Windows emoji panel

## v2.1.4 (Desktop)

This is a Desktop hotfix that fixes the message box freezing while typing, along with notification fixes, reminders on Windows, and a round of performance and reliability fixes.

### New

- Message reminders can now be viewed, rescheduled and canceled on Windows
- Microsoft Store installs can now install updates directly from the update dialog
- Date and time pickers now open in keyboard entry mode
- Logs can now be downloaded from Settings → Troubleshoot on desktop

### Fixes

- Fixes the message box freezing or lagging while typing, sometimes for several seconds, after switching chats or opening a chat from a notification
- Fixes stutters and brief freezes by moving file access, network checks and settings saves off the main thread
- Fixes new messages sometimes not showing up until the next sync (@blue-archon)
- Fixes the app hanging when closing on Windows
- Fixes high memory use while idle on Windows
- Fixes notification banners sometimes showing an older message's text on Windows
- Fixes notification clicks sometimes being ignored or not opening the app on Windows
- Replying to or reacting from a notification while the app is closed now opens that chat on Windows
- Fixes BlueBubbles not opening when launched while a previous copy is still closing on Windows (@SirTrek)
- Fixes Cancel in the server password dialog showing an error (@SirTrek)
- Fixes the prompt to turn on Private API never appearing, and Private API turning itself off after a restart when enabled from that prompt (@SirTrek)
- Fixes contact photos not showing for some contacts
- Fixes website icons in link previews constantly shrinking and growing
- Fixes background syncs sometimes using out-of-date settings
- Auto-downloading attachments on Wi-Fi only now also works over Ethernet
- Hides or rewords settings that don't apply on desktop
- Fixes newer emoji like 🫩 and 🫪 showing as empty boxes on Windows
- Fixes newer emoji not showing large when sent on their own

## v2.1.3 (Desktop)

This is a Desktop hotfix that fixes the input lag introduced in v2.1.2, along with a few other fixes.

### Fixes

- Fixes typing lag and sluggish input introduced in v2.1.2
- Fixes launching BlueBubbles while it's already running opening a second copy instead of bringing up the existing window on Linux
- Fixes a crash on startup when installed from the Snap Store on Linux
- Fixes flickering on virtual machines and systems without GPU acceleration on Linux

## v2.1.2

This update is focused on stability and polish across Android and Desktop. Thank you to all the contributors!

### Enhancements

- Image & video previews for Pinned Chats (@DeveloperBlue)
- Improved device adaptivity for the conversation details media gallery (@DeveloperBlue)
- Improvements to FindMy address display reliability (@brendandebeasi)
- Redesigned snackbars/toasts; on Android they now appear at the top so they don't cover the message field
- Fewer "saved to gallery" notifications when attachment auto-save is enabled
- Copy buttons for phone numbers and email addresses in chat details
- Chat details are now available for DMs on the Material skin
- The "Other Chats" filter chip for Custom Groups now restores your previous chat filters when toggled off
- [Windows] Message reminder support
- Improved update checks
- Improved offline backup creation
- Improved memory/cache management to avoid cold starts
- Clearer error message when your server password is incorrect
- Android now targets Android 16 (API 36)

### Fixes

- [Desktop] Fixes UI freezing on startup in certain circumstances
- Fixes socket disconnects when changing the server URL and improves detection of dead connections
- [Desktop] Fixes an issue where picking an emoji could wipe your settings in certain circumstances (@ianneub)
- Fixes the unread indicator not clearing when a chat is marked read from another device (@eikfour)
- Fixes LAN hostnames without a TLD (e.g. `http://mac-mini:1234`) being rejected as the server URL (@dvdsgl)
- Fixes desktop notifications not appearing in the narrow single-pane window layout (@blue-archon)
- [Linux] Fixes the app not fully exiting when using "Close App" from the system tray (@evman)
- Fixes voice message recording failures on Windows and shows a proper error when recording fails (@aminamos)
- [Android] Fixes manually exported contacts using the wrong format (@awang343)
- [Desktop] Fixes right-click "Paste" not appearing in the message field when an image is on the clipboard
- Fixes the "Share" action for attachments doing nothing on Desktop; unsupported message actions are now hidden on Desktop
- Fixes vertical drags accidentally interacting with photo stacks, and adds trackpad swipe support in the gallery
- Fixes the Pinned Chats attachment preview not showing a loader or "unavailable" state
- [Desktop] Fixes chat backgrounds flashing or re-decoding when resizing the window
- Fixes contact sync failures being reported as chat sync failures
- Fixes handling of very large messages in the Android background worker
- Fixes battery optimization checks on some Android devices
- Fixes a conversation view crash caused by a dispose race
- Fixes incremental sync not retrying after a failed chat sync
- Tons of other fixes & small improvements

## v2.1.1

This update includes a continuation of the v2.0.0 & v2.1.0 updates, bringing everyone an improved experience! This update in particular is mostly a bug-fix release, aimed to resolve some issues identified during the v2.x rollout.

### Enhancements

- Ability to fully toggle off the Google Firebase Provider (thanks @blue-archon)
- Adds an app version tag to the bottom of the settings page for easy viewing
- [Desktop] Settings Tile highlighting
- [Desktop] Voice message recording and fixes to voice message playback
- [Desktop] Improvements to the splash screen
- Smoother message list animations when sending

### Fixes

- Fixes issues with Pinned Chats (on iOS skin) not resizing
- Fixes issues with contacts not being detected or matched against handles on some devices
- Fixes state management issues with the socket connection, potentially causing an unnecessary amount of errors and other negative side effects
- Fixes issues with receiving notifications on some devices
- Fixes issue with sending a text reply from a notification
- Fixes some issues with skin-specific dialogs
- Fixes some issues with Google Firebase device registration

## v2.1.0

This update includes a continuation of the v2.0.0 rewrite updates to continue to bring everyone an improved experience!

### New Features

- **Chat Stats** - See tons of interesting stats about your chats (groups & DMs)
- **Dynamic Wallpapers** - Choose between 4 different animated wallpapers, based on the conversation's current theme.
- **Storage Analyzer** - Visualize how the app is using storage and take action by selectively clearing older messages.
- **Material 3 Expressive** - The Material & Samsung skins got a bit of a revamp to better align with the M3E design language.
- **Contact Management Page** - New settings page to visualize the app's connection to your device's contacts & matching to iMessage handles.

### Enhancements & Improvements

- Adds a way to sync all messages for a particular chat
- URL Preview widget has been redesigned to improve its reliability & efficiency
- Improved image processing pipeline to optimize image previews in the messages view, improving performance
- Improved video processing pipeline & preview image generation (now uses ffmpeg)
- Improved custom chat wallpaper processing pipeline
- Improved attachment downloading content widget
- Additional iOS (Cupertino) widgets to improve skin's cohesiveness
- Dedicated iCloud Photos interactive message widget
- Improved video unavailable widget

### Fixes

- Fixes issue with the v2 migration if an orphaned handle records exist
- Improvements to how we manage Firebase state
- Fixes chat subtitle redacted mode issue
- Fixes image gallery swipe interference with reply swipe
- Adds an "ungrouped" icon to represent chats not in any groups, when using the Custom Groups feature.
- Tons of other fixes & small improvements

## v2.0.0

The nearly full app rewrite that took about 8 months to complete. There have been plenty of UI tweaks and improvements, but the core of the changes were architectural.

### The Big Stuff

- Major Performance Improvements
- Reduced Battery Consumption
- Custom Groups & Chat Filtering
- Theme Studio (Revamped Advanced Theming)
- Improved New Chat Creator
- Improved Share Sheet/Menu
- Skin-Specific Dialogs
- Improved Attachment Explorer in the Conversation Details Page
- Send a Quick Reaction via a Notification Button
- Message View Swipe-able Image Gallery
- Chat-Specific Custom Theming
- Chat-Specific Custom Backgrounds
- Live Photo Support
- Digital Pass Support

### The Small Stuff

- Improved invisible ink consistency to prevent leaks
- Improved page & UI consistency
- You can now leave the app after sending a message without fear of it failing & duplicating
- Nickname support & default
- Settings Backup/Restore now supports pinned chats & custom groups
- Improved Attachments UI & Full Screen Viewer
- Redesigned Scheduled Messages Page
- iMessage Statistics Page
- Improved Redacted Mode
- Improve camera quality
- Improved video playback quality
- Reduced app size by ~50%
- Improved connection status bar
- Improved keyboard management
- Improved notification reliability
- Improved contact syncing & matching
- Resolved bug causing status bar icons to match the background color

### On Desktop
- Open images in your system's native image viewer

#### On Windows
- Notification Actions are more reliable and can work even with the app is fully closed
- New splash screen so the app shows something while it loads

#### On Linux
- Option to fully hide the title bar
- Fixes launch at startup and opening file locations in sandboxed environments
- Fixes clipboard handling
- The window now unminimizes when opening a chat from a notification
- Fixes the window failing to close

## v1.15.7 (Desktop)

This is a Desktop hotfix that actually fixes the lag introduced in v1.15.5.

## v1.15.6 (Desktop)

This is a Desktop hotfix that (hopefully) fixes the lag introduced in v1.15.5.

## v1.15.5 (Desktop)

This is a Desktop release that contains minor fixes and updates.

### The Big Stuff

**New Stuff**

- Better notifications when multiple messages arrive in the same chat
- Support copying attachments to clipboard

**Important Bug Fixes**

- Fixes client crash on Linux
- Fixes Google Sign-in issue on Windows
- Fix Received Message sound issues
- Fixes connection issues when URL changes

### The Nitty Gritty

#### Enhancements

- iOS Emoji font now applies in more places
- Zooming in on the map with a touchpad works better now
- Add escape shortcut for clearing picked attachments
- Add openstreetmap attribution

#### Fixes

- Fixes pasting attachment behavior on Windows when both a file and image are on the clipboard
- Don't paste text if pasting an attachment
- Fix Text Detection notifications
- Properly handle removing picked attachments if pasting the same attachment multiple times
- Fix send location preview
- Fixes custom headers setup flow (Thanks @qaisjp)

## v1.15.4 (Desktop)

This is a Desktop hotfix that fixes an issue introduced in v1.15.1.

**Important Bug Fixes**

- Fixed an issue where internet connection was not correctly detected for some Desktop users

## v1.15.3 (Desktop)

This is a Desktop hotfix that fixes the lag introduced in v1.15.1.

## v1.15.1 (Desktop)

This is a Desktop release that contains minor fixes and updates.

### The Big Stuff

**New Stuff**

- Added option to set a custom notification sound
- [Windows] Added ability to reply from a notification
- Markdown-style emoji insertion now contains the latest emoji set, and the emoji insertion popup now shows skin tone options
- Added ability to paste files (not just images) with Ctrl-V
  - *Note: On Linux, this will also paste the path of the item into the text field for now. This may be fixed later*

**Important Bug Fixes**

- Fixed an issue where internet connection loss was sometimes not detected (e.g. when closing a laptop), resulting in needing to manually sync messages.
- [Linux] Fixed launch at startup minimized not being minimized

### The Nitty Gritty

#### Enhancements

- Added toggle within the app to turn on/off notifications on desktop
- Added option to set a custom notification sound. This will mute the system notification sound.
- [Windows] Added ability to reply from a notification. This counts against the maximum of 5 notification actions, meaning only 4 additional actions will be selectable.
- Markdown-style emoji insertion now contains the latest emoji set, and the emoji insertion popup now shows skin tone options once the full name of an emoji supporting skin tones is typed, to clarify how to add skin tones to emoji in this format.
- Added ability to paste files (not just images) with Ctrl-V
  - *Note: On Linux, this will also paste the path of the item into the text field for now. This may be fixed later*

#### Fixes

- Fixed broken search UI in tablet mode
- Fixed notifications not being sent when viewing a page that wasn't the chat list or a chat
- The text field now gets focused after clicking the delete button on a picked attachment
- [Linux] Fixed receiving file drag/drop

## v1.15.0

### Enhancements

- Support for the Unified Push protocol (thanks @Garland-g)
- New `Notification Providers` settings page
    - You'll be able to manage all of the different providers for notifications (i.e. Firebase, Background Service, or Unified Push)
    - Better tools to manage your Firebase configuration
- Editing a message will be disabled for messages older than 15 minutes
- Adds the ability for the app to remember the reply-state for chats (thanks @cameronaaron)
- Adds troubleshooting tool to clear the last opened chat "state"
    - This is useful for users who run into the bug where the app will get stuck opening the same chat
- Adds support for setting custom headers during the setup process
- Adds support for using custom headers when connecting to the server's websocket via the background service

### Fixes

- Fixes app crash when background service is enabled and your password includes a `%` in it
- Fixes issue sending links on macOS Sonoma+
- Fixes issue where the app would not exit from the chat list, when using the Material or Samsung themes
- Improved background service error handling
- Fixes issue where Firebase tokens would not be revoked when resetting the app.
- Fixes issue loading FindMy devices from the server

## v1.14.0

This update brings a ton of QOL improvements and bug fixes.

### Big Stuff

- BlueBubbles can now run as a true background service
- Settings redesign
- Ability to re-order message details context menu

### Improvements

- Tons of UI tweaks for iOS, Material, and Samsung
- Slightly new send animation
- New overflow menu for iOS
- Improvements to how smooth the app runs
- Lowers average battery utilization by fixing some possible leaks
- Audio transcripts (when available)
- Video player UX improvements

### Bug Fixes

- Fixes issues where the unread indicators would not update in a timely manner
- Fixes issue causing duplicate images in your gallery due to HEIC images
- Fixes issue where downloading an original video would cause the app to crash on Samsung devices
- Fixes FCM registration issue where your app would try to re-register itself using a new ID
- Fixes issue with the Tasker Intent being incorrect
- Fixes issue using the universal back button when viewing archived chas
- Fixes issue where the date picker would not close properly when time selection was disabled
- Fixes issue where selecting a group chat in the new chat creator would append participants rather than replace the existing selection
- Fixes rendering issues on a handful of pages
- Fixes issues displaying URL previews
- Fixes issues sharing to an already open chat
- Fixes issue showing digital touch messages in the message view
- Fixes issue where downloading a live photo would crash the app
- Fixes issue where send/receive sounds would be backed-up causing a missing file path issue when restored
- Fixes issue where the FindMy page's initial location refresh may not update locations properly

### Desktop Specific

- Fixes issue where the system tray icon would not display properly for Flatpak installs
- Improves spellcheck
- Adds emoji picker
- Fixes issue launching from startup for Microsoft Store installs
- Escape key now closes the emoji picker

### Developer Specific

- Complete refactor of startup logic
- Unified logging across the codebase
- Flutter upgrade to v3.24.4
- Tons of dependency upgrades
- Adds indexes to the ObjectBox database to improve read speeds

## v1.13.3

This is a hotfix release

### Bug Fixes

- Fixes issue with app unnecessarily re-registering device under a different FCM ID

## v1.13.2

This is a hotfix release, fixing some issues introduced in v1.13.1

### Bug Fixes

- Fixes crash when running BlueBubbles as a Foreground Service on Android 14
- Fixes crash when using the photo picker on Android 10 and older

## v1.13.1

This update includes a couple of new minor features as well as a bunch of QOL enhancements and bug fixes.

### Enhancements

- Search improvements
    - You can now filter based on chat, sender, and date
- Updates iOS emoji pack to iOS 17.4
- App stays connected when "inactive" but not necessarily hidden
- Hiding the full screen image viewer controls will now also hide the app bar
- Adds light haptic feedback when sending a message
- App startup time is now slightly quicker
- Location widgets now show the Apple Maps preview
- Adds ability to switch linked Google Firebase projects

### Bug Fixes

- Fixes issue delivering background messages (i.e. replies from notifications)
- Fixes issue where an event dispatched to tasker would have the wrong intent
- Fixes issue where a custom landing page for the server would break the detect localhost feature
- Fixes issue where the keyboard would be dismissed when trying to change GBoard languages
- Fixes issue where non-US phone numbers would be formatted incorrectly
- Fixes issue causing the device ID for the app to change when your phone updated
- Fixes issue where a new chat would not show up in the chat list until a full app restart (sometimes two)
- Fixes issue where the search would return case-sensitive results from the server. The search is now case-insensitive
- Fixes issue where the app would hang on startup due to a failed network request
- Fixes issue with infinite "Server Password" popups when connecting to your Google Account

### Developer Notes

- Increased target SDK to 34
- Upgraded a ton of dependencies
- iOS emoji pack now always links to the latest release
    - This is so we don't need to update the app to push emoji font updates

## v1.13.0

This update sgnificantly overhauls the underlying Java code for the Android app, bringing better stability, fixing bugs, and more features.

### The Big Stuff

**New Stuff**

- Android backend is completely rewritten from Java to Kotlin, enabling some of the features and bug fixes in this list
- Notification when phone number deregisters

**Important Bug Fixes**

- Replying from the notification shade or in-car via Android Auto should now send much more reliably
- Firebase authentication detects if Google Services are available to avoid crashes on de-googled ROMs
- (Mostly) Fixes issue where the incorrect chat will be opened when opening from a notification

### The Nitty Gritty

#### Enhancements

- Replying from a notification will now confirm the reply only once it has sent from the client side (otherwise the loading animation still shows)
- Media colors now generates a Material You theme based on the album art itself
- "Open In Browser" now opens links in Android's Custom Tabs, which supports all default browsers, not just Chrome
- Improved Kotlin worker process for processing incoming items when the app is backgrounded or closed - Dart VM should be correctly cleaned up and all processes should be killed which improves battery life
- Changed FindMy to open exact coordinates in Maps app rather than the address
- FindMy Friends shows last location update
- FindMy Friends shows location status
- Faster FindMy load and refresh
- Added tooltip to manual mark unread/read button to make it more clear
- Allow adding newlines in text when creating a scheduled message
- Notification when phone number deregisters
- New profile screen to view/manage all iMessage account related tasks

#### Fixes

- Fixed issues with opening a contact's page or creating a new contact
- Creating a new contact from an unknown number allows you to add the number to an existing contact first
- Firebase authentication detects if Google Services are available to avoid crashes on de-googled ROMs
- Fixed quick reply actions not consistently showing in notifications
- Fixed legacy URL preview titles showing just "www"
- Fixed URL previews too condensed in tablet mode
- Fixed app not accepting URLs with port in manual entry
- Fixed send and receive sound volume not following the preference set in settings
- Fixed chat list not loading on Windows if Secure App is enabled and initial authentication is canceled.
- Fixed custom themes with long names not uploading to server
- Fixed issue displaying URL previews

### For Developers

- Upgraded to Flutter 3.19
- Updated dependencies

## v1.12.7

This update brings a handful of bug fixes & improvements, as well as some experimental features around better supporting FaceTime (Monterey+)!

### Changes

- Implements (experimental) ability to answer FaceTime calls
    - **This requires macOS Monterey+ and the Private API to be enabled for FaceTime.**
    - **This also requires the BlueBubbles Server v1.9.2 update**
- Fixes some issues parsing mentions in messages
- Adds button to open a FindMy Friends location in Google Maps
- Adds notice when the Private API is enabled on the server, but not on the client side
- Fixes to FaceTime call notifications

## v1.12.6

This is a hotfix update bringing bug fixes to recent issues,

### Changes

- Fixes issue with detecting and showing FaceTime notifications.
- Fixes issue where name would appear as "App Killer Manager" on French devices.
- Fixes issue where images would be pixelated when zooming in.
- Removes blurred background for message popups when on High Performance Mode.
- Fixes some issues with Firebase causing app crashes.
- Adds `ngrok-skip-browser-warning` header and custom User-Agent to fix Ngrok Tunnel compatibility issues.
- Fixes FindMy Friends issues for tablets and large-screen devices

## v1.12.5

This update fixes bugs (especially on Desktop) and brings some of the latest server's features to the client apps.

### The Big Stuff
**New Stuff**
- Added ability to check if an address is iMessage capable in the chat creator
- Brand new incoming FaceTime notification (aaaaaand maybe some extra new features if you're brave enough to try them)
- Added FindMy friends & redesigned FindMy screen

**Important Bug Fixes**
- Reworked "jump to last unread" logic to prevent lagging/freezing chats
- Fixed text field losing focus if mouse moved outside [Desktop]
- Fixed gesture interference preventing moving cursor when editing a message

### Enhancements

- Added autofill hints for password managers
- Improved send/receive sound UI & added volume setting
- Added ability to check if an address is iMessage capable in the chat creator
- Disabled swipe to reply when editing a message (gesture interference)
- Reworked "jump to last unread" logic to prevent lagging/freezing chats
- Added ability to jump to a message when tapping on it from the reply thread view
- Added better clarity to group member count text in conversation details
- "Always show avatar" now functions as expected [Material skin]
- Chat avatar now shows in conversation header [Material skin]
- Message content detection prioritizes the longest detected string in the message
- Improved Google Sign In UI
- Added ability to schedule messages on an hourly basis (Don't abuse this!)
- Added audio player seek bar [Desktop]
- Added ability to change user color even if colorful avatar is off
- Check if chat exists on server before creating a chat, in case it exists on the app but not on the server
- Added ability to sign in via Google in connection settings
- Ctrl + tab switches to the next chat even if the text field is focused [Desktop]
- Brand new FaceTime notification (aaaaaand maybe some extra new features if you're brave enough to try them)
- Added FindMy friends & redesigned FindMy screen
- Refocus main text field after editing a message
- Added up arrow shortcut setting to edit the last sent message

### Fixes

- Added better error handling to localhost detection
- Fixed initial conversation page not reacting to window effect change without a restart [Windows]
- Dispose video players properly [Desktop]
- Fixed non-functional send/receive sound [Desktop]
- Fixed text field losing focus if mouse moved outside [Desktop]
- Fixed issue where the app searches a chat called "minimized" when starting the app minimized [Desktop]
- Fixed text field focus when iMessage replying
- Fixed color emoji [Web]
- Fixed a few issues with displaying "Someone" (not all are fixed) [Web]
- Fixed issues loading settings backups
- Fixed window sizing with multiple monitors [Desktop]
- Fixed issues with window not coming to front when clicking a notification [Desktop]
- Fixed crash if Firestore collection is null [Android]
- Fixed right click not functioning on conversation tile [Desktop, Material / Samsung skin]
- Fixed video player controls [Desktop]
- Fixed whitespace getting saved as message drafts
- Fixed gesture interference preventing moving cursor when editing a message
- Fixed status indicators not updating for delivered or read messages in the chat list
- Fixed middle click scroll reversed and glitchy [Desktop]
- Fixed auto dark mode not working when window effects enabled [Windows]
- Fixed firebase error when project / configuration changes
- Fixed shared vCards without a contact photo using your personal avatar
- Fixed transparency issues in various components with a window effect enabled [Windows]
- Prevent crashes and unsupported behavior when running as Snap [Linux]

### For Developers
- Upgraded to Flutter 3.13
- Updated dependencies
- Improved snap build process

## v1.12.4

This update fixes a few bugs and brings the client apps up to speed with the latest server release's features.

### Enhancements

- Adds private API group chat creation (MacOS 11+)
- Adds support for imessage deep links (i.e. `imessage://` links) [Desktop]
- Adds video playback and audio recording support for all platforms [Desktop]
- Adds better localhost detection with ipv4 and ipv6
- Message info summary now shows human readable dates
- Tapping a message in iOS skin will show a timestamp

### Fixes

- Fixed issue where text cursor is blinking and BlueBubbles is not the active window
- Fixed missing scrollbars
- Fixed non-FCM servers not allowing to proceed with setup
- Fixed contacts not sorted alphabetically when adding to a group chat
- Fixed colors on switches in chat details
- Fixed esc key not backing out of photo fullscreen view
- Improved applying of window effects
- Fixed issues with multiple instances on Linux
- Fixed crash when replying to a notification on Android <9
- Fixed tapback options not visible for long messages
- Improved readability of contact options in chat details
- Fixed attachments not getting cleared after sharing to the app
- Fixed keyboard glitches when editing a message

## 1.12.3

### Enhancements

- Google Sign In
- Adds support for Google Firestore setups
- Replaces `Show Smart Replies` toggle with a more universal, `Smart Suggestions` toggle to encompass other "MLKit" related features
- Adds support for sharing location on Linux [Desktop]
- Adds support for imessage deep links (i.e. `imessage://` links)
- Adds video playback support for all platforms [Desktop]
- Adds showing your live location in the FindMy maps
- Updates iOS emojis to v16.4
- Ability to generate a custom theme color scheme from an image

### Fixes

- Fixes issue where notifications may be spammed when a manual or incremental sync is completed
- Fixes issues with loading shared attachments into the chat creator screen
- Fixes issue where reactions disappear when they are edited
- Fixes issue where edited and unsent messages were not being updated in the chat list
- Fixes issue with transparency in the chat creator [Desktop]
- Fixes issue where the socket error notification would be shown prematurely
- Fixes issue where GIFs would play at a high speed (Thanks @MatthewStadter)
- Fixes issue where special characters in an attachment name would cause a download to fail (Thanks @MatthewStadter)
- Fixes issue with downloading original attachments (i.e. an heic converted to a jpeg)
- Fixes issue where the camera icon would show on desktop/web
- Fixes issue where URL previews would not load properly
- Fixes potential issue with the QRCode scanner during setup

### Upgrades

- Flutter v3.10

## 1.12.2

### Fixes

* Fixed issue where shared media would not show properly in the text field when trying to share to a contact.
* Fixed issue where the sync would get stuck on 0%

## 1.12.1

### Fixes

- Fixed issue where transparency would not be applied correctly (Desktop)
- Fixed issue with not registering the client with the server to receive notifications (Android)
- Fixed issue where marking a chat as unread via the Private API would mark it read immediately after
- Fixed issue where texts/images would not be removed from the message view after being unsent

### Other Changes

- Username set in settings is now purely cosmetic
   - Any instance of yourself will be represented by `You`
- Keyboard status should now restore when returning from a different app

## 1.12.0

### The Big Stuff

- Send Mentions (Big Sur+) by typing "@" in the text field to initiate the mention picker
- Download live photos
- Bookmark messages for later
- Tasker integration (see settings for more details)
- Revamped backup and restore page
- Support FCM-less notifications using always-open socket connection & foreground service

### The Nitty Gritty

#### New Features

- Send Mentions (Big Sur+)
- Auto apply message effects for some phrases like iMessage
- Re-added copy text selection (long press copy option)
- Download live photos
- Bookmark messages for later
- Detect when the recipient keeps an audio message
- Tasker integration
- Revamped backup and restore page
- Added avatar-only view for chat list (Desktop / Web)
- Added shortcut to restore from backup directly after initial sync
- Support FCM-less notifications using always-open socket connection & foreground service
- Support extracting flight number / tracking number / dates from messages
- Toggle to unarchive chat when receiving a new message in it
- Added ability to scroll to last read message when opening a chat
- Added ability to initiate Google Duo call from chat details
- Added ability to set a custom name and avatar for "yourself"
- Added ability to secure Desktop app with Windows security
- When refocusing the Desktop app, the last focused chat text field is refocused
- View and modify message reminders (Android)

#### Bug Fixes

- Fixed server logs fetch status not resetting on Desktop / Web
- Fixed keyboard jitter when changing conversation name
- Fixed playing some screen effects would brick other effects from playing
- Fixed some issues with emoji picker
- Fixed issue fetching user focus state in some cases
- Fixed not being able to set custom avatar color in DM chats
- Fixed handwrittten message pad would show even if color picker was canceled
- Fixed typing indicators not sending after sending a message
- Fixed clicking on notifications not bringing window to foreground on Desktop
- Fixed invisible titlebar covering hitboxes for some buttons at the top of the app
- Fixed notification activation opening additional instance on Linux
- Fixed mentions not showing on Desktop or Web
- Fixed page pop bug when in tablet mode and downloading iOS font
- Fixed some weirdness with settings dividers in a few places
- Fixed handle is not found for searched for message
- Fixed search message service would persist when opening the chat from a non-search context
- Fixed database migration bug for new installs
- Fixed conversation details fetching attachments for deleted messages
- Fixed cases where passwords with special characters were not encoded correctly
- Fixed message reminder not getting canceled when canceling the time picker
- Properly remember when a chat is closed

#### Improvements

- Applied international phone number matching fixes everywhere
- Un-delete chats when creating a new chat to the same address
- Improved read receipts to show in more cases
- Support replying and sending effects to existing chats from the new chat creator
- Removed emojis tab from Giphy
- Clear search results when changing the search type
- Hide FindMy option for users below Catalina (FindMy doesn't exist before Catalina)
- Improved API status display in server management

#### For Developers

- Upgraded dependencies, fixing a few critical security vulnerabilities


## 1.11.5

### The Big Stuff

- New Private API features!
   - Leave group chat
   - Change / remove group chat icon (Big Sur+)
   - View and save digital touch or handwritten messages (Big Sur+)
   - View recipient focus mode (Monterey+)
   - Forcefully notify your message (break other user's focus mode) (Monterey+)
- Auto-update group chat icon changes
- Display Apple Pay transaction amounts

### The Nitty Gritty

#### New Features

- New Private API features!
   - Leave group chat
   - Change / remove group chat icon (Big Sur+)
   - View and save digital touch or handwritten messages (Big Sur+)
   - View recipient focus mode (Monterey+)
   - Forcefully notify your message (break other user's focus mode) (Monterey+)
- Auto-update group chat icon changes
- Display Apple Pay transaction amounts
- Better replies rendering with extremely complex threads
- Toggle to disable scroll to bottom when sending a new message
- Support creating chats with specific service (SMS Forwarding vs iMessage)
- New setting to lock the current group chat name / icon
- Added indicator in connection settings informing that server URL has bad certificate

#### Bug Fixes

- Fixed issues with attachments occassionally not showing up until a restart of the app
- Fixed crash when sharing images from Google Messages
- Fixed send sound playing even if the chat was not active
- Fixed broken chat list if unknown senders enabled and chat has empty participants
- Fixed material progress indicator shapes in a few places
- Fixed app would allow sending images as a reply even if Private API attachment send was not enabled
- Fixed popup rendering error if text is null
- Fixed interactive message with no payload data rendering incorrectly
- Fixed app incorrectly handling participant and group events sent by the server
- Fixed app not getting mark read/unread from socket properly
- Fixed new chat not showing up in chat list until close and reopen
- Fixed "loading more messages" not going away
- Fixed new messages not showing for newly created chats
- Fixed contacts sometimes getting duplicated in chat creator

#### Improvements

- Improved rendering of very thin media
- Display empty text on messages with subject and empty text to be more consistent with Apple
- Added failsafe to fetch chat details automatically (should hopefully prevent the issues with new chats not showing up or having the rendering issues)
- Reduced the number of places from which a chat is marked read via Private API to vastly reduce unnecessary duplicate calls to perform the same action
- Incremental sync refactor for better reliability
- Bad certificate override now applies to all isolates


## 1.11.4

### Changes

- Fixes issue sending attachments if the BlueBubbles server was v1.5.3/v1.5.4, and the Private API was not enabled.
- Audio player will now stop after it completes (rather than repeat)
- Fixes issue where timestamp dividers would not appear on the Samsung theme
- Fixes issue where audio would not pause when leaving a chat or closing the app

## 1.11.3

### The Big Stuff

- QOL improvements and bug fixes from the major rewrite
- Private API Attachment sending
   - Send attachment with effect
   - Send attachment as a reply
   - Voice notes now show up as voice notes for the recipient
- A few other minor new features

### The Nitty Gritty

#### New Features

- Automatically re-upload contacts to server when contacts changes are detected
- Added ability to connect with custom headers
- Added ability to enable read receipts / typing indicators for specific chats without enabling globally
- Connection status now has two categories - REST API connection & socket connection
- Show message sent status and date if tapped on (Material / Samsung)
- Long press camera button starts video recording (iOS)
- Private API Attachment sending
   - Send attachment with effect
   - Send attachment as a reply
   - Voice notes now show up as voice notes for the recipient

#### Bug Fixes

- Fixed issues with matching contacts if phone number starts with "0" for contact
- Fixed message size in message popup when in tablet mode
- Fixed delete chat not working on iOS
- Fixed scheduled message save button not appearing until clicking into the text field
- Fixed connection error messages on setup
- Fixed attachments not showing on first load (Desktop)
- Fixed sharing to app not getting the image when both text and image shared at once
- Fixed issue where app would not clear notifications / mark read on iDevices when actively in the chat
- Fixed issues with filtering unknown senders
- Fixed retrying failed attachment send makes it disappear
- Fixed accessing message details popup would sometimes result in a gray screen
- Fixed popping manually sync messages dialog would pop the underlying page
- Fixed color of navigation bar buttons
- Fixed sending a message to existing chat via chat creator would not send (tablet mode)

#### Improvements

- Added custom renderbox to chat list on samsung theme to fix weird issues with divider lines
- Mark all as read will now fetch chats from database to accurately mark everything as read
- Scheduled message interval field will not clear itself when a bad input is entered (Desktop)
- Improved algorithm for getting initials of contacts
- Reply thread viewer will always take up the whole screen now when in tablet mode
- Added "waiting for iMessage..." indicator when sending attachment
- Updated emoji regex for unicode 15
- Improved audio player design & timestamp display
- Improved design of a few screens in the setup menu
- System titlebar can now be removed properly (Linux)
- Auto submit address in chat creator if the user did not, but is sending a message
- Group events are now parsed more correctly
- Incremental sync now uses local IP override (incremental sync can complete even if proxy is inaccessible)
- Render subjects on interactive messages or attachment messages if they dont have plaintext
- iOS emojis are used in chat titles for the chat details page
- Material theme chat list got some love to look closer to Google Messages
- Audio recordings made from the app should now sound *much* better
- Force square aspect ratio when rendering QR code
- Account for left system padding (e.g. punch hole camera) when rendering message popup

#### Re-added Features

- Confetti effect re-added (Flutter 3.7 crash is fixed)

#### For Developers

- Updated to Flutter 3.7.3
- Parts of backend updated to successfully parse new server payload type (support for encryption)

## 1.11.2

### Changes

- Fixes issue where contact info would not show when searching
- Ability to set a default email for a given handle
- Mentions are now bold (previously was the primary theme color)
- When a 502 Gateway error is hit (for Cloudflare), the request is auto-retried
- The refresh button for the FindMy devices page will actually refresh locations now
- Improved URL preview design
- Better reply generation on swipe to show timestamp
- Fixes issue where media/files were not able to be saved to the device
- Fixes the connection indicator
- Fixes issue where the re-sync handles button would run against servers < v1.5.2

## 1.11.1

### The Big Stuff

- QOL improvements and bug fixes from the major rewrite
- Upgrade to Flutter 3.7
- New method to fully fix contacts issues

### The Nitty Gritty

#### New Features
- New switch design
- Confirmation dialog when deleting chat
- New function to properly reset / fix contacts glitches
- Open chat details when tapping group name in header (Material / Samsung)
- Cancel attachment send
- New camera button on iOS skin

#### Bug Fixes
- Fixed iOS pinned chats not reacting well to divider width changes when in tablet mode
- Fixed tab/enter emoji insertion in text field
- Fixed bugs with current chat highlight on chat list when in tablet mode
- Fixed shape and color of group overflow avatar
- Fixed refresh action overlapping with back button on findmy (Samsung)
- Fixed not being able to save edits to a scheduled message in some cases
- Fixed colors in send effect picker
- Fixed some bugs when going into the message view from search
- Fixed weirdness with deleting chats
- Fixed importing VCF not working
- Fixed rare lateinitializationerror for DB store
- Fixed attachment showing "Unknown" rather than the sender when viewing fullscreen
- Fixed URL preview getting cut off if preview image is too large
- Fixed bug where attachments wouldn't populate in view after opening chat via a notification
- Fixed attachment send timing out during the send
- Fixed rendering bugs when going in and out of tablet mode (rotating phone, disabling tablet mode, etc)

#### Improvements
- Allow for tab / shift+tab to move cursor between text fields
- Made connection indicator global
- Disabled swipe left / right on findmy page
- Detect right click on send button
- Added enter to send when editing a message
- Disabled fingerprint auth on Android 9 and under (to prevent crashes)
- Improved consistency of settings tiles
- Improved typing indicator going away animation
- Improved send animation (Material / Samsung)
- Removed video overlay on replied to widget
- Improved display of unread message counter when over 100

#### Removed Features (Temporarily)
- Confetti effect removed due to a crash on Flutter 3.7

#### For Developers
- Updated targetSdkVersion & compileSdkVersion to 33 (Android 13)
- Updated Java & Dart dependencies
- Updated to Flutter 3.7 / Dart 2.19

## 1.11.0

- Full rewrite of the **entire** app
  - Backend completely redone to reduce potential for bugs and increase maintainability
  - Frontend completely redone to improve performance drastically and make the app prettier & more fun to use 
  - Some stats:
    - 100,000+ lines of code modified
    - 500+ files changed
    - 100+ issues closed
    - 6 months / hundreds of hours in the making
- iMessage parity
  - Display mentions in **bold**
  - Display unsent messages
  - Display edited messages, along with their past edits
  - Display messages with attachments or other rich content in the correct order
  - Allow reacting to individual parts of a message
  - Improved URL previews
  - Display more information for iMessage apps (e.g. Shazam, Apple Pay, YouTube, OpenTable, etc)
  - Unsend sent messages (Ventura Private API)
  - Edit sent messages (Ventura Private API)
  - Send handwritten messages
- View FindMy Devices
- Scheduled messages
- Notification for incoming FaceTimes
- Option to use localhost address for low latency when on server WiFi network
- Choose an app font from nearly 1,400 custom fonts
- Way, way, way too many other changes to count. Bug fixes, performance improvements, new features - you name it, the app got it.

### Removed Features

* Swipe actions on conversation tiles in iOS theme - use long-press for same functionality instead
* Auto-play message effects - not reliable and seamless enough for prime-time
* Reduced number of options in redacted mode

### What's Next?

* 3 letters - take a guess ;) - how else could we follow up an update as big as this one?

## 1.10.1

### Fixes & Optimizations

* Upgraded flutter to v3.3.0.
   - This update should fix the keyboard lag issue some users were experiencing.
* Fixes issue uploading attachments on BlueBubbles Web.
* Fixes issue where a temporary chat mute would not apply properly.
* Fixes issue loading texts from macOS Ventura.
   - This fixes the "Unknown Group Event" issue with macOS Ventura.
* Fixes issue where new messages wouldn't show in an open chat until re-entering the chat.
* App can no longer be flipped upside-down, unless enabled in the Settings.
* Fixes issue where message previews for reactions would always show "You", rather than the real sender.
* Fixes big emoji issue where font size would be extremely large, on some devices.
* Fixes grey advanced theming page when the music theme was enabled.

## 1.10 (Bordeaux)

### The Big Stuff

- Full rewrite of theming system to make the app as pretty as possible
- Bug fixes
- Performance improvements

### The Nitty Gritty

#### New Features
- Theming system rewrite
  - UI Components are now more consistent towards their respective skins
  - Theme colors now apply in much more places throughout the UI
  - Many more options to modify theme colors
  - Simplified customization parameters
  - Buffed Material You - it now reaches much deeper into the UI to truly transform the app towards your system theme
  - Over 85 new default themes - there's something for everyone now!
  - Added visual feedback when tapping items in settings
  - Added transparency settings on Windows Desktop
  - Dialog design has been unified across the entire app
  - Revamped conversation details design
  - Revamped fullscreen media viewer design
  - Gradient backgrounds are now supported on default themes as well
  - Old themes will be completely deactivated, but they are still viewable from the advanced theming menu
- Added wearable actions to notifications (Pebble / Fitbit / etc smartwatches)
- Added support for modifying API Timeout duration
- macOS Ventura support
- Custom emoji font on Web
- Desktop
  - Made notification actions reorderable by dragging

#### Bug Fixes
- Fixed off-center UI components in various places
- Fixed broken audio sending
- Fixed broken audio player
- Fixed app requiring Firebase on setup
  - Firebase remains required when using Ngrok / Cloudflare
- Fixed zoomed in contact photos on notifications and share sheet
- Fixed app crashing after attaching large files
- Fixed "removed" reactions not actually getting removed from the UI
- Fixed stickers not loading in
- Fixed Giphy not working on Web
- Fixed taking photos / videos from camera button in the app would sometimes be unresponsive
- Fixed some issues removing people from chats
   - This may not reflect in the UI immediately still, but a restart of the app will reflect it
- Desktop
  - Fixed link previews
  - Fixed issues with window bounds going off screen
  - Fixed / improved wonky UI elements
  - Removed ability to disable tablet mode
  - Fixed error on convo tile right click
  - Fixed globalkey errors with details popup
  - Fixed appdata migration

#### Improvements
- Asynchronous incremental sync (better performance when loading the app from background)
- Share shortcuts are now set as conversations to interact better with Android system
- Improved contact photo matching (Desktop / Web)
- Don't auto-save interactive message attachments
- Force cloudflare URLs to https
- Request storage permissions when "save sync log" is enabled
- Improved customize theme error snackbar info
- Added detection for large files (> 100mb)
- Laid the groundwork for attributedBody support (mentions) for next update
- Improved Android 12+ splash screen
- Improved performance of loading chat messages

#### For Developers
- Updated targetSdkVersion & compileSdkVersion to 32 (Android 12L)
- Updated gradle plugin
- Updated Java & Dart dependencies
