import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obtainium/components/generated_form_renderer.dart'
    show TvTextFieldFocus;
import 'package:obtainium/components/tv_slider_wrapper.dart';
import 'package:obtainium/components/ui_widgets.dart' show TvFocusRing;
import 'package:obtainium/providers/settings_provider.dart' show hapticSelection;
import 'package:obtainium/theme/app_dialog_theme.dart';
import 'package:obtainium/theme/app_form_field_styles.dart';
import 'package:obtainium/utils/category_icons.dart';

/// Curated preset colors offered for Google Material Symbols icon tinting.
const List<Color> kMaterialIconColorPresets = <Color>[
  Color(0xFFE53935), // Red
  Color(0xFFD81B60), // Pink
  Color(0xFF8E24AA), // Purple
  Color(0xFF5E35B1), // Deep Purple
  Color(0xFF3949AB), // Indigo
  Color(0xFF1E88E5), // Blue
  Color(0xFF00ACC1), // Cyan
  Color(0xFF00897B), // Teal
  Color(0xFF43A047), // Green
  Color(0xFF9E9D24), // Lime
  Color(0xFFFFB300), // Amber
  Color(0xFFFB8C00), // Orange
  Color(0xFFF4511E), // Deep Orange
  Color(0xFF6D4C41), // Brown
  Color(0xFF546E7A), // Blue Grey
  Color(0xFFFFFFFF), // White
  Color(0xFF212121), // Charcoal
];

/// Opens a full custom color dialog featuring an interactive color wheel,
/// brightness & RGB sliders, RGB numeric fields, and a Hex (`#RRGGBB`) field.
Future<Color?> showIconColorPickerDialog(
  BuildContext context, {
  Color? initialColor,
  IconData? previewIcon,
}) {
  return showDialog<Color>(
    context: context,
    builder: (BuildContext _) => _IconColorPickerDialog(
      initialColor: initialColor ?? const Color(0xFF1E88E5),
      previewIcon: previewIcon ?? Symbols.sports_esports_rounded,
    ),
  );
}

class _IconColorPickerDialog extends StatefulWidget {
  const _IconColorPickerDialog({
    required this.initialColor,
    required this.previewIcon,
  });

  final Color initialColor;
  final IconData previewIcon;

  @override
  State<_IconColorPickerDialog> createState() => _IconColorPickerDialogState();
}

