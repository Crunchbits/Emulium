import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/category_icon_picker.dart';
import 'package:obtainium/components/icon_color_picker_dialog.dart';
import 'package:obtainium/folders/app_folder.dart';
import 'package:obtainium/pages/app.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/notifications_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/utils/category_icons.dart';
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

  int? lastSavedReminderDays;
  String? lastRecordedOpenedKey;

  @override
  Future<void> setWebLinkReminderDays(String listingKey, int days) async {
    lastSavedReminderDays = days;
    final AppInMemory? existing = apps[listingKey];
    if (existing == null) return;
    apps[listingKey] = AppInMemory(
      withWebLinkReminderDays(existing.app, days),
      existing.downloadProgress,
      existing.installedInfo,
      existing.icon,
    );
    notifyListeners();
  }

  @override
  Future<void> recordWebLinkOpened(String listingKey) async {
    lastRecordedOpenedKey = listingKey;
    final AppInMemory? existing = apps[listingKey];
    if (existing == null) return;
    apps[listingKey] = AppInMemory(
      withWebLinkOpenedNow(existing.app),
      existing.downloadProgress,
      existing.installedInfo,
      existing.icon,
    );
    notifyListeners();
  }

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
    tempAppsDir = Directory.systemTemp.createTempSync('emulium_retro_test_');
    SharedPreferences.setMockInitialValues(<String, Object>{
      'checkOnStart': false,
      'progressiveBlurEnabled': false,
      'useGradientBackground': false,
      'reduceVisualEffects': true,
      'showFoldersAsTabs': false,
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
    appsProvider.dispose();
    settings.dispose();
    if (tempAppsDir.existsSync()) {
      tempAppsDir.deleteSync(recursive: true);
    }
  });

  group('RetroActive SVG library & attribution', () {
    test('bundles all 547 SVGs with expected swipeable tabs and LICENSE.txt', () {
      expect(kRetroActiveIconOptions.length, 547);
      expect(kRetroActiveIconGroups.first, kAllIconsGroup);
      expect(
        kRetroActiveIconGroups,
        containsAllInOrder(<String>[
          'All',
          'Nintendo',
          'Sega',
          'Sony',
          'Atari',
          'NEC & SNK',
          'Commodore & PC',
          'Arcade & Engines',
          'Other Consoles',
          'UI & Actions',
        ]),
      );

      for (final CategoryIconOption option in kRetroActiveIconOptions) {
        expect(option.isRetroActive, isTrue);
        expect(option.id.startsWith(kRetroActiveIconPrefix), isTrue);
        expect(File(option.assetPath!).existsSync(), isTrue);
      }

      final File licenseFile = File(kRetroActiveLicenseAssetPath);
      expect(licenseFile.existsSync(), isTrue);
      final String licenseText = licenseFile.readAsStringSync();
      expect(licenseText, contains('MIT License'));
      expect(licenseText, contains('baxysquare'));
      expect(licenseText, contains('baxy-retroarch-themes'));
    });

    test('searchRetroActiveIcons filters by query and category tab', () {
      final List<CategoryIconOption> gbAll = searchRetroActiveIcons('game boy');
      expect(gbAll, isNotEmpty);
      expect(gbAll.any((CategoryIconOption o) => o.label.contains('(Media)')), isTrue);

      final List<CategoryIconOption> gbNintendo = searchRetroActiveIcons(
        'game boy',
        group: 'Nintendo',
      );
      expect(gbNintendo.length, gbAll.length);

      final List<CategoryIconOption> gbSony = searchRetroActiveIcons(
        'game boy',
        group: 'Sony',
      );
      expect(gbSony, isEmpty);
    });

    testWidgets('AppCategoryIcon renders SvgPicture for RetroActive IDs', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppCategoryIcon(
              iconId: 'retroactive:nintendo_game_boy',
              size: 28,
            ),
          ),
        ),
      );
      expect(find.byType(SvgPicture), findsOneWidget);
      expect(hasValidAppIcon('retroactive:nintendo_game_boy'), isTrue);
    });
  });

  group('Material Symbols custom color encoding & picker UI', () {
    test('encodes, parses, and resolves custom Material Symbol colors', () {
      const Color orange = Color(0xFFFF5722);
      final String encoded = formatAppIconId(
        'sports_esports',
        customColor: orange,
      );
      expect(encoded, 'sports_esports@#FF5722');

      final ParsedAppIconId? parsed = parseAppIconId(encoded);
      expect(parsed, isNotNull);
      expect(parsed!.baseId, 'sports_esports');
      expect(parsed.isMaterialSymbol, isTrue);
      expect(parsed.customColor, orange);

      expect(categoryIconDataFor(encoded), isNotNull);
      expect(categoryIconCustomColorFor(encoded), orange);
      expect(hasValidAppIcon(encoded), isTrue);
      expect(categoryIconOptionFor(encoded)?.id, 'sports_esports');

      // RetroActive IDs remain full-color and ignore custom colors.
      expect(
        formatAppIconId('retroactive:nintendo_game_boy', customColor: orange),
        'retroactive:nintendo_game_boy',
      );
      expect(
        categoryIconCustomColorFor('retroactive:nintendo_game_boy'),
        isNull,
      );
    });

    testWidgets('AppCategoryIcon applies custom Material Symbol color over default', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                AppCategoryIcon(
                  iconId: 'sports_esports@#FF5722',
                  color: Colors.blue,
                  size: 24,
                ),
                AppCategoryIcon(
                  iconId: 'sports_esports',
                  color: Colors.blue,
                  size: 24,
                ),
              ],
            ),
          ),
        ),
      );
      final List<CategorySymbolIcon> icons = tester
          .widgetList<CategorySymbolIcon>(find.byType(CategorySymbolIcon))
          .toList();
      expect(icons.length, 2);
      expect(icons[0].color, const Color(0xFFFF5722));
      expect(icons[1].color, Colors.blue);
    });

    testWidgets('custom color dialog syncs Hex & RGB fields and returns chosen color', (
      WidgetTester tester,
    ) async {
      Color? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext ctx) => FilledButton(
                onPressed: () async {
                  result = await showIconColorPickerDialog(
                    ctx,
                    initialColor: const Color(0xFF1E88E5),
                  );
                },
                child: const Text('Pick'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Pick'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('icon_color_wheel')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('icon_color_hex_field')),
        '#00C853',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('icon_color_r_field')),
            )
            .controller
            ?.text,
        '0',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('icon_color_g_field')),
            )
            .controller
            ?.text,
        '200',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('icon_color_b_field')),
            )
            .controller
            ?.text,
        '83',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('icon_color_apply_button')),
      );
      await tester.pumpAndSettle();
      expect(result, const Color(0xFF00C853));
    });

    testWidgets('icon picker switches between Material Symbols and RetroActive and encodes custom color', (
      WidgetTester tester,
    ) async {
      CategoryIconSelection? selection;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext ctx) => FilledButton(
                onPressed: () async {
                  selection = await showCategoryIconPickerSheet(ctx);
                },
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      // Switch to RetroActive library and verify tabs + attribution footer.
      await tester.tap(find.text('RetroActive'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('retroactive_attribution_footer')),
        findsOneWidget,
      );
      expect(find.text('Nintendo'), findsOneWidget);

      // Switch back to Material Symbols, choose Red preset, and pick an icon.
      await tester.tap(find.text('Material Symbols'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('icon_color_preset_#E53935')),
      );
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, 'sports_esports');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CategorySymbolIcon).first);
      await tester.pumpAndSettle();

      expect(selection, isNotNull);
      expect(selection!.iconId, endsWith('@#E53935'));
    });
  });

  group('Web Link Last Opened card, list date & reminders', () {
    test('tracks lastOpenedAt, due state, anti-spam notification cycle, and reset on open', () {
      final DateTime day0 = DateTime.utc(2026, 10, 1, 12);
      final DateTime day6 = DateTime.utc(2026, 10, 7, 11);
      final DateTime day8 = DateTime.utc(2026, 10, 9, 12);

      App link = WebLink().postProcessApp(
        const App(
          id: 'link12345678',
          url: 'https://emudocs.example.org',
          author: 'EmuDocs',
          name: 'EmuDocs',
          latestVersion: '',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          overrideSource: 'WebLink',
          additionalSettings: <String, dynamic>{},
        ),
      );

      expect(webLinkLastOpenedAt(link), isNull);
      expect(webLinkReminderDays(link), 0);
      expect(isWebLinkReminderDue(link, now: day8), isFalse);

      link = withWebLinkReminderDays(link, 7, now: day0);
      expect(webLinkReminderDays(link), 7);
      expect(isWebLinkReminderDue(link, now: day6), isFalse);
      expect(isWebLinkReminderDue(link, now: day8), isTrue);
      expect(shouldNotifyWebLinkReminder(link, now: day8), isTrue);

      // Once notified for this cycle, don't spam on subsequent wake-ups.
      link = withWebLinkReminderNotified(link);
      expect(isWebLinkReminderDue(link, now: day8), isTrue);
      expect(shouldNotifyWebLinkReminder(link, now: day8), isFalse);

      // Opening the link records lastOpenedAt and resets the reminder timer.
      link = withWebLinkOpenedNow(link, now: day8);
      expect(webLinkLastOpenedAt(link), isNotNull);
      expect(isWebLinkReminderDue(link, now: day8), isFalse);
      expect(
        shouldNotifyWebLinkReminder(
          link,
          now: day8.add(const Duration(days: 7)),
        ),
        isTrue,
      );

      final WebLinkReminderNotification notif = WebLinkReminderNotification(
        <App>[link],
      );
      expect(notif.id, webLinkReminderNotificationId);
      expect(notif.appId, link.listingKey);
      expect(notif.message, contains('EmuDocs'));
    });

    testWidgets('AppPage shows Link Activity card above Details and lets user configure reminder', (
      WidgetTester tester,
    ) async {
      final DateTime oldOpen = DateTime.now().subtract(const Duration(days: 20));
      App wl = WebLink().postProcessApp(
        const App(
          id: 'deadbeef8888',
          url: 'https://example.org/wiki',
          author: 'example.org',
          name: 'Wiki Link',
          latestVersion: '',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          overrideSource: 'WebLink',
          additionalSettings: <String, dynamic>{},
        ),
      );
      wl = withWebLinkOpenedNow(wl, now: oldOpen);
      wl = withWebLinkReminderDays(wl, 14, now: oldOpen);

      appsProvider.apps[wl.listingKey] = AppInMemory(wl, null, null, iconBytes);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 900);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<AppsProvider>.value(value: appsProvider),
          ],
          child: MaterialApp(home: AppPage(appId: wl.listingKey)),
        ),
      );
      await tester.pumpAndSettle();

      final Finder activityCard = find.byKey(
        const ValueKey<String>('web_link_activity_card'),
      );
      final Finder detailsTitle = find.text('DETAILS');
      expect(activityCard, findsOneWidget);
      expect(detailsTitle, findsOneWidget);
      expect(
        tester.getTopLeft(activityCard).dy,
        lessThan(tester.getTopLeft(detailsTitle).dy),
      );
      expect(
        find.byKey(const ValueKey<String>('web_link_due_badge')),
        findsOneWidget,
      );

      // Tap Check reminder row -> select 30 days -> Save.
      await tester.tap(
        find.byKey(const ValueKey<String>('web_link_reminder_row')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('web_link_reminder_preset_30')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('web_link_reminder_save_button')),
      );
      await tester.pumpAndSettle();

      expect(appsProvider.lastSavedReminderDays, 30);
    });

    testWidgets('AppsPage shows last opened date in Version column for Web Links', (
      WidgetTester tester,
    ) async {
      final App wlNever = WebLink().postProcessApp(
        const App(
          id: 'link_never_01',
          url: 'https://example.org/never',
          author: 'example.org',
          name: 'Never Opened Link',
          latestVersion: '',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          overrideSource: 'WebLink',
          additionalSettings: <String, dynamic>{},
        ),
      );
      appsProvider.apps[wlNever.listingKey] = AppInMemory(
        wlNever,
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
          child: const MaterialApp(home: AppsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Never Opened Link'), findsOneWidget);
      expect(find.text('Never'), findsOneWidget);
    });
  });

  group('Export / Import round-trip for RetroActive, custom colors, and Web Link reminders', () {
    test('preserves RetroActive IDs, custom Material Symbol colors, and Web Link metadata', () {
      const AppFolder retroFolder = AppFolder(
        id: 'f1',
        name: 'Handhelds',
        iconId: 'retroactive:nintendo_game_boy',
      );
      const AppFolder coloredFolder = AppFolder(
        id: 'f2',
        name: 'Favorites',
        iconId: 'star@#FFB300',
      );
      expect(
        AppFolder.fromJson(retroFolder.toJson()).iconId,
        'retroactive:nintendo_game_boy',
      );
      expect(
        AppFolder.fromJson(coloredFolder.toJson()).iconId,
        'star@#FFB300',
      );

      settings.homeTabIcon = 'retroactive:retroarch';
      expect(settings.homeTabIcon, 'retroactive:retroarch');
      settings.setCategoryIcons(<String, String>{
        'Retro': 'retroactive:sony_playstation',
        'Tools': 'build@#00ACC1',
      });
      expect(settings.categoryIcons['Retro'], 'retroactive:sony_playstation');
      expect(settings.categoryIcons['Tools'], 'build@#00ACC1');

      final DateTime openedAt = DateTime.utc(2026, 11, 5, 10, 30);
      App wl = WebLink().postProcessApp(
        const App(
          id: 'link_export_01',
          url: 'https://example.org/roms',
          author: 'example.org',
          name: 'ROMs Guide',
          latestVersion: '',
          apkUrls: <MapEntry<String, String>>[],
          preferredApkIndex: 0,
          overrideSource: 'WebLink',
          additionalSettings: <String, dynamic>{
            'badgeIcon': 'retroactive:nintendo_super_nintendo_entertainment_system',
          },
        ),
      );
      wl = withWebLinkOpenedNow(wl, now: openedAt);
      wl = withWebLinkReminderDays(wl, 30, now: openedAt);

      final App restored = App.fromJson(wl.toJson());
      expect(
        restored.additionalSettings['badgeIcon'],
        'retroactive:nintendo_super_nintendo_entertainment_system',
      );
      expect(webLinkReminderDays(restored), 30);
      expect(webLinkLastOpenedAt(restored)?.toUtc(), openedAt);
    });
  });
}
