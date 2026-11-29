import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:pdfrx/pdfrx.dart';

/// Image estimates include native render buffers and GPU image copies, not
/// total process memory. Visible work may temporarily exceed this budget.
int get readerImageBudgetBytes => (!kIsWeb &&
        {TargetPlatform.linux, TargetPlatform.macOS, TargetPlatform.windows}
            .contains(defaultTargetPlatform))
    ? 128 * 1024 * 1024
    : 64 * 1024 * 1024;

/// Keep off-screen previews cheap. pdfrx refines only the visible region at
/// higher zoom; enormous/scanned pages never become enormous preview bitmaps.
double readerPreviewScale(BuildContext context, PdfPage page,
        PdfViewerController controller, double estimatedScale) =>
    math.min(estimatedScale, 1536 / math.max(page.width, page.height));
