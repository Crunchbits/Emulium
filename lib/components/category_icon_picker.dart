import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/app_bottom_sheet.dart';
import 'package:obtainium/components/generated_form_renderer.dart'
    show TvTextFieldFocus;
import 'package:obtainium/components/icon_color_picker_dialog.dart';
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/theme/app_dialog_theme.dart';
import 'package:obtainium/theme/app_form_field_styles.dart';
import 'package:obtainium/utils/category_icons.dart';
import 'package:obtainium/utils/controller_navigation.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Result returned by [showCategoryIconPickerSheet].
///
/// Wrapped so callers can distinguish dismissing the sheet (`null`) from
/// explicitly clearing the icon (`CategoryIconSelection(null)`).
class CategoryIconSelection {
  const CategoryIconSelection(this.iconId);

  final String? iconId;
}

/// Opens a dialog displaying attributions and licenses for the bundled
/// third-party icon libraries (RetroActive MIT + ES-DE System Icon Set CC0 1.0).
Future<void> showRetroActiveLicenseDialog(BuildContext context) async {
  String retroLicenseText;
  try {
    retroLicenseText = await rootBundle.loadString(
      kRetroActiveLicenseAssetPath,
    );
  } catch (_) {
    retroLicenseText =
        '$kRetroActiveAttributionTitle\n'
        'Author: $kRetroActiveAttributionAuthor\n'
        'Source: $kRetroActiveRepoUrl\n'
        'License: MIT License';
  }
  String esdeLicenseText;
  try {
    esdeLicenseText = await rootBundle.loadString(kEsdeLicenseAssetPath);
  } catch (_) {
    esdeLicenseText =
        '$kEsdeAttributionTitle\n'
        'Author: $kEsdeAttributionAuthor\n'
        'Source: $kEsdeRepoUrl\n'
        'License: CC0 1.0 Universal (Public Domain)';
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      final ThemeData dialogTheme = Theme.of(dialogContext);
      final TextStyle? titleStyle = dialogTheme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
      );
      final TextStyle? monoStyle = dialogTheme.textTheme.bodySmall?.copyWith(
        fontFamily: 'monospace',
      );
      return AlertDialog(
        title: Text(tr('iconCreditsAndLicenses')),
        contentPadding: appDialogContentPadding,
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kRetroActiveAttributionTitle, style: titleStyle),
                const SizedBox(height: 6),
                Text(
                  tr('retroActiveAttributionSummary'),
                  style: dialogTheme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () {
                      unawaited(
                        launchUrlString(
                          kRetroActiveRepoUrl,
                          mode: LaunchMode.externalApplication,
                        ),
                      );
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(
                      '${tr('viewSource')} (${tr('iconLibraryRetroActive')})',
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(retroLicenseText.trim(), style: monoStyle),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Divider(),
                ),
                Text(kEsdeAttributionTitle, style: titleStyle),
                const SizedBox(height: 6),
                Text(
                  tr('esdeAttributionSummary'),
                  style: dialogTheme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () {
                      unawaited(
                        launchUrlString(
                          kEsdeRepoUrl,
                          mode: LaunchMode.externalApplication,
                        ),
                      );
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(
                      '${tr('viewSource')} (${tr('iconLibraryEsde')})',
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(esdeLicenseText.trim(), style: monoStyle),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('ok')),
          ),
        ],
      );
    },
  );
}

/// Opens a searchable, dual-library, tabbed modal bottom sheet listing the
/// built-in Google Material Symbols (with optional custom color tint) and
/// RetroActive SVG icon libraries.
Future<CategoryIconSelection?> showCategoryIconPickerSheet(
  BuildContext context, {
  String? selectedIconId,
  Color? accentColor,
  String? title,
}) {
  return showAppModalSheet<CategoryIconSelection>(
    context: context,
    builder: (BuildContext _) => _CategoryIconPickerSheet(
      selectedIconId: selectedIconId,
      accentColor: accentColor,
      title: title,
    ),
  );
}

/// Compact row used in App Edit and Add App Notes cards to pick or clear a
/// badge icon (Material Symbols or RetroActive) prepended to the app's notes.
class AppBadgePickerRow extends StatelessWidget {
  const AppBadgePickerRow({
    super.key,
    required this.iconId,
    required this.onChanged,
  });

