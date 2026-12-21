import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:provider/provider.dart';

/// Intent dispatched when the user presses gamepad **Select**
/// (`LogicalKeyboardKey.gameButtonSelect`) to trigger the long-press action on
/// the currently focused element.
class ControllerLongPressIntent extends Intent {
  const ControllerLongPressIntent();
}

/// Registers a long-press callback that gamepad **Select** can invoke when
/// focus is inside [child].
class ControllerLongPressTarget extends StatelessWidget {
  const ControllerLongPressTarget({
    super.key,
    required this.onLongPress,
    required this.child,
  });

  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final VoidCallback? handler = onLongPress;
    if (handler == null) return child;
    return Actions(
      actions: <Type, Action<Intent>>{
        ControllerLongPressIntent: CallbackAction<ControllerLongPressIntent>(
          onInvoke: (ControllerLongPressIntent _) {
            hapticLightImpact();
            handler();
            return null;
          },
        ),
      },
      child: child,
    );
  }
}

/// Callback table pushed by an active page or modal sheet onto
/// [ControllerNavigation] so gamepad buttons act on the topmost surface first.
class ControllerScopeCallbacks {
  ControllerScopeCallbacks({
    this.onShoulderLeft,
    this.onShoulderRight,
    this.onTriggerLeft,
    this.onTriggerRight,
    this.onSearch,
    this.onEdit,
    this.onStartAction,
    this.onStartWhileTyping,
    this.onBack,
  });

  /// Return `true` if handled, `false` to bubble down to the next scope.
  final bool Function()? onShoulderLeft;
  final bool Function()? onShoulderRight;
  final bool Function()? onTriggerLeft;
  final bool Function()? onTriggerRight;
  final bool Function()? onSearch;
  final bool Function()? onEdit;
  final bool Function()? onStartAction;
  final bool Function()? onStartWhileTyping;
  final bool Function()? onBack;
}

/// Central controller / gamepad navigation state, platform bridge, and
/// LIFO scope dispatcher.
class ControllerNavigation {
  ControllerNavigation._();

  static const MethodChannel uiPlatformChannel = MethodChannel(
    'dev.imranr.obtainium/ui_platform',
  );

  /// Whether directional/controller navigation is currently active and
  /// high-contrast focus highlights should be rendered. Automatically turns
  /// on when controller/D-pad input arrives and off on touch.
  static final ValueNotifier<bool> focusHighlightActive = ValueNotifier<bool>(
    false,
  );

  /// Tracks the currently controller-focused app listing key on [AppsPage]
  /// (so `X` = Edit and `Start` = Open/Install act on the focused row).
  static String? focusedAppListingKey;

  /// Remembers the most recently focused or opened app listing key on
  /// [AppsPage] even after focus leaves the list (so Back from App Details
  /// returns focus to that app entry).
  static String? lastFocusedAppListingKey;

  static final List<ControllerScopeCallbacks> _scopes =
      <ControllerScopeCallbacks>[];

  static int? _lastSyncedWindowBgArgb;
  static bool _channelBound = false;

  static void pushScope(ControllerScopeCallbacks scope) {
    _scopes.remove(scope);
    _scopes.add(scope);
  }

  static void popScope(ControllerScopeCallbacks scope) {
    _scopes.remove(scope);
  }

  /// Syncs the native Android activity window background color to match the
  /// active Flutter surface color so orientation jumpcuts never flash.
  static void syncWindowBackgroundColor(Color color) {
    final int argb = color.toARGB32();
    if (_lastSyncedWindowBgArgb == argb) return;
    _lastSyncedWindowBgArgb = argb;
    unawaited(
      uiPlatformChannel
          .invokeMethod<void>('setWindowBackgroundColor', <String, Object>{
            'color': argb,
          })
          .catchError((Object _) {
            // Ignored on non-Android platforms and widget tests.
          }),
    );
  }

