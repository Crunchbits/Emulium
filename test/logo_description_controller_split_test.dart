import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/app_dropdown_field.dart';
import 'package:obtainium/components/generated_form_renderer.dart'
    show TvTextFieldFocus;
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/pages/app.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/services/source_description_service.dart';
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
    ControllerNavigation.lastFocusedAppListingKey = null;
    tempAppsDir = Directory.systemTemp.createTempSync('emulium_s2_test_');
    SharedPreferences.setMockInitialValues(<String, Object>{
      'checkOnStart': false,
      'progressiveBlurEnabled': false,
      'useGradientBackground': false,
      'reduceVisualEffects': true,
      'showFoldersAsTabs': false,
      'appsListGroupBy': 'none',
    });
    settings = SettingsProvider()
      ..prefs = await SharedPreferences.getInstance();
    appsProvider = _TestAppsProvider()
      ..settingsProvider = settings
      ..cachedAppsDir = tempAppsDir;
    iconBytes = (await rootBundle.load(
      'assets/graphics/icon_small.png',
    )).buffer.asUint8List();
  });

  tearDown(() {
    ControllerNavigation.deactivateFocusHighlight();
    ControllerNavigation.focusedAppListingKey = null;
    ControllerNavigation.lastFocusedAppListingKey = null;
    appsProvider.dispose();
    settings.dispose();
    if (tempAppsDir.existsSync()) {
      tempAppsDir.deleteSync(recursive: true);
    }
  });

  group('Emulium launcher icons & adaptive background', () {
    test('configures #1B1429 adaptive background and generated mipmap icons', () {
      final String colorsXml = File(
        'android/app/src/main/res/values/colors.xml',
      ).readAsStringSync();
      expect(colorsXml, contains('#1B1429'));
      expect(colorsXml, contains('#BE9BFF'));

      final String adaptiveXml = File(
        'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
      ).readAsStringSync();
      expect(adaptiveXml, contains('@mipmap/ic_launcher_foreground'));
      expect(
        File('android/app/src/main/res/drawable/ic_launcher_foreground.xml')
            .existsSync(),
        isFalse,
      );

      for (final String density in <String>[
        'mdpi',
        'hdpi',
        'xhdpi',
        'xxhdpi',
        'xxxhdpi',
      ]) {
        expect(
          File(
            'android/app/src/main/res/mipmap-$density/ic_launcher.png',
          ).existsSync(),
          isTrue,
        );
        expect(
          File(
            'android/app/src/main/res/mipmap-$density/ic_launcher_foreground.png',
          ).existsSync(),
          isTrue,
        );
      }
      expect(File('assets/graphics/icon_small.png').existsSync(), isTrue);
      expect(File('assets/graphics/icon.png').existsSync(), isTrue);
    });
  });

  group('Source description fetcher & Notes UI', () {
    test('extracts concise descriptions from JSON APIs, Google Play HTML, F-Droid, and Web Links', () {
      expect(
        extractDescriptionFromJson(
          '{"name":"Emulium","description":"Fast emulator & app manager for handhelds."}',
        ),
        'Fast emulator & app manager for handhelds.',
      );

      const String playHtml = '''
      <html><head>
        <meta name="description" content="Retro handheld frontend and launcher.">
        <script type="application/ld+json">
          {"@type":"SoftwareApplication","description":"Longer JSON-LD description"}
        </script>
      </head><body></body></html>
      ''';
      expect(
        extractDescriptionFromHtml(playHtml, isGooglePlay: true),
        'Retro handheld frontend and launcher.',
      );

      const String webLinkHtml = '''
      <html><head>
        <meta property="og:description" content="  Community wiki for handheld emulators.  ">
      </head><body></body></html>
      ''';
      expect(
        extractDescriptionFromHtml(webLinkHtml),
        'Community wiki for handheld emulators.',
      );

      const String fdroidHtml = '''
      <html><body><div class="package-summary">Open-source NES emulator</div></body></html>
      ''';
      expect(
        extractDescriptionFromHtml(fdroidHtml),
        'Open-source NES emulator',
      );

      expect(
        canFetchSourceDescription('https://github.com/Crunchbits/Emulium'),
        isTrue,
      );
      expect(
        canFetchSourceDescription(
          'https://play.google.com/store/apps/details?id=org.ppsspp.ppsspp',
        ),
        isTrue,
      );
      expect(
        canFetchSourceDescription(
          'https://example.com/app.apk',
          overrideSource: 'DirectAPKLink',
        ),
        isFalse,
      );
      expect(
        canFetchSourceDescription('https://example.com/release/app.apk'),
        isFalse,
      );
    });

    testWidgets(
      'FetchSourceDescriptionButton auto-fills empty notes and default WebLink "Link", and prompts Replace/Append/Cancel when custom notes exist',
      (WidgetTester tester) async {
        final TextEditingController notesCtrl = TextEditingController();
        bool isWebLink = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: FetchSourceDescriptionButton(
                  urlProvider: () => 'https://github.com/example/emu',
                  isWebLinkProvider: () => isWebLink,
                  notesController: notesCtrl,
                  fetcherOverride: (_) async => 'Fetched emulator summary.',
                ),
              ),
            ),
          ),
        );

        // 1. Empty notes -> auto-applies without dialog.
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_source_description_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(notesCtrl.text, 'Fetched emulator summary.');

        // 2. Default WebLink placeholder "Link" -> auto-replaces without dialog.
        isWebLink = true;
        notesCtrl.text = kWebLinkDefaultNote;
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_source_description_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(notesCtrl.text, 'Fetched emulator summary.');

        // 3. Existing custom notes -> opens confirmation dialog: Append.
        isWebLink = false;
        notesCtrl.text = 'My custom note';
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_source_description_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_desc_append_button')),
        );
        await tester.pumpAndSettle();
        expect(notesCtrl.text, 'My custom note\n\nFetched emulator summary.');

        // 4. Existing custom notes -> Replace.
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_source_description_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_desc_replace_button')),
        );
        await tester.pumpAndSettle();
        expect(notesCtrl.text, 'Fetched emulator summary.');

        // 5. Cancel leaves existing notes unchanged.
        notesCtrl.text = 'Keep this';
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_source_description_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('fetch_desc_cancel_button')),
        );
        await tester.pumpAndSettle();
        expect(notesCtrl.text, 'Keep this');

        // 6. Export/Import round-trip of populated notes.
        final App app = _makeApp('com.example.emu', 'Emu').copyWith(
          additionalSettings: <String, dynamic>{'about': notesCtrl.text},
        );
        final App restored = App.fromJson(app.toJson());
        expect(restored.additionalSettings['about'], 'Keep this');
        notesCtrl.dispose();
      },
    );
  });

  group('Two-step TvTextFieldFocus, dropdown focus rings, LT/RT, and split-pane focus memory', () {
    testWidgets(
      'TvTextFieldFocus highlights without focusing TextField until Confirm, and exits on Confirm or Back',
      (WidgetTester tester) async {
        final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
        final FocusNode fieldFocus = FocusNode();
        addTearDown(fieldFocus.dispose);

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
              home: Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(onPressed: () {}, child: const Text('Top')),
                    TvTextFieldFocus(
                      key: const ValueKey<String>('two_step_tf'),
                      textFocusNode: fieldFocus,
                      child: TextField(focusNode: fieldFocus),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        ControllerNavigation.activateFocusHighlight();
        await tester.pump();

        final FocusNode outerFocus =
            ControllerNavigation.findFirstMatchingInContext(
              tester.element(find.byKey(const ValueKey<String>('two_step_tf'))),
            )!;
        outerFocus.requestFocus();
        await tester.pump();

        // Highlighted, NOT focused in TextField yet.
        expect(outerFocus.hasFocus, isTrue);
        expect(fieldFocus.hasFocus, isFalse);

        // Press Confirm (A) -> enters text editing.
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pumpAndSettle();
        expect(fieldFocus.hasFocus, isTrue);

        // Press Back (B) -> exits text editing back to outer highlight.
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
        await tester.pumpAndSettle();
        expect(fieldFocus.hasFocus, isFalse);
        expect(outerFocus.hasFocus, isTrue);

        // Press Confirm (A) to enter, then Confirm (A) again to exit.
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pumpAndSettle();
        expect(fieldFocus.hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pumpAndSettle();
        expect(fieldFocus.hasFocus, isFalse);
        expect(outerFocus.hasFocus, isTrue);
      },
    );

    testWidgets(
      'appDropdownField wraps dropdown with TvFocusRing for clear focus highlights',
      (WidgetTester tester) async {
        int selected = 0;
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settings,
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (BuildContext context) {
                    return appDropdownField<int>(
                      context: context,
                      value: selected,
                      labelText: 'Include in backup',
                      items: const <DropdownMenuItem<int>>[
                        DropdownMenuItem<int>(value: 0, child: Text('Apps')),
                        DropdownMenuItem<int>(
                          value: 1,
                          child: Text('Apps & settings'),
                        ),
                      ],
                      onChanged: (int? v) => selected = v ?? 0,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        expect(find.byType(TvFocusRing), findsOneWidget);
      },
    );

    testWidgets(
      'SplitPaneFocusController remembers last focused left/right elements on Left/Right crossing and Back, and auto-focuses right top on view change',
      (WidgetTester tester) async {
        final GlobalKey leftKey = GlobalKey();
        final GlobalKey rightKey = GlobalKey();
        final SplitPaneFocusController split = SplitPaneFocusController(
          leftPaneKey: leftKey,
          rightPaneKey: rightKey,
        );
        split.attach();
        addTearDown(split.detach);

        final FocusNode l1 = FocusNode(debugLabel: 'L1');
        final FocusNode l2 = FocusNode(debugLabel: 'L2');
        final FocusNode r1 = FocusNode(debugLabel: 'R1');
        final FocusNode r2 = FocusNode(debugLabel: 'R2');
        addTearDown(() {
          l1.dispose();
          l2.dispose();
          r1.dispose();
          r2.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  Expanded(
                    child: split.wrapLeftPane(
                      child: KeyedSubtree(
                        key: leftKey,
                        child: Column(
                          children: [
                            ElevatedButton(
                              focusNode: l1,
                              onPressed: () =>
                                  split.onRightPaneViewChanged(force: true),
                              child: const Text('Left 1'),
                            ),
                            ElevatedButton(
                              focusNode: l2,
                              onPressed: () =>
                                  split.onRightPaneViewChanged(force: true),
                              child: const Text('Left 2'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: split.wrapRightPane(
                      child: KeyedSubtree(
                        key: rightKey,
                        child: Column(
                          children: [
                            ElevatedButton(
                              focusNode: r1,
                              onPressed: () {},
                              child: const Text('Right 1'),
                            ),
                            ElevatedButton(
                              focusNode: r2,
                              onPressed: () {},
                              child: const Text('Right 2'),
                            ),
                          ],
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

        // Focus Left 2 -> press Right (no right focus yet) -> focuses top of right pane (R1).
        l2.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(r1.hasFocus, isTrue);

        // Move focus down to R2, then press Left -> returns to remembered L2 (not L1!).
        r2.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(l2.hasFocus, isTrue);

        // Press Right again -> returns to remembered R2 (not R1!).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(r2.hasFocus, isTrue);

        // Back from right pane -> returns to remembered L2.
        expect(split.focusLastLeftOrTop(), isTrue);
        await tester.pump();
        expect(l2.hasFocus, isTrue);

        // Activating L2 changes right-pane view -> resets right memory and focuses R1 (top).
        split.onRightPaneViewChanged(force: true);
        await tester.pumpAndSettle();
        expect(r1.hasFocus, isTrue);
      },
    );

    testWidgets(
      'Portrait Back from AppPage restores focus to the last focused app entry',
      (WidgetTester tester) async {
        final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
        final GlobalKey<AppsPageState> appsKey = GlobalKey<AppsPageState>();

        final App app1 = _makeApp('com.example.first', 'AAA First');
        final App app2 = _makeApp('com.example.second', 'ZZZ Second');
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

        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
        await tester.pumpAndSettle();

        expect(find.byType(AppPage), findsNothing);
        // Portrait Back returns to the exact last focused/opened app entry (app2).
        expect(ControllerNavigation.focusedAppListingKey, app2.listingKey);
      },
    );
  });
}
