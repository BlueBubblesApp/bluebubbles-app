import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bluebubbles/app/layouts/settings/pages/server/backup_restore_actions.dart';
import 'package:bluebubbles/app/layouts/settings/pages/server/backup_restore_panel.dart';
import 'package:bluebubbles/app/layouts/settings/pages/server/custom_groups_backup.dart';
import 'package:bluebubbles/app/layouts/settings/pages/server/pinned_chats_backup.dart';
import 'package:bluebubbles/app/layouts/setup/pages/sync/server_credentials.dart';
import 'package:bluebubbles/app/layouts/setup/setup_view.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/interfaces/custom_group_interface.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:cross_file/cross_file.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:device_info_plus_platform_interface/device_info_plus_platform_interface.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

// =============================================================================
// Shared Test Fakes (zero real network, sockets, OAuth popups, or native pickers)
// =============================================================================

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _RecordingHttpAdapter implements HttpClientAdapter {
  _RecordingHttpAdapter(this._handler);

  _AdapterHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_AdapterHandler next) => _handler = next;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object? body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

class _FakeGlobalIsolate extends GlobalIsolate {
  @override
  bool get isRunning => true;

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    return null as T;
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {}
}

class _RecordingSocketService extends SocketService {
  int restartSocketCalls = 0;
  int forgetConnectionCalls = 0;
  int closeSocketCalls = 0;

  @override
  void restartSocket() {
    restartSocketCalls++;
  }

  @override
  void closeSocket() {
    closeSocketCalls++;
    state.value = SocketState.disconnected;
  }

  @override
  void forgetConnection() {
    forgetConnectionCalls++;
    super.forgetConnection();
  }
}

class _FakeGoogleSignInPlatform extends GoogleSignInPlatform {
  final List<InitParameters> initCalls = [];
  int lightweightCalls = 0;
  final List<AuthenticateParameters> authenticateCalls = [];
  int signOutCalls = 0;
  final List<ClientAuthorizationTokensForScopesParameters> clientAuthCalls = [];

  Future<AuthenticationResults?> Function()? onLightweight;
  Future<AuthenticationResults> Function(AuthenticateParameters params)? onAuthenticate;
  Future<ClientAuthorizationTokenData?> Function(ClientAuthorizationTokensForScopesParameters params)? onClientAuth;
  Future<void> Function()? onSignOut;
  Future<void> Function(InitParameters params)? onInit;

  @override
  Future<void> init(InitParameters params) async {
    initCalls.add(params);
    if (onInit != null) {
      await onInit!(params);
    }
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) {
    lightweightCalls++;
    if (onLightweight != null) return onLightweight!();
    return Future.value(null);
  }

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async {
    authenticateCalls.add(params);
    if (onAuthenticate != null) return onAuthenticate!(params);
    throw const GoogleSignInException(code: GoogleSignInExceptionCode.canceled, description: 'Canceled');
  }

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    clientAuthCalls.add(params);
    if (onClientAuth != null) return onClientAuth!(params);
    return null;
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async {
    return null;
  }

  @override
  Future<void> signOut(SignOutParams params) async {
    signOutCalls++;
    if (onSignOut != null) await onSignOut!();
  }

  @override
  Future<void> disconnect(DisconnectParams params) async {}
}

AuthenticationResults _fakeAuthResults({
  String id = 'user-1',
  String email = 'user@example.com',
  String displayName = 'Test User',
}) {
  return AuthenticationResults(
    user: GoogleSignInUserData(id: id, email: email, displayName: displayName),
    authenticationTokens: const AuthenticationTokenData(idToken: 'id-token-123'),
  );
}

final class _MemoryPlatformFile extends fp.PlatformFile {
  _MemoryPlatformFile({required this.name, required Uint8List bytes}) : _bytes = Uint8List.fromList(bytes);

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Uri get uri => Uri.dataFromBytes(_bytes);

  @override
  XFile get xFile => XFile.fromData(_bytes, name: name);

  @override
  int? lengthSync() => _bytes.length;

  @override
  Future<int?> length() async => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

class _FakeFilePickerPlatform extends fp.FilePickerPlatform {
  fp.PlatformFile? nextFile;
  int pickCalls = 0;

  @override
  Future<fp.PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    fp.FileType type = fp.FileType.any,
    List<String>? allowedExtensions,
    Function(fp.FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    fp.AndroidOptions androidOptions = const fp.AndroidOptions(),
    fp.DarwinOptions darwinOptions = const fp.DarwinOptions(),
    fp.WindowsOptions windowsOptions = const fp.WindowsOptions(),
    fp.LinuxOptions linuxOptions = const fp.LinuxOptions(),
    fp.WebOptions webOptions = const fp.WebOptions(),
  }) async {
    pickCalls++;
    return nextFile;
  }
}

class _RecordingMediaStore extends NativeMediaStore {
  final List<({String fileName, Uint8List? bytes, String? mimeType})> savedFiles = [];

  @override
  Future<String?> saveOrDownloadFile({
    required String fileName,
    Uint8List? bytes,
    String? sourceLocalPath,
    Uri? remoteUrl,
    String? mimeType,
  }) async {
    savedFiles.add((fileName: fileName, bytes: bytes, mimeType: mimeType));
    return fileName;
  }
}

class _FakeDeviceInfoPlatform extends DeviceInfoPlatform {
  _FakeDeviceInfoPlatform(this._info);

  final BaseDeviceInfo _info;

  @override
  Future<BaseDeviceInfo> deviceInfo() async => _info;
}

Widget _wrapApp(Widget home, {Size? size, TextScaler textScaler = TextScaler.noScaling}) {
  return GetMaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.light(useMaterial3: true),
    home: MediaQuery(
      data: MediaQueryData(size: size ?? const Size(600, 900), textScaler: textScaler),
      child: Scaffold(body: home),
    ),
  );
}

