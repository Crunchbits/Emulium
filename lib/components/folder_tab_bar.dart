import 'dart:ui' show ImageFilter;

import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/utils/category_icons.dart';
import 'package:obtainium/utils/controller_navigation.dart';

/// Synthetic tab identifier for the On-Demand Only folder tab.
const String kOnDemandFolderTabId = '__on_demand_only_tab__';

/// Synthetic editor sentinel for the Home tab inside Manage Folders.
const String kHomeFolderTabEditId = '__home_tab_edit__';

/// One tab entry rendered in [AppsFolderTabBar].
class FolderTabEntry {
  const FolderTabEntry({
    required this.id,
    required this.label,
    required this.icon,
    this.iconId,
    this.useMaterialSymbol = true,
    this.updateCount = 0,
  });

  /// `null` for the Home tab, a folder's `AppFolder.id` for user folders, or
  /// [kOnDemandFolderTabId] for the On-Demand Only tab.
  final String? id;

  final String label;
  final IconData icon;

  /// Optional persisted icon ID (Material Symbol with optional `@#RRGGBB` tint,
  /// or `retroactive:<slug>` full-color SVG). Takes precedence over [icon] when
  /// valid.
  final String? iconId;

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
///
/// Supports press-and-hold + drag scrubbing to switch between folder tabs live,
/// while press-and-hold + release on the same tab triggers [onLongPressHome]
/// (for the Home tab) or [onLongPressFolder] (for user folders).
class AppsFolderTabBar extends StatefulWidget {
  const AppsFolderTabBar({
    super.key,
    required this.axis,
    required this.tabs,
    required this.selectedId,
    required this.onSelected,
    required this.onManageFolders,
    this.onLongPressFolder,
    this.onLongPressHome,
    this.blur = true,
  });

  final Axis axis;
  final List<FolderTabEntry> tabs;
  final String? selectedId;
  final ValueChanged<String?> onSelected;
  final VoidCallback onManageFolders;
  final ValueChanged<String>? onLongPressFolder;
  final VoidCallback? onLongPressHome;
  final bool blur;

  @override
  State<AppsFolderTabBar> createState() => _AppsFolderTabBarState();
}

class _AppsFolderTabBarState extends State<AppsFolderTabBar> {
  static const String _homeMapKey = '__home__';

  final Map<String, GlobalKey> _tabKeys = <String, GlobalKey>{};
  String? _scrubStartKey;
  String? _scrubLastKey;
  bool _scrubMovedToOtherTab = false;

  String _keyForId(String? id) => id ?? _homeMapKey;

  String? _idForKey(String key) => key == _homeMapKey ? null : key;

  GlobalKey _tabKeyFor(String? id) {
    final String mapKey = _keyForId(id);
    return _tabKeys.putIfAbsent(mapKey, GlobalKey.new);
  }

  bool _isEditableFolderId(String? id) =>
      id != null && id != kOnDemandFolderTabId;

  @override
  void didUpdateWidget(AppsFolderTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Set<String> activeKeys = widget.tabs
        .map((FolderTabEntry e) => _keyForId(e.id))
        .toSet();
    _tabKeys.removeWhere((String k, _) => !activeKeys.contains(k));
  }

  /// Resolves which tab's bounding box contains [globalPosition].
  /// When [allowCrossAxisSlop] is true (during an active hold-drag scrub),
  /// allows generous perpendicular drift so the finger doesn't have to stay
  /// strictly inside the narrow pill height/rail width.
  String? _hitTestTabKey(
    Offset globalPosition, {
    bool allowCrossAxisSlop = false,
  }) {
    final double slop = allowCrossAxisSlop ? 48.0 : 4.0;
    for (final FolderTabEntry entry in widget.tabs) {
      final String mapKey = _keyForId(entry.id);
      final BuildContext? itemCtx = _tabKeys[mapKey]?.currentContext;
      if (itemCtx == null) continue;
      final RenderObject? ro = itemCtx.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) continue;
      final Offset topLeft = ro.localToGlobal(Offset.zero);
      final Rect rect = topLeft & ro.size;
      if (widget.axis == Axis.horizontal) {
        if (globalPosition.dx >= rect.left &&
            globalPosition.dx <= rect.right &&
            globalPosition.dy >= rect.top - slop &&
            globalPosition.dy <= rect.bottom + slop) {
          return mapKey;
        }
      } else {
        if (globalPosition.dy >= rect.top &&
            globalPosition.dy <= rect.bottom &&
            globalPosition.dx >= rect.left - slop &&
            globalPosition.dx <= rect.right + slop) {
          return mapKey;
        }
      }
    }
    return null;
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    final String? startKey = _hitTestTabKey(details.globalPosition);
    _scrubStartKey = startKey;
    _scrubLastKey = startKey;
    _scrubMovedToOtherTab = false;
    if (startKey != null) {
      hapticLightImpact();
    }
  }