  /// Ensures the platform method call handler is attached for native Android
  /// analog trigger events (`AXIS_LTRIGGER` / `AXIS_RTRIGGER`).
  static void ensurePlatformChannelBound() {
    if (_channelBound) return;
    _channelBound = true;
    uiPlatformChannel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'controllerTrigger') {
        final Object? args = call.arguments;
        final String? trigger = args is Map
            ? args['trigger'] as String?
            : null;
        if (trigger == 'lt') {
          activateFocusHighlight();
          dispatchTriggerLeft();
        } else if (trigger == 'rt') {
          activateFocusHighlight();
          dispatchTriggerRight();
        }
      }
      return null;
    });
  }

  static void activateFocusHighlight() {
    if (!focusHighlightActive.value) {
      focusHighlightActive.value = true;
    }
  }

  static void deactivateFocusHighlight() {
    if (focusHighlightActive.value) {
      focusHighlightActive.value = false;
    }
  }

  /// Scrolls a [ScrollController] smoothly (or jumps if very far / testing)
  /// to top (`toBottom == false`) or bottom (`toBottom == true`).
  static bool scrollControllerToEdge(
    ScrollController? controller, {
    required bool toBottom,
  }) {
    if (controller == null || !controller.hasClients) return false;
    final ScrollPosition position = controller.position;
    final double target = toBottom
        ? position.maxScrollExtent
        : position.minScrollExtent;
    if ((position.pixels - target).abs() < 1.0) return true;
    unawaited(
      controller.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
    return true;
  }

  /// Fallback edge-scroll for whichever [Scrollable] encloses the currently
  /// focused widget (works across Add App, Import/Export, Settings, sheets).
  static bool scrollFocusedScrollableToEdge({required bool toBottom}) {
    final BuildContext? focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx == null) return false;
    final ScrollableState? scrollable = Scrollable.maybeOf(focusCtx);
    if (scrollable == null) return false;
    final ScrollPosition position = scrollable.position;
    final double target = toBottom
        ? position.maxScrollExtent
        : position.minScrollExtent;
    if ((position.pixels - target).abs() < 1.0) return true;
    unawaited(
      position.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
    return true;
  }

  static bool dispatchShoulderLeft() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onShoulderLeft);

  static bool dispatchShoulderRight() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onShoulderRight);

  static bool dispatchTriggerLeft() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onTriggerLeft);

  static bool dispatchTriggerRight() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onTriggerRight);

  static bool dispatchSearch() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onSearch);

  static bool dispatchEdit() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onEdit);

  static bool dispatchStartAction() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onStartAction);

  static bool dispatchStartWhileTyping() =>
      _dispatchTopDown((ControllerScopeCallbacks s) => s.onStartWhileTyping);

  static bool dispatchBack(GlobalKey<NavigatorState>? navigatorKey) {
    if (_dispatchTopDown((ControllerScopeCallbacks s) => s.onBack)) {
      return true;
    }
    final NavigatorState? nav = navigatorKey?.currentState;
    if (nav != null) {
      unawaited(nav.maybePop());
      return true;
    }
    return false;
  }

  static bool _dispatchTopDown(
    bool Function()? Function(ControllerScopeCallbacks) selector,
  ) {
    for (int i = _scopes.length - 1; i >= 0; i--) {
      final bool Function()? fn = selector(_scopes[i]);
      if (fn != null && fn()) {
        return true;
      }
    }
    return false;
  }

  static GlobalKey<NavigatorState>? _registeredNavigatorKey;

  static final List<bool Function()> _focusFirstAppEntryHandlers =
      <bool Function()>[];

  /// Registers a handler (pushed by [AppsPageState]) that moves focus to the
  /// first visible app entry in the active Apps list.
  static void pushFocusFirstAppEntryHandler(bool Function() handler) {
    _focusFirstAppEntryHandlers.remove(handler);
    _focusFirstAppEntryHandlers.add(handler);
  }

  /// Unregisters a previously registered first-app-entry focus handler.
  static void popFocusFirstAppEntryHandler(bool Function() handler) {
    _focusFirstAppEntryHandlers.remove(handler);
  }

  /// Invokes the topmost registered [AppsPageState] first-app-entry handler.
  static bool requestFocusFirstAppEntry() {
    for (int i = _focusFirstAppEntryHandlers.length - 1; i >= 0; i--) {
      if (_focusFirstAppEntryHandlers[i]()) {
        return true;
      }
    }
    return false;
  }

  /// Schedules [requestFocusFirstAppEntry] after the current frame when
  /// controller focus highlights are active.
  static void scheduleFocusFirstAppEntry() {
    if (!focusHighlightActive.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!focusHighlightActive.value) return;
      requestFocusFirstAppEntry();
    });
  }

  /// Whether [child] is the same element as or a descendant of [ancestor].
  static bool isContextDescendantOf(
    BuildContext? child,
    BuildContext? ancestor,
  ) {
    if (child == null || ancestor == null) return false;
    if (!child.mounted || !ancestor.mounted) return false;
    if (identical(child, ancestor)) return true;
    bool found = false;
    child.visitAncestorElements((Element element) {
      if (identical(element, ancestor)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  /// Whether the current primary focus is inside [rootContext]'s widget tree.
  static bool isFocusInsideContext(BuildContext? rootContext) {
    if (rootContext == null || !rootContext.mounted) return false;
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    if (primary == null) return false;
    return isContextDescendantOf(primary.context, rootContext);
  }

  /// Whether [ctx] is currently mounted, not inside an active [Offstage], and
  /// laid out with non-empty size.
  static bool isContextVisibleOnScreen(BuildContext? ctx) {
    if (ctx == null || !ctx.mounted) return false;
    bool hidden = false;
    ctx.visitAncestorElements((Element element) {
      final Widget w = element.widget;
      if (w is Offstage && w.offstage) {
        hidden = true;
        return false;
      }
      return true;
    });
    if (hidden) return false;
    final RenderObject? ro = ctx.findRenderObject();
    return ro is RenderBox && ro.attached && ro.hasSize && !ro.size.isEmpty;
  }

  static bool isValidVisibleFocusNode(FocusNode? node) {
    if (node == null || node is FocusScopeNode) return false;
    if (!node.canRequestFocus || node.skipTraversal) return false;
    final BuildContext? ctx = node.context;
    if (ctx == null || !ctx.mounted) return false;
    final RenderObject? ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
    if (ro.size.isEmpty) return false;
    return true;
  }

  /// Finds the first valid visible leaf [FocusNode] inside [rootContext] in
  /// reading order, optionally filtered by [predicate].
  static FocusNode? findFirstMatchingInContext(
    BuildContext? rootContext, {
    bool Function(FocusNode node)? predicate,
  }) {
    if (rootContext == null || !rootContext.mounted) return null;
    final FocusScopeNode scope = FocusScope.of(rootContext);
    final List<FocusNode> candidates = <FocusNode>[];
    for (final FocusNode node in scope.traversalDescendants) {
      if (!isValidVisibleFocusNode(node)) continue;
      if (!isContextDescendantOf(node.context, rootContext)) continue;
      if (predicate != null && !predicate(node)) continue;
      candidates.add(node);
    }
    if (candidates.isEmpty) return null;
    final Iterable<FocusNode> sorted = ReadingOrderTraversalPolicy()
        .sortDescendants(candidates, scope);
    return sorted.isNotEmpty ? sorted.first : candidates.first;
  }

  /// Focuses the first valid visible leaf [FocusNode] inside [rootContext]
  /// (optionally filtered by [predicate]).
  static bool focusFirstInContext(
    BuildContext? rootContext, {
    bool Function(FocusNode node)? predicate,
  }) {
    final FocusNode? candidate = findFirstMatchingInContext(
      rootContext,
      predicate: predicate,
    );
    if (candidate != null) {
      candidate.requestFocus();
      return true;
    }
    return false;
  }

  /// Whether another valid visible focus node exists inside [paneContext]
  /// horizontally adjacent to [current] in [direction] (Left or Right) with
  /// vertical overlap. Used by [SplitPaneFocusController] so intra-pane rows
  /// (e.g. `Open` ↔ `Update` ↔ `⋮`) traverse normally before crossing panes.
  static bool hasHorizontalNeighborInPane(
    BuildContext? paneContext,
    FocusNode? current, {
    required bool toRight,
  }) {
    if (paneContext == null || !paneContext.mounted || current == null) {
      return false;
    }
    final BuildContext? curCtx = current.context;
    if (curCtx == null || !curCtx.mounted) return false;
    final RenderObject? curRo = curCtx.findRenderObject();
    if (curRo is! RenderBox || !curRo.attached || !curRo.hasSize) return false;
    final Offset curTopLeft = curRo.localToGlobal(Offset.zero);
    final Rect curRect = curTopLeft & curRo.size;

    final FocusScopeNode scope = FocusScope.of(paneContext);
    for (final FocusNode node in scope.traversalDescendants) {
      if (identical(node, current)) continue;
      if (!isValidVisibleFocusNode(node)) continue;
      if (!isContextDescendantOf(node.context, paneContext)) continue;
      final RenderObject? ro = node.context?.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      final Rect rect = ro.localToGlobal(Offset.zero) & ro.size;
      // Require vertical overlap with current row.
      if (rect.bottom <= curRect.top + 1 || rect.top >= curRect.bottom - 1) {
        continue;
      }
      if (toRight && rect.center.dx > curRect.right - 2) {
        return true;
      }
      if (!toRight && rect.center.dx < curRect.left + 2) {
        return true;
      }
    }
    return false;
  }

  /// Finds and focuses the first visible, focusable leaf control inside the
  /// active route or modal scope when focus has been lost or stranded on a
  /// bare [FocusScopeNode].
  static bool recoverFocusInActiveRoute([
    GlobalKey<NavigatorState>? navigatorKey,
  ]) {
    final GlobalKey<NavigatorState>? key =
        navigatorKey ?? _registeredNavigatorKey;
    final BuildContext? navCtx = key?.currentContext;
    if (navCtx == null || !navCtx.mounted) return false;
    final FocusScopeNode rootScope = FocusScope.of(navCtx);
    FocusScopeNode targetScope = rootScope;
    final FocusScopeNode? enclosingScope =
        FocusManager.instance.primaryFocus?.enclosingScope;
    if (enclosingScope != null &&
        enclosingScope.context != null &&
        enclosingScope.context!.mounted) {
      targetScope = enclosingScope;
    }

    FocusNode? firstValidInScope(FocusScopeNode scope) {
      final FocusNode? policyFirst = ReadingOrderTraversalPolicy()
          .findFirstFocus(scope, ignoreCurrentFocus: true);
      if (isValidVisibleFocusNode(policyFirst)) {
        return policyFirst;
      }
      for (final FocusNode node in scope.traversalDescendants) {
        if (isValidVisibleFocusNode(node)) {
          return node;
        }
      }
      return null;
    }

    final FocusNode? candidate =
        firstValidInScope(targetScope) ??
        (identical(targetScope, rootScope)
            ? null
            : firstValidInScope(rootScope));
    if (candidate != null) {
      candidate.requestFocus();
      return true;
    }
    return false;
  }

  /// Schedules focus recovery after the current frame when controller mode is
  /// active and focus has become lost (e.g. after switching tabs/folders or
  /// unmounting a focused list item).
  static void scheduleFocusRecovery([GlobalKey<NavigatorState>? navigatorKey]) {
    if (!focusHighlightActive.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!focusHighlightActive.value) return;
      if (!isValidVisibleFocusNode(FocusManager.instance.primaryFocus)) {
        recoverFocusInActiveRoute(navigatorKey);
      }
    });
  }

  static final Set<BuildContext> _bottomOverlayContexts = <BuildContext>{};
  static final Set<BuildContext> _topOverlayContexts = <BuildContext>{};
  static FocusNode? _lastContentNodeBeforeBottomOverlay;

  static void _registerBottomOverlay(BuildContext ctx) {
    _bottomOverlayContexts.add(ctx);
  }

  static void _unregisterBottomOverlay(BuildContext ctx) {
    _bottomOverlayContexts.remove(ctx);
  }

  static void _registerTopOverlay(BuildContext ctx) {
    _topOverlayContexts.add(ctx);
  }

  static void _unregisterTopOverlay(BuildContext ctx) {
    _topOverlayContexts.remove(ctx);
  }

  static bool isInsideBottomOverlay(BuildContext? ctx) {
    if (ctx == null || !ctx.mounted) return false;
    return ctx.findAncestorWidgetOfExactType<ControllerBottomOverlay>() != null;
  }

  static bool isInsideTopOverlay(BuildContext? ctx) {
    if (ctx == null || !ctx.mounted) return false;
    return ctx.findAncestorWidgetOfExactType<ControllerTopOverlay>() != null ||
        ctx.findAncestorWidgetOfExactType<SliverAppBar>() != null ||
        ctx.findAncestorWidgetOfExactType<AppBar>() != null;
  }

  static Rect? _globalRectOf(BuildContext? ctx) {
    if (ctx == null || !ctx.mounted) return null;
    final RenderObject? ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) {
      return null;
    }
    return ro.localToGlobal(Offset.zero) & ro.size;
  }

  static bool _isOverlayActiveForRoute(BuildContext overlayCtx) {
    if (!isContextVisibleOnScreen(overlayCtx)) return false;
    final ModalRoute<dynamic>? route = ModalRoute.of(overlayCtx);
    if (route != null && !route.isCurrent) return false;
    return true;
  }

  /// Ensures [node] stays comfortably visible inside its enclosing vertical
  /// [Scrollable], clearing any overlapping top [ControllerTopOverlay] (e.g.
  /// pinned `CustomAppBar`) and bottom [ControllerBottomOverlay] (e.g. FABs,
  /// floating nav bar, or details action bar).
  static void ensureFocusedNodeVisibleWithClearance(FocusNode? node) {
    if (!focusHighlightActive.value) return;
    if (!isValidVisibleFocusNode(node)) return;
    final BuildContext? nodeCtx = node!.context;
    if (nodeCtx == null || !nodeCtx.mounted) return;
    if (ModalRoute.of(nodeCtx) is PopupRoute) return;
    if (isInsideBottomOverlay(nodeCtx) || isInsideTopOverlay(nodeCtx)) return;

    final ScrollableState? scrollable = Scrollable.maybeOf(nodeCtx);
    if (scrollable == null) return;
    if (scrollable.axisDirection != AxisDirection.down &&
        scrollable.axisDirection != AxisDirection.up) {
      return;
    }
    final ScrollPosition position = scrollable.position;
    if (!position.hasPixels || !position.hasContentDimensions) return;

    final Rect? viewportRect = _globalRectOf(scrollable.context);
    final Rect? itemRect = _globalRectOf(nodeCtx);
    if (viewportRect == null || itemRect == null) return;

    double safeTop = viewportRect.top + 8.0;
    double safeBottom = viewportRect.bottom - 8.0;

    for (final BuildContext topCtx in _topOverlayContexts.toList()) {
      if (!_isOverlayActiveForRoute(topCtx)) continue;
      final Rect? topRect = _globalRectOf(topCtx);
      if (topRect == null) continue;
      if (topRect.right <= viewportRect.left + 8.0 ||
          topRect.left >= viewportRect.right - 8.0) {
        continue;
      }
      if (topRect.top < viewportRect.center.dy &&
          topRect.bottom > viewportRect.top &&
          topRect.bottom < viewportRect.bottom - 64.0) {
        safeTop = math.max(safeTop, topRect.bottom + 8.0);
      }
    }

    for (final BuildContext bottomCtx in _bottomOverlayContexts.toList()) {
      if (!_isOverlayActiveForRoute(bottomCtx)) continue;
      final Rect? bottomRect = _globalRectOf(bottomCtx);
      if (bottomRect == null) continue;
      if (bottomRect.right <= viewportRect.left + 8.0 ||
          bottomRect.left >= viewportRect.right - 8.0) {
        continue;
      }
      if (bottomRect.bottom > viewportRect.center.dy &&
          bottomRect.top < viewportRect.bottom &&
          bottomRect.top > viewportRect.top + 64.0) {
        safeBottom = math.min(safeBottom, bottomRect.top - 12.0);
      }
    }

    if (safeBottom <= safeTop + 24.0) {
      safeTop = viewportRect.top + 12.0;
      safeBottom = viewportRect.bottom - 12.0;
    }

    final double safeBandHeight = safeBottom - safeTop;
    double? targetPixels;
    if (itemRect.bottom > safeBottom) {
      double delta = itemRect.bottom - safeBottom;
      if (itemRect.height < safeBandHeight - 16.0) {
        delta = math.min(
          delta + 8.0,
          math.max(delta, itemRect.top - safeTop - 4.0),
        );
      }
      targetPixels = (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
    } else if (itemRect.top < safeTop) {
      double delta = safeTop - itemRect.top;
      if (itemRect.height < safeBandHeight - 16.0) {
        delta = math.min(
          delta + 8.0,
          math.max(delta, safeBottom - itemRect.bottom - 4.0),
        );
      }
      targetPixels = (position.pixels - delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
    }

    if (targetPixels != null && (targetPixels - position.pixels).abs() >= 1.5) {
      unawaited(
        position.animateTo(
          targetPixels,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  /// Handles D-pad / Left-joystick Up and Down so that:
  /// - Up stays inside a scrollable list until the top item is reached (never
  ///   jumping prematurely to pinned header buttons).
  /// - Down scrolls through all items and, once at the bottom, enters any
  ///   overlapping [ControllerBottomOverlay] (e.g. bottom FABs / action bar).
  /// - Up from a [ControllerBottomOverlay] moves up within the overlay and then
  ///   returns cleanly to the last content item above it.
  static bool handleVerticalDirectionalKey({required bool goingDown}) {
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    if (!isValidVisibleFocusNode(primary)) return false;
    final BuildContext? primaryCtx = primary!.context;
    if (primaryCtx == null || !primaryCtx.mounted) return false;
    if (ModalRoute.of(primaryCtx) is PopupRoute) return false;

    final Rect? curRect = _globalRectOf(primaryCtx);
    if (curRect == null) return false;

    FocusNode? pickNearestVertical(
      Iterable<FocusNode> candidates, {
      required bool below,
    }) {
      FocusNode? best;
      double bestPrimaryGap = double.infinity;
      double bestHorizontalPenalty = double.infinity;
      for (final FocusNode node in candidates) {
        if (identical(node, primary)) continue;
        final Rect? rect = _globalRectOf(node.context);
        if (rect == null) continue;
        if (below) {
          if (rect.center.dy <= curRect.bottom - 4.0 ||
              rect.bottom <= curRect.bottom + 1.0) {
            continue;
          }
        } else {
          if (rect.center.dy >= curRect.top + 4.0 ||
              rect.top >= curRect.top - 1.0) {
            continue;
          }
        }
        final double verticalGap = below
            ? math.max(0.0, rect.top - curRect.bottom)
            : math.max(0.0, curRect.top - rect.bottom);
        final bool horizOverlap =
            rect.right > curRect.left + 2.0 && rect.left < curRect.right - 2.0;
        final double dx = (rect.center.dx - curRect.center.dx).abs();
        final double horizontalPenalty = horizOverlap ? dx * 0.25 : dx + 1000.0;
        if (verticalGap < bestPrimaryGap - 6.0 ||
            ((verticalGap - bestPrimaryGap).abs() <= 6.0 &&
                horizontalPenalty < bestHorizontalPenalty)) {
          best = node;
          bestPrimaryGap = verticalGap;
          bestHorizontalPenalty = horizontalPenalty;
        }
      }
      return best;
    }

    // 1. Inside a ControllerBottomOverlay (FABs, floating nav, details footer).
    if (isInsideBottomOverlay(primaryCtx)) {
      BuildContext? enclosingOverlayCtx;
      for (final BuildContext ctx in _bottomOverlayContexts.toList()) {
        if (isContextDescendantOf(primaryCtx, ctx)) {
          enclosingOverlayCtx = ctx;
          break;
        }
      }
      if (enclosingOverlayCtx != null) {
        final FocusScopeNode scope = FocusScope.of(enclosingOverlayCtx);
        final List<FocusNode> overlayNodes = <FocusNode>[
          for (final FocusNode node in scope.traversalDescendants)
            if (isValidVisibleFocusNode(node) &&
                isContextDescendantOf(node.context, enclosingOverlayCtx))
              node,
        ];
        final FocusNode? inOverlayTarget = pickNearestVertical(
          overlayNodes,
          below: goingDown,
        );
        if (inOverlayTarget != null) {
          inOverlayTarget.requestFocus();
          return true;
        }
      }
      if (goingDown) {
        return true;
      }
      // Pressing Up from the top row of the bottom overlay returns to the
      // last focused content item above it.
      final FocusNode? remembered = _lastContentNodeBeforeBottomOverlay;
      if (isValidVisibleFocusNode(remembered) &&
          !isInsideBottomOverlay(remembered!.context) &&
          isContextVisibleOnScreen(remembered.context)) {
        remembered.requestFocus();
        return true;
      }
      final FocusScopeNode scope = FocusScope.of(primaryCtx);
      final Rect overlayRect = _globalRectOf(enclosingOverlayCtx) ?? curRect;
      FocusNode? lowestAbove;
      double lowestBottom = -double.infinity;
      for (final FocusNode node in scope.traversalDescendants) {
        if (!isValidVisibleFocusNode(node)) continue;
        if (isInsideBottomOverlay(node.context) ||
            isInsideTopOverlay(node.context)) {
          continue;
        }
        final Rect? rect = _globalRectOf(node.context);
        if (rect == null) continue;
        if (rect.right <= overlayRect.left + 8.0 ||
            rect.left >= overlayRect.right - 8.0) {
          continue;
        }
        if (rect.bottom > lowestBottom) {
          lowestBottom = rect.bottom;
          lowestAbove = node;
        }
      }
      if (lowestAbove != null) {
        lowestAbove.requestFocus();
        return true;
      }
      return false;
    }

    // 2. Inside a pinned top header: let normal traversal handle Up/Down.
    if (isInsideTopOverlay(primaryCtx)) {
      return false;
    }

    // 3. Inside a vertical Scrollable body.
    final ScrollableState? scrollable = Scrollable.maybeOf(primaryCtx);
    if (scrollable == null) return false;
    if (scrollable.axisDirection != AxisDirection.down &&
        scrollable.axisDirection != AxisDirection.up) {
      return false;
    }
    final Rect? viewportRect = _globalRectOf(scrollable.context);
    if (viewportRect == null) return false;

    FocusNode? findBestInScrollable({required bool below}) {
      if (!scrollable.mounted) return null;
      final FocusScopeNode scope = FocusScope.of(scrollable.context);
      final List<FocusNode> bodyNodes = <FocusNode>[
        for (final FocusNode node in scope.traversalDescendants)
          if (isValidVisibleFocusNode(node) &&
              isContextDescendantOf(node.context, scrollable.context) &&
              !isInsideTopOverlay(node.context) &&
              !isInsideBottomOverlay(node.context))
            node,
      ];
      return pickNearestVertical(bodyNodes, below: below);
    }

    bool focusMatchingBottomOverlay() {
      final List<FocusNode> fabNodes = <FocusNode>[];
      final List<FocusNode> allOverlayNodes = <FocusNode>[];
      for (final BuildContext overlayCtx in _bottomOverlayContexts.toList()) {
        if (!_isOverlayActiveForRoute(overlayCtx)) continue;
        final Rect? overlayRect = _globalRectOf(overlayCtx);
        if (overlayRect == null) continue;
        if (overlayRect.right <= viewportRect.left + 8.0 ||
            overlayRect.left >= viewportRect.right - 8.0) {
          continue;
        }
        final FocusScopeNode scope = FocusScope.of(overlayCtx);
        for (final FocusNode node in scope.traversalDescendants) {
          if (!isValidVisibleFocusNode(node)) continue;
          if (!isContextDescendantOf(node.context, overlayCtx)) continue;
          allOverlayNodes.add(node);
          if (node.context?.findAncestorWidgetOfExactType<
                  FloatingActionButton>() !=
              null) {
            fabNodes.add(node);
          }
        }
      }
      final List<FocusNode> pool = fabNodes.isNotEmpty
          ? fabNodes
          : allOverlayNodes;
      if (pool.isEmpty) return false;
      FocusNode? best;
      double bestTop = double.infinity;
      double bestDx = double.infinity;
      for (final FocusNode node in pool) {
        final Rect? rect = _globalRectOf(node.context);
        if (rect == null) continue;
        final double dx = (rect.center.dx - curRect.center.dx).abs();
        if (rect.top < bestTop - 12.0 ||
            ((rect.top - bestTop).abs() <= 12.0 && dx < bestDx)) {
          best = node;
          bestTop = rect.top;
          bestDx = dx;
        }
      }
      if (best != null) {
        _lastContentNodeBeforeBottomOverlay = primary;
        best.requestFocus();
        return true;
      }
      return false;
    }

    final ScrollPosition position = scrollable.position;
    final bool hasScrollDims =
        position.hasPixels && position.hasContentDimensions;

    if (!goingDown) {
      final FocusNode? above = findBestInScrollable(below: false);
      if (above != null) {
        above.requestFocus();
        return true;
      }
      if (hasScrollDims && position.pixels > position.minScrollExtent + 1.5) {
        final double step = math.max(140.0, viewportRect.height * 0.4);
        final double target = math.max(
          position.minScrollExtent,
          position.pixels - step,
        );
        position.jumpTo(target);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!focusHighlightActive.value || !scrollable.mounted) return;
          final FocusNode? revealed = findBestInScrollable(below: false);
          revealed?.requestFocus();
        });
        return true;
      }
      // At the very top of the scrollable list: allow Up to move into the
      // header (CustomAppBar) naturally.
      return false;
    }

    // Going Down inside the scrollable body:
    final FocusNode? below = findBestInScrollable(below: true);
    if (below != null) {
      below.requestFocus();
      return true;
    }
    if (hasScrollDims && position.pixels < position.maxScrollExtent - 2.0) {
      final double step = math.max(140.0, viewportRect.height * 0.4);
      final double target = math.min(
        position.maxScrollExtent,
        position.pixels + step,
      );
      position.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!focusHighlightActive.value || !scrollable.mounted) return;
        final FocusNode? revealed = findBestInScrollable(below: true);
        if (revealed != null) {
          revealed.requestFocus();
        } else if (position.hasPixels &&
            position.hasContentDimensions &&
            position.pixels >= position.maxScrollExtent - 2.0) {
          focusMatchingBottomOverlay();
        }
      });
      return true;
    }
    return focusMatchingBottomOverlay();
  }

  static bool isControllerOrDirectionalKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.tab ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.gameButtonB ||
        key == LogicalKeyboardKey.gameButtonX ||
        key == LogicalKeyboardKey.gameButtonY ||
        key == LogicalKeyboardKey.gameButtonLeft1 ||
        key == LogicalKeyboardKey.gameButtonRight1 ||
        key == LogicalKeyboardKey.gameButtonLeft2 ||
        key == LogicalKeyboardKey.gameButtonRight2 ||
        key == LogicalKeyboardKey.gameButtonStart ||
        key == LogicalKeyboardKey.gameButtonSelect ||
        key == LogicalKeyboardKey.gameButtonThumbLeft ||
        key == LogicalKeyboardKey.gameButtonThumbRight;
  }
}

