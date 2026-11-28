import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Annotation colours are independent of the app's theme colours.
const annotationPalette = <String, Color>{
  'Yellow': Color(0xFFFAB005),
  'Blue': Color(0xFF1971C2),
  'Green': Color(0xFF2F9E44),
  'Red': Color(0xFFE03131),
};
const penWidths = <String, double>{
  'Fine': .0015,
  'Medium': .003,
  'Thick': .006,
  'Broad': .009,
};

class AnnotationStyleControls extends StatelessWidget {
  const AnnotationStyleControls({
    super.key,
    required this.color,
    required this.customColor,
    required this.onColorChanged,
    required this.onCustomColorChanged,
    required this.width,
    required this.onWidthChanged,
    required this.showWidth,
    required this.compact,
  });
  final Color color;
  final Color? customColor;
  final ValueChanged<Color> onColorChanged;
  final ValueChanged<Color> onCustomColorChanged;
  final double width;
  final ValueChanged<double> onWidthChanged;
  final bool showWidth;
  final bool compact;

  Future<void> _custom(BuildContext context) async {
    final selected =
        await showCustomAnnotationColor(context, customColor ?? color);
    if (context.mounted && selected != null) onCustomColorChanged(selected);
  }

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (showWidth)
          PopupMenuButton<double>(
            tooltip: 'Pen thickness',
            initialValue: width,
            onSelected: onWidthChanged,
            icon: const Icon(Icons.line_weight),
            itemBuilder: (_) => [
              for (final entry in penWidths.entries)
                PopupMenuItem(
                  value: entry.value,
                  child: Row(children: [
                    SizedBox(width: 80, child: Text(entry.key)),
                    Container(
                        width: 52,
                        height: entry.value * 1000,
                        color: Theme.of(context).colorScheme.onSurface),
                  ]),
                ),
            ],
          ),
        if (compact)
          PopupMenuButton<Object>(
            tooltip: 'Annotation colour',
            onSelected: (value) {
              if (value is Color) {
                onColorChanged(value);
              } else {
                _custom(context);
              }
            },
            itemBuilder: (_) => [
              for (final entry in annotationPalette.entries)
                PopupMenuItem(
                    value: entry.value,
                    child: Row(children: [
                      AnnotationSwatch(
                          color: entry.value, selected: color == entry.value),
                      const SizedBox(width: 12),
                      Text(entry.key),
                    ])),
              PopupMenuItem(
                  value: 'custom',
                  child: Row(children: [
                    if (customColor != null)
                      AnnotationSwatch(
                          color: customColor!, selected: color == customColor)
                    else
                      const Icon(Icons.add),
                    const SizedBox(width: 12),
                    const Text('Custom colour…'),
                  ])),
            ],
            child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                    child: AnnotationSwatch(color: color, selected: true))),
          )
        else ...[
          for (final entry in annotationPalette.entries)
            IconButton(
              tooltip: entry.key,
              isSelected: color == entry.value,
              onPressed: () => onColorChanged(entry.value),
              icon: AnnotationSwatch(
                  color: entry.value, selected: color == entry.value),
            ),
          IconButton(
            tooltip: 'Custom colour',
            isSelected: customColor != null && color == customColor,
            onPressed: () => _custom(context),
            icon: customColor == null
                ? const Icon(Icons.add)
                : AnnotationSwatch(
                    color: customColor!, selected: color == customColor),
          ),
        ],
      ]);
}

class AnnotationSwatch extends StatelessWidget {
  const AnnotationSwatch(
      {super.key, required this.color, this.selected = false});
  final Color color;
  final bool selected;
  @override
  Widget build(BuildContext context) => Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
            color: color,
            border: Border.all(
                width: selected ? 3 : 1,
                color: Theme.of(context).colorScheme.primary)),
        child: selected
            ? Icon(Icons.check,
                size: 18,
                color: color.computeLuminance() > .45
                    ? Colors.black
                    : Colors.white)
            : null,
      );
}

Future<Color?> showCustomAnnotationColor(BuildContext context, Color initial) =>
    showDialog<Color>(
        context: context, builder: (_) => _CustomColorDialog(initial: initial));

class _CustomColorDialog extends StatefulWidget {
  const _CustomColorDialog({required this.initial});
  final Color initial;
  @override
  State<_CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<_CustomColorDialog> {
  late Color _color = widget.initial;
  late final _hex = TextEditingController(text: _hexValue(_color));
  bool _valid = true;
  static String _hexValue(Color color) => (color.toARGB32() & 0xFFFFFF)
      .toRadixString(16)
      .padLeft(6, '0')
      .toUpperCase();
  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _channel(int shift, double value) => setState(() {
        final rgb = _color.toARGB32();
        _color = Color((rgb & ~(255 << shift)) | (value.round() << shift));
        _hex.text = _hexValue(_color);
        _valid = true;
      });
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Custom colour'),
        scrollable: true,
        content: SizedBox(
            width: 280,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(height: 48, color: _color),
              const SizedBox(height: 16),
              TextField(
                controller: _hex,
                decoration: InputDecoration(
                    labelText: 'Hex colour',
                    prefixText: '#',
                    errorText: _valid ? null : 'Enter six hex digits.'),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
                  LengthLimitingTextInputFormatter(6)
                ],
                onChanged: (text) => setState(() {
                  _valid = text.length == 6;
                  if (_valid) {
                    _color = Color(0xFF000000 | int.parse(text, radix: 16));
                  }
                }),
              ),
              const SizedBox(height: 8),
              for (final entry
                  in const {'Red': 16, 'Green': 8, 'Blue': 0}.entries)
                Row(children: [
                  SizedBox(width: 48, child: Text(entry.key)),
                  Expanded(
                      child: Slider(
                    semanticFormatterCallback: (v) =>
                        '${entry.key} ${v.round()}',
                    value:
                        ((_color.toARGB32() >> entry.value) & 255).toDouble(),
                    min: 0,
                    max: 255,
                    divisions: 255,
                    onChanged: (v) => _channel(entry.value, v),
                  )),
                ]),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _valid ? () => Navigator.pop(context, _color) : null,
              child: const Text('Use colour')),
        ],
      );
}
