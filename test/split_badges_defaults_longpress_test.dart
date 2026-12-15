import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/category_action_chip.dart';
import 'package:obtainium/components/category_icon_picker.dart';
import 'package:obtainium/components/folder_tab_bar.dart';
import 'package:obtainium/models/app.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/providers/apps_provider_import_export.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/theme/m3e_expressive_list.dart';
import 'package:obtainium/utils/category_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Updated app defaults', () {
    test('fresh SettingsProvider has requested Show Info, sort, group, bury, and swipe defaults', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      // Show Info: only Version and Notes enabled by default.
      expect(sp.showVersionBadge, isTrue);
      expect(sp.showNotesBadge, isTrue);
      expect(sp.showAppTypeBadge, isFalse);
      expect(sp.showTrackedStoreBadge, isFalse);
      expect(sp.showCategoriesBadge, isFalse);
      expect(sp.showAuthorBadge, isFalse);

      // Sort by Release Date descending, Group by Category, bury non-installed.
      expect(sp.sortColumn, SortColumnSettings.releaseDate);
      expect(sp.sortOrder, SortOrderSettings.descending);
      expect(sp.appsListGroupBy, AppsListGroupBy.category);
      expect(sp.buryNonInstalled, isTrue);

      // Right swipe = Edit app, Left swipe = Open app.
      expect(sp.rightSwipeAction, SwipeAction.edit);
      expect(sp.leftSwipeAction, SwipeAction.open);
    });
  });

  group('Horizontal Apps split ratio setting and export', () {
    test('defaults to 0.43, clamps to 0.25..0.75, and exports in settingsObtainX', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      expect(sp.appsSplitRatio, SettingsProvider.appsSplitRatioDefault);

      sp.appsSplitRatio = 0.60;
      expect(sp.appsSplitRatio, 0.60);

      sp.appsSplitRatio = 0.05;
      expect(sp.appsSplitRatio, SettingsProvider.appsSplitRatioMin);

      sp.appsSplitRatio = 0.99;
      expect(sp.appsSplitRatio, SettingsProvider.appsSplitRatioMax);

      final SplitExportSettings split = splitSettingsForExport(<String, dynamic>{
        'appsSplitRatio': 0.58,
        'theme': ThemeSettings.dark.index,
      });
      expect(split.settings.containsKey('appsSplitRatio'), isFalse);
      expect(split.settingsObtainX?['appsSplitRatio'], 0.58);
    });
  });

  group('App badge icon helper, picker, and JSON round-trip', () {
    test('appBadgeIconId normalizes blank/missing values and round-trips through App JSON', () {
      App makeApp(Map<String, dynamic> extra) => App(
        id: 'com.example.demo',
        url: 'https://github.com/example/demo',
        author: 'example',
        name: 'Demo',
        latestVersion: '1.0.0',
        preferredApkIndex: 0,
        additionalSettings: extra,
      );

      expect(appBadgeIconId(makeApp(const {})), isNull);
      expect(appBadgeIconId(makeApp(const {'badgeIcon': '   '})), isNull);

      final App badged = makeApp(const {
        'about': 'My custom note',
        'badgeIcon': 'sports_esports',
      });
      expect(appBadgeIconId(badged), 'sports_esports');

      final App decoded = App.fromJson(badged.toJson());
      expect(appBadgeIconId(decoded), 'sports_esports');
      expect(appNotesPreviewText(decoded), 'My custom note');
    });

    testWidgets('AppBadgePickerRow opens icon picker, selects icon, and clears icon', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      String? pickedIcon;
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: sp,
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: AppBadgePickerRow(
                    iconId: pickedIcon,
                    onChanged: (String? next) {
                      setState(() => pickedIcon = next);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('app_badge_picker_button')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'sports_esports');
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Sports Esports'));
      await tester.pumpAndSettle();

      expect(pickedIcon, 'sports_esports');
      expect(find.byType(CategorySymbolIcon), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('app_badge_clear_button')),
      );
      await tester.pumpAndSettle();
      expect(pickedIcon, isNull);
    });
  });

  group('Long-press editing hooks on folder tabs and categories', () {
    testWidgets('AppsFolderTabBar long-press fires only for user folders in both orientations', (
      WidgetTester tester,
    ) async {
      final List<String> longPressed = <String>[];
      final List<FolderTabEntry> tabs = <FolderTabEntry>[
        const FolderTabEntry(
          id: null,
          label: 'Home',
          icon: Symbols.home_rounded,
        ),
        FolderTabEntry(
          id: 'games',
          label: 'Games',
          icon: folderIconDataFor('sports_esports'),
        ),
        const FolderTabEntry(
          id: kOnDemandFolderTabId,
          label: 'On-Demand Only',
          icon: Symbols.folder_special_rounded,
        ),
      ];

      for (final Axis axis in <Axis>[Axis.horizontal, Axis.vertical]) {
        longPressed.clear();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppsFolderTabBar(
                axis: axis,
                tabs: tabs,
                selectedId: null,
                onSelected: (_) {},
                onManageFolders: () {},
                onLongPressFolder: longPressed.add,
                blur: false,
              ),
            ),
          ),
        );

        await tester.longPress(
          find.byKey(const ValueKey<String>('folder-tab-home')),
        );
        await tester.longPress(
          find.byKey(const ValueKey<String>('folder-tab-$kOnDemandFolderTabId')),
        );
        expect(longPressed, isEmpty);

        await tester.longPress(
          find.byKey(const ValueKey<String>('folder-tab-games')),
        );
        expect(longPressed, <String>['games']);
      }
    });

    testWidgets('M3eCollapsibleGroupHeader and CategoryActionChip trigger onLongPress', (
      WidgetTester tester,
    ) async {
      bool headerLongPressed = false;
      bool chipLongPressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => Column(
                children: [
                  M3eCollapsibleGroupHeader(
                    title: 'Emulators',
                    count: 3,
                    isExpanded: true,
                    onTap: () {},
                    onLongPress: () => headerLongPressed = true,
                    collapsedRadius: 16,
                    colorScheme: Theme.of(context).colorScheme,
                  ),
                  CategoryActionChip(
                    label: 'Emulators',
                    color: Colors.blue,
                    iconId: 'sports_esports',
                    state: CategoryActionChipState.plain,
                    onLongPress: () => chipLongPressed = true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.longPress(find.byType(M3eCollapsibleGroupHeader));
      expect(headerLongPressed, isTrue);

      await tester.longPress(find.byType(CategoryActionChip));
      expect(chipLongPressed, isTrue);
    });
  });
}
