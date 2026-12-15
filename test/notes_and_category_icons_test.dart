import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/category_action_chip.dart';
import 'package:obtainium/components/generated_form_renderer.dart';
import 'package:obtainium/models/app.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/providers/apps_provider_import_export.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/utils/category_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Built-in Google Material Symbols (rounded fill) catalog', () {
    test('all entries have unique IDs and use MaterialSymbolsRounded font', () {
      expect(kCategoryIconOptions, isNotEmpty);
      final Set<String> seenIds = <String>{};
      for (final CategoryIconOption option in kCategoryIconOptions) {
        expect(option.id.trim(), isNotEmpty);
        expect(option.label.trim(), isNotEmpty);
        expect(option.group.trim(), isNotEmpty);
        expect(
          seenIds.add(option.id),
          isTrue,
          reason: 'Duplicate category icon id: ${option.id}',
        );
        expect(option.icon.fontFamily, 'MaterialSymbolsRounded');
        expect(categoryIconDataFor(option.id), option.icon);
      }
      expect(categoryIconDataFor(null), isNull);
      expect(categoryIconDataFor(''), isNull);
      expect(categoryIconDataFor('nonexistent_symbol_xyz'), isNull);
    });

    test('searchCategoryIcons matches by label, id, group, and keywords', () {
      final List<CategoryIconOption> gameMatches = searchCategoryIcons('game');
      expect(
        gameMatches.any((CategoryIconOption o) => o.id == 'sports_esports'),
        isTrue,
      );
      expect(
        searchCategoryIcons('emulator').any(
          (CategoryIconOption o) => o.id == 'videogame_asset',
        ),
        isTrue,
      );
      expect(searchCategoryIcons(''), hasLength(kCategoryIconOptions.length));
    });
  });

  group('CategoryActionChip icon prepending', () {
    testWidgets('prepends rounded filled Material Symbol before label text', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CategoryActionChip(
              label: 'Games',
              color: Colors.blue,
              iconId: 'sports_esports',
              state: CategoryActionChipState.plain,
            ),
          ),
        ),
      );

      final Finder iconFinder = find.byType(CategorySymbolIcon);
      final Finder textFinder = find.text('Games');
      expect(iconFinder, findsOneWidget);
      expect(textFinder, findsOneWidget);

      final Icon renderedIcon = tester.widget<Icon>(find.byType(Icon));
      expect(renderedIcon.fill, 1.0);
      expect(renderedIcon.icon?.fontFamily, 'MaterialSymbolsRounded');

      // Icon is prepended to the category name text.
      expect(
        tester.getTopLeft(iconFinder).dx,
        lessThan(tester.getTopLeft(textFinder).dx),
      );
    });

    testWidgets('omits CategorySymbolIcon when iconId is null or unknown', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                CategoryActionChip(
                  label: 'NoIcon',
                  color: Colors.green,
                  state: CategoryActionChipState.plain,
                ),
                CategoryActionChip(
                  label: 'UnknownIcon',
                  color: Colors.orange,
                  iconId: 'does_not_exist',
                  state: CategoryActionChipState.plain,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(CategorySymbolIcon), findsNothing);
      expect(find.text('NoIcon'), findsOneWidget);
      expect(find.text('UnknownIcon'), findsOneWidget);
    });
  });

  group('Notes view options and settings', () {
    test('appNotesPreviewText normalizes line endings and trims whitespace', () {
      App makeApp(dynamic about) => App(
        id: 'com.example.app',
        url: 'https://github.com/example/app',
        author: 'example',
        name: 'Example',
        latestVersion: '1.0.0',
        preferredApkIndex: 0,
        additionalSettings: about == null
            ? const <String, dynamic>{}
            : <String, dynamic>{'about': about},
      );

      expect(appNotesPreviewText(makeApp(null)), isEmpty);
      expect(appNotesPreviewText(makeApp('   \n  ')), isEmpty);
      expect(
        appNotesPreviewText(makeApp('  Line 1\r\nLine 2\rLine 3  ')),
        'Line 1\nLine 2\nLine 3',
      );
    });

    test('SettingsProvider persists showNotesBadge, folder overrides, and notesPreviewMaxLines', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      expect(sp.showNotesBadge, isFalse);
      expect(sp.notesPreviewMaxLines, 2);
      expect(sp.folderShowNotesBadge('folder-1'), isFalse);

      sp.showNotesBadge = true;
      expect(sp.showNotesBadge, isTrue);
      expect(sp.folderShowNotesBadge('folder-1'), isTrue);

      sp.setFolderShowNotesBadge('folder-1', false);
      expect(sp.folderShowNotesBadge('folder-1'), isFalse);
      expect(sp.showNotesBadge, isTrue);

      sp.notesPreviewMaxLines = 3;
      expect(sp.notesPreviewMaxLines, 3);
      sp.notesPreviewMaxLines = 1;
      expect(sp.notesPreviewMaxLines, 1);
      // Out-of-range values clamp to 1..3.
      sp.notesPreviewMaxLines = 99;
      expect(sp.notesPreviewMaxLines, 3);
      sp.notesPreviewMaxLines = 0;
      expect(sp.notesPreviewMaxLines, 1);
    });

    test('SettingsProvider persists categoryIcons cleanly', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      expect(sp.categoryIcons, isEmpty);
      sp.setCategoryIcons(<String, String>{
        'Games': 'sports_esports',
        'Blank': '   ',
      });
      expect(sp.categoryIcons, <String, String>{'Games': 'sports_esports'});
      expect(sp.categoryIconFor('Games'), 'sports_esports');
      expect(sp.categoryIconFor('Blank'), isNull);

      // Re-reading from prefs reproduces the persisted map.
      final SettingsProvider spReloaded = SettingsProvider();
      spReloaded.prefs = await SharedPreferences.getInstance();
      expect(spReloaded.categoryIcons, <String, String>{
        'Games': 'sports_esports',
      });
    });

    testWidgets('View Options sheet toggles Notes in Show info', (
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

      final Finder notesChip = find.widgetWithText(FilterChip, 'Notes');
      expect(notesChip, findsOneWidget);
      expect(sp.showNotesBadge, isFalse);

      await tester.tap(notesChip);
      await tester.pumpAndSettle();
      expect(sp.showNotesBadge, isTrue);

      await tester.tap(notesChip);
      await tester.pumpAndSettle();
      expect(sp.showNotesBadge, isFalse);
    });
  });

  group('Category icon picker flow', () {
    testWidgets('CategoryEditorFields opens picker, searches, selects, and clears icon', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsProvider sp = SettingsProvider();
      sp.prefs = await SharedPreferences.getInstance();

      String? selectedIcon;
      final TextEditingController nameController = TextEditingController(
        text: 'Gaming',
      );
      addTearDown(nameController.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: sp,
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: CategoryEditorFields(
                      nameController: nameController,
                      color: Colors.deepPurple,
                      iconId: selectedIcon,
                      onNameChanged: (_) => setState(() {}),
                      onColorHexChanged: (_) {},
                      onIconChanged: (String? next) {
                        setState(() => selectedIcon = next);
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('category_icon_picker_button')),
      );
      await tester.pumpAndSettle();

      // Search inside the icon picker sheet.
      await tester.enterText(find.byType(TextField).last, 'gamepad');
      await tester.pumpAndSettle();

      final Finder gamepadTooltip = find.byTooltip('Gamepad');
      expect(gamepadTooltip, findsOneWidget);
      await tester.tap(gamepadTooltip);
      await tester.pumpAndSettle();

      expect(selectedIcon, 'sports_esports');
      expect(find.byType(CategorySymbolIcon), findsAtLeastNWidgets(1));

      // Clear icon via clear button.
      await tester.tap(
        find.byKey(const ValueKey<String>('category_icon_clear_button')),
      );
      await tester.pumpAndSettle();
      expect(selectedIcon, isNull);
    });
  });

  group('Export / Import / Restore for notes settings and category icons', () {
    App app(String id, List<String> categories) => App(
      id: id,
      url: 'https://github.com/example/$id',
      author: 'example',
      name: id,
      latestVersion: '1.0',
      preferredApkIndex: 0,
      additionalSettings: const <String, dynamic>{},
      categories: categories,
    );

    test('ObtainX-only keys include showNotesBadge, notesPreviewMaxLines, and categoryIcons', () {
      final SplitExportSettings split = splitSettingsForExport(<String, dynamic>{
        'showNotesBadge': true,
        'notesPreviewMaxLines': 3,
        'categoryIcons': jsonEncode(<String, String>{'Games': 'sports_esports'}),
        'folderView_f1': jsonEncode(<String, dynamic>{'showNotesBadge': true}),
        'theme': ThemeSettings.dark.index,
      });

      expect(split.settings.containsKey('showNotesBadge'), isFalse);
      expect(split.settings.containsKey('notesPreviewMaxLines'), isFalse);
      expect(split.settings.containsKey('categoryIcons'), isFalse);
      expect(split.settings.containsKey('folderView_f1'), isFalse);
      expect(split.settingsObtainX?['showNotesBadge'], isTrue);
      expect(split.settingsObtainX?['notesPreviewMaxLines'], 3);
      expect(
        split.settingsObtainX?['categoryIcons'],
        jsonEncode(<String, String>{'Games': 'sports_esports'}),
      );
      expect(
        split.settingsObtainX?['folderView_f1'],
        jsonEncode(<String, dynamic>{'showNotesBadge': true}),
      );
    });

    test('categoryIconsForExport omits icons when settings are exported, includes used icons otherwise', () {
      expect(
        categoryIconsForExport(
          settingsExported: true,
          icons: const <String, String>{'Games': 'sports_esports'},
          appJsons: const <Map<String, dynamic>>[
            <String, dynamic>{
              'categories': <String>['Games'],
            },
          ],
        ),
        isNull,
      );

      expect(
        categoryIconsForExport(
          settingsExported: false,
          icons: const <String, String>{
            'Games': 'sports_esports',
            'Tools': 'build',
            'Unused': 'star',
          },
          appJsons: const <Map<String, dynamic>>[
            <String, dynamic>{
              'categories': <String>['Games', 'NoIcon'],
            },
            <String, dynamic>{
              'categories': <String>['Tools'],
            },
          ],
        ),
        <String, String>{'Games': 'sports_esports', 'Tools': 'build'},
      );
    });

    test('categoryIconsFromBackup reads top-level categoryIcons or settingsMap fallback', () {
      expect(
        categoryIconsFromBackup(
          backupIcons: const <String, String>{'Games': 'sports_esports'},
          settingsMap: <String, dynamic>{
            'categoryIcons': jsonEncode(<String, String>{'Games': 'star'}),
          },
        ),
        <String, String>{'Games': 'sports_esports'},
      );
      expect(
        categoryIconsFromBackup(
          settingsMap: <String, dynamic>{
            'categoryIcons': jsonEncode(<String, String>{
              'Tools': 'build',
              'Empty': '  ',
            }),
          },
        ),
        <String, String>{'Tools': 'build'},
      );
      expect(
        categoryIconsFromBackup(
          settingsMap: const <String, dynamic>{'categoryIcons': '{broken'},
        ),
        isNull,
      );
      expect(categoryIconsFromBackup(), isNull);
    });

    test('categoryIconsAfterImport merges properly for settings import, apps-only import, and restore', () {
      // With settings imported: backup wins over current; orphaned keys pruned.
      expect(
        categoryIconsAfterImport(
          current: const <String, String>{
            'Games': 'star',
            'LocalOnly': 'home',
            'Deleted': 'bolt',
          },
          backupIcons: const <String, String>{
            'Games': 'sports_esports',
            'Tools': 'build',
          },
          settingsImported: true,
          importedApps: <App>[app('a', const <String>[])],
          finalCategories: const <String>{'Games', 'Tools', 'LocalOnly'},
        ),
        <String, String>{
          'Games': 'sports_esports',
          'Tools': 'build',
          'LocalOnly': 'home',
        },
      );

      // Without settings imported: existing local icons stay, newly imported
      // apps' category icons are added.
      expect(
        categoryIconsAfterImport(
          current: const <String, String>{'Games': 'star'},
          backupIcons: const <String, String>{
            'Games': 'sports_esports',
            'Tools': 'build',
            'Unused': 'music_note',
          },
          settingsImported: false,
          importedApps: <App>[
            app('a', const <String>['Games', 'Tools']),
          ],
          finalCategories: const <String>{'Games', 'Tools'},
        ),
        <String, String>{'Games': 'star', 'Tools': 'build'},
      );

      // Restore (current cleared to empty): only backup icons remain.
      expect(
        categoryIconsAfterImport(
          current: const <String, String>{},
          backupIcons: const <String, String>{'Games': 'sports_esports'},
          settingsImported: true,
          importedApps: <App>[
            app('a', const <String>['Games']),
          ],
          finalCategories: const <String>{'Games'},
        ),
        <String, String>{'Games': 'sports_esports'},
      );
    });

    test('ExportSchema round-trips categoryIcons', () {
      final ExportSchema schema = ExportSchema(
        schemaVersion: currentExportSchemaVersion,
        exportedAt: '2026-12-15T00:00:00.000',
        appVersion: '2.36.0',
        apps: const <Map<String, dynamic>>[],
        categoryIcons: const <String, String>{
          'Games': 'sports_esports',
          'Tools': 'build',
        },
      );

      final Map<String, dynamic> encoded = schema.toJson();
      expect(encoded['categoryIcons'], <String, String>{
        'Games': 'sports_esports',
        'Tools': 'build',
      });

      final ExportSchema decoded = ExportSchema.fromJson(
        jsonDecode(jsonEncode(encoded)) as Map<String, dynamic>,
      );
      expect(decoded.categoryIcons, <String, String>{
        'Games': 'sports_esports',
        'Tools': 'build',
      });
    });
  });
}
