import 'dart:convert';
import 'dart:io';

import 'package:android_package_manager/android_package_manager.dart'
    show PackageInfo;
import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/custom_app_bar.dart';
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/folders/app_folder.dart';
import 'package:obtainium/main.dart' show globalNavigatorKey;
import 'package:obtainium/pages/app.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/pages/settings.dart';
import 'package:obtainium/providers/logs_provider.dart';
import 'package:obtainium/services/app_check_store.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/utils/controller_navigation.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentLogs extends Fake implements LogsProvider {
  @override
  Future<Log> add(String message, {LogLevel level = LogLevel.info}) async {
    return Log(message, level);
  }
}

class _NoOpAppCheckStore extends Fake implements AppCheckStore {
  @override
  final Map<String, String> revisions = <String, String>{};

  @override
  bool get isAvailable => false;

  @override
  void rememberRecord(
    String id,
    String revision,
    Map<String, dynamic> record,
  ) {
    revisions[id] = revision;
  }

  @override
  Future<void> save(List<Map<String, Object?>> checkpoints) async {}

  @override
  Future<DateTime?> modified() async => null;

  @override
  Future<void> close() async {}
}

class _TestAppsProvider extends ChangeNotifier implements AppsProvider {
  @override
  final AppListings apps = AppListings();
  @override
  final Map<String, ({String? title, String message})> appPageErrors =
      <String, ({String? title, String message})>{};
  @override
  final LogsProvider logs = _SilentLogs();
  @override
  late SettingsProvider settingsProvider;
  @override
  Directory? cachedAppsDir;
  @override
  Directory get userAppIconsDir => cachedAppsDir!;
  @override
  Directory get iconsCacheDir => cachedAppsDir!;
  @override
  AppCheckStore? appCheckStore;
  @override
  DateTime? appDirectoryModifiedAt;
  @override
  DateTime? appCheckStoreModifiedAt;
  @override
  bool get loadingApps => false;
  @override
  bool get isForeground => false;
  @override
  bool get isBg => false;
  @override
  int appsListRevision = 0;
  @override
  int get pendingUpdateCount => 0;

  @override
  void clearAppPageError(String appId) {
    appPageErrors.remove(appId);
  }

  @override
  void setAppPageError(String appId, Object error, {String? title}) {
    appPageErrors[appId] = (title: title, message: error.toString());
    notifyListeners();
  }

  @override
  void markAppsChanged() {
    appsListRevision += 1;
  }

  @override
  void scheduleAutoExport() {}

  @override
  void notify() => notifyListeners();

  @override
  Future<void> waitForAppsToLoad() async {}

