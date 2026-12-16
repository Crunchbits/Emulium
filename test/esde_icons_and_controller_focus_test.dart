import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/category_icon_picker.dart';
import 'package:obtainium/components/tv_slider_wrapper.dart';
import 'package:obtainium/folders/app_folder.dart';
import 'package:obtainium/pages/app.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/utils/category_icons.dart';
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

App _makeApp(String id, String name) {
  return App(
    id: id,
    url: 'https://github.com/example/$id',
    author: 'example',
    name: name,
    latestVersion: '1.0.0',
    installedVersion: '1.0.0',
    apkUrls: const <MapEntry<String, String>>[],
    preferredApkIndex: 0,
    additionalSettings: const <String, dynamic>{},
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
    ControllerNavigation.deactivateFocusHighlight();
    ControllerNavigation.focusedAppListingKey = null;
    tempAppsDir = Directory.systemTemp.createTempSync('emulium_esde_test_');
    SharedPreferences.setMockInitialValues(<String, Object>{
      'checkOnStart': false,
      'progressiveBlurEnabled': false,
      'useGradientBackground': false,
      'reduceVisualEffects': true,
      'showFoldersAsTabs': true,
      'appsListGroupBy': 'none',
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
    ControllerNavigation.deactivateFocusHighlight();
    ControllerNavigation.focusedAppListingKey = null;
    appsProvider.dispose();
    settings.dispose();
    if (tempAppsDir.existsSync()) {
      tempAppsDir.deleteSync(recursive: true);
    }
  });

  group('ES-DE System Icon Set library, optimization & attribution', () {
    test(
      'bundles all 282 optimized WebP icons (<2 MB total), tabs, and CC0 LICENSE.txt',
      () {
        expect(kEsdeIconOptions.length, 282);
        expect(kEsdeIconGroups.first, kAllIconsGroup);
        expect(
          kEsdeIconGroups,
          containsAll(<String>[
            'All',
            'Nintendo',
            'Sega',
            'Sony',
            'Atari',
            'NEC & SNK',
            'Commodore & PC',
            'Arcade & Engines',
            'Other Consoles',
            'Apps & Misc',
          ]),
        );

        int totalBytes = 0;
        for (final CategoryIconOption option in kEsdeIconOptions) {
          expect(option.isEsde, isTrue);
          expect(option.isFullColorAsset, isTrue);
          expect(option.id.startsWith(kEsdeIconPrefix), isTrue);
          expect(option.assetPath, isNotNull);
          expect(option.assetPath!.endsWith('.webp'), isTrue);
          final File file = File(option.assetPath!);
          expect(
            file.existsSync(),
            isTrue,
            reason: 'Missing ES-DE asset: ${option.assetPath}',
          );
          totalBytes += file.lengthSync();
        }
        // Optimized 128x128 lossless WebP set must stay well under 2 MB.
        expect(totalBytes, lessThan(2 * 1024 * 1024));

        final File licenseFile = File(kEsdeLicenseAssetPath);
        expect(licenseFile.existsSync(), isTrue);
        final String licenseText = licenseFile.readAsStringSync();
        expect(licenseText, contains('Zoidburg13'));
        expect(licenseText, contains('CC0 1.0'));
      },
    );

    test('parses, formats, validates, and searches ES-DE icons cleanly', () {
      final ParsedAppIconId? parsed = parseAppIconId('esde:snes');
      expect(parsed, isNotNull);
      expect(parsed!.isEsde, isTrue);
      expect(parsed.baseId, 'esde:snes');
      expect(parsed.customColor, isNull);
      expect(hasValidAppIcon('esde:snes'), isTrue);
      expect(hasValidAppIcon('esde:does_not_exist'), isFalse);
      // ES-DE icons ignore custom tints.
      expect(
        formatAppIconId('esde:snes', customColor: const Color(0xFFFF0000)),
        'esde:snes',
      );
      expect(categoryIconCustomColorFor('esde:snes'), isNull);

      final List<CategoryIconOption> snesNintendo = searchEsdeIcons(
        'snes',
        group: 'Nintendo',
      );
      expect(snesNintendo.any((CategoryIconOption o) => o.id == 'esde:snes'), isTrue);
      final List<CategoryIconOption> snesSony = searchEsdeIcons(
        'snes',
        group: 'Sony',
      );
      expect(snesSony, isEmpty);
    });

    testWidgets(
      'icon picker switches to ES-DE, displays attribution footer & dual licenses, and returns esde:<slug>',
      (WidgetTester tester) async {
        CategoryIconSelection? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (BuildContext context) {
                return Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () async {
                        result = await showCategoryIconPickerSheet(context);
                      },
                      child: const Text('Open Picker'),
                    ),
                  ),
                );
              },
            ),
          ),
        );

        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        // Switch to ES-DE library.
        await tester.tap(find.text('ES-DE'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('esde_attribution_footer')),
          findsOneWidget,
        );
        expect(find.text('Nintendo'), findsOneWidget);

        // Open license credits dialog from footer and verify both libraries appear.
        await tester.tap(
          find.byKey(const ValueKey<String>('esde_attribution_footer')),
        );
        await tester.pumpAndSettle();
        expect(find.text(kRetroActiveAttributionTitle), findsOneWidget);
        expect(find.text(kEsdeAttributionTitle), findsOneWidget);
        await tester.tap(find.text('Okay'));
        await tester.pumpAndSettle();

        // Filter for Dreamcast and pick the icon.
        await tester.enterText(find.byType(TextField), 'dreamcast');
        await tester.pumpAndSettle();
        final Finder esdeImages = find.byType(Image);
        expect(esdeImages, findsWidgets);
        await tester.tap(esdeImages.first);
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.iconId, startsWith(kEsdeIconPrefix));
        expect(hasValidAppIcon(result!.iconId), isTrue);
      },
    );

    test('Export / Import / Restore round-trips esde:<slug> icon IDs', () {
      const String esdeCatIcon = 'esde:snes';
      const String esdeFolderIcon = 'esde:psx';
      const String esdeHomeIcon = 'esde:dreamcast';
      const String esdeBadgeIcon = 'esde:gba';

      settings.setCategoryIcons(<String, String>{'SNES': esdeCatIcon});
      settings.homeTabIcon = esdeHomeIcon;
      const AppFolder folder = AppFolder(
        id: 'sony_folder',
        name: 'PlayStation',
        iconId: esdeFolderIcon,
      );
      settings.appFolders = <AppFolder>[folder];

      final AppFolder restoredFolder = AppFolder.fromJson(folder.toJson());
      expect(restoredFolder.iconId, esdeFolderIcon);
      expect(settings.categoryIcons['SNES'], esdeCatIcon);
      expect(settings.homeTabIcon, esdeHomeIcon);

      final App app = _makeApp('com.example.mgba', 'mGBA').copyWith(
        additionalSettings: const <String, dynamic>{
          'badgeIcon': esdeBadgeIcon,
        },
      );
      final App roundTripped = App.fromJson(app.toJson());
      expect(appBadgeIconId(roundTripped), esdeBadgeIcon);
      expect(hasValidAppIcon(appBadgeIconId(roundTripped)), isTrue);
    });
  });

  group('Two-step controller slider adjustment & split divider focus exclusion', () {
    testWidgets(
      'TVSliderWrapper ignores arrows until Confirm, adjusts with Left/Right, exits with Confirm or Back, ignores Select',
      (WidgetTester tester) async {
        final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
        double value = 5.0;
        double? endedValue;
        bool poppedOuter = false;

        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settings,
            child: MaterialApp(
              navigatorKey: navKey,
              builder: (BuildContext context, Widget? child) {
                return ControllerNavigationHost(
                  navigatorKey: navKey,
                  child: child!,
                );
              },
              home: PopScope(
                canPop: false,
                onPopInvokedWithResult: (bool didPop, Object? _) {
                  poppedOuter = true;
                },
                child: Scaffold(
                  body: StatefulBuilder(
                    builder: (BuildContext context, StateSetter setState) {
                      return Column(
                        children: [
                          ElevatedButton(
                            onPressed: () {},
                            child: const Text('Above'),
                          ),
                          TVSliderWrapper(
                            key: const ValueKey<String>('test_slider_wrap'),
                            value: value,
                            min: 0,
                            max: 10,
                            divisions: 10,
                            onChanged: (double v) => setState(() => value = v),
                            onChangeEnd: (double v) => endedValue = v,
                            child: Slider(
                              value: value,
                              min: 0,
                              max: 10,
                              divisions: 10,
                              onChanged: (double v) =>
                                  setState(() => value = v),
                            ),
                          ),
                          ElevatedButton(
                            onPressed: () {},
                            child: const Text('Below'),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Focus the slider wrapper's FocusNode (the inner Slider is ExcludeFocus).
        final FocusNode sliderFocus =
            ControllerNavigation.findFirstMatchingInContext(
              tester.element(
                find.byKey(const ValueKey<String>('test_slider_wrap')),
              ),
            )!;
        ControllerNavigation.activateFocusHighlight();
        sliderFocus.requestFocus();
        await tester.pump();
        expect(sliderFocus.hasFocus, isTrue);

        // 1. D-pad Left/Right while merely highlighted must NOT change value.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(value, 5.0);

        // Re-focus in case traversal moved it.
        sliderFocus.requestFocus();
        await tester.pump();

        // 2. Gamepad Select (long-press button) must NOT toggle slider editing.
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonSelect);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(value, 5.0);

        // 3. Gamepad Confirm (A) enters adjustment mode; Left/Right now adjust value.
        sliderFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(value, 7.0);

        // Up/Down stay locked to slider while adjusting.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(sliderFocus.hasFocus, isTrue);

        // 4. Controller Back (B) exits adjustment mode without popping outer route.
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
        await tester.pump();
        expect(endedValue, 7.0);
        expect(poppedOuter, isFalse);

        // After exiting, arrowRight no longer changes the slider value.
        sliderFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(value, 7.0);

        // 5. Confirm again enters and Confirm again exits adjustment mode.
        sliderFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(value, 6.0);
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pump();
        expect(endedValue, 6.0);
      },
    );

    testWidgets(
      'Split drag handle is excluded from focus and Back from split/full AppPage + folder switch focus first app entry',
      (WidgetTester tester) async {
        final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
        final GlobalKey<AppsPageState> appsKey = GlobalKey<AppsPageState>();

        final App app1 = _makeApp('com.example.alpha', 'Alpha App');
        final App app2 = _makeApp('com.example.beta', 'Beta App');
        final App appFolder1 = _makeApp(
          'com.example.gamma',
          'Gamma Folder App',
        ).copyWith(
          additionalSettings: const <String, dynamic>{
            'folderIds': <String>['f_emulators'],
          },
        );
        appsProvider.apps[app1.listingKey] = AppInMemory(
          app1,
          null,
          null,
          iconBytes,
        );
        appsProvider.apps[app2.listingKey] = AppInMemory(
          app2,
          null,
          null,
          iconBytes,
        );
        appsProvider.apps[appFolder1.listingKey] = AppInMemory(
          appFolder1,
          null,
          null,
          iconBytes,
        );
        settings.appFolders = <AppFolder>[
          const AppFolder(id: 'f_emulators', name: 'Emulators'),
        ];

        // Landscape split-screen size.
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1100, 700);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProvider<AppsProvider>.value(value: appsProvider),
            ],
            child: MaterialApp(
              navigatorKey: navKey,
              builder: (BuildContext context, Widget? child) {
                return ControllerNavigationHost(
                  navigatorKey: navKey,
                  child: child!,
                );
              },
              home: AppsPage(key: appsKey),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Split drag handle is wrapped in ExcludeFocus.
        final Finder handle = find.byKey(
          const ValueKey<String>('apps_split_drag_handle'),
        );
        expect(handle, findsOneWidget);
        final Finder excludeAncestor = find.ancestor(
          of: handle,
          matching: find.byWidgetPredicate(
            (Widget w) => w is ExcludeFocus && w.excluding,
          ),
        );
        expect(excludeAncestor, findsWidgets);

        // 2. Switching folder tabs with controller active focuses first app entry in new folder.
        ControllerNavigation.activateFocusHighlight();
        appsKey.currentState!.selectFolderTab('f_emulators');
        await tester.pumpAndSettle();
        expect(
          ControllerNavigation.focusedAppListingKey,
          appFolder1.listingKey,
        );

        // Switch back to Home tab -> focuses first app entry in Home.
        appsKey.currentState!.selectFolderTab(null);
        await tester.pumpAndSettle();
        expect(
          ControllerNavigation.focusedAppListingKey,
          anyOf(app1.listingKey, app2.listingKey),
        );

        // 3. Split-screen embedded AppPage: focus inside right pane, press controller Back ->
        //    moves focus to first app entry in left list while keeping AppPage visible.
        appsKey.currentState!.openAppById(app2.listingKey, autoScroll: false);
        await tester.pumpAndSettle();
        expect(find.byType(AppPage), findsOneWidget);

        final BuildContext appPageCtx = tester.element(find.byType(AppPage));
        final bool focusedRight = ControllerNavigation.focusFirstInContext(
          appPageCtx,
        );
        expect(focusedRight, isTrue);
        await tester.pump();
        expect(ControllerNavigation.isFocusInsideContext(appPageCtx), isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
        await tester.pumpAndSettle();

        // Right-hand AppPage stays open, and focus returned to first app entry.
        expect(find.byType(AppPage), findsOneWidget);
        expect(ControllerNavigation.isFocusInsideContext(appPageCtx), isFalse);
        expect(
          ControllerNavigation.focusedAppListingKey,
          anyOf(app1.listingKey, app2.listingKey),
        );
      },
    );

    testWidgets(
      'Portrait full-screen AppPage Back focuses the first app entry in Apps list',
      (WidgetTester tester) async {
        final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
        final GlobalKey<AppsPageState> appsKey = GlobalKey<AppsPageState>();

        final App app1 = _makeApp('com.example.first', 'AAA First App');
        final App app2 = _makeApp('com.example.second', 'ZZZ Second App');
        appsProvider.apps[app1.listingKey] = AppInMemory(
          app1,
          null,
          null,
          iconBytes,
        );
        appsProvider.apps[app2.listingKey] = AppInMemory(
          app2,
          null,
          null,
          iconBytes,
        );

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(420, 900);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProvider<AppsProvider>.value(value: appsProvider),
            ],
            child: MaterialApp(
              navigatorKey: navKey,
              builder: (BuildContext context, Widget? child) {
                return ControllerNavigationHost(
                  navigatorKey: navKey,
                  child: child!,
                );
              },
              home: AppsPage(key: appsKey),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ControllerNavigation.activateFocusHighlight();
        appsKey.currentState!.openAppById(app2.listingKey, autoScroll: false);
        await tester.pumpAndSettle();
        expect(find.byType(AppPage), findsOneWidget);

        // Press controller Back (B) to pop full-screen AppPage.
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
        await tester.pumpAndSettle();

        expect(find.byType(AppPage), findsNothing);
        expect(
          ControllerNavigation.focusedAppListingKey,
          anyOf(app1.listingKey, app2.listingKey),
        );
      },
    );
  });
}
