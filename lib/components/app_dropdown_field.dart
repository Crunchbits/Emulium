import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/theme/app_form_field_styles.dart';
import 'package:obtainium/utils/controller_navigation.dart';
import 'package:provider/provider.dart';

double appDropdownMenuWidth(
  BuildContext context,
  Iterable<String> labels, {
  TextStyle? style,
  double horizontalPadding = 96,
  double minWidth = 120,
  double maxWidthInset = 48,
}) {
  final TextStyle? effectiveStyle =
      style ?? Theme.of(context).textTheme.bodyLarge;
  double maxTextWidth = 0;
  for (final String label in labels) {
    final textPainter = TextPainter(
      text: TextSpan(text: label, style: effectiveStyle),
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    if (textPainter.width > maxTextWidth) {
      maxTextWidth = textPainter.width;
    }
  }
  final double availableWidth = math.max(
    0.0,
    MediaQuery.sizeOf(context).width - maxWidthInset,
  );
  final double effectiveMinWidth = math.min(minWidth, availableWidth);
  return (maxTextWidth + horizontalPadding).clamp(
    effectiveMinWidth,
    availableWidth,
  );
}

/// Renders a high-contrast primary focus border and tint on the currently
/// highlighted item inside an open [DropdownButton] popup menu when using
/// controller/D-pad navigation.
class _DropdownPopupItemFocusHighlight extends StatelessWidget {
  const _DropdownPopupItemFocusHighlight({required this.child});

  final Widget child;

  bool _isTV(BuildContext context) {
    try {
      return context.read<SettingsProvider>().isTV;
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final FocusNode? focusNode = Focus.maybeOf(context);
    if (focusNode == null) return child;
    final bool isTV = _isTV(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: ControllerNavigation.focusHighlightActive,
      builder: (BuildContext context, bool controllerActive, _) {
        return ListenableBuilder(
          listenable: focusNode,
          builder: (BuildContext context, _) {
            final bool showFocus =
                (isTV || controllerActive) && focusNode.hasFocus;
            if (!showFocus) return child;
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.16),
                border: Border.all(color: scheme.primary, width: 2.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: child,
            );
          },
        );
      },
    );
  }
}

Widget appDropdownField<T>({
  Key? key,
  required BuildContext context,
  required T? value,
  required List<DropdownMenuItem<T>> items,
  required void Function(T? value) onChanged,
  String? labelText,
  bool enabled = true,
  double borderRadius = 12,
  double? menuWidth,
  bool isDense = true,
  bool updateInternalValueOnChange = true,
  InputDecoration? decoration,
}) {
  final ThemeData theme = Theme.of(context);
  final ColorScheme scheme = theme.colorScheme;
  final TextStyle? dropdownTextStyle = theme.textTheme.bodyLarge?.copyWith(
    color: scheme.onSurface,
  );
  final InputDecoration fieldDecoration =
      decoration ??
      appPageDropdownInputDecoration(
        context,
        labelText: labelText,
        borderRadius: borderRadius,
      );

  final List<DropdownMenuItem<T>> enhancedItems = items
      .map(
        (DropdownMenuItem<T> item) => DropdownMenuItem<T>(
          key: item.key,
          value: item.value,
          onTap: item.onTap,
          enabled: item.enabled,
          alignment: item.alignment,
          child: _DropdownPopupItemFocusHighlight(child: item.child),
        ),
      )
      .toList(growable: false);

  return FormField<T>(
    key: key,
    initialValue: value,
    builder: (FormFieldState<T> fieldState) {
      return TvFocusRing(
        borderRadius: BorderRadius.circular(borderRadius),
        child: ButtonTheme(
          alignedDropdown: true,
          child: InputDecorator(
            decoration: fieldDecoration.copyWith(
              errorText: fieldState.errorText,
            ),
            isEmpty: fieldState.value == null,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: fieldState.value,
                isExpanded: true,
                isDense: isDense,
                // Allow wrapped multi-line labels (narrow screens / large text
                // scales) to grow beyond kMinInteractiveDimension without clipping.
                itemHeight: null,
                menuWidth: menuWidth,
                dropdownColor: scheme.surfaceContainerHigh,
                focusColor: scheme.primary.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(borderRadius),
                style: dropdownTextStyle,
                iconEnabledColor: scheme.onSurfaceVariant,
                iconDisabledColor: scheme.onSurface.withValues(alpha: 0.38),
                items: enhancedItems,
                selectedItemBuilder: (BuildContext ctx) =>
                    items.map((DropdownMenuItem<T> item) => item.child).toList(),
                onChanged: enabled
                    ? (T? newValue) {
                        if (updateInternalValueOnChange) {
                          fieldState.didChange(newValue);
                        }
                        onChanged(newValue);
                      }
                    : null,
              ),
            ),
          ),
        ),
      );
    },
  );
}