  Future<PackageInfo?> getInstalledInfo(
    String? appId, {
    bool printErr = true,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

App _makeApp({
  required String id,
  required String name,
  String latestVersion = '2.0.0',
  String? installedVersion = '1.0.0',
  Map<String, dynamic> additionalSettings = const <String, dynamic>{},
}) {
  return App(
    id: id,
    url: 'https://github.com/example/$id',
    author: 'example',
    name: name,
    latestVersion: latestVersion,
    installedVersion: installedVersion,
    apkUrls: const <MapEntry<String, String>>[
      MapEntry<String, String>(
        'app.apk',
        'https://github.com/example/releases/download/v2.0.0/app.apk',
      ),
    ],
    preferredApkIndex: 0,
    additionalSettings: additionalSettings,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsProvider settings;
  late _TestAppsProvider appsProvider;
  late Uint8List iconBytes;
  late Directory tempAppsDir;

  setUpAll(() async {
    final Map<String, dynamic> translations =
        (await const RootBundleAssetLoader().load(
          'assets/translations',
          const Locale('en'),
        ))!;
    Localization.load(
      const Locale('en'),
      translations: Translations(translations),
    );
  });

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async => tempAppsDir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/device_info'),
          (MethodCall call) async => <String, dynamic>{
            'version': <String, dynamic>{
              'baseOS': 'Android',
              'codename': 'REL',
              'incremental': '1',
              'previewSdkInt': 0,
              'release': '14',
              'sdkInt': 34,
              'securityPatch': '2026-01-01',
            },
            'board': 'test',
            'bootloader': 'test',
            'brand': 'test',
            'device': 'test',
            'display': 'test',
            'fingerprint': 'test',
            'hardware': 'test',
            'host': 'test',
            'id': 'test',
            'manufacturer': 'test',
            'model': 'test',
            'product': 'test',
            'supported32BitAbis': <String>[],
            'supported64BitAbis': <String>['arm64-v8a'],
            'supportedAbis': <String>['arm64-v8a'],
            'tags': 'release-keys',
            'type': 'user',
            'isPhysicalDevice': true,
            'systemFeatures': <String>[],
            'serialNumber': 'unknown',
            'isLowRamDevice': false,
            'time': 0,
            'physicalRamSize': 8192,
            'availableRamSize': 4096,
            'freeDiskSize': 1024000,
            'totalDiskSize': 2048000,
          },
        );
    ControllerNavigation.deactivateFocusHighlight();
    ControllerNavigation.focusedAppListingKey = null;
    ControllerNavigation.lastFocusedAppListingKey = null;
    tempAppsDir = Directory.systemTemp.createTempSync('emulium_s3_test_');
    SharedPreferences.setMockInitialValues(<String, Object>{
      'checkOnStart': false,
      'progressiveBlurEnabled': false,
      'useGradientBackground': false,
      'reduceVisualEffects': true,
      'showFoldersAsTabs': true,
      'appsListGroupBy': AppsListGroupBy.none.index,
      'updateButtonsAtTopOfAppPage': true,
    });
    settings = SettingsProvider()
      ..prefs = await SharedPreferences.getInstance();
    appsProvider = _TestAppsProvider()
      ..settingsProvider = settings
      ..cachedAppsDir = tempAppsDir
      ..appCheckStore = _NoOpAppCheckStore();
    iconBytes = (await rootBundle.load(
      'assets/graphics/icon_small.png',
    )).buffer.asUint8List();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/device_info'),
          null,
        );
    ControllerNavigation.deactivateFocusHighlight();
    ControllerNavigation.focusedAppListingKey = null;
    ControllerNavigation.lastFocusedAppListingKey = null;
    await appsProvider.appCheckStore?.close();
    appsProvider.dispose();
    settings.dispose();
    if (tempAppsDir.existsSync()) {
      tempAppsDir.deleteSync(recursive: true);
    }
  });

  Widget wrapWithApp(
    Widget home, {
    GlobalKey<NavigatorState>? navigatorKey,
    bool withEasyLocalization = false,
  }) {
    final GlobalKey<NavigatorState> navKey =
        navigatorKey ?? globalNavigatorKey;
    Widget buildMaterialApp(BuildContext? locContext) {
      return MaterialApp(
        navigatorKey: navKey,
        localizationsDelegates: locContext?.localizationDelegates,
        supportedLocales:
            locContext?.supportedLocales ?? const <Locale>[Locale('en')],
        locale: locContext?.locale,
        builder: (BuildContext context, Widget? child) {
          return ControllerNavigationHost(
            navigatorKey: navKey,
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: home,
      );
    }

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider<AppsProvider>.value(value: appsProvider),
      ],
      child: withEasyLocalization
          ? EasyLocalization(
              supportedLocales: const <Locale>[Locale('en')],
              path: 'assets/translations',
              fallbackLocale: const Locale('en'),
              startLocale: const Locale('en'),
              useOnlyLangCode: true,
              child: Builder(
                builder: (BuildContext locCtx) => buildMaterialApp(locCtx),
              ),
            )
          : buildMaterialApp(null),
    );
  }