class _IconColorPickerDialogState extends State<_IconColorPickerDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hexController;
  late final TextEditingController _rController;
  late final TextEditingController _gController;
  late final TextEditingController _bController;
  bool _syncingFields = false;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor.withAlpha(255));
    final Color c = _currentColor;
    _hexController = TextEditingController(text: colorToUpperHex(c));
    _rController = TextEditingController(text: '${_red(c)}');
    _gController = TextEditingController(text: '${_green(c)}');
    _bController = TextEditingController(text: '${_blue(c)}');
  }

  @override
  void dispose() {
    _hexController.dispose();
    _rController.dispose();
    _gController.dispose();
    _bController.dispose();
    super.dispose();
  }

  Color get _currentColor => _hsv.toColor().withAlpha(255);

  int _red(Color c) => (c.r * 255.0).round().clamp(0, 255);
  int _green(Color c) => (c.g * 255.0).round().clamp(0, 255);
  int _blue(Color c) => (c.b * 255.0).round().clamp(0, 255);

  void _syncTextControllers({
    bool skipHex = false,
    bool skipRgb = false,
  }) {
    _syncingFields = true;
    final Color c = _currentColor;
    if (!skipHex) {
      final String hex = colorToUpperHex(c);
      if (_hexController.text != hex) {
        _hexController.text = hex;
      }
    }
    if (!skipRgb) {
      final String r = '${_red(c)}';
      final String g = '${_green(c)}';
      final String b = '${_blue(c)}';
      if (_rController.text != r) _rController.text = r;
      if (_gController.text != g) _gController.text = g;
      if (_bController.text != b) _bController.text = b;
    }
    _syncingFields = false;
  }

  void _setHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _syncTextControllers();
    });
  }

  void _setRgb(int r, int g, int b, {bool skipRgbFields = false}) {
    final Color nextColor = Color.fromARGB(
      255,
      r.clamp(0, 255),
      g.clamp(0, 255),
      b.clamp(0, 255),
    );
    setState(() {
      _hsv = HSVColor.fromColor(nextColor);
      _syncTextControllers(skipRgb: skipRgbFields);
    });
  }

  void _onHexChanged(String raw) {
    if (_syncingFields) return;
    final Color? parsed = parseIconHexColor(raw);
    if (parsed == null) return;
    setState(() {
      _hsv = HSVColor.fromColor(parsed);
      _syncTextControllers(skipHex: true);
    });
  }

  void _onRgbFieldChanged() {
    if (_syncingFields) return;
    final int? r = int.tryParse(_rController.text.trim());
    final int? g = int.tryParse(_gController.text.trim());
    final int? b = int.tryParse(_bController.text.trim());
    if (r == null || g == null || b == null) return;
    _setRgb(r, g, b, skipRgbFields: true);
  }

  Widget _buildSliderRow({
    required String label,
    required double value,
    required double max,
    required Color activeColor,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 24,
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: TVSliderWrapper(
            value: value.clamp(0, max),
            min: 0,
            max: max,
            divisions: max > 1 ? max.round() : 20,
            onChanged: onChanged,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: activeColor,
                thumbColor: activeColor,
                trackHeight: 4,
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: Slider(
                value: value.clamp(0, max),
                min: 0,
                max: max,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRgbTextField({
    required Key fieldKey,
    required String label,
    required TextEditingController controller,
  }) {
    return Expanded(
      child: TvTextFieldFocus(
        borderRadius: 12,
        child: TextField(
          key: fieldKey,
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          decoration: appPageOutlinedInputDecoration(
            context,
            labelText: label,
            isDense: true,
          ),
          onChanged: (_) => _onRgbFieldChanged(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color color = _currentColor;
    final int r = _red(color);
    final int g = _green(color);
    final int b = _blue(color);

    return AlertDialog(
      title: Text(tr('customIconColor')),
      contentPadding: appDialogContentPadding,
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Live preview row
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.outlineVariant,
                        width: 1,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: CategorySymbolIcon(
                        icon: widget.previewIcon,
                        size: 26,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TvTextFieldFocus(
                      borderRadius: 12,
                      child: TextField(
                        key: const ValueKey<String>('icon_color_hex_field'),
                        controller: _hexController,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[#0-9a-fA-F]'),
                          ),
                          LengthLimitingTextInputFormatter(7),
                        ],
                        decoration: appPageOutlinedInputDecoration(
                          context,
                          labelText: tr('hexColor'),
                          hintText: '#FF5722',
                          isDense: true,
                        ),
                        onChanged: _onHexChanged,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Interactive Hue / Saturation Color Wheel
              Center(
                child: _ColorWheel(
                  key: const ValueKey<String>('icon_color_wheel'),
                  hue: _hsv.hue,
                  saturation: _hsv.saturation,
                  value: _hsv.value,
                  size: 184,
                  onChanged: (double hue, double saturation) {
                    _setHsv(
                      _hsv.withHue(hue).withSaturation(saturation),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              // Brightness (Value) + RGB sliders
              _buildSliderRow(
                label: 'V',
                value: _hsv.value,
                max: 1.0,
                activeColor: HSVColor.fromAHSV(
                  1,
                  _hsv.hue,
                  _hsv.saturation,
                  1,
                ).toColor(),
                onChanged: (double v) => _setHsv(_hsv.withValue(v)),
              ),
              _buildSliderRow(
                label: 'R',
                value: r.toDouble(),
                max: 255,
                activeColor: const Color(0xFFE53935),
                onChanged: (double v) => _setRgb(v.round(), g, b),
              ),
              _buildSliderRow(
                label: 'G',
                value: g.toDouble(),
                max: 255,
                activeColor: const Color(0xFF43A047),
                onChanged: (double v) => _setRgb(r, v.round(), b),
              ),
              _buildSliderRow(
                label: 'B',
                value: b.toDouble(),
                max: 255,
                activeColor: const Color(0xFF1E88E5),
                onChanged: (double v) => _setRgb(r, g, v.round()),
              ),
              const SizedBox(height: 10),
              // R / G / B text fields
              Row(
                children: [
                  _buildRgbTextField(
                    fieldKey: const ValueKey<String>('icon_color_r_field'),
                    label: 'R',
                    controller: _rController,
                  ),
                  const SizedBox(width: 8),
                  _buildRgbTextField(
                    fieldKey: const ValueKey<String>('icon_color_g_field'),
                    label: 'G',
                    controller: _gController,
                  ),
                  const SizedBox(width: 8),
                  _buildRgbTextField(
                    fieldKey: const ValueKey<String>('icon_color_b_field'),
                    label: 'B',
                    controller: _bController,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TvFocusRing(
          borderRadius: BorderRadius.circular(20),
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('cancel')),
          ),
        ),
        TvFocusRing(
          borderRadius: BorderRadius.circular(20),
          child: FilledButton(
            key: const ValueKey<String>('icon_color_apply_button'),
            onPressed: () {
              hapticSelection();
              Navigator.of(context).pop(_currentColor);
            },
            child: Text(tr('ok')),
          ),
        ),
      ],
    );
  }
}

class _ColorWheel extends StatelessWidget {
  const _ColorWheel({
    super.key,
    required this.hue,
    required this.saturation,
    required this.value,
    required this.size,
    required this.onChanged,
  });

  final double hue;
  final double saturation;
  final double value;
  final double size;
  final void Function(double hue, double saturation) onChanged;

  void _handleLocalOffset(Offset localPosition) {
    final double radius = size / 2;
    final Offset delta = localPosition - Offset(radius, radius);
    final double distance = delta.distance.clamp(0.0, radius);
    final double sat = (distance / radius).clamp(0.0, 1.0);
    double angleDeg = math.atan2(delta.dy, delta.dx) * 180.0 / math.pi;
    if (angleDeg < 0) angleDeg += 360.0;
    onChanged(angleDeg % 360.0, sat);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanDown: (DragDownDetails d) => _handleLocalOffset(d.localPosition),
      onPanUpdate: (DragUpdateDetails d) => _handleLocalOffset(d.localPosition),
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _ColorWheelPainter(
            hue: hue,
            saturation: saturation,
            value: value,
          ),
        ),
      ),
    );
  }
}

class _ColorWheelPainter extends CustomPainter {
  const _ColorWheelPainter({
    required this.hue,
    required this.saturation,
    required this.value,
  });

  final double hue;
  final double saturation;
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    // Hue sweep gradient
    final Paint huePaint = Paint()
      ..shader = const SweepGradient(
        colors: <Color>[
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ],
      ).createShader(rect);
    canvas.drawCircle(center, radius, huePaint);

    // Saturation radial white-to-transparent fade
    final Paint satPaint = Paint()
      ..shader = const RadialGradient(
        colors: <Color>[Color(0xFFFFFFFF), Color(0x00FFFFFF)],
      ).createShader(rect);
    canvas.drawCircle(center, radius, satPaint);

    // Brightness overlay
    if (value < 1.0) {
      final Paint dimPaint = Paint()
        ..color = Color.fromARGB(((1.0 - value) * 255).round(), 0, 0, 0);
      canvas.drawCircle(center, radius, dimPaint);
    }

    // Outer subtle border
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x33000000),
    );

    // Selection thumb
    final double rad = hue * math.pi / 180.0;
    final Offset thumbCenter = Offset(
      center.dx + math.cos(rad) * saturation * radius,
      center.dy + math.sin(rad) * saturation * radius,
    );
    final Color thumbColor = HSVColor.fromAHSV(
      1,
      hue,
      saturation,
      value,
    ).toColor();
    canvas.drawCircle(
      thumbCenter,
      10,
      Paint()..color = thumbColor,
    );
    canvas.drawCircle(
      thumbCenter,
      10,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = const Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      thumbCenter,
      11.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x66000000),
    );
  }

  @override
  bool shouldRepaint(covariant _ColorWheelPainter oldDelegate) {
    return oldDelegate.hue != hue ||
        oldDelegate.saturation != saturation ||
        oldDelegate.value != value;
  }
}