/// Marks a floating bottom UI chrome region (e.g. FABs, floating nav pill,
/// App Details footer) so controller navigation:
/// 1. Keeps focused scrollable content scrolled clear above it.
/// 2. Routes Down-arrow focus into it once the user reaches the bottom of the
///    scrollable page content (and Up returns to the last content item).
class ControllerBottomOverlay extends StatefulWidget {
  const ControllerBottomOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<ControllerBottomOverlay> createState() =>
      _ControllerBottomOverlayState();
}

class _ControllerBottomOverlayState extends State<ControllerBottomOverlay> {
  @override
  void initState() {
    super.initState();
    ControllerNavigation._registerBottomOverlay(context);
  }

  @override
  void dispose() {
    ControllerNavigation._unregisterBottomOverlay(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Marks a pinned top header (e.g. [CustomAppBar]) so controller navigation
/// clears it when scrolling focused items into view and avoids jumping Up into
/// it before the user reaches the top of a scrollable list.
class ControllerTopOverlay extends StatefulWidget {
  const ControllerTopOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<ControllerTopOverlay> createState() => _ControllerTopOverlayState();
}

class _ControllerTopOverlayState extends State<ControllerTopOverlay> {
  @override
  void initState() {
    super.initState();
    ControllerNavigation._registerTopOverlay(context);
  }

  @override
  void dispose() {
    ControllerNavigation._unregisterTopOverlay(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// App-wide host placed inside [MaterialApp.builder] that:
/// 1. Syncs the native Android window background color to the current surface.
/// 2. Tracks directional/controller input vs touch to toggle focus highlights.
/// 3. Handles global gamepad buttons (A/B with swap setting, LB/RB, LT/RT,
///    X, Y, Start, Select).
class ControllerNavigationHost extends StatefulWidget {
  const ControllerNavigationHost({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<ControllerNavigationHost> createState() =>
      _ControllerNavigationHostState();
}

class _ControllerBackIntent extends Intent {
  const _ControllerBackIntent();
}

class _ControllerShoulderLeftIntent extends Intent {
  const _ControllerShoulderLeftIntent();
}

class _ControllerShoulderRightIntent extends Intent {
  const _ControllerShoulderRightIntent();
}

class _ControllerTriggerLeftIntent extends Intent {
  const _ControllerTriggerLeftIntent();
}

class _ControllerTriggerRightIntent extends Intent {
  const _ControllerTriggerRightIntent();
}

class _ControllerSearchIntent extends Intent {
  const _ControllerSearchIntent();
}

class _ControllerEditIntent extends Intent {
  const _ControllerEditIntent();
}

class _ControllerStartIntent extends Intent {
  const _ControllerStartIntent();
}

class _ControllerNavigationHostState extends State<ControllerNavigationHost> {
  bool _recoveryScheduled = false;
  bool _visibilityScrollScheduled = false;

  @override
  void initState() {
    super.initState();
    ControllerNavigation._registeredNavigatorKey = widget.navigatorKey;
    ControllerNavigation.ensurePlatformChannelBound();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    FocusManager.instance.addListener(_handlePrimaryFocusChanged);
  }

  @override
  void didUpdateWidget(covariant ControllerNavigationHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    ControllerNavigation._registeredNavigatorKey = widget.navigatorKey;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_handlePrimaryFocusChanged);
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    super.dispose();
  }

  void _handlePrimaryFocusChanged() {
    if (!mounted || !ControllerNavigation.focusHighlightActive.value) return;
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    if (ControllerNavigation.isValidVisibleFocusNode(primary)) {
      if (!_visibilityScrollScheduled) {
        _visibilityScrollScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _visibilityScrollScheduled = false;
          if (!mounted || !ControllerNavigation.focusHighlightActive.value) {
            return;
          }
          ControllerNavigation.ensureFocusedNodeVisibleWithClearance(
            FocusManager.instance.primaryFocus,
          );
        });
      }
      return;
    }
    if (_recoveryScheduled) return;
    _recoveryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recoveryScheduled = false;
      if (!mounted || !ControllerNavigation.focusHighlightActive.value) return;
      if (!ControllerNavigation.isValidVisibleFocusNode(
        FocusManager.instance.primaryFocus,
      )) {
        ControllerNavigation.recoverFocusInActiveRoute(widget.navigatorKey);
      }
    });
  }

  bool _isEditableTextFocused() {
    final BuildContext? ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted) return false;
    final LogicalKeyboardKey key = event.logicalKey;
    if (ControllerNavigation.isControllerOrDirectionalKey(key)) {
      ControllerNavigation.activateFocusHighlight();
    }

    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;

    // If the user presses a D-pad arrow or left joystick while nothing valid
    // is focused (or focus fell onto a bare FocusScopeNode / unmounted node),
    // immediately recover focus onto the first visible control.
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final FocusNode? primary = FocusManager.instance.primaryFocus;
      if (!ControllerNavigation.isValidVisibleFocusNode(primary)) {
        return ControllerNavigation.recoverFocusInActiveRoute(
          widget.navigatorKey,
        );
      }
    }
    return false;
  }

  bool _watchSwapAB(BuildContext context) {
    try {
      return context.select<SettingsProvider, bool>(
        (SettingsProvider s) => s.swapControllerAB,
      );
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color surfaceColor = Theme.of(context).colorScheme.surface;
    ControllerNavigation.syncWindowBackgroundColor(surfaceColor);
    final bool swapAB = _watchSwapAB(context);

    final Map<ShortcutActivator, Intent> shortcuts =
        <ShortcutActivator, Intent>{
          const SingleActivator(LogicalKeyboardKey.gameButtonA): swapAB
              ? const _ControllerBackIntent()
              : const ActivateIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonB): swapAB
              ? const ActivateIntent()
              : const _ControllerBackIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonLeft1):
              const _ControllerShoulderLeftIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonRight1):
              const _ControllerShoulderRightIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonLeft2):
              const _ControllerTriggerLeftIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonRight2):
              const _ControllerTriggerRightIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonY):
              const _ControllerSearchIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonX):
              const _ControllerEditIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonStart):
              const _ControllerStartIntent(),
          const SingleActivator(LogicalKeyboardKey.gameButtonSelect):
              const ControllerLongPressIntent(),
        };

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (PointerDownEvent event) {
        if (event.kind == PointerDeviceKind.touch) {
          ControllerNavigation.deactivateFocusHighlight();
        }
      },
      child: Shortcuts(
        shortcuts: shortcuts,
        child: Actions(
          actions: <Type, Action<Intent>>{
            DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
              onInvoke: (DirectionalFocusIntent intent) {
                ControllerNavigation.activateFocusHighlight();
                final FocusNode? primary = FocusManager.instance.primaryFocus;
                if (!ControllerNavigation.isValidVisibleFocusNode(primary)) {
                  ControllerNavigation.recoverFocusInActiveRoute(
                    widget.navigatorKey,
                  );
                  return null;
                }
                if (!_isEditableTextFocused() &&
                    (intent.direction == TraversalDirection.up ||
                        intent.direction == TraversalDirection.down)) {
                  if (ControllerNavigation.handleVerticalDirectionalKey(
                    goingDown: intent.direction == TraversalDirection.down,
                  )) {
                    return null;
                  }
                }
                primary!.focusInDirection(intent.direction);
                return null;
              },
            ),
            _ControllerBackIntent: CallbackAction<_ControllerBackIntent>(
              onInvoke: (_ControllerBackIntent _) {
                if (_isEditableTextFocused()) {
                  if (ControllerNavigation._dispatchTopDown(
                    (ControllerScopeCallbacks s) => s.onBack,
                  )) {
                    return null;
                  }
                  FocusManager.instance.primaryFocus?.unfocus();
                  return null;
                }
                ControllerNavigation.dispatchBack(widget.navigatorKey);
                return null;
              },
            ),
            _ControllerShoulderLeftIntent:
                CallbackAction<_ControllerShoulderLeftIntent>(
                  onInvoke: (_ControllerShoulderLeftIntent _) {
                    if (_isEditableTextFocused()) return null;
                    ControllerNavigation.dispatchShoulderLeft();
                    return null;
                  },
                ),
            _ControllerShoulderRightIntent:
                CallbackAction<_ControllerShoulderRightIntent>(
                  onInvoke: (_ControllerShoulderRightIntent _) {
                    if (_isEditableTextFocused()) return null;
                    ControllerNavigation.dispatchShoulderRight();
                    return null;
                  },
                ),
            _ControllerTriggerLeftIntent:
                CallbackAction<_ControllerTriggerLeftIntent>(
                  onInvoke: (_ControllerTriggerLeftIntent _) {
                    if (_isEditableTextFocused()) return null;
                    ControllerNavigation.dispatchTriggerLeft();
                    return null;
                  },
                ),
            _ControllerTriggerRightIntent:
                CallbackAction<_ControllerTriggerRightIntent>(
                  onInvoke: (_ControllerTriggerRightIntent _) {
                    if (_isEditableTextFocused()) return null;
                    ControllerNavigation.dispatchTriggerRight();
                    return null;
                  },
                ),
            _ControllerSearchIntent: CallbackAction<_ControllerSearchIntent>(
              onInvoke: (_ControllerSearchIntent _) {
                if (_isEditableTextFocused()) return null;
                ControllerNavigation.dispatchSearch();
                return null;
              },
            ),
            _ControllerEditIntent: CallbackAction<_ControllerEditIntent>(
              onInvoke: (_ControllerEditIntent _) {
                if (_isEditableTextFocused()) return null;
                ControllerNavigation.dispatchEdit();
                return null;
              },
            ),
            _ControllerStartIntent: CallbackAction<_ControllerStartIntent>(
              onInvoke: (_ControllerStartIntent _) {
                if (_isEditableTextFocused()) {
                  ControllerNavigation.dispatchStartWhileTyping();
                  return null;
                }
                ControllerNavigation.dispatchStartAction();
                return null;
              },
            ),
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Manages controller / D-pad focus memory and directional crossing between
/// a split-pane screen's left (master) and right (detail) panes.
///
/// - Tracks the last focused [FocusNode] in each pane.
/// - Crossing Left from the right pane restores the last focused element in
///   the left pane (or top selectable element if none), rather than jumping by
///   vertical alignment.
/// - Crossing Right from the left pane restores the last focused element in
///   the right pane (or top selectable element if none).
/// - When an action in the left pane changes the right pane's view,
///   [onRightPaneViewChanged] clears right-pane memory, scrolls the right pane
///   to the top, and focuses its first selectable top element.
/// - [focusLastLeftOrTop] returns focus from the right pane back to the last
///   focused element in the left pane (used on controller/system Back).
class SplitPaneFocusController {
  SplitPaneFocusController({
    required this.leftPaneKey,
    required this.rightPaneKey,
    this.leftDefaultPredicate,
  });

  final GlobalKey leftPaneKey;
  final GlobalKey rightPaneKey;
  final bool Function(FocusNode node)? leftDefaultPredicate;

  FocusNode? lastLeftFocusNode;
  FocusNode? lastRightFocusNode;
  bool _attached = false;

  void attach() {
    if (_attached) return;
    _attached = true;
    FocusManager.instance.addListener(_onPrimaryFocusChanged);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    FocusManager.instance.removeListener(_onPrimaryFocusChanged);
  }

  void _onPrimaryFocusChanged() {
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    if (!ControllerNavigation.isValidVisibleFocusNode(primary)) return;
    if (ControllerNavigation.isContextDescendantOf(
      primary!.context,
      leftPaneKey.currentContext,
    )) {
      lastLeftFocusNode = primary;
    } else if (ControllerNavigation.isContextDescendantOf(
      primary.context,
      rightPaneKey.currentContext,
    )) {
      lastRightFocusNode = primary;
    }
  }

  bool get isFocusInRightPane =>
      ControllerNavigation.isFocusInsideContext(rightPaneKey.currentContext);

  bool get isFocusInLeftPane =>
      ControllerNavigation.isFocusInsideContext(leftPaneKey.currentContext);

  /// Restores the last focused element in the left pane, or focuses its top
  /// selectable element if none is remembered / valid.
  bool focusLastLeftOrTop({bool Function(FocusNode node)? fallbackPredicate}) {
    final BuildContext? leftCtx = leftPaneKey.currentContext;
    if (leftCtx == null || !leftCtx.mounted) return false;
    final FocusNode? remembered = lastLeftFocusNode;
    if (ControllerNavigation.isValidVisibleFocusNode(remembered) &&
        ControllerNavigation.isContextDescendantOf(
          remembered!.context,
          leftCtx,
        )) {
      remembered.requestFocus();
      return true;
    }
    final bool Function(FocusNode)? pred =
        fallbackPredicate ?? leftDefaultPredicate;
    if (pred != null &&
        ControllerNavigation.focusFirstInContext(leftCtx, predicate: pred)) {
      return true;
    }
    return ControllerNavigation.focusFirstInContext(leftCtx);
  }

  /// Restores the last focused element in the right pane, or focuses its top
  /// selectable element if none is remembered / valid.
  bool focusLastRightOrTop() {
    final BuildContext? rightCtx = rightPaneKey.currentContext;
    if (rightCtx == null || !rightCtx.mounted) return false;
    final FocusNode? remembered = lastRightFocusNode;
    if (ControllerNavigation.isValidVisibleFocusNode(remembered) &&
        ControllerNavigation.isContextDescendantOf(
          remembered!.context,
          rightCtx,
        )) {
      remembered.requestFocus();
      return true;
    }
    return ControllerNavigation.focusFirstInContext(rightCtx);
  }

  void _scrollFirstScrollableInContextToTop(BuildContext? rootCtx) {
    if (rootCtx == null || !rootCtx.mounted) return;
    void visit(Element el) {
      if (el is StatefulElement && el.state is ScrollableState) {
        final ScrollPosition pos = (el.state as ScrollableState).position;
        if (pos.hasPixels && pos.pixels > pos.minScrollExtent) {
          pos.jumpTo(pos.minScrollExtent);
        }
        return;
      }
      el.visitChildren(visit);
    }

    if (rootCtx is Element) {
      rootCtx.visitChildren(visit);
    }
  }

  /// Call when selecting an item on the left pane changes the right pane's
  /// view. Resets right-pane focus memory, scrolls the right pane to top, and
  /// focuses its first selectable top element (when controller mode is active
  /// or [force] is true).
  void onRightPaneViewChanged({
    ScrollController? rightScrollController,
    bool force = false,
  }) {
    lastRightFocusNode = null;
    if (!force && !ControllerNavigation.focusHighlightActive.value) return;

    void focusTopOfRightPane({int remainingRetries = 1}) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (rightScrollController != null &&
            rightScrollController.hasClients &&
            rightScrollController.offset > 0) {
          rightScrollController.jumpTo(0);
        } else {
          _scrollFirstScrollableInContextToTop(rightPaneKey.currentContext);
        }
        final bool focused = ControllerNavigation.focusFirstInContext(
          rightPaneKey.currentContext,
        );
        if (!focused && remainingRetries > 0) {
          focusTopOfRightPane(remainingRetries: remainingRetries - 1);
        }
      });
    }

    focusTopOfRightPane();
  }

  bool _isEditableText(FocusNode? node) {
    final BuildContext? ctx = node?.context;
    if (ctx == null || !ctx.mounted) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// Wraps the left pane widget to intercept Right-arrow crossing to the right
  /// pane using remembered focus instead of vertical alignment.
  Widget wrapLeftPane({required Widget child}) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey != LogicalKeyboardKey.arrowRight) {
          return KeyEventResult.ignored;
        }
        final FocusNode? primary = FocusManager.instance.primaryFocus;
        if (_isEditableText(primary)) return KeyEventResult.ignored;
        if (ControllerNavigation.hasHorizontalNeighborInPane(
          leftPaneKey.currentContext,
          primary,
          toRight: true,
        )) {
          return KeyEventResult.ignored;
        }
        if (rightPaneKey.currentContext == null) {
          return KeyEventResult.ignored;
        }
        if (focusLastRightOrTop()) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }

  /// Wraps the right pane widget to intercept Left-arrow crossing back to the
  /// left pane using remembered focus instead of vertical alignment.
  Widget wrapRightPane({required Widget child}) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey != LogicalKeyboardKey.arrowLeft) {
          return KeyEventResult.ignored;
        }
        final FocusNode? primary = FocusManager.instance.primaryFocus;
        if (_isEditableText(primary)) return KeyEventResult.ignored;
        if (ControllerNavigation.hasHorizontalNeighborInPane(
          rightPaneKey.currentContext,
          primary,
          toRight: false,
        )) {
          return KeyEventResult.ignored;
        }
        if (leftPaneKey.currentContext == null) {
          return KeyEventResult.ignored;
        }
        if (focusLastLeftOrTop()) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }
}