ThemeStruct _makeCustomTheme(String name, {Brightness brightness = Brightness.dark, Color primary = const Color(0xFF8A2BE2)}) {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(primary: primary),
    textTheme: Typography.englishLike2021.merge(
      brightness == Brightness.dark ? Typography.whiteMountainView : Typography.blackMountainView,
    ),
  ).copyWith(
    extensions: [
      const BubbleColors(
        iMessageBubbleColor: Color(0xFF112233),
        oniMessageBubbleColor: Color(0xFFFFFFFF),
        smsBubbleColor: Color(0xFF22AA44),
        onSmsBubbleColor: Color(0xFF000000),
        receivedBubbleColor: Color(0xFF444444),
        onReceivedBubbleColor: Color(0xFFEEEEEE),
      ),
      BubbleText(
        bubbleText: Typography.englishLike2021.bodyMedium!.copyWith(
          fontSize: 17,
          color: brightness == Brightness.dark ? Colors.white : Colors.black,
        ),
      ),
    ],
  );
  return ThemeStruct(name: name, themeData: base, gradientBg: true, googleFont: 'Default');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // PART 1: Google OAuth Helpers & GoogleOAuthFlowController
  // ===========================================================================
  group('OAuth helpers & GoogleOAuthFlowController', () {
    late SharedPreferencesService prefsSvc;
    late SettingsService settingsSvc;
    late HttpService httpSvc;
    late _RecordingHttpAdapter httpAdapter;
    late _FakeGoogleSignInPlatform fakeGsi;
    late GoogleSignInPlatform originalGsi;

    setUp(() async {
      await GetIt.I.reset();
      Get.testMode = true;
      Get.reset();
      setCapabilitiesForTesting(PlatformCapabilities.android());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      GetIt.I.registerSingleton<GlobalIsolate>(_FakeGlobalIsolate());

      httpSvc = HttpService();
      await httpSvc.init();
      httpSvc.dio.transformer = SyncTransformer();
      httpAdapter = _RecordingHttpAdapter((_) async => _jsonBody({'status': 200, 'data': {}}));
      httpSvc.dio.httpClientAdapter = httpAdapter;
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      originalGsi = GoogleSignInPlatform.instance;
      fakeGsi = _FakeGoogleSignInPlatform();
      GoogleSignInPlatform.instance = fakeGsi;
    });

    tearDown(() async {
      GoogleSignInPlatform.instance = originalGsi;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('io.invertase.flutter/desktop_webview_auth'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        null,
      );
      setCapabilitiesForTesting(null);
      Get.reset();
      await GetIt.I.reset();
    });

    test('GoogleOAuthException exposes userMessage and returns technicalMessage from toString()', () {
      const ex = GoogleOAuthException(
        userMessage: 'Friendly message',
        technicalMessage: 'Low-level technical detail',
      );
      expect(ex.userMessage, 'Friendly message');
      expect(ex.technicalMessage, 'Low-level technical detail');
      expect(ex.toString(), 'Low-level technical detail');
    });

    testWidgets('googleOAuth (Android) uses lightweight session when available and reports stages in order',
        (tester) async {
      fakeGsi.onLightweight = () async => _fakeAuthResults();
      fakeGsi.onClientAuth = (params) async {
        expect(params.request.promptIfUnauthorized, isFalse);
        return const ClientAuthorizationTokenData(accessToken: 'lightweight-access-token');
      };

      late BuildContext ctx;
      await tester.pumpWidget(_wrapApp(Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      })));

      final stages = <String>[];
      final token = await googleOAuth(ctx, onStageChanged: stages.add);

      expect(token, 'lightweight-access-token');
      expect(stages, [
        'Initializing Google Sign-In',
        'Checking for an existing Google session',
        'Authorizing Google API scopes',
      ]);
      expect(fakeGsi.initCalls, hasLength(1));
      expect(fakeGsi.initCalls.single.clientId, isNull);
      expect(fakeGsi.initCalls.single.serverClientId, isNotNull);
      expect(fakeGsi.lightweightCalls, 1);
      expect(fakeGsi.signOutCalls, 0);
      expect(fakeGsi.authenticateCalls, isEmpty);
    });

    testWidgets('googleOAuth (Android) falls back to interactive sign-in & authorizeScopes, and honors forceAccountPicker',
        (tester) async {
      fakeGsi.onLightweight = () async => null;
      fakeGsi.onAuthenticate = (_) async => _fakeAuthResults(email: 'second@example.com');
      fakeGsi.onClientAuth = (params) async {
        if (!params.request.promptIfUnauthorized) return null;
        return const ClientAuthorizationTokenData(accessToken: 'interactive-token');
      };

      late BuildContext ctx;
      await tester.pumpWidget(_wrapApp(Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      })));

      // Interactive fallback when lightweight returns null
      final stages1 = <String>[];
      final token1 = await googleOAuth(ctx, onStageChanged: stages1.add);
      expect(token1, 'interactive-token');
      expect(stages1, [
        'Initializing Google Sign-In',
        'Checking for an existing Google session',
        'Preparing Google account chooser',
        'Opening Google sign-in popup',
        'Authorizing Google API scopes',
      ]);
      expect(fakeGsi.signOutCalls, 1);
      expect(fakeGsi.authenticateCalls, hasLength(1));
      expect(fakeGsi.clientAuthCalls.map((c) => c.request.promptIfUnauthorized), [false, true]);

      // forceAccountPicker skips lightweight authentication entirely
      final stages2 = <String>[];
      final token2 = await googleOAuth(ctx, onStageChanged: stages2.add, forceAccountPicker: true);
      expect(token2, 'interactive-token');
      expect(stages2, [
        'Initializing Google Sign-In',
        'Resetting Google session',
        'Opening Google sign-in popup',
        'Authorizing Google API scopes',
      ]);
      expect(fakeGsi.lightweightCalls, 1); // unchanged
      expect(fakeGsi.signOutCalls, 2);
    });

    testWidgets('googleOAuth (Web) shows Important Notice dialog and passes web clientId', (tester) async {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      fakeGsi.onLightweight = () async => _fakeAuthResults();
      fakeGsi.onClientAuth = (_) async => const ClientAuthorizationTokenData(accessToken: 'web-token');

      late BuildContext ctx;
      await tester.pumpWidget(_wrapApp(Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      })));

      final future = googleOAuth(ctx);
      await tester.pumpAndSettle();

      expect(find.text('Important Notice'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      final token = await future;
      expect(token, 'web-token');
      expect(fakeGsi.initCalls.single.clientId, isNotNull);
      expect(fakeGsi.initCalls.single.serverClientId, isNull);
    });

    testWidgets('googleOAuth classifies cancel, scope denial, empty token, and desktop OAuth errors cleanly',
        (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(_wrapApp(Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      })));

      // 1. Canceled interactive sign-in
      fakeGsi.onLightweight = () async => null;
      fakeGsi.onAuthenticate = (_) async => throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'User closed dialog',
      );
      await expectLater(
        () => googleOAuth(ctx),
        throwsA(
          isA<GoogleOAuthException>().having(
            (e) => e.userMessage,
            'userMessage',
            'Google sign-in was canceled or could not be started. Please try again.',
          ),
        ),
      );

      // 2. Scope authorization returns empty access token -> permission denied message
      fakeGsi.onLightweight = () async => _fakeAuthResults();
      fakeGsi.onClientAuth = (_) async => const ClientAuthorizationTokenData(accessToken: '');
      await expectLater(
        () => googleOAuth(ctx),
        throwsA(
          isA<GoogleOAuthException>().having(
            (e) => e.userMessage,
            'userMessage',
            'Google sign-in succeeded, but required Google permissions were not granted.',
          ),
        ),
      );

      // 3. Desktop OAuth flow via MethodChannel (success + canceled)
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      await prefsSvc.desktop.setWindowDimensions(width: 1000, height: 800);

      const authChannel = MethodChannel('io.invertase.flutter/desktop_webview_auth');
      const windowChannel = MethodChannel('window_manager');
      int windowShowCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        windowChannel,
        (call) async {
          if (call.method == 'isMinimized') return false;
          if (call.method == 'show') windowShowCalls++;
          return null;
        },
      );

      // Success callback with access_token in fragment
      Map<dynamic, dynamic>? capturedSignInArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        authChannel,
        (call) async {
          if (call.method == 'signIn') {
            capturedSignInArgs = call.arguments as Map<dynamic, dynamic>;
            scheduleMicrotask(() async {
              await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
                authChannel.name,
                const StandardMethodCodec().encodeMethodCall(
                  const MethodCall('onCallbackUrlReceived', {
                    'flow': 'signIn',
                    'url': 'http://localhost:8641/oauth/callback#access_token=desktop-tok-999&token_type=Bearer',
                  }),
                ),
                (_) {},
              );
            });
          }
          return null;
        },
      );

      final desktopStages = <String>[];
      final desktopToken = await googleOAuth(ctx, onStageChanged: desktopStages.add);
      expect(desktopToken, 'desktop-tok-999');
      expect(desktopStages, ['Opening Google sign-in window']);
      expect(capturedSignInArgs?['width'], 900);
      expect(capturedSignInArgs?['height'], 720);
      // Flush the 500ms Future.delayed windowManager.show() timer
      await tester.pump(const Duration(milliseconds: 600));
      expect(windowShowCalls, 1);

      // Dismissed desktop window -> throws GoogleOAuthException
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        authChannel,
        (call) async {
          if (call.method == 'signIn') {
            scheduleMicrotask(() async {
              await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
                authChannel.name,
                const StandardMethodCodec().encodeMethodCall(
                  const MethodCall('onDismissed', {'flow': 'signIn'}),
                ),
                (_) {},
              );
            });
          }
          return null;
        },
      );

      await expectLater(
        () => googleOAuth(ctx),
        throwsA(
          isA<GoogleOAuthException>().having(
            (e) => e.userMessage,
            'userMessage',
            'Google sign-in could not be completed. Please try again.',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
    });

    test('forgetGoogleOAuthSession signs out on Android/Web, swallows errors, and is a no-op on desktop', () async {
      // Android signs out cleanly
      setCapabilitiesForTesting(PlatformCapabilities.android());
      await forgetGoogleOAuthSession();
      expect(fakeGsi.initCalls, hasLength(1));
      expect(fakeGsi.signOutCalls, 1);

      // Errors during signOut are swallowed
      fakeGsi.onSignOut = () async => throw Exception('SDK failure');
      await expectLater(forgetGoogleOAuthSession(), completes);

      // Desktop is a no-op
      fakeGsi.initCalls.clear();
      fakeGsi.signOutCalls = 0;
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      await forgetGoogleOAuthSession();
      expect(fakeGsi.initCalls, isEmpty);
      expect(fakeGsi.signOutCalls, 0);
    });

    test('fetchFirebaseProjects resolves RTDB & Firestore projects, skips null URLs, and handles failures', () async {
      // Mixed RTDB + Firestore + project with null serverUrl + failing project
      httpAdapter.handler = (options) async {
        if (options.path.contains('firebase.googleapis.com/v1beta1/projects')) {
          return _jsonBody({
            'results': [
              {
                'projectId': 'proj-rtdb',
                'displayName': 'RTDB Server',
                'resources': {'realtimeDatabaseInstance': 'proj-rtdb-default-rtdb'},
              },
              {
                'projectId': 'proj-cf',
                'displayName': 'Firestore Server',
                'resources': <String, dynamic>{},
              },
              {
                'projectId': 'proj-null-url',
                'displayName': 'Empty URL Server',
                'resources': {'realtimeDatabaseInstance': 'proj-empty-rtdb'},
              },
              {
                'projectId': 'proj-broken',
                'displayName': 'Broken Server',
                'resources': <String, dynamic>{},
              },
            ],
          });
        }
        if (options.path.contains('proj-rtdb-default-rtdb.firebaseio.com')) {
          return _jsonBody({'serverUrl': 'https://rtdb.example.com'});
        }
        if (options.path.contains('proj-empty-rtdb.firebaseio.com')) {
          return _jsonBody({'serverUrl': null});
        }
        if (options.path.contains('/projects/proj-cf/')) {
          return _jsonBody({
            'fields': {
              'serverUrl': {'stringValue': 'https://cf.example.com'},
            },
          });
        }
        if (options.path.contains('/projects/proj-broken/')) {
          return _jsonBody({'error': 'not found'}, statusCode: 404);
        }
        return _jsonBody({}, statusCode: 404);
      };

      final projects = await fetchFirebaseProjects('tok-1');
      expect(projects.map((p) => p['projectId']).toList(), ['proj-rtdb', 'proj-cf']);
      expect(projects[0]['serverUrl'], 'https://rtdb.example.com');
      expect(projects[1]['serverUrl'], 'https://cf.example.com');

      // Empty results array returns empty list
      httpAdapter.handler = (_) async => _jsonBody({'results': <Map<String, dynamic>>[]});
      expect(await fetchFirebaseProjects('tok-1'), isEmpty);

      // Every project fails -> throws GoogleOAuthException
      httpAdapter.handler = (options) async {
        if (options.path.contains('firebase.googleapis.com')) {
          return _jsonBody({
            'results': [
              {'projectId': 'p-err', 'displayName': 'Err', 'resources': <String, dynamic>{}},
            ],
          });
        }
        return _jsonBody({'error': 'permission denied'}, statusCode: 403);
      };
      await expectLater(
        () => fetchFirebaseProjects('tok-1'),
        throwsA(
          isA<GoogleOAuthException>().having(
            (e) => e.userMessage,
            'userMessage',
            contains("couldn't load your Firebase projects"),
          ),
        ),
      );

      // Account with zero Firebase projects (`{}` without 'results') returns [].
      httpAdapter.handler = (_) async => _jsonBody(<String, dynamic>{});
      expect(await fetchFirebaseProjects('tok-1'), isEmpty);

      // Project entry omitting `resources` falls through cleanly to Firestore lookup.
      httpAdapter.handler = (options) async {
        if (options.path.contains('firebase.googleapis.com')) {
          return _jsonBody({
            'results': [
              {'projectId': 'proj-no-resources', 'displayName': 'No Resources'},
            ],
          });
        }
        return _jsonBody({
          'fields': {
            'serverUrl': {'stringValue': 'https://fallback.example.com'},
          },
        });
      };
      final fallbackProjects = await fetchFirebaseProjects('tok-1');
      expect(fallbackProjects, hasLength(1));
      expect(fallbackProjects.single['serverUrl'], 'https://fallback.example.com');
    });

    testWidgets(
      'GoogleOAuthFlowController handles happy path, re-entrancy guard, error cleanup, retryConnections, and chooseDifferentAccount',
      (tester) async {
        late BuildContext ctx;
        await tester.pumpWidget(_wrapApp(Builder(builder: (c) {
          ctx = c;
          return const SizedBox.shrink();
        })));

        final controller = GoogleOAuthFlowController();
        final errors = <String>[];

        fakeGsi.onLightweight = () async => _fakeAuthResults();
        fakeGsi.onClientAuth = (_) async => const ClientAuthorizationTokenData(accessToken: 'tok-ok');

        httpAdapter.handler = (options) async {
          if (options.path.contains('oauth2/v1/userinfo')) {
            return _jsonBody({'name': 'Alice Smith', 'picture': 'https://example.com/alice.png'});
          }
          if (options.path.contains('firebase.googleapis.com')) {
            return _jsonBody({
              'results': [
                {
                  'projectId': 'p1',
                  'displayName': 'Home Mac',
                  'resources': {'realtimeDatabaseInstance': 'p1-rtdb'},
                },
                {
                  'projectId': 'p2',
                  'displayName': 'Work Mac',
                  'resources': {'realtimeDatabaseInstance': 'p2-rtdb'},
                },
              ],
            });
          }
          if (options.path.contains('p1-rtdb')) return _jsonBody({'serverUrl': 'https://home.example.com'});
          if (options.path.contains('p2-rtdb')) return _jsonBody({'serverUrl': 'https://work.example.com'});
          return _jsonBody({}, statusCode: 404);
        };

        Future<void> runSignIn() => tester.runAsync(() => controller.handleGoogleSignIn(ctx, onError: errors.add));

        // 1. Happy path
        await runSignIn();
        expect(errors, ['']); // cleared error at start, no failure
        expect(controller.token.value, 'tok-ok');
        expect(controller.googleName.value, 'Alice Smith');
        expect(controller.googlePicture.value, 'https://example.com/alice.png');
        expect(controller.usableProjects, hasLength(2));
        expect(controller.triedConnecting.map((r) => r.value), [false, false]);
        expect(controller.reachable.map((r) => r.value), [false, false]);
        expect(controller.fetchingFirebase.value, isFalse);
        expect(controller.googleSignInInFlight.value, isFalse);
        expect(controller.googleSignInStatus.value, isEmpty);

        // 2. retryConnections resets all triedConnecting flags back to false
        controller.triedConnecting[0].value = true;
        controller.triedConnecting[1].value = true;
        controller.retryConnections();
        expect(controller.triedConnecting.map((r) => r.value), [false, false]);

        // 3. Re-entrancy guard prevents overlapping sign-ins
        controller.googleSignInInFlight.value = true;
        final callsBefore = fakeGsi.initCalls.length;
        await runSignIn();
        expect(fakeGsi.initCalls.length, callsBefore);
        controller.googleSignInInFlight.value = false;

        // 4. chooseDifferentAccount forces picker, forgets SDK session, and clears state
        await tester.runAsync(controller.chooseDifferentAccount);
        expect(controller.forceGoogleAccountPicker.value, isTrue);
        expect(controller.token.value, isNull);
        expect(controller.googleName.value, isNull);
        expect(controller.googlePicture.value, isNull);
        expect(controller.usableProjects, isEmpty);
        expect(controller.triedConnecting, isEmpty);
        expect(controller.reachable, isEmpty);
        expect(fakeGsi.signOutCalls, 1);

        // Next sign-in with forceGoogleAccountPicker=true fails -> preserves forceGoogleAccountPicker=true
        fakeGsi.onAuthenticate = (_) async => throw const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
        );
        errors.clear();
        await runSignIn();
        expect(errors, ['', 'Google sign-in was canceled or could not be started. Please try again.']);
        expect(controller.forceGoogleAccountPicker.value, isTrue);
        expect(controller.token.value, isNull);

        // Retry succeeds -> resets forceGoogleAccountPicker back to false
        fakeGsi.onAuthenticate = (_) async => _fakeAuthResults(email: 'other@example.com');
        errors.clear();
        await runSignIn();
        expect(errors, ['']);
        expect(controller.forceGoogleAccountPicker.value, isFalse);
        expect(controller.token.value, 'tok-ok');

        // 5. Account details failure clears session data and surfaces specific error
        httpAdapter.handler = (options) async {
          if (options.path.contains('oauth2/v1/userinfo')) {
            return _jsonBody({'error': 'unauthorized'}, statusCode: 401);
          }
          return _jsonBody({});
        };
        errors.clear();
        await runSignIn();
        expect(errors, ['', "Signed in, but we couldn't load your Google account details. Please try again."]);
        expect(controller.token.value, isNull);
        expect(controller.googleName.value, isNull);
        expect(controller.googleSignInInFlight.value, isFalse);

        // 6. Unexpected non-GoogleOAuthException error hits generic catch and clears session data
        fakeGsi.onLightweight = () async => throw const GoogleSignInException(
          code: GoogleSignInExceptionCode.clientConfigurationError,
          description: 'Bad config',
        );
        errors.clear();
        await runSignIn();
        expect(errors, ['', 'Google sign-in failed. Please try again.']);
        expect(controller.token.value, isNull);
        expect(controller.googleSignInInFlight.value, isFalse);
      },
    );

    testWidgets('requestPassword disables OK while empty, ignores cancel, and invokes connect on submit',
        (tester) async {
      final calls = <(String, String)>[];
      late BuildContext ctx;
      await tester.pumpWidget(_wrapApp(Builder(builder: (c) {
        ctx = c;
        return const SizedBox.shrink();
      })));

      // 1. Open dialog, try tapping disabled OK, then Cancel -> connect NOT called
      final f1 = requestPassword(ctx, 'https://srv.example.com', (u, p) async => calls.add((u, p)));
      await tester.pumpAndSettle();
      expect(find.text('Enter Server Password'), findsOneWidget);

      await tester.tap(find.text('OK'), warnIfMissed: false);
      await tester.pump();
      expect(find.text('Enter Server Password'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await f1;
      expect(calls, isEmpty);

      // 2. Open dialog, enter password, tap OK -> connect called with exact credentials
      final f2 = requestPassword(ctx, 'https://srv.example.com', (u, p) async => calls.add((u, p)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'my-secret-pw');
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await f2;
      expect(calls, [('https://srv.example.com', 'my-secret-pw')]);
    });
  });

  // ===========================================================================
  // PART 2: ServerCredentials & ErrorText (Setup / Onboarding)
  // ===========================================================================
  group('ServerCredentials & ErrorText', () {
    late Directory tempDir;
    late SharedPreferencesService prefsSvc;
    late SettingsService settingsSvc;
    late HttpService httpSvc;
    late _RecordingHttpAdapter httpAdapter;
    late _RecordingSocketService socketSvc;
    late SetupViewController setupController;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_server_creds_');
      await GetIt.I.reset();
      Get.testMode = true;
      Get.reset();

      // Desktop macOS preset keeps capabilities clean (no camera scanner, no Android FCM dialog)
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);
      GetIt.I.registerSingleton<GlobalIsolate>(_FakeGlobalIsolate());
      GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

      await Database.init(testOverride: AppDatabase.inMemory());

      httpSvc = HttpService();
      await httpSvc.init();
      httpSvc.dio.transformer = SyncTransformer();
      httpAdapter = _RecordingHttpAdapter((_) async => _jsonBody({'status': 200, 'data': {}}));
      httpSvc.dio.httpClientAdapter = httpAdapter;
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      socketSvc = _RecordingSocketService();
      GetIt.I.registerSingleton<SocketService>(socketSvc);

      setupController = Get.put(SetupViewController(), permanent: true);
      // Place ServerCredentials at pageOfNoReturn so goToNextPage() advances PageView
      setupController.currentPage = setupController.pageOfNoReturn;
    });

    tearDown(() async {
      if (Get.isRegistered<SetupViewController>()) {
        Get.delete<SetupViewController>(force: true);
      }
      await Database.close();
      setCapabilitiesForTesting(null);
      Get.reset();
      await GetIt.I.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Widget buildCredentialsHost(WidgetTester tester) {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      return _wrapApp(
        PageView(
          controller: setupController.pageController,
          children: const [
            ServerCredentials(),
            Center(child: Text('Next Setup Page')),
          ],
        ),
        size: const Size(1200, 1000),
        // Flutter test Ahem font has wide 1:1 glyphs that slightly overflow fixed-width 200px buttons
        textScaler: const TextScaler.linear(0.8),
      );
    }

    Future<void> openManualAndSubmit(WidgetTester tester, {required String url, required String password}) async {
      if (find.text('Manual entry').evaluate().isNotEmpty && find.text('Connect').evaluate().isEmpty) {
        await tester.tap(find.text('Manual entry'));
        await tester.pumpAndSettle();
      }
      final urlField = find.widgetWithText(TextField, 'URL');
      final passField = find.widgetWithText(TextField, 'Password');
      await tester.enterText(urlField, url);
      await tester.enterText(passField, password);
      await tester.pump();
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
    }

    testWidgets('ErrorText reacts to SetupViewController.updateConnectError and hides when cleared', (tester) async {
      await tester.pumpWidget(_wrapApp(ErrorText(parentController: setupController)));
      expect(find.byType(Text), findsNothing);

      setupController.updateConnectError('Authentication failed. Incorrect password!');
      await tester.pump();
      expect(find.text('Authentication failed. Incorrect password!'), findsOneWidget);

      setupController.updateConnectError('');
      await tester.pump();
      expect(find.text('Authentication failed. Incorrect password!'), findsNothing);
    });

    testWidgets('manual entry toggles form visibility, password obscurity, and Cancel', (tester) async {
      await tester.pumpWidget(buildCredentialsHost(tester));
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Manual entry'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'URL'), findsNothing);

      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'URL'), findsOneWidget);
      final passFinder = find.widgetWithText(TextField, 'Password');
      expect(passFinder, findsOneWidget);
      expect(tester.widget<TextField>(passFinder).obscureText, isTrue);

      // Toggle visibility icon
      await tester.tap(find.byIcon(Icons.visibility_off));
      await tester.pump();
      expect(tester.widget<TextField>(passFinder).obscureText, isFalse);

      // Cancel returns to login buttons
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'URL'), findsNothing);
    });

    testWidgets('rejects invalid URLs and missing passwords without probing server', (tester) async {
      await tester.pumpWidget(buildCredentialsHost(tester));

      // Invalid URL scheme
      await openManualAndSubmit(tester, url: 'ftp://bad.example.com', password: 'secret');
      expect(find.text('Please enter a valid URL and password!'), findsOneWidget);
      expect(httpAdapter.requests, isEmpty);

      // JavaScript URI
      await openManualAndSubmit(tester, url: 'javascript:alert(1)', password: 'secret');
      expect(find.text('Please enter a valid URL and password!'), findsOneWidget);
      expect(httpAdapter.requests, isEmpty);

      // Missing password with valid URL
      await openManualAndSubmit(tester, url: 'https://bb.example.com', password: '');
      expect(find.text('Please enter a valid URL and password!'), findsOneWidget);
      expect(httpAdapter.requests, isEmpty);
    });

    testWidgets('handles 401 unauthorized, 403 forbidden, unreachable server, and tunnel without Firebase',
        (tester) async {
      await tester.pumpWidget(buildCredentialsHost(tester));

      // 1. 401 Unauthorized -> specific incorrect-password message + forgetConnection
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) {
          return _jsonBody({'status': 401, 'error': {'message': 'Unauthorized'}}, statusCode: 401);
        }
        return _jsonBody({'status': 401}, statusCode: 401);
      };

      await openManualAndSubmit(tester, url: '192.168.1.50:1234/', password: 'wrong');
      expect(find.text('Authentication failed. Incorrect password!'), findsOneWidget);
      expect(socketSvc.forgetConnectionCalls, 1);
      // Confirm scheme-less address with trailing slash was sanitized to http://192.168.1.50:1234 before probe
      expect(httpAdapter.requests.first.uri.toString(), startsWith('http://192.168.1.50:1234/api/v1/server/info'));
      expect(find.text('Next Setup Page'), findsNothing);

      // 2. 403 Forbidden -> falls into statusCode != 200 unreachable/connect error + forgetConnection
      httpAdapter.requests.clear();
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) {
          return _jsonBody({'status': 403, 'error': {'message': 'Forbidden'}}, statusCode: 403);
        }
        return _jsonBody({'status': 403}, statusCode: 403);
      };

      await openManualAndSubmit(tester, url: 'https://proxy.example.com', password: 'secret');
      expect(
        find.text(
          "Failed to connect to https://proxy.example.com! Please ensure your Server's URL is accessible from your device.",
        ),
        findsOneWidget,
      );
      expect(socketSvc.forgetConnectionCalls, 2);
      expect(find.text('Next Setup Page'), findsNothing);

      // 3. Unreachable server (network exception) -> connection failure error + forgetConnection
      httpAdapter.handler = (options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          error: const SocketException('Connection refused'),
        );
      };

      await openManualAndSubmit(tester, url: '10.0.0.99:1234', password: 'secret');
      expect(
        find.text(
          "Failed to connect to http://10.0.0.99:1234! Please ensure your Server's URL is accessible from your device.",
        ),
        findsOneWidget,
      );
      expect(socketSvc.forgetConnectionCalls, 3);
      expect(find.text('Next Setup Page'), findsNothing);

      // 4. Cloudflare / Ngrok tunnel URL with missing Firebase config -> requires Firebase
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) {
          return _jsonBody({'status': 200, 'data': {'server_version': '2.1.0'}});
        }
        if (options.path.endsWith('/api/v1/fcm/client')) {
          return _jsonBody({'status': 200, 'data': null});
        }
        return _jsonBody({'status': 200, 'data': {}});
      };

      await openManualAndSubmit(tester, url: 'demo.trycloudflare.com', password: 'secret');
      expect(find.text('Firebase is required when using Ngrok or Cloudflare!'), findsOneWidget);
      expect(settingsSvc.settings.serverAddress.value, 'https://demo.trycloudflare.com');
      expect(find.text('Next Setup Page'), findsNothing);
    });

    testWidgets('connects successfully on valid server + FCM, saves FCMData, restarts socket, and advances page',
        (tester) async {
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/server/info')) {
          return _jsonBody({'status': 200, 'data': {'server_version': '2.1.0'}});
        }
        if (options.path.endsWith('/api/v1/fcm/client')) {
          return _jsonBody({
            'status': 200,
            'data': {
              'project_info': {
                'project_number': '123456',
                'firebase_url': 'https://bb-test.firebaseio.com',
                'project_id': 'bb-test',
                'storage_bucket': 'bb-test.appspot.com',
              },
              'client': [
                {
                  'client_info': {
                    'mobilesdk_app_id': '1:123456:android:abc',
                    'android_client_info': {'package_name': 'com.bluebubbles.messaging'},
                  },
                  'oauth_client': [
                    {'client_id': 'oauth-client-id', 'client_type': 3},
                  ],
                  'api_key': [
                    {'current_key': 'api-key-xyz'},
                  ],
                },
              ],
            },
          });
        }
        return _jsonBody({'status': 200, 'data': {}});
      };

      await tester.pumpWidget(buildCredentialsHost(tester));
      await openManualAndSubmit(tester, url: '192.168.1.25:1234', password: 'good-password');

      expect(settingsSvc.settings.serverAddress.value, 'http://192.168.1.25:1234');
      expect(settingsSvc.settings.guidAuthKey.value, 'good-password');
      expect(settingsSvc.fcmData.projectID, 'bb-test');
      expect(settingsSvc.fcmData.apiKey, 'api-key-xyz');
      expect(socketSvc.restartSocketCalls, greaterThanOrEqualTo(1));
      expect(find.text('Next Setup Page'), findsOneWidget);
    });
  });

  // ===========================================================================
  // PART 3: BackupRestorePanel, Settings & Theme Backup/Restore JSON Fidelity
  // ===========================================================================
  group('Settings & Theme backup/restore logic and BackupRestorePanel widget flows', () {
    late Directory tempDir;
    late SharedPreferencesService prefsSvc;
    late SettingsService settingsSvc;
    late ThemesService themesSvc;
    late HttpService httpSvc;
    late _RecordingHttpAdapter httpAdapter;
    late _FakeFilePickerPlatform fakePicker;
    late fp.FilePickerPlatform originalPicker;
    late _RecordingMediaStore fakeMediaStore;
    late DeviceInfoPlatform originalDeviceInfo;
    late HandleService handleSvc;
    late ChatsService chatsSvc;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_backup_restore_');
      await GetIt.I.reset();
      Get.testMode = true;
      Get.reset();

      // Web capability preset avoids native bitsdojo_window FFI in showSnackbar
      // and routes local exports cleanly through MediaStoreSvc.saveOrDownloadFile.
      setCapabilitiesForTesting(PlatformCapabilities.web());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.serverAddress.value = 'https://backup.example.com';
      settingsSvc.settings.guidAuthKey.value = 'super-secret-guid';
      settingsSvc.settings.customHeaders.value = {'X-Custom': 'keep-me'};
      settingsSvc.settings.finishedSetup.value = true;
      settingsSvc.settings.skin.value = Skins.Material;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);
      GetIt.I.registerSingleton<GlobalIsolate>(_FakeGlobalIsolate());
      GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

      await Database.init(testOverride: AppDatabase.inMemory());

      themesSvc = ThemesService();
      await themesSvc.init();
      GetIt.I.registerSingleton<ThemesService>(themesSvc);

      fakeMediaStore = _RecordingMediaStore();
      GetIt.I.registerSingleton<MediaStore>(fakeMediaStore);

      handleSvc = HandleService()..init();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      chatsSvc = ChatsService();
      chatsSvc.loadedAllChats.complete();
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);

      httpSvc = HttpService();
      await httpSvc.init();
      httpSvc.dio.transformer = SyncTransformer();
      httpAdapter = _RecordingHttpAdapter((options) async {
        if (options.path.endsWith('/api/v1/backup/settings') && options.method == 'GET') {
          return _jsonBody({'status': 200, 'data': <Map<String, dynamic>>[]});
        }
        if (options.path.endsWith('/api/v1/backup/theme') && options.method == 'GET') {
          return _jsonBody({'status': 200, 'data': <Map<String, dynamic>>[]});
        }
        return _jsonBody({'status': 200, 'data': {}});
      });
      httpSvc.dio.httpClientAdapter = httpAdapter;
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      originalPicker = fp.FilePickerPlatform.instance;
      fakePicker = _FakeFilePickerPlatform();
      fp.FilePickerPlatform.instance = fakePicker;

      originalDeviceInfo = DeviceInfoPlatform.instance;
      DeviceInfoPlatform.instance = _FakeDeviceInfoPlatform(
        WebBrowserInfo(
          appCodeName: 'Mozilla',
          appName: 'Netscape',
          appVersion: '5.0',
          deviceMemory: 8,
          language: 'en-US',
          languages: const ['en-US'],
          platform: 'MacIntel',
          product: 'Gecko',
          productSub: '20030107',
          userAgent: 'Mozilla/5.0 Chrome/120.0.0.0',
          vendor: 'Google Inc.',
          vendorSub: '',
          maxTouchPoints: 0,
          hardwareConcurrency: 8,
        ),
      );
    });

    tearDown(() async {
      fp.FilePickerPlatform.instance = originalPicker;
      DeviceInfoPlatform.instance = originalDeviceInfo;
      chatsSvc.close();
      handleSvc.close();
      await Database.close();
      setCapabilitiesForTesting(null);
      Get.reset();
      await GetIt.I.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<void> flushSnackbars(WidgetTester tester) async {
      // Drain up to two queued GetX snackbars (each needs its display timer + dismiss animation settled).
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    test('Settings toMap/updateFromMap round-trip strips & protects deviceLocalKeys and ignores unknown extra keys', () {
      // Configure non-default portable & device-local values
      final s = settingsSvc.settings;
      s.autoDownload.value = false;
      s.denseChatTiles.value = true;
      s.sendDelay.value = 5;
      s.userName.value = 'Zach';
      s.skin.value = Skins.Samsung;
      s.theme.value = ThemeMode.dark;
      s.linkPreviewPolicy.value = LinkPreviewPolicy.never;
      s.savedChatFilters.value = {'read': 'unread'};
      s.use24HrFormat.value = true;

      // Export with includeAll: false (backup mode)
      final exported = s.toMap(includeAll: false);
      for (final localKey in Settings.deviceLocalKeys) {
        expect(exported.containsKey(localKey), isFalse, reason: '$localKey must be omitted from backups');
      }

      // Mutate current settings to different values, keeping device-local credentials distinct
      s.autoDownload.value = true;
      s.denseChatTiles.value = false;
      s.sendDelay.value = 0;
      s.userName.value = 'SomeoneElse';
      s.skin.value = Skins.iOS;
      s.theme.value = ThemeMode.light;
      s.linkPreviewPolicy.value = LinkPreviewPolicy.always;
      s.savedChatFilters.value = {};
      s.use24HrFormat.value = false;

      // Inject unknown future keys + attempt to smuggle deviceLocalKeys into backup JSON
      final payload = jsonDecode(
        jsonEncode({
          ...exported,
          'futureV9Toggle': true,
          'unknownNestedBlob': {'a': 1, 'b': ['x']},
          'serverAddress': 'https://evil.attacker.invalid',
          'guidAuthKey': 'hijacked-key',
          'customHeaders': {'X-Evil': '1'},
          'finishedSetup': false,
        }),
      ) as Map<String, dynamic>;

      Settings.updateFromMap(payload, includeAll: false, save: false);

      // Portable settings round-tripped faithfully
      expect(s.autoDownload.value, isFalse);
      expect(s.denseChatTiles.value, isTrue);
      expect(s.sendDelay.value, 5);
      expect(s.userName.value, 'Zach');
      expect(s.skin.value, Skins.Samsung);
      expect(s.theme.value, ThemeMode.dark);
      expect(s.linkPreviewPolicy.value, LinkPreviewPolicy.never);
      expect(s.savedChatFilters.value, {'read': 'unread'});
      expect(s.use24HrFormat.value, isTrue);

      // Device-local credentials were NOT overwritten
      expect(s.serverAddress.value, 'https://backup.example.com');
      expect(s.guidAuthKey.value, 'super-secret-guid');
      expect(s.customHeaders.value, {'X-Custom': 'keep-me'});
      expect(s.finishedSetup.value, isTrue);
    });

    test('Settings.updateFromMap preserves legacy migrations (fetchUrlPreviews, generateFakeMessageContent, useCustomTitleBar)',
        () {
      final s = settingsSvc.settings;

      // Legacy fetchUrlPreviews: false -> LinkPreviewPolicy.never; out-of-range linkPreviewPolicy falls back safely
      Settings.updateFromMap(
        {
          'fetchUrlPreviews': false,
          'generateFakeMessageContent': true,
          'useCustomTitleBar': false,
          'useWindowsAccent': true,
        },
        includeAll: false,
        save: false,
      );
      expect(s.linkPreviewPolicy.value, LinkPreviewPolicy.never);
      expect(s.hideMessageContent.value, isTrue);
      expect(s.titleBarStyle.value, BBTitleBarStyle.native);
      expect(s.useDesktopAccent.value, isTrue);

      // Out-of-range linkPreviewPolicy is guarded by _readLinkPreviewPolicy
      Settings.updateFromMap({'linkPreviewPolicy': 999}, includeAll: false, save: false);
      expect(s.linkPreviewPolicy.value, LinkPreviewPolicy.contactsOnly);

      // BUG: lib/database/global/settings.dart:555-755
      // Settings.updateFromMap mutates fields in-place without upfront validation or rollback,
      // and every enum except linkPreviewPolicy indexes `Enum.values[map[...]]` directly.
      // A wrong-typed value or future/out-of-range enum index throws mid-way and leaves
      // earlier fields mutated in memory!
      s.autoDownload.value = true;
      s.skin.value = Skins.iOS;
      expect(
        () => Settings.updateFromMap({'autoDownload': false, 'skin': 999}, includeAll: false, save: false),
        throwsRangeError,
      );
      // Demonstrates partial mutation bug: autoDownload was overwritten before `skin` threw
      expect(s.autoDownload.value, isFalse);
      expect(s.skin.value, Skins.iOS);
    });

    test('ThemeStruct toMap/fromMap round-trip preserves colors/fonts/bubble extensions, ignores extra keys, and rejects corrupt schema',
        () {
      final custom = _makeCustomTheme('Midnight Violet', brightness: Brightness.dark, primary: const Color(0xFF8A2BE2));
      final map = custom.toMap();

      // Forward-compatibility: unknown top-level and nested keys are safely ignored
      final withExtraKeys = jsonDecode(
        jsonEncode({
          ...map,
          'futureThemeVersion': 42,
          'data': {
            ...(map['data'] as Map<String, dynamic>),
            'experimentalMotion': {'spring': 0.5},
            'colorScheme': {
              ...((map['data'] as Map<String, dynamic>)['colorScheme'] as Map<String, dynamic>),
              'futureSurfaceRole': 0xFF123456,
            },
          },
        }),
      ) as Map<String, dynamic>;

      final restored = ThemeStruct.fromMap(withExtraKeys);
      expect(restored.name, 'Midnight Violet');
      expect(restored.gradientBg, isTrue);
      expect(restored.data.colorScheme.brightness, Brightness.dark);
      expect(restored.data.colorScheme.primary.toARGB32(), const Color(0xFF8A2BE2).toARGB32());
      final bubbles = restored.data.extensions[BubbleColors] as BubbleColors?;
      expect(bubbles?.iMessageBubbleColor?.toARGB32(), const Color(0xFF112233).toARGB32());
      expect(bubbles?.smsBubbleColor?.toARGB32(), const Color(0xFF22AA44).toARGB32());
      final bubbleText = restored.data.extensions[BubbleText] as BubbleText?;
      expect(bubbleText?.bubbleText.fontSize, 17);

      // Corrupt / missing-schema theme maps throw cleanly without silently producing invalid state
      expect(() => ThemeStruct.fromMap({'name': 'NoData'}), throwsA(isA<TypeError>()));
      expect(
        () => ThemeStruct.fromMap({'name': 'BadData', 'data': {'colorScheme': <String, dynamic>{}}}),
        throwsA(isA<TypeError>()),
      );
    });

    test('BackupRestoreActions fetches & sorts settings backups descending, handles server failures, and deletes items',
        () async {
      final settingsList = <Map<String, dynamic>>[];
      final themesList = <Map<String, dynamic>>[];

      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/backup/settings') && options.method == 'GET') {
          return _jsonBody({
            'status': 200,
            'data': [
              {'name': 'Old', 'timestamp': 1000},
              {'name': 'Newest', 'timestamp': 3000},
              {'name': 'Middle', 'timestamp': 2000},
            ],
          });
        }
        if (options.path.endsWith('/api/v1/backup/theme') && options.method == 'GET') {
          return _jsonBody({
            'status': 200,
            'data': [
              _makeCustomTheme('Cloud Theme').toMap(),
            ],
          });
        }
        return _jsonBody({'status': 200, 'data': {}});
      };

      final ok = await BackupRestoreActions.fetchBackups(settings: settingsList, themes: themesList);
      expect(ok, isTrue);
      expect(settingsList.map((e) => e['name']).toList(), ['Newest', 'Middle', 'Old']);
      expect(themesList.map((e) => e['name']).toList(), ['Cloud Theme']);

      // Deleting removes immediately from local list and sends fire-and-forget DELETE requests
      final deletesDone = Completer<void>();
      final deletedPaths = <String>[];
      httpAdapter.handler = (options) async {
        if (options.method == 'DELETE') {
          deletedPaths.add(options.path);
          if (deletedPaths.length == 2 && !deletesDone.isCompleted) {
            deletesDone.complete();
          }
        }
        return _jsonBody({'status': 200, 'data': {}});
      };
      BackupRestoreActions.deleteSettings(settings: settingsList, name: 'Middle');
      expect(settingsList.map((e) => e['name']).toList(), ['Newest', 'Old']);
      BackupRestoreActions.deleteTheme(themes: themesList, name: 'Cloud Theme');
      expect(themesList, isEmpty);
      await deletesDone.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(Duration.zero);
      expect(
        deletedPaths,
        containsAll(['https://backup.example.com/api/v1/backup/settings', 'https://backup.example.com/api/v1/backup/theme']),
      );

      // Server error returns false
      httpAdapter.handler = (_) async => _jsonBody({'status': 500}, statusCode: 500);
      expect(await BackupRestoreActions.fetchBackups(settings: settingsList, themes: themesList), isFalse);
    });

    test('PinnedChatsBackup & CustomGroupsBackup round-trip by participant address and report unmatched skips', () async {
      final chat = Chat(
        guid: 'iMessage;-;+15551234567',
        chatIdentifier: '+15551234567',
        style: 45,
        isPinned: true,
        pinIndex: 0,
        handles: [Handle(address: '+15551234567')],
      );
      final savedChat = await ChatRepo.upsertChat(chat, syncHandles: true);
      await chatsSvc.addChat(savedChat, immediate: true);

      // Export pinned chats
      final exportedPins = PinnedChatsBackup.exportList();
      expect(exportedPins, hasLength(1));
      expect(exportedPins.first['type'], 'dm');
      expect(exportedPins.first['participants'], ['+15551234567']);

      // Unpin via ChatsService then restore along with an unmatched entry
      await chatsSvc.setChatPinned(savedChat, false);
      expect(chatsSvc.pinnedChats, isEmpty);
      final pinResult = await PinnedChatsBackup.restore([
        ...exportedPins,
        {'type': 'dm', 'displayName': null, 'participants': ['+15550009999'], 'pinIndex': 1},
      ]);
      expect(pinResult.restored, hasLength(1));
      expect(pinResult.skipped, hasLength(1));
      expect(chatsSvc.pinnedChats.map((c) => c.guid), contains(savedChat.guid));
      expect((await ChatRepo.findByGuid(savedChat.guid))?.isPinned, isTrue);

      // Custom groups export, collision rename on restore, and unmatched chat skip
      await CustomGroupInterface.create(name: 'VIPs', chatGuids: [savedChat.guid]);
      final exportedGroups = await CustomGroupsBackup.exportList();
      expect(exportedGroups, hasLength(1));
      expect(exportedGroups.first['name'], 'VIPs');

      final groupResult = await CustomGroupsBackup.restore([
        ...exportedGroups,
        {
          'name': 'MissingMembers',
          'chats': [
            {'type': 'namedGroup', 'displayName': 'Ghost Group', 'participants': <String>[]},
          ],
        },
      ]);
      expect(groupResult.restored, contains('VIPs (renamed to "VIPs (1)")'));
      expect(groupResult.skipped, hasLength(1));
    });

    testWidgets('BackupRestorePanel renders offline banner when server is unreachable and empty states when reachable',
        (tester) async {
      // Unreachable server -> offline banner + fallback empty states
      httpAdapter.handler = (_) async => _jsonBody({'status': 500}, statusCode: 500);
      await tester.pumpWidget(_wrapApp(const BackupRestorePanel()));
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Couldn't reach the server, so cloud backups aren't available. You can still create and restore local backups.",
        ),
        findsOneWidget,
      );
      expect(find.text("Couldn't load server backups"), findsNWidgets(2));

      // Reachable server with no backups -> empty state copy
      httpAdapter.handler = (options) async {
        if (options.method == 'GET') return _jsonBody({'status': 200, 'data': <Map<String, dynamic>>[]});
        return _jsonBody({'status': 200, 'data': {}});
      };
      await tester.pumpWidget(_wrapApp(const BackupRestorePanel(key: ValueKey('online'))));
      await tester.pumpAndSettle();

      expect(find.text('No settings backups yet'), findsOneWidget);
      expect(find.text('No theme backups yet'), findsOneWidget);
    });

    testWidgets(
      'BackupRestorePanel local Settings export & restore round-trips JSON and handles corrupt/non-JSON/wrong-schema safely',
      (tester) async {
        // Set distinctive settings values before export
        settingsSvc.settings.denseChatTiles.value = true;
        settingsSvc.settings.sendDelay.value = 7;
        settingsSvc.settings.userName.value = 'ExportedUser';

        await tester.pumpWidget(_wrapApp(const BackupRestorePanel()));
        await tester.pumpAndSettle();

        // 1. Export Settings locally (first "Create New" button belongs to Settings Backups)
        await tester.tap(find.text('Create New').first);
        await tester.pumpAndSettle();
        expect(find.text('Choose Backup Location'), findsOneWidget);

        await tester.tap(find.text('Local'));
        await tester.pumpAndSettle();
        expect(find.text('Settings Backup Creation'), findsOneWidget);

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(fakeMediaStore.savedFiles, hasLength(1));
        final exported = fakeMediaStore.savedFiles.single;
        expect(exported.fileName, startsWith('BB-Settings-Web (chrome)'));
        expect(exported.mimeType, 'application/json');
        final exportedMap = jsonDecode(utf8.decode(exported.bytes!)) as Map<String, dynamic>;
        expect(exportedMap['denseChatTiles'], isTrue);
        expect(exportedMap['sendDelay'], 7);
        expect(exportedMap['userName'], 'ExportedUser');
        expect(exportedMap.containsKey('guidAuthKey'), isFalse);

        // 2. Change settings, then Restore Local using the exported JSON bytes (+ unknown extra keys)
        settingsSvc.settings.denseChatTiles.value = false;
        settingsSvc.settings.sendDelay.value = 0;
        settingsSvc.settings.userName.value = 'ModifiedUser';

        final enrichedBytes = Uint8List.fromList(
          utf8.encode(jsonEncode({...exportedMap, 'extraFutureKey': 'ignored-cleanly'})),
        );
        fakePicker.nextFile = _MemoryPlatformFile(name: 'backup.json', bytes: enrichedBytes);

        await tester.tap(find.text('Restore Local').first);
        await tester.pumpAndSettle();
        expect(find.text('Restore Settings?'), findsOneWidget);

        await tester.tap(find.text('Yes'));
        await tester.pumpAndSettle();
        await flushSnackbars(tester);

        expect(settingsSvc.settings.denseChatTiles.value, isTrue);
        expect(settingsSvc.settings.sendDelay.value, 7);
        expect(settingsSvc.settings.userName.value, 'ExportedUser');
        expect(settingsSvc.settings.guidAuthKey.value, 'super-secret-guid');

        // 3. Corrupt non-JSON input -> no crash, preserves existing settings
        fakePicker.nextFile = _MemoryPlatformFile(
          name: 'corrupt.json',
          bytes: Uint8List.fromList(utf8.encode('{{{ not valid json !!!')),
        );
        await tester.tap(find.text('Restore Local').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Yes'));
        await tester.pumpAndSettle();
        await flushSnackbars(tester);

        expect(settingsSvc.settings.denseChatTiles.value, isTrue);
        expect(settingsSvc.settings.sendDelay.value, 7);
        expect(settingsSvc.settings.userName.value, 'ExportedUser');

        // 4. Wrong top-level JSON schema (Array instead of Object) -> no crash, preserves existing settings
        fakePicker.nextFile = _MemoryPlatformFile(
          name: 'array.json',
          bytes: Uint8List.fromList(utf8.encode('[1, 2, 3]')),
        );
        await tester.tap(find.text('Restore Local').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Yes'));
        await tester.pumpAndSettle();
        await flushSnackbars(tester);

        expect(settingsSvc.settings.denseChatTiles.value, isTrue);
        expect(settingsSvc.settings.sendDelay.value, 7);
        expect(settingsSvc.settings.userName.value, 'ExportedUser');

        // 5. Wrong-typed field in Settings JSON (e.g. pinnedChats is a String instead of List)
        // Must reject before mutating existing Settings values.
        fakePicker.nextFile = _MemoryPlatformFile(
          name: 'bad_pinned.json',
          bytes: Uint8List.fromList(
            utf8.encode(jsonEncode({'sendDelay': 99, 'pinnedChats': 'not-a-list'})),
          ),
        );
        await tester.tap(find.text('Restore Local').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Yes'));
        await tester.pumpAndSettle();
        await flushSnackbars(tester);
        expect(settingsSvc.settings.sendDelay.value, 7);
      },
    );

    testWidgets(
      'BackupRestorePanel local Theme export & restore round-trips custom themes, skips presets, and handles corrupt input safely',
      (tester) async {
        // Save a custom theme into ThemesService / Drift
        final customTheme = _makeCustomTheme('Ocean Neon', brightness: Brightness.dark, primary: const Color(0xFF00B4D8));
        await themesSvc.saveTheme(customTheme);

        await tester.pumpWidget(_wrapApp(const BackupRestorePanel()));
        await tester.pumpAndSettle();

        // 1. Export Themes locally (second "Create New" button belongs to Theme Backups)
        await tester.tap(find.text('Create New').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Local'));
        await tester.pumpAndSettle();

        expect(fakeMediaStore.savedFiles, hasLength(1));
        final exported = fakeMediaStore.savedFiles.single;
        expect(exported.fileName, startsWith('BlueBubbles-theming-'));
        final exportedList = jsonDecode(utf8.decode(exported.bytes!)) as List<dynamic>;
        // Only custom themes are exported; preset themes are excluded
        expect(exportedList, hasLength(1));
        expect((exportedList.first as Map<String, dynamic>)['name'], 'Ocean Neon');

        // 2. Delete custom theme, then restore from JSON containing both a preset theme and the custom theme
        await themesSvc.deleteTheme('Ocean Neon');
        expect(themesSvc.findByName('Ocean Neon'), isNull);

        final presetMap = ThemesService.defaultThemes.first.toMap();
        final restoreBytes = Uint8List.fromList(utf8.encode(jsonEncode([presetMap, exportedList.first])));
        fakePicker.nextFile = _MemoryPlatformFile(name: 'themes.json', bytes: restoreBytes);

        await tester.tap(find.text('Restore Local').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Yes'));
        await tester.pumpAndSettle();
        await flushSnackbars(tester);

        final restored = themesSvc.findByName('Ocean Neon');
        expect(restored, isNotNull);
        expect(restored!.data.colorScheme.primary.toARGB32(), const Color(0xFF00B4D8).toARGB32());

        // 3. Corrupt non-JSON and wrong-schema (Object instead of List) theme files -> no crash, existing theme preserved
        for (final badPayload in ['not json {{{', '{"name": "SingleObjectNotList"}']) {
          fakePicker.nextFile = _MemoryPlatformFile(
            name: 'bad_theme.json',
            bytes: Uint8List.fromList(utf8.encode(badPayload)),
          );
          await tester.tap(find.text('Restore Local').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Yes'));
          await tester.pumpAndSettle();
          await flushSnackbars(tester);
        }

        expect(themesSvc.findByName('Ocean Neon'), isNotNull);
        expect(themesSvc.findByName('SingleObjectNotList'), isNull);
      },
    );

    testWidgets('BackupRestorePanel renders cloud settings/theme tiles and guards legacy incompatible theme backups',
        (tester) async {
      final cloudTheme = _makeCustomTheme('Cloud Sunset', brightness: Brightness.light);
      httpAdapter.handler = (options) async {
        if (options.path.endsWith('/api/v1/backup/settings') && options.method == 'GET') {
          return _jsonBody({
            'status': 200,
            'data': [
              {
                'name': 'Desktop Backup',
                // BUG: lib/app/layouts/settings/widgets/content/settings_tile.dart:95-96
                // Setting a non-empty `description` sets `isThreeLine: true` on SettingsTile,
                // which adds `EdgeInsets.only(bottom: 10)` around `trailing`, shrinking the
                // 56px ListTile trailing box to 46px and overflowing the 48px IconButton Row
                // by 2.0 pixels vertically.
                'timestamp': 1700000000000,
                'userName': 'CloudUser',
              },
            ],
          });
        }
        if (options.path.endsWith('/api/v1/backup/theme') && options.method == 'GET') {
          return _jsonBody({
            'status': 200,
            'data': [
              cloudTheme.toMap(),
              {'name': 'Legacy Theme'}, // missing 'data' key -> incompatible backup
            ],
          });
        }
        return _jsonBody({'status': 200, 'data': {}});
      };

      await tester.pumpWidget(_wrapApp(const BackupRestorePanel()));
      await tester.pumpAndSettle();

      expect(find.text('Desktop Backup'), findsOneWidget);
      expect(find.text('Cloud Sunset'), findsOneWidget);
      expect(find.text('Light theme'), findsOneWidget);
      expect(find.text('Legacy Theme'), findsOneWidget);
      expect(find.text('Incompatible backup!'), findsOneWidget);

      // Tapping incompatible legacy theme shows error snackbar without opening confirmation dialog
      await tester.tap(find.text('Legacy Theme'));
      await tester.pumpAndSettle();
      expect(find.text('Restore Backup?'), findsNothing);
      await flushSnackbars(tester);

      // Tapping cloud settings backup -> confirm Yes -> restores userName
      await tester.tap(find.text('Desktop Backup'));
      await tester.pumpAndSettle();
      expect(find.text('Restore Backup?'), findsOneWidget);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      await flushSnackbars(tester);
      expect(settingsSvc.settings.userName.value, 'CloudUser');
    });
  });
}