  group('Update overflow menu (Mark updated / Mark downgraded)', () {
    testWidgets(
      'moves Mark updated into the ⋮ overflow menu for track-only updates',
      (WidgetTester tester) async {
        final App trackOnlyApp = _makeApp(
          id: 'com.example.trackonly',
          name: 'TrackOnlyApp',
          installedVersion: '1.0.0',
          latestVersion: '2.0.0',
          additionalSettings: const <String, dynamic>{'trackOnly': true},
        );
        appsProvider.apps[trackOnlyApp.listingKey] = AppInMemory(
          trackOnlyApp,
          null,
          null,
          iconBytes,
        );

        await tester.pumpWidget(
          wrapWithApp(AppPage(appId: trackOnlyApp.listingKey)),
        );
        await tester.pumpAndSettle();

        expect(find.text(tr('markUpdated')), findsNothing);
        final Finder overflowBtn = find.byKey(
          const ValueKey<String>('app_update_overflow_menu'),
        );
        expect(overflowBtn, findsOneWidget);

        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();

        expect(find.text(tr('markUpdated')), findsOneWidget);
        expect(find.text(tr('skipVersion')), findsOneWidget);
      },
    );

    testWidgets(
      'moves Mark downgraded into the ⋮ overflow menu for track-only downgrades',
      (WidgetTester tester) async {
        final App downgradeApp = _makeApp(
          id: 'com.example.trackonlydown',
          name: 'TrackOnlyDown',
          installedVersion: '2.0.0',
          latestVersion: '1.0.0',
          additionalSettings: const <String, dynamic>{'trackOnly': true},
        );
        appsProvider.apps[downgradeApp.listingKey] = AppInMemory(
          downgradeApp,
          null,
          null,
          iconBytes,
        );

        await tester.pumpWidget(
          wrapWithApp(AppPage(appId: downgradeApp.listingKey)),
        );
        await tester.pumpAndSettle();

        expect(find.text(tr('markDowngraded')), findsNothing);
        final Finder overflowBtn = find.byKey(
          const ValueKey<String>('app_update_overflow_menu'),
        );
        expect(overflowBtn, findsOneWidget);

        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();

        expect(find.text(tr('markDowngraded')), findsOneWidget);
      },
    );

    testWidgets(
      'embedded App Details bottom action bar stays visible when scrolling down',
      (WidgetTester tester) async {
        final App app = _makeApp(
          id: 'com.example.embeddedfooter',
          name: 'FooterApp',
          additionalSettings: const <String, dynamic>{
            'about': 'Line 1\nLine 2\nLine 3\nLine 4\nLine 5\nLine 6\nLine 7',
          },
        );
        appsProvider.apps[app.listingKey] = AppInMemory(
          app,
          null,
          null,
          iconBytes,
        );

        await tester.pumpWidget(
          wrapWithApp(AppPage(appId: app.listingKey, isEmbedded: true)),
        );
        await tester.pumpAndSettle();

        final Finder editBtn = find.byIcon(Icons.edit_outlined);
        expect(editBtn, findsOneWidget);
        final Offset beforeOffset = tester.getCenter(editBtn);

        await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await tester.pumpAndSettle();

        final Offset afterOffset = tester.getCenter(editBtn);
        expect(afterOffset.dy, closeTo(beforeOffset.dy, 1.0));
      },
    );
  });

