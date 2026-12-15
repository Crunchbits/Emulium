import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/app_bottom_sheet.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/theme/app_form_field_styles.dart';
import 'package:obtainium/utils/category_icons.dart';

/// Result returned by [showCategoryIconPickerSheet].
///
/// Wrapped so callers can distinguish dismissing the sheet (`null`) from
/// explicitly clearing the icon (`CategoryIconSelection(null)`).
class CategoryIconSelection {
  const CategoryIconSelection(this.iconId);

  final String? iconId;
}

/// Opens a searchable modal bottom sheet listing the built-in Google Material
/// Symbols (rounded fill) icon library.
Future<CategoryIconSelection?> showCategoryIconPickerSheet(
  BuildContext context, {
  String? selectedIconId,
  Color? accentColor,
}) {
  return showAppModalSheet<CategoryIconSelection>(
    context: context,
    builder: (BuildContext _) => _CategoryIconPickerSheet(
      selectedIconId: selectedIconId,
      accentColor: accentColor,
    ),
  );
}

class _CategoryIconPickerSheet extends StatefulWidget {
  const _CategoryIconPickerSheet({
    this.selectedIconId,
    this.accentColor,
  });

  final String? selectedIconId;
  final Color? accentColor;

  @override
  State<_CategoryIconPickerSheet> createState() =>
      _CategoryIconPickerSheetState();
}

class _CategoryIconPickerSheetState extends State<_CategoryIconPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final List<CategoryIconOption> matches = searchCategoryIcons(_query);

    // Group matches while preserving catalog section order.
    final Map<String, List<CategoryIconOption>> grouped =
        <String, List<CategoryIconOption>>{};
    for (final CategoryIconOption option in matches) {
      grouped.putIfAbsent(option.group, () => <CategoryIconOption>[]).add(
        option,
      );
    }

    final Color highlightBg = widget.accentColor ?? colorScheme.primary;
    final Color highlightFg = highlightBg.computeLuminance() > 0.35
        ? Colors.black87
        : Colors.white;

    return AppSheetScaffold(
      bodyScrollController: _scrollController,
      headerPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      bodyPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      header: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('pickCategoryIcon'),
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
        ],
      ),
      bodyChildren: matches.isEmpty
          ? <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    tr('noResults'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ]
          : <Widget>[
              for (final MapEntry<String, List<CategoryIconOption>> entry
                  in grouped.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Text(
                    entry.key,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: entry.value.map((CategoryIconOption option) {
                    final bool isSelected = widget.selectedIconId == option.id;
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
                            Navigator.pop(
                              context,
                              CategoryIconSelection(option.id),
                            );
                          },
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(
                              child: CategorySymbolIcon(
                                icon: option.icon,
                                size: 24,
                                color: isSelected
                                    ? highlightFg
                                    : colorScheme.onSurface,
                                semanticLabel: option.label,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
              ],
            ],
    );
  }
}
