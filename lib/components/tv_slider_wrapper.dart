import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/utils/controller_navigation.dart';
import 'package:provider/provider.dart';

/// Wraps any [Slider] so D-pad / controller / keyboard navigation uses a
/// two-step interaction everywhere (phones, handhelds, tablets, and TV):
///
/// 1. **Highlighted (navigation mode):** Focusing the slider renders a focus
///    ring, while D-pad / joystick directions traverse normally without
///    modifying the slider value.
/// 2. **Adjusting (edit mode):** Pressing Confirm (`A`, or `B` when A/B are
///    swapped, or Enter/Space/Select key on TV remotes) enters adjustment mode.
///    Left/Right adjust the value while Up/Down stay locked to the slider.
///    Pressing Confirm again, controller Back, or Android Back exits adjustment
///    mode without leaving the current page.
///
/// Touch and pointer drags on the wrapped [Slider] continue to work directly.
class TVSliderWrapper extends StatefulWidget {
  const TVSliderWrapper({
    super.key,
    required this.child,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.enabled = true,
  });

  final Widget child;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final bool enabled;

  @override
  State<TVSliderWrapper> createState() => _TVSliderWrapperState();
}

class _TVSliderWrapperState extends State<TVSliderWrapper> {
  late final FocusNode _focusNode;
  late final ControllerScopeCallbacks _backScope;
  bool _isAdjusting = false;
  bool _dirtyWhileAdjusting = false;
  double? _lastAdjustedValue;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _focusNode.addListener(_handleFocusChange);
    _backScope = ControllerScopeCallbacks(
      onBack: () {
        if (!_isAdjusting) return false;
        _exitAdjusting();
        return true;
      },
    );
  }

  @override
  void didUpdateWidget(covariant TVSliderWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _isAdjusting) {
      _exitAdjusting(commit: false);
    }
  }

  @override
  void dispose() {
    if (_isAdjusting) {
      ControllerNavigation.popScope(_backScope);
    }
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!_focusNode.hasFocus && _isAdjusting) {
      _exitAdjusting();
    }
  }

  void _enterAdjusting() {
    if (!widget.enabled || _isAdjusting) return;
    hapticSelection();
    _dirtyWhileAdjusting = false;
    _lastAdjustedValue = widget.value;
    ControllerNavigation.pushScope(_backScope);
    setState(() => _isAdjusting = true);
  }

  void _exitAdjusting({bool commit = true}) {
    if (!_isAdjusting) return;
    ControllerNavigation.popScope(_backScope);
    final bool shouldCommit = commit && _dirtyWhileAdjusting;
    final double commitValue = (_lastAdjustedValue ?? widget.value).clamp(
      widget.min,
      widget.max,
    );
    _dirtyWhileAdjusting = false;
    _lastAdjustedValue = null;
    if (mounted) {
      setState(() => _isAdjusting = false);
    } else {
      _isAdjusting = false;
    }
    if (shouldCommit) {
      widget.onChangeEnd?.call(commitValue);
    }
  }

  void _toggleAdjusting() {
    if (!widget.enabled) return;
    if (_isAdjusting) {
      hapticSelection();
      _exitAdjusting();
    } else {
      _enterAdjusting();
    }
  }

  void _adjustValue(double delta) {
    if (!widget.enabled) return;
    final int divs = widget.divisions ?? 20;
    final double step = (widget.max - widget.min) / (divs > 0 ? divs : 20);
    final double current = _lastAdjustedValue ?? widget.value;
    final double newValue = (current + delta * step).clamp(
      widget.min,
      widget.max,
    );
    _lastAdjustedValue = newValue;
    _dirtyWhileAdjusting = true;
    widget.onChanged(newValue);
  }

  bool _readIsTV(BuildContext context) {
    try {
      return context.read<SettingsProvider>().isTV;
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isTV = _readIsTV(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_isAdjusting,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && _isAdjusting) {
          _exitAdjusting();
        }
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (ActivateIntent _) {
              _toggleAdjusting();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (ButtonActivateIntent _) {
              _toggleAdjusting();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _focusNode,
          canRequestFocus: widget.enabled,
          skipTraversal: !widget.enabled,
          onKeyEvent: (FocusNode node, KeyEvent event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            final LogicalKeyboardKey key = event.logicalKey;
            if (!_isAdjusting) {
              if (event is KeyDownEvent &&
                  (key == LogicalKeyboardKey.select ||
                      key == LogicalKeyboardKey.enter ||
                      key == LogicalKeyboardKey.numpadEnter ||
                      key == LogicalKeyboardKey.space)) {
                _enterAdjusting();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            }

            // Adjusting mode active:
            if (key == LogicalKeyboardKey.arrowLeft) {
              _adjustValue(-1.0);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.arrowRight) {
              _adjustValue(1.0);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.arrowUp ||
                key == LogicalKeyboardKey.arrowDown) {
              // Keep focus locked on the slider while adjusting.
              return KeyEventResult.handled;
            }
            if (event is KeyDownEvent &&
                (key == LogicalKeyboardKey.select ||
                    key == LogicalKeyboardKey.enter ||
                    key == LogicalKeyboardKey.numpadEnter ||
                    key == LogicalKeyboardKey.space ||
                    key == LogicalKeyboardKey.escape ||
                    key == LogicalKeyboardKey.goBack)) {
              hapticSelection();
              _exitAdjusting();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: ValueListenableBuilder<bool>(
            valueListenable: ControllerNavigation.focusHighlightActive,
            builder: (BuildContext context, bool highlightActive, _) {
              return ListenableBuilder(
                listenable: _focusNode,
                builder: (BuildContext context, _) {
                  final bool showRing =
                      _focusNode.hasFocus && (isTV || highlightActive);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: showRing || _isAdjusting
                        ? const EdgeInsets.symmetric(vertical: 2, horizontal: 6)
                        : EdgeInsets.zero,
                    decoration: _isAdjusting
                        ? BoxDecoration(
                            border: Border.all(
                              color: scheme.primary,
                              width: 2.5,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            color: scheme.primary.withValues(alpha: 0.14),
                          )
                        : showRing
                        ? BoxDecoration(
                            border: Border.all(
                              color: scheme.primary,
                              width: 2,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            color: scheme.primary.withValues(alpha: 0.08),
                          )
                        : null,
                    child: Row(
                      children: [
                        if (_isAdjusting)
                          Icon(
                            Icons.chevron_left_rounded,
                            size: 18,
                            color: scheme.primary,
                          ),
                        Expanded(
                          child: ExcludeFocus(
                            excluding: true,
                            child: widget.child,
                          ),
                        ),
                        if (_isAdjusting)
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: scheme.primary,
                          ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
