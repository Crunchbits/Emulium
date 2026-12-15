import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' show parse;
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/app_sources/googleplay.dart';
import 'package:obtainium/app_sources/html.dart';
import 'package:obtainium/app_sources/weblink.dart';
import 'package:obtainium/pages/app.dart';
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
    tempAppsDir = Directory.systemTemp.createTempSync('emulium_gp_wl_test_');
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

  group('GooglePlay source parsing and update semantics', () {
    test('normalizes play.google.com and market:// URLs and auto-selects GooglePlay', () {
      const String marketUrl = 'market://details?id=com.example.retro';
      expect(
        preStandardizeUrl(marketUrl),
        'https://play.google.com/store/apps/details?id=com.example.retro',
      );
      expect(SourceProvider().getSource(marketUrl), isA<GooglePlay>());
      expect(
        SourceProvider().getSource(
          'https://play.google.com/store/apps/details?id=com.example.retro&hl=en&gl=US',
        ),
        isA<GooglePlay>(),
      );
      expect(
        GooglePlay().standardizeUrl(
          'https://play.google.com/store/apps/details?id=com.example.retro&hl=fr&pli=1',
        ),
        'https://play.google.com/store/apps/details?id=com.example.retro',
      );
      expect(extractGooglePlayPackageId(marketUrl), 'com.example.retro');
    });

    test('parses JSON-LD, upsized icon, version, Updated on date, and What\'s New', () {
      final List<dynamic> ds5Slots = List<dynamic>.filled(146, null);
      ds5Slots[144] = <dynamic>[
        null,
        <dynamic>[null, 'Fixed gamepad input<br>Added shaders.'],
      ];
      final String ds5Data =
          '[null,[null,null,${List<dynamic>.from(ds5Slots).map((dynamic e) => e == null ? 'null' : '[null,[null,"Fixed gamepad input<br>Added shaders."]]').toList()}]]';
      final String html = '''
<!doctype html>
<html>
  <head>
    <meta property="og:title" content="RetroBox - Apps on Google Play" />
    <meta property="og:image" content="https://play-lh.googleusercontent.com/abc123=w240-h480" />
    <script type="application/ld+json">
      {
        "@context": "https://schema.org",
        "@type": "SoftwareApplication",
        "name": "RetroBox",
        "author": {"@type": "Person", "name": "Crunchbits"},
        "image": "https://play-lh.googleusercontent.com/abc123=s64",
        "softwareVersion": "3.2.1"
      }
    </script>
    <script>AF_initDataCallback({key: 'ds:5', hash: '1', data:$ds5Data, sideChannel: {}});</script>
  </head>
  <body>
    <div>Updated on</div>
    <div>Oct 14, 2026</div>
  </body>
</html>
''';
      final GooglePlayParsedListing parsed = parseGooglePlayListingHtml(
        html,
        'com.crunchbits.retrobox',
      );
      expect(parsed.name, 'RetroBox');
      expect(parsed.author, 'Crunchbits');
      expect(
        parsed.iconUrl,
        'https://play-lh.googleusercontent.com/abc123=s256',
      );
      expect(parsed.version, '3.2.1');
      expect(parsed.releaseDate, DateTime(2026, 10, 14));
      expect(parsed.changeLog, 'Fixed gamepad input\nAdded shaders.');
    });

    test('Varies with device never produces false update or downgrade badges', () {
      expect(isPlayStoreVariesWithDeviceVersion('Varies with device'), isTrue);
      expect(isPlayStoreVariesWithDeviceVersion('varies with device'), isTrue);
      expect(isPlayStoreVariesWithDeviceVersion('2.4.0'), isFalse);

      final App variesApp = GooglePlay().postProcessApp(
        const App(
          id: 'com.google.android.apps.maps',
          url:
              'https://play.google.com/store/apps/details?id=com.google.android.apps.maps',
          author: 'Google LLC',
          name: 'Maps',
          installedVersion: '11.150.0101',
          latestVersion: kPlayStoreVariesWithDevice,
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          additionalSettings: <String, dynamic>{},
        ),
      );
      expect(variesApp.additionalSettings['trackOnly'], isTrue);
      expect(variesApp.additionalSettings['googlePlayLink'], isTrue);
      expect(isGooglePlayApp(variesApp), isTrue);
      expect(appHasActionableUpdate(variesApp), isFalse);
      expect(versionOrderUncertainUpdate(variesApp), isFalse);
      expect(appOffersDowngrade(variesApp), isFalse);
      expect(
        appUpdateIsUserVisible(variesApp, includeVersionOrderUncertain: true),
        isFalse,
      );
    });
  });

  group('WebLink source metadata, defaults, and update guards', () {
    test('never auto-selects over HTML, but works when overridden', () {
      expect(
        SourceProvider().getSource('https://example.org/wiki'),
        isA<HTML>(),
      );
      expect(
        SourceProvider().getSource(
          'https://example.org/wiki',
          overrideSource: 'WebLink',
        ),
        isA<WebLink>(),
      );
    });

    test('parses title, site name, and prefers raster apple-touch-icon over SVG', () {
      const String html = '''
<!doctype html>
<html>
  <head>
    <title>Fallback Title</title>
    <meta property="og:title" content="Emulation Wiki" />
    <meta property="og:site_name" content="EmuDocs" />
    <link rel="icon" type="image/svg+xml" href="/logo.svg" />
    <link rel="icon" sizes="32x32" href="/favicon-32.png" />
    <link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png" />
  </head>
  <body></body>
</html>
''';
      final WebLinkParsedMetadata meta = parseWebLinkMetadataDocument(
        parse(html),
        Uri.parse('https://emudocs.example.org/guides/shaders'),
      );
      expect(meta.title, 'Emulation Wiki');
      expect(meta.siteName, 'EmuDocs');
      expect(
        meta.iconUrl,
        'https://emudocs.example.org/apple-touch-icon.png',
      );
    });

    test('postProcessApp applies default Link note and link badge, and suppresses updates', () {
      final App linkApp = WebLink().postProcessApp(
        const App(
          id: 'abc123def456',
          url: 'https://emudocs.example.org/guides',
          author: 'EmuDocs',
          name: 'Emulation Wiki',
          latestVersion: '',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          overrideSource: 'WebLink',
          additionalSettings: <String, dynamic>{},
        ),
      );
      expect(isWebLinkApp(linkApp), isTrue);
      expect(linkApp.additionalSettings['trackOnly'], isTrue);
      expect(linkApp.additionalSettings['webLinkOnly'], isTrue);
      expect(linkApp.additionalSettings['about'], kWebLinkDefaultNote);
      expect(linkApp.additionalSettings['badgeIcon'], kWebLinkDefaultBadgeIcon);
      expect(appHasActionableUpdate(linkApp), isFalse);
      expect(versionOrderUncertainUpdate(linkApp), isFalse);
      expect(appOffersDowngrade(linkApp), isFalse);
      expect(appUpdateIsUserVisible(linkApp), isFalse);

      // Excluded from manual pull-to-refresh list.
      expect(
        appIdsForManualRefresh(
          apps: <App>[linkApp],
          onDemandOnlyList: false,
          folderId: null,
          showFolderedAppsOnMainPage: true,
          existingFolderIds: const <String>{},
        ),
        isEmpty,
      );

      // Respects explicit user clear via customization flags.
      final App clearedLinkApp = WebLink().postProcessApp(
        linkApp.copyWith(
          additionalSettings: const <String, dynamic>{
            'webLinkNoteCustomized': true,
            'webLinkBadgeCustomized': true,
          },
        ),
      );
      expect(clearedLinkApp.additionalSettings.containsKey('about'), isFalse);
      expect(
        clearedLinkApp.additionalSettings.containsKey('badgeIcon'),
        isFalse,
      );
    });

    test('GooglePlay and WebLink entries round-trip through JSON export/import', () {
      final App gp = GooglePlay().postProcessApp(
        const App(
          id: 'com.example.playapp',
          url:
              'https://play.google.com/store/apps/details?id=com.example.playapp',
          author: 'Dev',
          name: 'Play App',
          latestVersion: '1.5.0',
          iconUrl: 'https://play-lh.googleusercontent.com/icon=s256',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          additionalSettings: <String, dynamic>{
            'about': 'Controller friendly',
            'badgeIcon': 'sports_esports',
          },
        ),
      );
      final App wl = WebLink().postProcessApp(
        const App(
          id: 'deadbeef1234',
          url: 'https://example.org/roms-guide',
          author: 'example.org',
          name: 'Guide',
          latestVersion: '',
          iconUrl: 'https://example.org/apple-touch-icon.png',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          overrideSource: 'WebLink',
          additionalSettings: <String, dynamic>{},
        ),
      );

      final App gpRestored = App.fromJson(gp.toJson());
      expect(isGooglePlayApp(gpRestored), isTrue);
      expect(gpRestored.iconUrl, gp.iconUrl);
      expect(gpRestored.additionalSettings['about'], 'Controller friendly');
      expect(gpRestored.additionalSettings['badgeIcon'], 'sports_esports');

      final App wlRestored = App.fromJson(wl.toJson());
      expect(isWebLinkApp(wlRestored), isTrue);
      expect(wlRestored.overrideSource, 'WebLink');
      expect(wlRestored.iconUrl, wl.iconUrl);
      expect(wlRestored.additionalSettings['about'], 'Link');
      expect(wlRestored.additionalSettings['badgeIcon'], 'link');
    });
  });

  group('AppPage UI for GooglePlay and WebLink', () {
    Future<void> pumpAppPage(WidgetTester tester, App app) async {
      appsProvider.apps[app.listingKey] = AppInMemory(
        app,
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
          child: MaterialApp(home: AppPage(appId: app.listingKey)),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('GooglePlay not installed shows View Link only (no Open or Install)', (
      WidgetTester tester,
    ) async {
      final App gp = GooglePlay().postProcessApp(
        const App(
          id: 'com.example.playapp',
          url:
              'https://play.google.com/store/apps/details?id=com.example.playapp',
          author: 'Dev Studio',
          name: 'Play App',
          installedVersion: null,
          latestVersion: '2.4.0',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          additionalSettings: <String, dynamic>{},
        ),
      );
      await pumpAppPage(tester, gp);

      expect(
        find.byKey(const ValueKey<String>('app_detail_view_link_button')),
        findsOneWidget,
      );
      expect(find.text('View Link'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('app_detail_open_button')),
        findsNothing,
      );
      expect(find.text('None → 2.4.0'), findsOneWidget);
    });

    testWidgets('GooglePlay installed shows Open on left and View Link on right', (
      WidgetTester tester,
    ) async {
      final App gp = GooglePlay().postProcessApp(
        const App(
          id: 'com.example.playapp',
          url:
              'https://play.google.com/store/apps/details?id=com.example.playapp',
          author: 'Dev Studio',
          name: 'Play App',
          installedVersion: '2.0.0',
          latestVersion: '2.4.0',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          additionalSettings: <String, dynamic>{},
        ),
      );
      await pumpAppPage(tester, gp);

      final Finder openBtn = find.byKey(
        const ValueKey<String>('app_detail_open_button'),
      );
      final Finder viewLinkBtn = find.byKey(
        const ValueKey<String>('app_detail_view_link_button'),
      );
      expect(openBtn, findsOneWidget);
      expect(viewLinkBtn, findsOneWidget);
      expect(
        tester.getTopLeft(openBtn).dx,
        lessThan(tester.getTopLeft(viewLinkBtn).dx),
      );
      expect(
        find.byKey(const ValueKey<String>('app_detail_skip_menu_button')),
        findsNothing,
      );
    });

    testWidgets('WebLink shows View Link only, hides Version card, and renders default Link note', (
      WidgetTester tester,
    ) async {
      final App wl = WebLink().postProcessApp(
        const App(
          id: 'deadbeef9999',
          url: 'https://example.org/docs',
          author: 'example.org',
          name: 'Example Docs',
          latestVersion: '',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          overrideSource: 'WebLink',
          additionalSettings: <String, dynamic>{},
        ),
      );
      await pumpAppPage(tester, wl);

      expect(
        find.byKey(const ValueKey<String>('app_detail_view_link_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('app_detail_open_button')),
        findsNothing,
      );
      expect(find.text('Version'), findsNothing);
      expect(find.text('Link'), findsOneWidget);
    });
  });

  group('Controller navigation focus recovery', () {
    testWidgets('D-pad recovers focus onto a visible control when focus is lost', (
      WidgetTester tester,
    ) async {
      final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
      final FocusNode firstButtonFocus = FocusNode(debugLabel: 'first_btn');
      addTearDown(firstButtonFocus.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settings,
          child: MaterialApp(
            navigatorKey: navKey,
            builder: (BuildContext context, Widget? child) {
              return ControllerNavigationHost(
                navigatorKey: navKey,
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: Scaffold(
              body: Column(
                children: [
                  FilledButton(
                    focusNode: firstButtonFocus,
                    onPressed: () {},
                    child: const Text('First'),
                  ),
                  FilledButton(onPressed: () {}, child: const Text('Second')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ensure focus starts lost/null.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        ControllerNavigation.isValidVisibleFocusNode(
          FocusManager.instance.primaryFocus,
        ),
        isFalse,
      );

      // Press D-pad Down: focus must recover cleanly onto a real focusable leaf.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      expect(ControllerNavigation.focusHighlightActive.value, isTrue);
      expect(
        ControllerNavigation.isValidVisibleFocusNode(
          FocusManager.instance.primaryFocus,
        ),
        isTrue,
      );
    });
  });
}
