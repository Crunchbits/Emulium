import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/app_bottom_sheet.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/theme/app_form_field_styles.dart';
import 'package:obtainium/utils/category_icons.dart';
import 'package:obtainium/utils/controller_navigation.dart';

/// Result returned by [showCategoryIconPickerSheet].
///
/// Wrapped so callers can distinguish dismissing the sheet (`null`) from
/// explicitly clearing the icon (`CategoryIconSelection(null)`).
class CategoryIconSelection {
  const CategoryIconSelection(this.iconId);

  final String? iconId;
}

/// Opens a searchable, tabbed modal bottom sheet listing the full built-in
/// Google Material Symbols (rounded fill) icon library.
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
/// Material Symbols (rounded fill) badge icon prepended to the app's notes.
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
    final IconData? iconData = selectedOption?.icon ?? categoryIconDataFor(iconId);

    return Row(
      children: [
        Tooltip(
          message: tr('pickAppBadgeIcon'),
          child: Material(
            color: iconData != null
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
                  child: iconData != null
                      ? CategorySymbolIcon(
                          icon: iconData,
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
        if (iconData != null)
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
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late final List<String> _groups;
  late final TabController _tabController;
  late final ControllerScopeCallbacks _controllerScope;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _groups = kCategoryIconGroups;
    _tabController = TabController(length: _groups.length, vsync: this);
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

  bool _cycleTab(int delta) {
    if (_groups.length <= 1) return true;
    final int next = (_tabController.index + delta) % _groups.length;
    final int wrapped = next < 0 ? next + _groups.length : next;
    hapticSelection();
    _tabController.animateTo(wrapped);
    return true;
  }

  @override
  void dispose() {
    ControllerNavigation.popScope(_controllerScope);
    _searchFocusNode.dispose();
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  String _tabLabel(String group) {
    if (group == kAllIconsGroup) return tr('all');
    return group;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final bool hasQuery = _query.trim().isNotEmpty;

    final Color highlightBg = widget.accentColor ?? colorScheme.primary;
    final Color highlightFg = highlightBg.computeLuminance() > 0.35
        ? Colors.black87
        : Colors.white;

    final Map<String, List<CategoryIconOption>> filteredByGroup =
        <String, List<CategoryIconOption>>{
          for (final String group in _groups)
            group: searchCategoryIcons(_query, group: group),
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
          const SizedBox(height: 12),
          TextField(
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
          const SizedBox(height: 8),
          TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: colorScheme.outlineVariant.withValues(alpha: 0.45),
            tabs: _groups.map((String group) {
              final String label = _tabLabel(group);
              if (!hasQuery) return Tab(text: label);
              final int count = filteredByGroup[group]?.length ?? 0;
              return Tab(text: '$label ($count)');
            }).toList(),
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        children: _groups.map((String group) {
          final List<CategoryIconOption> matches =
              filteredByGroup[group] ?? const <CategoryIconOption>[];
          return _IconPickerGridTab(
            key: PageStorageKey<String>('icon-picker-tab-$group'),
            matches: matches,
            selectedIconId: widget.selectedIconId,
            highlightBg: highlightBg,
            highlightFg: highlightFg,
          );
        }).toList(),
      ),
    );
  }
}

class _IconPickerGridTab extends StatelessWidget {
  const _IconPickerGridTab({
    super.key,
    required this.matches,
    required this.selectedIconId,
    required this.highlightBg,
    required this.highlightFg,
  });

  final List<CategoryIconOption> matches;
  final String? selectedIconId;
  final Color highlightBg;
  final Color highlightFg;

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

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 56,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: matches.length,
      itemBuilder: (BuildContext context, int index) {
        final CategoryIconOption option = matches[index];
        final bool isSelected = selectedIconId == option.id;
        return Tooltip(
          message: option.label,
          child: Material(
            color: isSelected
                ? highlightBg
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                hapticSelection();
                Navigator.pop(context, CategoryIconSelection(option.id));
              },
              child: Center(
                child: CategorySymbolIcon(
                  icon: option.icon,
                  size: 24,
                  color: isSelected ? highlightFg : colorScheme.onSurface,
                  semanticLabel: option.label,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
