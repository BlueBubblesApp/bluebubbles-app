import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/app/layouts/setup/pages/permissions/request_permissions.dart';
import 'package:bluebubbles/app/layouts/setup/pages/setup_checks/battery_optimization.dart';
import 'package:bluebubbles/app/layouts/setup/dialogs/failed_to_connect_dialog.dart';
import 'package:bluebubbles/app/layouts/setup/pages/sync/sync_settings.dart';
import 'package:bluebubbles/app/layouts/setup/pages/sync/server_credentials.dart';
import 'package:bluebubbles/app/layouts/setup/pages/setup_checks/mac_setup_check.dart';
import 'package:bluebubbles/app/layouts/setup/pages/sync/sync_progress.dart';
import 'package:bluebubbles/app/layouts/setup/pages/welcome/welcome_page.dart';
import 'package:bluebubbles/app/wrappers/stateful_boilerplate.dart';
import 'package:bluebubbles/helpers/backend/settings_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:get/get.dart';

class SetupViewController extends StatefulController {
  SetupViewController({this.resyncOnly = false});

  final bool resyncOnly;
  final pageController = PageController(initialPage: 0);
  int currentPage = 1;
  int numberToDownload = 25;
  bool skipEmptyChats = true;
  bool saveToDownloads = false;
  bool syncGroupChatIcons = false;
  int? syncTimeFilter = 15552000000; // 6 months in milliseconds (default)
  String error = "";
  bool obscurePass = true;

  int get pageOfNoReturn => resyncOnly ? 1 : (Capabilities.hasSmsAndMobilePermissions ? 5 : 3);

  int get totalPages => resyncOnly ? 2 : (Capabilities.hasSmsAndMobilePermissions ? 7 : 5);

  void updatePage(int newPage) {
    currentPage = newPage;
    updateWidgets<PageNumber>(newPage);
  }

  void updateNumberToDownload(int num) {
    numberToDownload = num;
    updateWidgets<NumberOfMessagesText>(num);
  }

  void updateConnectError(String newError) {
    error = newError;
    updateWidgets<ErrorText>(newError);
  }
}

class SetupView extends StatefulWidget {
  const SetupView({super.key, this.resyncOnly = false});

  /// When true, renders only the sync portion of onboarding (`SyncSettings` →
  /// `SyncProgress`) so the user can resync from their already-configured
  /// server without touching existing preferences, credentials, themes, or FCM.
  final bool resyncOnly;

  @override
  State<SetupView> createState() => _SetupViewState();
}

class _SetupViewState extends State<SetupView> {
  late final SetupViewController controller;
  Worker? _socketWorker;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<SetupViewController>()) {
      Get.delete<SetupViewController>(force: true);
    }
    controller = Get.put(SetupViewController(resyncOnly: widget.resyncOnly), permanent: true);

    _socketWorker = ever(SocketSvc.state, (event) {
      final bool isSyncing = controller.resyncOnly
          ? SyncSvc.fullSyncManager?.status.value == SyncStatus.IN_PROGRESS
          : !SettingsSvc.settings.finishedSetup.value;
      if (event == SocketState.error &&
          mounted &&
          isSyncing &&
          controller.pageController.hasClients &&
          controller.currentPage > controller.pageOfNoReturn) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => FailedToConnectDialog(
            onDismiss: () {
              controller.pageController.animateToPage(
                controller.pageOfNoReturn - 1,
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeInOut,
              );
              Navigator.of(context).pop();
            },
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _socketWorker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: SettingsSvc.settings.windowEffect.value != WindowEffect.disabled
            ? Colors.transparent
            : context.theme.colorScheme.surface,
        body: SafeArea(child: Column(children: <Widget>[SetupHeader(), const SizedBox(height: 20), SetupPages()])),
      ),
    );
  }
}

class SetupHeader extends StatelessWidget {
  final SetupViewController controller = Get.find<SetupViewController>();

  SetupHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: Capabilities.hasWindowControls ? 40 : 20, left: 20, right: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Hero(
                tag: "setup-icon",
                child: Image.asset("assets/icon/icon.png", width: 30, fit: BoxFit.contain),
              ),
              const SizedBox(width: 10),
              Text(
                "BlueBubbles",
                style: context.theme.textTheme.bodyLarge!.apply(fontWeightDelta: 2, fontSizeFactor: 1.35),
              ),
            ],
          ),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(25),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                colors: [HexColor('2772C3'), HexColor('5CA7F8').darkenPercent(5)],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 13),
              child: PageNumber(parentController: controller),
            ),
          ),
        ],
      ),
    );
  }
}

class PageNumber extends CustomStateful<SetupViewController> {
  const PageNumber({super.key, required super.parentController});

  @override
  State<StatefulWidget> createState() => _PageNumberState();
}

class _PageNumberState extends CustomState<PageNumber, int, SetupViewController> {
  @override
  void updateWidget(int newVal) {
    controller.currentPage = newVal;
    super.updateWidget(newVal);
  }

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        children: [
          TextSpan(
            text: "${controller.currentPage}",
            style: context.theme.textTheme.bodyLarge!.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          TextSpan(
            text: " of ${controller.totalPages}",
            style: context.theme.textTheme.bodyLarge!.copyWith(color: Colors.white38, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

class SetupPages extends StatelessWidget {
  final SetupViewController controller = Get.find<SetupViewController>();

  SetupPages({super.key});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: PageView(
        onPageChanged: (page) {
          // skip pages if the things required are already complete
          if (!controller.resyncOnly &&
              Capabilities.hasSmsAndMobilePermissions &&
              page == 2 &&
              controller.currentPage == 2) {
            isBatteryOptimizationDisabled().then((isDisabled) {
              if (isDisabled) {
                controller.pageController.nextPage(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                );
              }
            });
          }
          controller.updatePage(page + 1);
        },
        physics: const NeverScrollableScrollPhysics(),
        controller: controller.pageController,
        children: controller.resyncOnly
            ? <Widget>[SyncSettings(), const SyncProgress()]
            : <Widget>[
                const WelcomePage(),
                if (Capabilities.hasSmsAndMobilePermissions) const RequestPermissions(),
                if (Capabilities.hasSmsAndMobilePermissions) const BatteryOptimizationCheck(),
                const MacSetupCheck(),
                const ServerCredentials(),
                SyncSettings(),
                const SyncProgress(),
                //ThemeSelector(),
              ],
      ),
    );
  }
}