  void _handleLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    final String? hoveredKey = _hitTestTabKey(
      details.globalPosition,
      allowCrossAxisSlop: true,
    );
    if (hoveredKey == null) return;
    _scrubStartKey ??= hoveredKey;
    if (hoveredKey != _scrubLastKey) {
      _scrubMovedToOtherTab = true;
      _scrubLastKey = hoveredKey;
      final String? targetId = _idForKey(hoveredKey);
      hapticSelection();
      if (targetId != widget.selectedId) {
        widget.onSelected(targetId);
      }
    }
  }

  void _handleLongPressEnd(LongPressEndDetails details) {
    final String? startKey = _scrubStartKey;
    final bool moved = _scrubMovedToOtherTab;
    _scrubStartKey = null;
    _scrubLastKey = null;
    _scrubMovedToOtherTab = false;
    if (moved || startKey == null) return;
    final String? targetId = _idForKey(startKey);
    if (targetId == null) {
      widget.onLongPressHome?.call();
    } else if (_isEditableFolderId(targetId)) {
      widget.onLongPressFolder?.call(targetId);
    }
  }

  void _handleLongPressCancel() {
    _scrubStartKey = null;
    _scrubLastKey = null;
    _scrubMovedToOtherTab = false;
  }

  VoidCallback? _longPressCallbackFor(String? id) {
    if (id == null) return widget.onLongPressHome;
    if (_isEditableFolderId(id) && widget.onLongPressFolder != null) {
      return () => widget.onLongPressFolder!(id);
    }
    return null;
  }

  Widget _buildIcon(
    FolderTabEntry entry, {
    required double size,
    required Color color,
  }) {
    final Widget rawIcon = hasValidAppIcon(entry.iconId)
        ? AppCategoryIcon(
            iconId: entry.iconId,
            fallbackIcon: entry.icon,
            size: size,
            color: color,
          )
        : (entry.useMaterialSymbol
              ? CategorySymbolIcon(icon: entry.icon, size: size, color: color)
              : Icon(entry.icon, size: size, color: color));
    if (entry.updateCount <= 0) return rawIcon;
    return Badge(label: Text(entry.updateCount.toString()), child: rawIcon);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    if (widget.axis == Axis.vertical) {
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
            enabled: widget.blur,
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(
                  alpha: widget.blur ? 0.55 : 1.0,
                ),
                borderRadius: BorderRadius.circular(30),
              ),
              padding: const EdgeInsets.all(4.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: GestureDetector(
                      key: const ValueKey<String>(
                        'folder-tab-bar-scrub-gesture',
                      ),
                      behavior: HitTestBehavior.translucent,
                      onLongPressStart: _handleLongPressStart,
                      onLongPressMoveUpdate: _handleLongPressMoveUpdate,
                      onLongPressEnd: _handleLongPressEnd,
                      onLongPressCancel: _handleLongPressCancel,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: widget.tabs.map((FolderTabEntry entry) {
                            final bool isSelected =
                                entry.id == widget.selectedId;
                            final Color fg = isSelected
                                ? scheme.onPrimaryContainer
                                : scheme.onSurfaceVariant;
                            return KeyedSubtree(
                              key: _tabKeyFor(entry.id),
                              child: Semantics(
                                selected: isSelected,
                                button: true,
                                label: entry.label,
                                child: ControllerLongPressTarget(
                                  onLongPress: _longPressCallbackFor(entry.id),
                                  child: TvFocusRing(
                                    borderRadius: BorderRadius.circular(22),
                                    child: InkWell(
                                      key: ValueKey<String>(
                                        'folder-tab-${entry.id ?? 'home'}',
                                      ),
                                      borderRadius: BorderRadius.circular(22),
                                      onTap: () {
                                        hapticSelection();
                                        widget.onSelected(entry.id);
                                      },
                                      child: AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 300,
                                        ),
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
                                          borderRadius: BorderRadius.circular(
                                            22,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _buildIcon(
                                              entry,
                                              size: 18,
                                              color: fg,
                                            ),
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
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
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
                    child: TvFocusRing(
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        key: const ValueKey<String>('folder-tab-manage'),
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          hapticSelection();
                          widget.onManageFolders();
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
                child: GestureDetector(
                  key: const ValueKey<String>('folder-tab-bar-scrub-gesture'),
                  behavior: HitTestBehavior.translucent,
                  onLongPressStart: _handleLongPressStart,
                  onLongPressMoveUpdate: _handleLongPressMoveUpdate,
                  onLongPressEnd: _handleLongPressEnd,
                  onLongPressCancel: _handleLongPressCancel,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8.0,
                      horizontal: 6.0,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: widget.tabs.map((FolderTabEntry entry) {
                        final bool isSelected = entry.id == widget.selectedId;
                        final Color iconColor = isSelected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant;
                        final Color textColor = isSelected
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant;
                        return KeyedSubtree(
                          key: _tabKeyFor(entry.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4.0),
                            child: Semantics(
                              selected: isSelected,
                              button: true,
                              label: entry.label,
                              child: ControllerLongPressTarget(
                                onLongPress: _longPressCallbackFor(entry.id),
                                child: TvFocusRing(
                                  borderRadius: BorderRadius.circular(16),
                                  child: InkWell(
                                    key: ValueKey<String>(
                                      'folder-tab-${entry.id ?? 'home'}',
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () {
                                      hapticSelection();
                                      widget.onSelected(entry.id);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4.0,
                                        horizontal: 2.0,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 300,
                                            ),
                                            curve:
                                                Curves.easeInOutCubicEmphasized,
                                            width: 56,
                                            height: 32,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: isSelected
                                                  ? scheme.primaryContainer
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(16),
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
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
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
                child: TvFocusRing(
                  borderRadius: BorderRadius.circular(20),
                  child: IconButton.filledTonal(
                    key: const ValueKey<String>('folder-tab-manage'),
                    tooltip: manageTooltip,
                    onPressed: () {
                      hapticSelection();
                      widget.onManageFolders();
                    },
                    icon: Icon(
                      Icons.add_rounded,
                      size: 22,
                      semanticLabel: manageTooltip,
                    ),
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
