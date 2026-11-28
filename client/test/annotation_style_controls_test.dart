import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfsync/ui/annotation_style_controls.dart';
import 'package:pdfsync/ui/app_theme.dart';

void main() {
  for (final compact in [true, false]) {
    testWidgets('presets, custom slot and thickness; compact=$compact',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          compact ? const Size(390, 844) : const Size(1280, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Color color = annotationPalette.values.first;
      Color? custom;
      double width = .003;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(compact ? Brightness.light : Brightness.dark),
        home: Scaffold(
            body: StatefulBuilder(
          builder: (context, update) => AnnotationStyleControls(
            color: color,
            customColor: custom,
            width: width,
            showWidth: true,
            compact: compact,
            onColorChanged: (v) => update(() => color = v),
            onCustomColorChanged: (v) => update(() {
              custom = v;
              color = v;
            }),
            onWidthChanged: (v) => update(() => width = v),
          ),
        )),
      ));
      expect(annotationPalette.keys, ['Yellow', 'Blue', 'Green', 'Red']);
      if (compact) {
        await tester.tap(find.byTooltip('Annotation colour'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Blue'));
      } else {
        await tester.tap(find.byTooltip('Blue'));
      }
      await tester.pumpAndSettle();
      expect(color, annotationPalette['Blue']);
      await tester.tap(find.byTooltip('Pen thickness'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Broad'));
      await tester.pumpAndSettle();
      expect(width, .009);

      Future<void> openCustom() async {
        if (compact) {
          await tester.tap(find.byTooltip('Annotation colour'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Custom colour…'));
        } else {
          await tester.tap(find.byTooltip('Custom colour'));
        }
        await tester.pumpAndSettle();
      }

      await openCustom();
      await tester.enterText(find.byType(TextField), '123');
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Use colour'))
              .onPressed,
          isNull);
      await tester.enterText(find.byType(TextField), '#8A2BE2');
      await tester.pump();
      await tester.tap(find.text('Use colour'));
      await tester.pumpAndSettle();
      expect(custom, const Color(0xFF8A2BE2));
      expect(color, custom);
      await openCustom();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '8A2BE2');
      await tester.enterText(find.byType(TextField), '102030');
      await tester.tap(find.text('Use colour'));
      await tester.pumpAndSettle();
      expect(custom, const Color(0xFF102030));
      await openCustom();
      await tester.enterText(find.byType(TextField), 'FFFFFF');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(custom, const Color(0xFF102030));
      expect(tester.takeException(), isNull);
    });
  }
}