  final String? iconId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final CategoryIconOption? selectedOption = categoryIconOptionFor(iconId);
    final bool hasIcon = hasValidAppIcon(iconId);

    return Row(
      children: [
        Tooltip(
          message: tr('pickAppBadgeIcon'),
          child: Material(
            color: hasIcon
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey<String>('app_badge_picker_button'),
              onTap: () async {
                hapticSelection();
                final CategoryIconSelection? selection =
                    await showCategoryIconPickerSheet(
                      context,
                      selectedIconId: iconId,
                      title: tr('pickAppBadgeIcon'),
                    );
                if (selection != null) {
                  onChanged(selection.iconId);
                }
              },
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: hasIcon
                      ? AppCategoryIcon(
                          iconId: iconId,
                          size: 22,
                          color: colorScheme.onPrimaryContainer,
                        )
                      : Icon(
                          Icons.add_rounded,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              hapticSelection();
              final CategoryIconSelection? selection =
                  await showCategoryIconPickerSheet(
                    context,
                    selectedIconId: iconId,
                    title: tr('pickAppBadgeIcon'),
                  );
              if (selection != null) {
                onChanged(selection.iconId);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr('appBadge'),
                    style: theme.textTheme.labelLarge,
                  ),
                  Text(
                    selectedOption?.label ?? tr('noIcon'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hasIcon)
          IconButton(
            key: const ValueKey<String>('app_badge_clear_button'),
            tooltip: tr('noIcon'),
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () {
              hapticSelection();
              onChanged(null);
            },
          ),
      ],
    );
  }
}

class _CategoryIconPickerSheet extends StatefulWidget {
  const _CategoryIconPickerSheet({
    this.selectedIconId,
    this.accentColor,
    this.title,
  });

  final String? selectedIconId;
  final Color? accentColor;
  final String? title;

  @override
  State<_CategoryIconPickerSheet> createState() =>
      _CategoryIconPickerSheetState();
}

class _CategoryIconPickerSheetState extends State<_CategoryIconPickerSheet>
    with TickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late final List<String> _materialGroups;
  late final List<String> _retroGroups;
  late final List<String> _esdeGroups;
  late final TabController _materialTabController;
  late final TabController _retroTabController;
  late final TabController _esdeTabController;
  late final ControllerScopeCallbacks _controllerScope;
  late AppIconLibrary _selectedLibrary;
  Color? _customMaterialColor;
  String? _initialMaterialBaseId;
  Color? _initialMaterialColor;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _materialGroups = kCategoryIconGroups;
    _retroGroups = kRetroActiveIconGroups;
    _esdeGroups = kEsdeIconGroups;
    _materialTabController = TabController(
      length: _materialGroups.length,
      vsync: this,
    );
    _retroTabController = TabController(
      length: _retroGroups.length,
      vsync: this,
    );
    _esdeTabController = TabController(
      length: _esdeGroups.length,
      vsync: this,
    );
    final ParsedAppIconId? parsedInitial = parseAppIconId(
      widget.selectedIconId,
    );
    if (parsedInitial != null && parsedInitial.isRetroActive) {
      _selectedLibrary = AppIconLibrary.retroActive;
    } else if (parsedInitial != null && parsedInitial.isEsde) {
      _selectedLibrary = AppIconLibrary.esde;
    } else {
      _selectedLibrary = AppIconLibrary.materialSymbols;
      if (parsedInitial != null && parsedInitial.isMaterialSymbol) {
        _initialMaterialBaseId = parsedInitial.baseId;
        _initialMaterialColor = parsedInitial.customColor;
        _customMaterialColor = parsedInitial.customColor;
      }
    }
    _controllerScope = ControllerScopeCallbacks(
      onShoulderLeft: () => _cycleTab(-1),
      onShoulderRight: () => _cycleTab(1),
      onSearch: () {
        _searchFocusNode.requestFocus();
        return true;
      },
    );
    ControllerNavigation.pushScope(_controllerScope);
  }

  TabController get _activeTabController => switch (_selectedLibrary) {
    AppIconLibrary.materialSymbols => _materialTabController,
    AppIconLibrary.retroActive => _retroTabController,
    AppIconLibrary.esde => _esdeTabController,
  };

  List<String> get _activeGroups => switch (_selectedLibrary) {
    AppIconLibrary.materialSymbols => _materialGroups,
    AppIconLibrary.retroActive => _retroGroups,
    AppIconLibrary.esde => _esdeGroups,
  };

  bool _cycleTab(int delta) {
    final List<String> groups = _activeGroups;
    if (groups.length <= 1) return true;
    final TabController controller = _activeTabController;
    final int next = (controller.index + delta) % groups.length;
    final int wrapped = next < 0 ? next + groups.length : next;
    hapticSelection();
    controller.animateTo(wrapped);
    return true;
  }

  @override
  void dispose() {
    ControllerNavigation.popScope(_controllerScope);
    _searchFocusNode.dispose();
    _searchController.dispose();
    _materialTabController.dispose();
    _retroTabController.dispose();
    _esdeTabController.dispose();
    super.dispose();
  }

  String _tabLabel(String group) {
    if (group == kAllIconsGroup) return tr('all');
    return group;
  }

  bool get _canApplyColorOnlyToExistingIcon =>
      _selectedLibrary == AppIconLibrary.materialSymbols &&
      _initialMaterialBaseId != null &&
      _customMaterialColor != _initialMaterialColor;

  Future<void> _openCustomColorDialog() async {
    final IconData? previewIcon = _initialMaterialBaseId != null
        ? categoryIconDataFor(_initialMaterialBaseId)
        : null;
    final Color? picked = await showIconColorPickerDialog(
      context,
      initialColor: _customMaterialColor ?? widget.accentColor,
      previewIcon: previewIcon,
    );
    if (picked != null && mounted) {
      setState(() {
        _customMaterialColor = picked.withAlpha(255);
      });
    }
  }

  Widget _buildMaterialColorStrip(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool isDefaultSelected = _customMaterialColor == null;
    final bool isCustomNonPreset =
        _customMaterialColor != null &&
        !kMaterialIconColorPresets.any(
          (Color c) => c.toARGB32() == _customMaterialColor!.toARGB32(),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              // Default (auto theme tint) chip
              TvFocusRing(
                borderRadius: BorderRadius.circular(18),
                child: ChoiceChip(
                  key: const ValueKey<String>('icon_color_default_chip'),
                  label: Text(tr('defaultColor')),
                  selected: isDefaultSelected,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    hapticSelection();
                    setState(() => _customMaterialColor = null);
                  },
                ),
              ),
              const SizedBox(width: 6),
              // Custom color wheel / sliders / RGB / Hex dialog trigger
              TvFocusRing(
                borderRadius: BorderRadius.circular(18),
                child: ActionChip(
                  key: const ValueKey<String>('icon_color_custom_button'),
                  avatar: isCustomNonPreset
                      ? Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: _customMaterialColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: scheme.outline,
                              width: 1,
                            ),
                          ),
                        )
                      : const Icon(Icons.colorize_rounded, size: 16),
                  label: Text(
                    isCustomNonPreset
                        ? colorToUpperHex(_customMaterialColor!)
                        : tr('customColor'),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    hapticSelection();
                    unawaited(_openCustomColorDialog());
                  },
                ),
              ),
              const SizedBox(width: 8),
              // Preset color swatches
              for (final Color preset in kMaterialIconColorPresets) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Center(
                    child: TvFocusRing(
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        key: ValueKey<String>(
                          'icon_color_preset_${colorToUpperHex(preset)}',
                        ),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          hapticSelection();
                          setState(() => _customMaterialColor = preset);
                        },
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: preset,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  _customMaterialColor?.toARGB32() ==
                                      preset.toARGB32()
                                  ? scheme.primary
                                  : scheme.outlineVariant,
                              width:
                                  _customMaterialColor?.toARGB32() ==
                                      preset.toARGB32()
                                  ? 2.5
                                  : 1,
                            ),
                          ),
                          child:
                              _customMaterialColor?.toARGB32() ==
                                  preset.toARGB32()
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: preset.computeLuminance() > 0.45
                                      ? Colors.black87
                                      : Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_canApplyColorOnlyToExistingIcon) ...[
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TvFocusRing(
              borderRadius: BorderRadius.circular(18),
              child: FilledButton.tonalIcon(
                key: const ValueKey<String>('icon_color_apply_existing_button'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  hapticSelection();
                  Navigator.pop(
                    context,
                    CategoryIconSelection(
                      formatAppIconId(
                        _initialMaterialBaseId!,
                        customColor: _customMaterialColor,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.check_rounded, size: 16),
                label: Text(tr('applyColorToCurrentIcon')),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool hasQuery = _query.trim().isNotEmpty;
    final bool isMaterial = _selectedLibrary == AppIconLibrary.materialSymbols;
    final List<String> groups = _activeGroups;
    final TabController tabController = _activeTabController;

    final Color highlightBg = widget.accentColor ?? colorScheme.primary;
    final Color highlightFg = highlightBg.computeLuminance() > 0.35
        ? Colors.black87
        : Colors.white;

    final ParsedAppIconId? parsedSelected = parseAppIconId(
      widget.selectedIconId,
    );
    final String? selectedBaseId = parsedSelected?.baseId;

    final Map<String, List<CategoryIconOption>> filteredByGroup =
        <String, List<CategoryIconOption>>{
          for (final String group in groups)
            group: switch (_selectedLibrary) {
              AppIconLibrary.materialSymbols => searchCategoryIcons(
                _query,
                group: group,
              ),
              AppIconLibrary.retroActive => searchRetroActiveIcons(
                _query,
                group: group,
              ),
              AppIconLibrary.esde => searchEsdeIcons(_query, group: group),
            },
        };

    final Widget bodyContent = TabBarView(
      key: ValueKey<AppIconLibrary>(_selectedLibrary),
      controller: tabController,
      children: groups.map((String group) {
        final List<CategoryIconOption> matches =
            filteredByGroup[group] ?? const <CategoryIconOption>[];
        return _IconPickerGridTab(
          key: PageStorageKey<String>(
            'icon-picker-tab-${_selectedLibrary.name}-$group',
          ),
          matches: matches,
          selectedBaseId: selectedBaseId,
          highlightBg: highlightBg,
          highlightFg: highlightFg,
          customMaterialColor: isMaterial ? _customMaterialColor : null,
        );
      }).toList(),
    );

    final String? attributionFooterText = switch (_selectedLibrary) {
      AppIconLibrary.materialSymbols => null,
      AppIconLibrary.retroActive => tr('retroActiveAttributionShort'),
      AppIconLibrary.esde => tr('esdeAttributionShort'),
    };
    final Key? attributionFooterKey = switch (_selectedLibrary) {
      AppIconLibrary.materialSymbols => null,
      AppIconLibrary.retroActive => const ValueKey<String>(
        'retroactive_attribution_footer',
      ),
      AppIconLibrary.esde => const ValueKey<String>('esde_attribution_footer'),
    };

    return AppSheetScaffold(
      expand: true,
      headerPadding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      bodyPadding: EdgeInsets.zero,
      header: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title ?? tr('pickCategoryIcon'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.selectedIconId != null)
                TextButton.icon(
                  onPressed: () {
                    hapticSelection();
                    Navigator.pop(context, const CategoryIconSelection(null));
                  },
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: Text(tr('noIcon')),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Tri-library switcher: Material | RetroActive | ES-DE
          SegmentedButton<AppIconLibrary>(
            key: const ValueKey<String>('icon_library_segmented_button'),
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            segments: <ButtonSegment<AppIconLibrary>>[
              ButtonSegment<AppIconLibrary>(
                value: AppIconLibrary.materialSymbols,
                label: Text(
                  tr('iconLibraryMaterialShort'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                icon: const Icon(Icons.interests_rounded, size: 16),
              ),
              ButtonSegment<AppIconLibrary>(
                value: AppIconLibrary.retroActive,
                label: Text(
                  tr('iconLibraryRetroActive'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                icon: const Icon(Icons.sports_esports_rounded, size: 16),
              ),
              ButtonSegment<AppIconLibrary>(
                value: AppIconLibrary.esde,
                label: Text(
                  tr('iconLibraryEsde'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                icon: const Icon(Icons.videogame_asset_rounded, size: 16),
              ),
            ],
            selected: <AppIconLibrary>{_selectedLibrary},
            showSelectedIcon: false,
            onSelectionChanged: (Set<AppIconLibrary> next) {
              if (next.isEmpty) return;
              hapticSelection();
              setState(() {
                _selectedLibrary = next.first;
              });
            },
          ),
          const SizedBox(height: 10),
          TvTextFieldFocus(
            textFocusNode: _searchFocusNode,
            borderRadius: 12,
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              decoration:
                  appPageOutlinedInputDecoration(
                    context,
                    labelText: null,
                    hintText: tr('searchIcons'),
                    isDense: true,
                  ).copyWith(
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                  ),
              onChanged: (String value) => setState(() => _query = value),
            ),
          ),
          if (isMaterial) ...[
            const SizedBox(height: 8),
            _buildMaterialColorStrip(context),
          ],
          const SizedBox(height: 6),
          TabBar(
            key: ValueKey<String>('icon-tabs-${_selectedLibrary.name}'),
            controller: tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: colorScheme.outlineVariant.withValues(alpha: 0.45),
            tabs: groups.map((String group) {
              final String label = _tabLabel(group);
              if (!hasQuery) return Tab(text: label);
              final int count = filteredByGroup[group]?.length ?? 0;
              return Tab(text: '$label ($count)');
            }).toList(),
          ),
        ],
      ),
      body: attributionFooterText == null
          ? bodyContent
          : Column(
              children: [
                Expanded(child: bodyContent),
                InkWell(
                  key: attributionFooterKey,
                  onTap: () => unawaited(showRetroActiveLicenseDialog(context)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 14,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            attributionFooterText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _IconPickerGridTab extends StatelessWidget {
  const _IconPickerGridTab({
    super.key,
    required this.matches,
    required this.selectedBaseId,
    required this.highlightBg,
    required this.highlightFg,
    required this.customMaterialColor,
  });

  final List<CategoryIconOption> matches;
  final String? selectedBaseId;
  final Color highlightBg;
  final Color highlightFg;
  final Color? customMaterialColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    if (matches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
          child: Text(
            tr('noResults'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final bool isFullColorList = matches.first.isFullColorAsset;

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: isFullColorList ? 64 : 56,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: matches.length,
      itemBuilder: (BuildContext context, int index) {
        final CategoryIconOption option = matches[index];
        final bool isSelected = selectedBaseId == option.id;
        return Tooltip(
          message: option.label,
          child: TvFocusRing(
            borderRadius: BorderRadius.circular(12),
            child: Material(
              color: isSelected
                  ? (option.isFullColorAsset
                        ? highlightBg.withValues(alpha: 0.28)
                        : (customMaterialColor != null
                              ? colorScheme.primaryContainer
                              : highlightBg))
                  : colorScheme.surfaceContainerHighest,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side:
                    isSelected &&
                        (option.isFullColorAsset || customMaterialColor != null)
                    ? BorderSide(color: highlightBg, width: 2)
                    : BorderSide.none,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  hapticSelection();
                  final String resultId = option.isFullColorAsset
                      ? option.id
                      : formatAppIconId(
                          option.id,
                          customColor: customMaterialColor,
                        );
                  Navigator.pop(context, CategoryIconSelection(resultId));
                },
                child: Center(
                  child: option.isRetroActive && option.assetPath != null
                      ? SvgPicture.asset(
                          option.assetPath!,
                          width: 36,
                          height: 36,
                          fit: BoxFit.contain,
                          semanticsLabel: option.label,
                        )
                      : option.isEsde && option.assetPath != null
                      ? Image.asset(
                          option.assetPath!,
                          width: 38,
                          height: 38,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.medium,
                          semanticLabel: option.label,
                        )
                      : CategorySymbolIcon(
                          icon: option.icon!,
                          size: 24,
                          color:
                              customMaterialColor ??
                              (isSelected
                                  ? highlightFg
                                  : colorScheme.onSurface),
                          semanticLabel: option.label,
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
