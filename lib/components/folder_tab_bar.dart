import 'dart:ui' show ImageFilter;

import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/utils/category_icons.dart';

/// Synthetic tab identifier for the On-Demand Only folder tab.
const String kOnDemandFolderTabId = '__on_demand_only_tab__';

/// One tab entry rendered in [AppsFolderTabBar].
class FolderTabEntry {
  const FolderTabEntry({
    required this.id,
    required this.label,
    required this.icon,
    this.useMaterialSymbol = true,
    this.updateCount = 0,
  });

  /// `null` for the Home tab, a folder's `AppFolder.id` for user folders, or
  /// [kOnDemandFolderTabId] for the On-Demand Only tab.
  final String? id;

  final String label;
  final IconData icon;

  /// When true, renders [icon] with [CategorySymbolIcon] (Material Symbols
  /// rounded fill); otherwise renders a standard [Icon].
  final bool useMaterialSymbol;

  /// Pending update count for this tab (shown as a small badge when > 0).
  final int updateCount;
}

/// Expressive folder tab bar paired with [HomePage]'s main navigation chrome:
///
/// - [Axis.horizontal]: a floating pill bar placed right above the bottom
///   navigation pill in phone/vertical layout.
/// - [Axis.vertical]: a compact scrollable tab rail placed right next to
///   (to the right of) the left [NavigationRail] in wide/horizontal layout.
class AppsFolderTabBar extends StatelessWidget {
  const AppsFolderTabBar({
    super.key,
    required this.axis,
    required this.tabs,
    required this.selectedId,
    required this.onSelected,
    required this.onManageFolders,
    this.onLongPressFolder,
    this.blur = true,
  });

  final Axis axis;
  final List<FolderTabEntry> tabs;
  final String? selectedId;
  final ValueChanged<String?> onSelected;
  final VoidCallback onManageFolders;
  final ValueChanged<String>? onLongPressFolder;
  final bool blur;

  bool _isEditableFolderId(String? id) =>
      id != null && id != kOnDemandFolderTabId;

  Widget _buildIcon(
    FolderTabEntry entry, {
    required double size,
    required Color color,
  }) {
    final Widget rawIcon = entry.useMaterialSymbol
        ? CategorySymbolIcon(icon: entry.icon, size: size, color: color)
        : Icon(entry.icon, size: size, color: color);
    if (entry.updateCount <= 0) return rawIcon;
    return Badge(
      label: Text(entry.updateCount.toString()),
      child: rawIcon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    if (axis == Axis.vertical) {
      return _buildVerticalRail(context, theme, scheme);
    }
    return _buildHorizontalPill(context, theme, scheme);
  }

  Widget _buildHorizontalPill(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final String manageTooltip = tr('manageFolders');
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width - 24.0,
      ),
      child: Material(
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(30),
        color: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: BackdropFilter(
            enabled: blur,
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(
                  alpha: blur ? 0.55 : 1.0,
                ),
                borderRadius: BorderRadius.circular(30),
              ),
              padding: const EdgeInsets.all(4.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: tabs.map((FolderTabEntry entry) {
                          final bool isSelected = entry.id == selectedId;
                          final Color fg = isSelected
                              ? scheme.onPrimaryContainer
                              : scheme.onSurfaceVariant;
                          final bool canLongPress =
                              onLongPressFolder != null &&
                              _isEditableFolderId(entry.id);
                          return Semantics(
                            selected: isSelected,
                            button: true,
                            label: entry.label,
                            child: InkWell(
                              key: ValueKey<String>(
                                'folder-tab-${entry.id ?? 'home'}',
                              ),
                              borderRadius: BorderRadius.circular(22),
                              onTap: () {
                                hapticSelection();
                                onSelected(entry.id);
                              },
                              onLongPress: canLongPress
                                  ? () {
                                      hapticLightImpact();
                                      onLongPressFolder!(entry.id!);
                                    }
                                  : null,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOutCubicEmphasized,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2.0,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12.0,
                                  vertical: 7.0,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? scheme.primaryContainer
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(22),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _buildIcon(entry, size: 18, color: fg),
                                    const SizedBox(width: 6),
                                    Text(
                                      entry.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.0,
                                        fontWeight: isSelected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: fg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 22,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    color: scheme.outlineVariant.withValues(alpha: 0.55),
                  ),
                  Tooltip(
                    message: manageTooltip,
                    child: InkWell(
                      key: const ValueKey<String>('folder-tab-manage'),
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        hapticSelection();
                        onManageFolders();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(7.0),
                        child: Icon(
                          Icons.add_rounded,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                          semanticLabel: manageTooltip,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVerticalRail(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final String manageTooltip = tr('manageFolders');
    return Material(
      color: scheme.surface,
      child: SizedBox(
        width: 88,
        child: SafeArea(
          left: false,
          right: false,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8.0,
                    horizontal: 6.0,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: tabs.map((FolderTabEntry entry) {
                      final bool isSelected = entry.id == selectedId;
                      final Color iconColor = isSelected
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant;
                      final Color textColor = isSelected
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant;
                      final bool canLongPress =
                          onLongPressFolder != null &&
                          _isEditableFolderId(entry.id);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4.0),
                        child: Semantics(
                          selected: isSelected,
                          button: true,
                          label: entry.label,
                          child: InkWell(
                            key: ValueKey<String>(
                              'folder-tab-${entry.id ?? 'home'}',
                            ),
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              hapticSelection();
                              onSelected(entry.id);
                            },
                            onLongPress: canLongPress
                                ? () {
                                    hapticLightImpact();
                                    onLongPressFolder!(entry.id!);
                                  }
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 4.0,
                                horizontal: 2.0,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 300),
                                    curve: Curves.easeInOutCubicEmphasized,
                                    width: 56,
                                    height: 32,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? scheme.primaryContainer
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: _buildIcon(
                                      entry,
                                      size: 20,
                                      color: iconColor,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    entry.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: textColor,
                                          fontWeight: isSelected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              Divider(
                height: 1,
                indent: 14,
                endIndent: 14,
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: IconButton.filledTonal(
                  key: const ValueKey<String>('folder-tab-manage'),
                  tooltip: manageTooltip,
                  onPressed: () {
                    hapticSelection();
                    onManageFolders();
                  },
                  icon: Icon(
                    Icons.add_rounded,
                    semanticLabel: manageTooltip,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
