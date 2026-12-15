import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/category_icon_picker.dart';
import 'package:obtainium/components/folder_tab_bar.dart';
import 'package:obtainium/folders/app_folder.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/providers/apps_provider_import_export.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/utils/category_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Full Google Material Symbols (rounded fill) library', () {
    test('includes the full rounded library organized into All + official categories', () {
      expect(kCategoryIconOptions.length, greaterThan(4000));
      expect(kCategoryIconGroups.first, kAllIconsGroup);
      expect(kCategoryIconGroups.last, 'Others');
      expect(kCategoryIconGroups.length, greaterThanOrEqualTo(18));
      expect(kCategoryIconGroups, contains('Activities'));
      expect(kCategoryIconGroups, contains('Audio & Video'));
      expect(kCategoryIconGroups, contains('UI Actions'));

      // Folder default fallback and custom icon resolution.
      expect(folderIconDataFor(null), kDefaultFolderIcon);
      expect(folderIconDataFor(''), kDefaultFolderIcon);
      expect(folderIconDataFor('does_not_exist_xyz'), kDefaultFolderIcon);
      expect(folderIconDataFor('sports_esports'), Symbols.sports_esports_rounded);
    });

    test('searchCategoryIcons filters within All and within individual category tabs', () {
      final List<CategoryIconOption> allMatches = searchCategoryIcons(
        'esports',
        group: kAllIconsGroup,
      );
      expect(allMatches.any((o) => o.id == 'sports_esports'), isTrue);

      final List<CategoryIconOption> activitiesMatches = searchCategoryIcons(
        'esports',
        group: 'Activities',
      );
      expect(activitiesMatches.any((o) => o.id == 'sports_esports'), isTrue);

      final List<CategoryIconOption> transitMatches = searchCategoryIcons(
        'esports',
        group: 'Transit',
      );
      expect(transitMatches.any((o) => o.id == 'sports_esports'), isFalse);
    });

    testWidgets('icon picker shows swipeable tabs starting with All and searchable grid', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      CategoryIconSelection? result;
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: sp,
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    result = await showCategoryIconPickerSheet(
                      context,
                      title: 'Choose folder icon',
                    );
                  },
                  child: const Text('Pick'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pick'));
      await tester.pumpAndSettle();

      expect(find.text('Choose folder icon'), findsOneWidget);
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byType(TabBarView), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Actions'), findsOneWidget);

      // Search filters icons across tabs and allows selecting an icon.
      await tester.enterText(find.byType(TextField), 'sports_esports');
      await tester.pumpAndSettle();

      final Finder esportsTile = find.byTooltip('Sports Esports');
      expect(esportsTile, findsOneWidget);
      await tester.tap(esportsTile);
      await tester.pumpAndSettle();

      expect(result?.iconId, 'sports_esports');
    });
  });

  group('AppFolder iconId and showFoldersAsTabs setting', () {
    test('AppFolder serializes, deserializes, and updates iconId', () {
      const AppFolder folder = AppFolder(
        id: 'f1',
        name: 'Games',
        iconId: 'sports_esports',
      );
      final Map<String, dynamic> encoded = folder.toJson();
      expect(encoded['iconId'], 'sports_esports');

      final AppFolder decoded = AppFolder.fromJson(encoded);
      expect(decoded.id, 'f1');
      expect(decoded.name, 'Games');
      expect(decoded.iconId, 'sports_esports');

      final AppFolder cleared = decoded.copyWith(clearIcon: true);
      expect(cleared.iconId, isNull);
      expect(cleared.toJson().containsKey('iconId'), isFalse);
    });

    test('showFoldersAsTabs defaults to true and exports under ObtainX-only settings', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      expect(sp.showFoldersAsTabs, isTrue);
      sp.showFoldersAsTabs = false;
      expect(sp.showFoldersAsTabs, isFalse);

      final SplitExportSettings split = splitSettingsForExport(<String, dynamic>{
        'showFoldersAsTabs': false,
        'appFolders': jsonEncode(<Map<String, dynamic>>[
          const AppFolder(
            id: 'f1',
            name: 'Emulators',
            iconId: 'videogame_asset',
          ).toJson(),
        ]),
        'theme': ThemeSettings.dark.index,
      });

      expect(split.settings.containsKey('showFoldersAsTabs'), isFalse);
      expect(split.settingsObtainX?['showFoldersAsTabs'], isFalse);
      final List<dynamic> exportedFolders =
          jsonDecode(split.settingsObtainX?['appFolders'] as String)
              as List<dynamic>;
      expect(
        AppFolder.fromJson(exportedFolders.single as Map<String, dynamic>)
            .iconId,
        'videogame_asset',
      );
    });

    testWidgets('View Options shows Show folders as tabs and hides Show foldered apps on main page when enabled', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: sp,
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showAppsViewOptionsSheet(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Default is true: Show folders as tabs is shown; Show foldered apps on main page is hidden.
      final Finder tabsToggle = find.text('Show folders as tabs');
      await tester.scrollUntilVisible(
        tabsToggle,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(tabsToggle, findsOneWidget);
      expect(find.text('Show foldered apps on main page'), findsNothing);

      // Turning Show folders as tabs off reveals Show foldered apps on main page.
      await tester.tap(tabsToggle);
      await tester.pumpAndSettle();
      expect(sp.showFoldersAsTabs, isFalse);
      expect(find.text('Show foldered apps on main page'), findsOneWidget);
    });
  });

  group('AppsFolderTabBar horizontal & vertical modes', () {
    List<FolderTabEntry> sampleTabs() => <FolderTabEntry>[
      const FolderTabEntry(
        id: null,
        label: 'Home',
        icon: Symbols.home_rounded,
        updateCount: 2,
      ),
      FolderTabEntry(
        id: 'games',
        label: 'Games',
        icon: folderIconDataFor('sports_esports'),
        updateCount: 3,
      ),
      FolderTabEntry(
        id: 'plain',
        label: 'Plain',
        icon: folderIconDataFor(null),
      ),
      const FolderTabEntry(
        id: kOnDemandFolderTabId,
        label: 'On-Demand Only',
        icon: Symbols.folder_special_rounded,
      ),
    ];

    testWidgets('horizontal pill bar attaches icons to names, shows update badges, selects tabs, and opens manage', (
      WidgetTester tester,
    ) async {
      String? selectedId;
      bool manageTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: AppsFolderTabBar(
                axis: Axis.horizontal,
                tabs: sampleTabs(),
                selectedId: selectedId,
                onSelected: (String? id) => selectedId = id,
                onManageFolders: () => manageTapped = true,
                blur: false,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Games'), findsOneWidget);
      expect(find.text('Plain'), findsOneWidget);
      expect(find.text('On-Demand Only'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      // Every tab renders a rounded filled Material Symbol icon.
      final Iterable<Icon> symbolIcons = tester
          .widgetList<Icon>(find.byType(Icon))
          .where((Icon i) => i.icon?.fontFamily == 'MaterialSymbolsRounded');
      expect(symbolIcons.length, 4);
      expect(symbolIcons.every((Icon i) => i.fill == 1.0), isTrue);

      await tester.tap(find.byKey(const ValueKey<String>('folder-tab-games')));
      expect(selectedId, 'games');

      await tester.tap(find.byKey(const ValueKey<String>('folder-tab-manage')));
      expect(manageTapped, isTrue);
    });

    testWidgets('vertical rail renders tabs, badges, and manage button', (
      WidgetTester tester,
    ) async {
      String? selectedId = 'games';
      bool manageTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                AppsFolderTabBar(
                  axis: Axis.vertical,
                  tabs: sampleTabs(),
                  selectedId: selectedId,
                  onSelected: (String? id) => selectedId = id,
                  onManageFolders: () => manageTapped = true,
                ),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Games'), findsOneWidget);
      expect(find.text('On-Demand Only'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('folder-tab-$kOnDemandFolderTabId')),
      );
      expect(selectedId, kOnDemandFolderTabId);

      await tester.tap(find.byKey(const ValueKey<String>('folder-tab-manage')));
      expect(manageTapped, isTrue);
    });
  });
}