  group('Edit Entry screen Back, X, and Start controller behavior', () {
    testWidgets(
      'split-pane embedded Edit Entry handles Back, X, and Start (close when clean, save + toast when dirty)',
      (WidgetTester tester) async {
        final App app = _makeApp(
          id: 'com.example.editctrl',
          name: 'EditCtrlApp',
        );
        appsProvider.apps[app.listingKey] = AppInMemory(
          app,
          null,
          null,
          iconBytes,
        );

        bool Function()? registeredBackHandler;
        bool parentEmbeddedBackCalled = false;

        await tester.runAsync(EasyLocalization.ensureInitialized);
        await tester.pumpWidget(
          wrapWithApp(
            AppPage(
              appId: app.listingKey,
              isEmbedded: true,
              openInEditMode: true,
              onEmbeddedBack: () => parentEmbeddedBackCalled = true,
              onRegisterEmbeddedBackHandler: (bool Function() h) =>
                  registeredBackHandler = h,
              onUnregisterEmbeddedBackHandler: (bool Function() h) {
                if (identical(registeredBackHandler, h)) {
                  registeredBackHandler = null;
                }
              },
            ),
            withEasyLocalization: true,
          ),
        );
        for (int frame = 0; frame < 5; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.close), findsOneWidget);
        expect(registeredBackHandler, isNotNull);

        // 1. System Back while clean exits edit mode (handled = true, does not close app).
        expect(registeredBackHandler!(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.close), findsNothing);
        expect(parentEmbeddedBackCalled, isFalse);

        // Re-enter edit mode via Edit button.
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.close), findsOneWidget);

        // 2. Pressing X when clean exits edit mode.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonX);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonX);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.close), findsNothing);

        // 3. Re-enter edit mode and press Start with NO changes -> closes edit screen without saving.
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.close), findsOneWidget);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonStart);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonStart);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.close), findsNothing);
        expect(
          appsProvider.apps[app.listingKey]!.app.additionalSettings['appName'],
          isNull,
        );

        // 4. Re-enter edit mode, modify Name field, press X -> shows Unsaved Changes dialog.
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        final Finder nameField = find.byType(TextField).first;
        await tester.enterText(nameField, 'RenamedCtrlApp');
        await tester.pumpAndSettle();

        // Exit typing focus first so X is active.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonX);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonX);
        await tester.pumpAndSettle();
        expect(find.text(tr('appEditsUnsavedTitle')), findsOneWidget);

        // Tap Keep Editing to stay in edit mode.
        await tester.tap(find.text(tr('keepEditing')));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.close), findsOneWidget);

        // 5. Focus text field again to prove Start saves even while typing and shows toast.
        await tester.tap(nameField);
        await tester.pumpAndSettle();
        final bool hadEditableAncestor =
            FocusManager.instance.primaryFocus?.context
                    ?.findAncestorWidgetOfExactType<EditableText>() !=
                null ||
            FocusManager.instance.primaryFocus?.context?.widget is EditableText;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonStart);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonStart);
        for (int i = 0; i < 25; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
          if (find.byIcon(Icons.edit_outlined).evaluate().isNotEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        expect(hadEditableAncestor, isTrue);
        expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
        expect(find.byIcon(Icons.close), findsNothing);
        expect(find.byIcon(Icons.check), findsNothing);
        expect(
          appsProvider.apps[app.listingKey]!.app.additionalSettings['appName'],
          'RenamedCtrlApp',
        );
        expect(find.text(tr('saved')), findsOneWidget);

        // Flush toast timer before test teardown.
        await tester.pump(const Duration(seconds: 4));
      },
    );
  });

  group('Controller vertical navigation, FAB reachability, and clearance', () {
    testWidgets(
      'Up does not jump to pinned header mid-list, Down reaches bottom FAB, and Up returns to list',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(400, 500);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ScrollController scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final List<FocusNode> itemNodes = List<FocusNode>.generate(
          20,
          (_) => FocusNode(),
        );
        addTearDown(() {
          for (final FocusNode n in itemNodes) {
            n.dispose();
          }
        });
        final FocusNode headerBtnNode = FocusNode();
        final FocusNode fabNode = FocusNode();
        addTearDown(headerBtnNode.dispose);
        addTearDown(fabNode.dispose);

        await tester.pumpWidget(
          wrapWithApp(
            Scaffold(
              body: Stack(
                children: [
                  CustomScrollView(
                    controller: scrollController,
                    slivers: [
                      CustomAppBar(
                        title: 'TestList',
                        actions: [
                          IconButton(
                            focusNode: headerBtnNode,
                            icon: const Icon(Icons.search),
                            onPressed: () {},
                          ),
                        ],
                      ),
                      SliverList(
                        delegate: SliverChildBuilderDelegate((
                          BuildContext context,
                          int index,
                        ) {
                          return SizedBox(
                            height: 60,
                            child: TvFocusRing(
                              child: ListTile(
                                focusNode: itemNodes[index],
                                title: Text('Item $index'),
                                onTap: () {},
                              ),
                            ),
                          );
                        }, childCount: itemNodes.length),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 80)),
                    ],
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: ControllerBottomOverlay(
                      child: TvFocusRing(
                        child: FloatingActionButton(
                          focusNode: fabNode,
                          onPressed: () {},
                          child: const Icon(Icons.tune),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll partway down and focus Item 10.
        scrollController.jumpTo(520);
        await tester.pumpAndSettle();
        ControllerNavigation.activateFocusHighlight();
        itemNodes[10].requestFocus();
        await tester.pumpAndSettle();

        // Pressing Up must go to Item 9, NOT jump to header Search button.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(headerBtnNode.hasFocus, isFalse);
        expect(
          itemNodes[9].hasFocus,
          isTrue,
          reason:
              'primaryFocus=${FocusManager.instance.primaryFocus} '
              'item10HasFocus=${itemNodes[10].hasFocus} '
              'item9Valid=${ControllerNavigation.isValidVisibleFocusNode(itemNodes[9])} '
              'pixels=${scrollController.position.pixels}',
        );

        // Scroll all the way to the bottom (twice so lazy SliverList settles maxScrollExtent).
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pumpAndSettle();
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pumpAndSettle();
        itemNodes[19].requestFocus();
        await tester.pumpAndSettle();
        expect(itemNodes[19].hasFocus, isTrue);

        // Item 19 is scrolled clear above the bottom FAB.
        final Rect item19Rect = tester.getRect(find.text('Item 19'));
        final Rect fabRect = tester.getRect(find.byType(FloatingActionButton));
        expect(item19Rect.bottom, lessThanOrEqualTo(fabRect.top));

        // Pressing Down at the very bottom focuses the bottom FAB.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(
          fabNode.hasFocus,
          isTrue,
          reason:
              'primaryFocus=${FocusManager.instance.primaryFocus} '
              'pixels=${scrollController.position.pixels} '
              'max=${scrollController.position.maxScrollExtent} '
              'fabValid=${ControllerNavigation.isValidVisibleFocusNode(fabNode)}',
        );

        // Pressing Up from the bottom FAB returns to Item 19.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(itemNodes[19].hasFocus, isTrue);
      },
    );
  });

  group('Settings tab session focus persistence', () {
    testWidgets(
      'restores last focused element in Settings when returning to the tab',
      (WidgetTester tester) async {
        final GlobalKey<SettingsPageState> settingsKey =
            GlobalKey<SettingsPageState>();
        final FocusNode otherTabButtonNode = FocusNode();
        addTearDown(otherTabButtonNode.dispose);
        final ValueNotifier<bool> onSettingsTab = ValueNotifier<bool>(true);
        addTearDown(onSettingsTab.dispose);

        await tester.pumpWidget(
          wrapWithApp(
            ValueListenableBuilder<bool>(
              valueListenable: onSettingsTab,
              builder: (BuildContext context, bool showSettings, Widget? _) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: showSettings,
                      child: Scaffold(
                        body: Center(
                          child: ElevatedButton(
                            focusNode: otherTabButtonNode,
                            onPressed: () {},
                            child: const Text('OtherTab'),
                          ),
                        ),
                      ),
                    ),
                    Offstage(
                      offstage: !showSettings,
                      child: SettingsPage(key: settingsKey),
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder appearanceHeader = find.text(tr('appearance'));
        expect(appearanceHeader, findsOneWidget);
        final FocusNode? targetNode = Focus.maybeOf(
          tester.element(appearanceHeader),
        );
        expect(targetNode, isNotNull);

        ControllerNavigation.activateFocusHighlight();
        targetNode!.requestFocus();
        await tester.pumpAndSettle();
        expect(targetNode.hasFocus, isTrue);

        // Switch away to the other tab (Settings goes offstage).
        onSettingsTab.value = false;
        await tester.pumpAndSettle();
        otherTabButtonNode.requestFocus();
        await tester.pumpAndSettle();
        expect(otherTabButtonNode.hasFocus, isTrue);

        // Switch back to Settings and restore last focus.
        onSettingsTab.value = true;
        await tester.pumpAndSettle();
        expect(settingsKey.currentState!.restoreLastFocusOrFirst(), isTrue);
        await tester.pumpAndSettle();
        expect(targetNode.hasFocus, isTrue);
      },
    );
  });

  group('Folder order backup/restore reconciliation', () {
    test('aligns folder order to backup when importing with settings', () async {
      // Local folders start in order [Alpha, Beta, LocalOnly].
      settings.appFolders = <AppFolder>[
        const AppFolder(id: 'local_alpha', name: 'Alpha'),
        const AppFolder(id: 'local_beta', name: 'Beta'),
        const AppFolder(id: 'local_only', name: 'LocalOnly'),
      ];

      // Backup puts [Beta, Gamma, Alpha] in that order.
      final String backupJson = jsonEncode(<String, dynamic>{
        'apps': const <Map<String, dynamic>>[],
        'settings': <String, dynamic>{
          'appFolders': jsonEncode(<Map<String, dynamic>>[
            const AppFolder(id: 'bak_beta', name: 'Beta').toJson(),
            const AppFolder(id: 'bak_gamma', name: 'Gamma').toJson(),
            const AppFolder(id: 'bak_alpha', name: 'Alpha').toJson(),
          ]),
        },
      });

      await appsProvider.import(
        backupJson,
        replaceExisting: false,
        importSettings: true,
      );

      expect(
        settings.appFolders.map((AppFolder f) => f.name).toList(),
        equals(<String>['Beta', 'Gamma', 'Alpha', 'LocalOnly']),
      );
    });

    test('preserves exact backup folder order on full Restore', () async {
      settings.appFolders = <AppFolder>[
        const AppFolder(id: 'old_one', name: 'OldOne'),
      ];

      final String backupJson = jsonEncode(<String, dynamic>{
        'apps': const <Map<String, dynamic>>[],
        'settings': <String, dynamic>{
          'appFolders': jsonEncode(<Map<String, dynamic>>[
            const AppFolder(id: 'f3', name: 'Third').toJson(),
            const AppFolder(id: 'f1', name: 'First').toJson(),
            const AppFolder(id: 'f2', name: 'Second').toJson(),
          ]),
        },
      });

      await appsProvider.import(
        backupJson,
        replaceExisting: true,
        importSettings: true,
      );

      expect(
        settings.appFolders.map((AppFolder f) => f.name).toList(),
        equals(<String>['Third', 'First', 'Second']),
      );
    });

    testWidgets(
      'Manage Folders shows drag handles only for non-Home folders and supports LB/RB reordering',
      (WidgetTester tester) async {
        settings.appFolders = <AppFolder>[
          const AppFolder(id: 'f_first', name: 'Emulators'),
          const AppFolder(id: 'f_second', name: 'Tools'),
          const AppFolder(id: 'f_third', name: 'Games'),
        ];
        final App sampleApp = _makeApp(
          id: 'com.example.sample',
          name: 'SampleApp',
        );
        appsProvider.apps[sampleApp.listingKey] = AppInMemory(
          sampleApp,
          null,
          null,
          iconBytes,
        );

        await tester.pumpWidget(
          wrapWithApp(const AppsPage()),
        );
        await tester.pumpAndSettle();

        // Open Manage Folders sheet via the Manage button in the folder tab bar.
        final Finder manageBtn = find.byKey(
          const ValueKey<String>('folder-tab-manage'),
        );
        expect(manageBtn, findsOneWidget);
        await tester.tap(manageBtn);
        await tester.pumpAndSettle();

        // Home is pinned first with edit button and NO drag handle.
        expect(
          find.byKey(const ValueKey<String>('manage-folders-edit-home')),
          findsOneWidget,
        );
        // Each user folder has a drag handle.
        expect(
          find.byKey(const ValueKey<String>('folder-drag-handle-f_first')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('folder-drag-handle-f_second')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('folder-drag-handle-f_third')),
          findsOneWidget,
        );

        // Focus the Edit button on the first folder row ('Emulators') and press RB to move it down.
        final Finder firstRowEditBtn = find.descendant(
          of: find.byKey(
            const ValueKey<String>('manage-folder-item-f_first'),
          ),
          matching: find.byIcon(Icons.edit_outlined),
        );
        expect(firstRowEditBtn, findsOneWidget);
        final FocusNode? editBtnFocus = Focus.maybeOf(
          tester.element(firstRowEditBtn),
        );
        expect(editBtnFocus, isNotNull);
        ControllerNavigation.activateFocusHighlight();
        editBtnFocus!.requestFocus();
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonRight1);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonRight1);
        await tester.pumpAndSettle();

        expect(
          settings.appFolders.map((AppFolder f) => f.id).toList(),
          equals(<String>['f_second', 'f_first', 'f_third']),
        );

        // Press LB to move 'Emulators' back up to index 0.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonLeft1);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonLeft1);
        await tester.pumpAndSettle();

        expect(
          settings.appFolders.map((AppFolder f) => f.id).toList(),
          equals(<String>['f_first', 'f_second', 'f_third']),
        );
      },
    );
  });
}
