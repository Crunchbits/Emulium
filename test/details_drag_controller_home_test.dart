import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/folder_tab_bar.dart';
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/folders/app_folder.dart';
import 'package:obtainium/pages/app.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/utils/controller_navigation.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAppsProvider extends ChangeNotifier implements AppsProvider {
  @override
  final AppListings apps = AppListings();
  @override
  final Map<String, ({String? title, String message})> appPageErrors =
      <String, ({String? title, String message})>{};
  @override
  late SettingsProvider settingsProvider;
  @override
  Directory? cachedAppsDir;
  @override
  bool get loadingApps => false;
  @override
  bool get isForeground => false;
  @override
  int appsListRevision = 0;
  @override
  int get pendingUpdateCount => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
    ControllerNavigation.focusHighlightActive.value = false;
    ControllerNavigation.focusedAppListingKey = null;
    tempAppsDir = Directory.systemTemp.createTempSync('emulium_test_apps_');
    SharedPreferences.setMockInitialValues(<String, Object>{
      'checkOnStart': false,
      'progressiveBlurEnabled': false,
      'useGradientBackground': false,
      'reduceVisualEffects': true,
    });
    settings = SettingsProvider()
      ..prefs = await SharedPreferences.getInstance();
    appsProvider = _TestAppsProvider()
      ..settingsProvider = settings
      ..cachedAppsDir = tempAppsDir;
    iconBytes = (await rootBundle.load(
      'assets/graphics/logo_remember.png',
    )).buffer.asUint8List();
  });

  tearDown(() {
    ControllerNavigation.focusHighlightActive.value = false;
    ControllerNavigation.focusedAppListingKey = null;
    appsProvider.dispose();
    settings.dispose();
    if (tempAppsDir.existsSync()) {
      tempAppsDir.deleteSync(recursive: true);
    }
  });

  group('Settings defaults, persistence, and export/import', () {
    test(
      'updateButtonsAtTopOfAppPage defaults to true and new prefs round-trip',
      () {
        expect(settings.updateButtonsAtTopOfAppPage, isTrue);
        expect(settings.homeTabName, isEmpty);
        expect(settings.homeTabIcon, isNull);
        expect(settings.swapControllerAB, isFalse);

        settings.homeTabName = '  Library  ';
        settings.homeTabIcon = 'sports_esports';
        settings.swapControllerAB = true;

        expect(settings.homeTabName, 'Library');
        expect(settings.homeTabIcon, 'sports_esports');
        expect(settings.swapControllerAB, isTrue);

        settings.homeTabName = '   ';
        settings.homeTabIcon = null;
        expect(settings.homeTabName, isEmpty);
        expect(settings.homeTabIcon, isNull);
      },
    );

    test(
      'new settings are included in obtainXOnlySettingKeys and round-trip',
      () {
        expect(obtainXOnlySettingKeys, contains('homeTabName'));
        expect(obtainXOnlySettingKeys, contains('homeTabIcon'));
        expect(obtainXOnlySettingKeys, contains('swapControllerAB'));

        final Map<String, dynamic> raw = <String, dynamic>{
          'homeTabName': 'Games',
          'homeTabIcon': 'sports_esports',
          'swapControllerAB': true,
          'updateButtonsAtTopOfAppPage': true,
        };
        final SplitExportSettings split = splitSettingsForExport(raw);
        expect(split.settingsObtainX?['homeTabName'], 'Games');
        expect(split.settingsObtainX?['homeTabIcon'], 'sports_esports');
        expect(split.settingsObtainX?['swapControllerAB'], isTrue);
        expect(split.settings.containsKey('homeTabName'), isFalse);
        expect(split.settings.containsKey('homeTabIcon'), isFalse);
        expect(split.settings.containsKey('swapControllerAB'), isFalse);

        final Map<String, dynamic>? merged = mergeImportedSettingsMaps(
          split.settings,
          split.settingsObtainX,
        );
        expect(merged?['homeTabName'], 'Games');
        expect(merged?['homeTabIcon'], 'sports_esports');
        expect(merged?['swapControllerAB'], isTrue);
      },
    );
  });

  group('App Details merged Version row and action bar', () {
    Future<void> pumpAppPage(WidgetTester tester, App app) async {
      appsProvider.apps[app.listingKey] = AppInMemory(
        app,
        null,
        null,
        iconBytes,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 1000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppsProvider>.value(value: appsProvider),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            home: AppPage(appId: app.listingKey),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'shows merged Version row with arrow, Open button, and 3-dot Skip menu when update available',
      (WidgetTester tester) async {
        const App app = App(
          id: 'com.example.updatable',
          url: 'https://github.com/example/updatable',
          name: 'Updatable App',
          author: 'Example',
          installedVersion: '1.0.0',
          latestVersion: '2.0.0',
          preferredApkIndex: 0,
          additionalSettings: <String, dynamic>{},
        );
        await pumpAppPage(tester, app);

        expect(find.text(tr('versionRowLabel')), findsOneWidget);
        expect(find.text('1.0.0 \u2192 2.0.0'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('app_detail_open_button')),
          findsOneWidget,
        );
        expect(find.text(tr('open')), findsOneWidget);
        final Finder overflowBtn = find.byKey(
          const ValueKey<String>('app_update_overflow_menu'),
        );
        expect(overflowBtn, findsOneWidget);
        // Skip this version is inside the 3-dot menu, not inline below the bar.
        expect(find.text(tr('skipVersion')), findsNothing);

        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();
        expect(find.text(tr('skipVersion')), findsOneWidget);

        // Dismiss menu and verify Unskip this version appears when skipped.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        final App skippedApp = app.copyWith(
          additionalSettings: <String, dynamic>{
            'skippedLatestVersion': '2.0.0',
          },
        );
        appsProvider.apps[app.listingKey] = AppInMemory(
          skippedApp,
          null,
          null,
          iconBytes,
        );
        appsProvider.notifyListeners();
        await tester.pumpAndSettle();

        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();
        expect(find.text(tr('unskipVersion')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'collapses Version row and hides 3-dot menu when installed equals latest',
      (WidgetTester tester) async {
        const App app = App(
          id: 'com.example.uptodate',
          url: 'https://github.com/example/uptodate',
          name: 'Up To Date App',
          author: 'Example',
          installedVersion: '1.5.0',
          latestVersion: '1.5.0',
          preferredApkIndex: 0,
          additionalSettings: <String, dynamic>{},
        );
        await pumpAppPage(tester, app);

        expect(find.text(tr('versionRowLabel')), findsOneWidget);
        expect(find.text('1.5.0'), findsOneWidget);
        expect(find.textContaining('\u2192'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('app_detail_open_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('app_update_overflow_menu')),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'shows None -> latest and hides Open and 3-dot menu when not installed',
      (WidgetTester tester) async {
        const App app = App(
          id: 'com.example.notinstalled',
          url: 'https://github.com/example/notinstalled',
          name: 'Not Installed App',
          author: 'Example',
          installedVersion: null,
          latestVersion: '3.0.0',
          preferredApkIndex: 0,
          additionalSettings: <String, dynamic>{},
        );
        await pumpAppPage(tester, app);

        expect(find.text('${tr('none')} \u2192 3.0.0'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('app_detail_open_button')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('app_update_overflow_menu')),
          findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Home tab header sync and folder tab hold-drag / hold-release', () {
    testWidgets('Apps header mirrors Home tab name and updates on edit', (
      WidgetTester tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 1000);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppsProvider>.value(value: appsProvider),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            home: const AppsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default with showFoldersAsTabs == true: header shows "Home".
      expect(find.text(tr('homeTab')), findsWidgets);

      // Custom name updates header immediately.
      settings.homeTabName = 'Emulators';
      await tester.pumpAndSettle();
      expect(find.text('Emulators'), findsWidgets);

      // Turning off showFoldersAsTabs restores "Apps".
      settings.showFoldersAsTabs = false;
      await tester.pumpAndSettle();
      expect(find.text(tr('appsString')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'AppsFolderTabBar hold-drag switches tabs without firing edit, while hold-release edits Home',
      (WidgetTester tester) async {
        String? selectedId;
        bool homeLongPressed = false;
        String? folderLongPressed;

        final List<FolderTabEntry> tabs = <FolderTabEntry>[
          const FolderTabEntry(
            id: null,
            label: 'Home',
            icon: Icons.home_rounded,
            useMaterialSymbol: false,
          ),
          const FolderTabEntry(
            id: 'f1',
            label: 'Games',
            icon: Icons.folder_rounded,
            useMaterialSymbol: false,
          ),
          const FolderTabEntry(
            id: 'f2',
            label: 'Tools',
            icon: Icons.folder_rounded,
            useMaterialSymbol: false,
          ),
        ];

        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settings,
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: StatefulBuilder(
                    builder: (BuildContext context, StateSetter setState) {
                      return AppsFolderTabBar(
                        axis: Axis.horizontal,
                        blur: false,
                        tabs: tabs,
                        selectedId: selectedId,
                        onSelected: (String? id) =>
                            setState(() => selectedId = id),
                        onManageFolders: () {},
                        onLongPressHome: () => homeLongPressed = true,
                        onLongPressFolder: (String id) =>
                            folderLongPressed = id,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Hold + release on Home tab without dragging -> triggers onLongPressHome.
        final Offset homeCenter = tester.getCenter(
          find.byKey(const ValueKey<String>('folder-tab-home')),
        );
        final TestGesture holdRelease = await tester.startGesture(homeCenter);
        await tester.pump(const Duration(milliseconds: 600));
        await holdRelease.up();
        await tester.pumpAndSettle();
        expect(homeLongPressed, isTrue);
        expect(folderLongPressed, isNull);

        // 2. Hold on Home tab + drag onto Games tab -> switches tab and does NOT fire edit.
        homeLongPressed = false;
        final Offset gamesCenter = tester.getCenter(
          find.byKey(const ValueKey<String>('folder-tab-f1')),
        );
        final TestGesture holdDrag = await tester.startGesture(homeCenter);
        await tester.pump(const Duration(milliseconds: 600));
        await holdDrag.moveTo(gamesCenter);
        await tester.pump();
        await holdDrag.up();
        await tester.pumpAndSettle();
        expect(selectedId, 'f1');
        expect(homeLongPressed, isFalse);
        expect(folderLongPressed, isNull);
      },
    );
  });

  group('Controller navigation, focus highlights, and A/B swap', () {
    testWidgets(
      'gamepad activates focus ring, Select triggers long-press, and A/B swap flips Confirm/Back',
      (WidgetTester tester) async {
        final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
        int activatedCount = 0;
        int longPressedCount = 0;
        int backCount = 0;
        final FocusNode btnFocus = FocusNode();
        addTearDown(btnFocus.dispose);

        final ControllerScopeCallbacks scope = ControllerScopeCallbacks(
          onBack: () {
            backCount++;
            return true;
          },
        );
        ControllerNavigation.pushScope(scope);
        addTearDown(() => ControllerNavigation.popScope(scope));

        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settings,
            child: MaterialApp(
              navigatorKey: navKey,
              builder: (BuildContext context, Widget? child) =>
                  ControllerNavigationHost(
                    navigatorKey: navKey,
                    child: child ?? const SizedBox.shrink(),
                  ),
              home: Scaffold(
                body: Center(
                  child: ControllerLongPressTarget(
                    onLongPress: () => longPressedCount++,
                    child: TvFocusRing(
                      child: FilledButton(
                        focusNode: btnFocus,
                        onPressed: () => activatedCount++,
                        child: const Text('Target'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        btnFocus.requestFocus();
        await tester.pump();

        // Standard layout (swapControllerAB == false): A confirms, B goes back.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pump();
        expect(ControllerNavigation.focusHighlightActive.value, isTrue);
        expect(activatedCount, 1);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonB);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonB);
        await tester.pump();
        expect(backCount, 1);

        // Select triggers ControllerLongPressTarget.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonSelect);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonSelect);
        await tester.pump();
        expect(longPressedCount, 1);

        // Swap A and B: now B confirms and A goes back!
        settings.swapControllerAB = true;
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonB);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonB);
        await tester.pump();
        expect(activatedCount, 2);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pump();
        expect(backCount, 2);

        // Touch pointer-down hides controller focus highlight again.
        await tester.tap(find.text('Target'));
        await tester.pump();
        expect(ControllerNavigation.focusHighlightActive.value, isFalse);
      },
    );

    testWidgets('LB and RB wrap around folder tabs on AppsPage', (
      WidgetTester tester,
    ) async {
      settings.appFolders = <AppFolder>[
        const AppFolder(id: 'f1', name: 'Alpha'),
        const AppFolder(id: 'f2', name: 'Beta'),
      ];
      final GlobalKey<AppsPageState> appsKey = GlobalKey<AppsPageState>();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 1000);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppsProvider>.value(value: appsProvider),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            home: AppsPage(key: appsKey),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on Home -> LB wraps to Beta (last tab).
      expect(appsKey.currentState!.cycleFolderTab(-1), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsWidgets);

      // RB from Beta (last tab) wraps back to Home (first tab).
      expect(appsKey.currentState!.cycleFolderTab(1), isTrue);
      await tester.pumpAndSettle();
      expect(find.text(tr('homeTab')), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
