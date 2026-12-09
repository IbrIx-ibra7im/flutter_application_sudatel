import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// أوضاع فلاتر تحسين المستندات الممسوحة ضوئياً
enum ScanFilterMode {
  original('الأصل', Icons.image_outlined),
  autoEnhance('تحسين تلقائي', Icons.auto_fix_high_rounded),
  magicColor('ألوان سحرية', Icons.color_lens_rounded),
  grayscale('تدرج رمادي', Icons.gradient_rounded),
  blackAndWhite('أبيض وأسود', Icons.contrast_rounded);

  final String label;
  final IconData icon;
  const ScanFilterMode(this.label, this.icon);
}

/// نمط طمس البيانات الحساسة (PII Redaction)
enum RedactionStyle {
  mosaic('فسيفساء (Mosaic)'),
  blackout('إخفاء أسود');

  final String label;
  const RedactionStyle(this.label);
}

/// ضربة قلم أو توقيع إلكتروني بإحداثيات معيارية (0.0 .. 1.0)
class InkStroke {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;

  const InkStroke({
    required this.points,
    this.color = const Color(0xFF0F172A),
    this.strokeWidth = 3.5,
  });

  InkStroke copyWith({
    List<Offset>? points,
    Color? color,
    double? strokeWidth,
  }) {
    return InkStroke(
      points: points ?? this.points,
      color: color ?? this.color,
      strokeWidth: strokeWidth ?? this.strokeWidth,
    );
  }
}

/// مستطيل طمس البيانات الحساسة بإحداثيات معيارية (0.0 .. 1.0)
class RedactionBox {
  final Rect normalizedRect;
  final RedactionStyle style;

  const RedactionBox({
    required this.normalizedRect,
    this.style = RedactionStyle.mosaic,
  });
}

/// مسودة صفحة داخل محرر المستندات متعدد الصفحات
class DocumentPageDraft {
  final String id;
  final Uint8List sourceBytes;
  final ScanFilterMode filter;
  final int quarterTurns;
  final List<InkStroke> strokes;
  final List<RedactionBox> redactions;

  const DocumentPageDraft({
    required this.id,
    required this.sourceBytes,
    this.filter = ScanFilterMode.autoEnhance,
    this.quarterTurns = 0,
    this.strokes = const [],
    this.redactions = const [],
  });

  DocumentPageDraft copyWith({
    Uint8List? sourceBytes,
    ScanFilterMode? filter,
    int? quarterTurns,
    List<InkStroke>? strokes,
    List<RedactionBox>? redactions,
  }) {
    return DocumentPageDraft(
      id: id,
      sourceBytes: sourceBytes ?? this.sourceBytes,
      filter: filter ?? this.filter,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      strokes: strokes ?? this.strokes,
      redactions: redactions ?? this.redactions,
    );
  }
}

/// خدمة معالجة الصور، فلاتر المسح الضوئي، دمج بطاقة الهوية، التوقيع، الطمس، وتوليد PDF
class DocumentScannerService {
  /// إرجاع مصفوفة ColorFilter للفلتر المحدد للمعاينة الفورية والرسم النهائي
  static List<double>? getColorFilterMatrix(ScanFilterMode mode) {
    switch (mode) {
      case ScanFilterMode.original:
        return null;
      case ScanFilterMode.autoEnhance:
        // زيادة التباين (+20%) وسطوع خفيف لإزالة الظلال وتوضيح النصوص
        return const <double>[
          1.22, 0, 0, 0, -18,
          0, 1.22, 0, 0, -18,
          0, 0, 1.22, 0, -18,
          0, 0, 0, 1, 0,
        ];
      case ScanFilterMode.magicColor:
        // تباين عالٍ وتشبع للألوان لإبراز الأختام والنصوص الملونة
        return const <double>[
          1.42, -0.10, -0.10, 0, -16,
          -0.10, 1.42, -0.10, 0, -16,
          -0.10, -0.10, 1.42, 0, -16,
          0, 0, 0, 1, 0,
        ];
      case ScanFilterMode.grayscale:
        // تحويل قياسي إلى تدرج رمادي مع تباين مريح للقراءة
        return const <double>[
          0.33, 0.59, 0.11, 0, -5,
          0.33, 0.59, 0.11, 0, -5,
          0.33, 0.59, 0.11, 0, -5,
          0, 0, 0, 1, 0,
        ];
      case ScanFilterMode.blackAndWhite:
        // تباين حاد لتحويل المستند إلى أبيض وأسود شبه ثنائي
        return const <double>[
          0.95, 1.65, 0.35, 0, -210,
          0.95, 1.65, 0.35, 0, -210,
          0.95, 1.65, 0.35, 0, -210,
          0, 0, 0, 1, 0,
        ];
    }
  }

  /// إنشاء صفحة توقيع بيضاء فارغة بمقاس مناسب لتوقيع المستندات أو الملاحظات
  static Future<Uint8List> createBlankSignatureCanvas({
    int width = 1200,
    int height = 1600,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = Colors.white,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return byteData!.buffer.asUint8List();
  }

  /// فك تشفير بايتات الصورة إلى ui.Image
  static Future<ui.Image> decodeImage(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// دمج صورتي الوجه الأمامي والوجه الخلفي لبطاقة الهوية في مستند رسمي واحد
  static Future<Uint8List> combineIdCardImages(
    Uint8List frontBytes,
    Uint8List backBytes,
  ) async {
    final frontImg = await decodeImage(frontBytes);
    final backImg = await decodeImage(backBytes);

    try {
      const double canvasWidth = 1240;
      const double padding = 64;
      const double gap = 48;
      final double maxCardWidth = canvasWidth - (padding * 2);

      final double frontScale = maxCardWidth / frontImg.width;
      final double frontHeight = frontImg.height * frontScale;

      final double backScale = maxCardWidth / backImg.width;
      final double backHeight = backImg.height * backScale;

      const double labelHeight = 38;
      final double canvasHeight =
          padding + labelHeight + frontHeight + gap + labelHeight + backHeight + padding;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, canvasWidth, canvasHeight),
      );

      // خلفية بيضاء رسمية
      canvas.drawRect(
        Rect.fromLTWH(0, 0, canvasWidth, canvasHeight),
        Paint()..color = Colors.white,
      );

      final borderPaint = Paint()
        ..color = const Color(0xFFCBD5E1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;

      // رسم التسمية والوجه الأمامي
      _drawArabicLabel(canvas, 'الوجه الأمامي للبطاقة', padding, padding, maxCardWidth);
      final frontDst = Rect.fromLTWH(
        padding,
        padding + labelHeight,
        maxCardWidth,
        frontHeight,
      );
      canvas.drawImageRect(
        frontImg,
        Rect.fromLTWH(0, 0, frontImg.width.toDouble(), frontImg.height.toDouble()),
        frontDst,
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.drawRect(frontDst, borderPaint);

      // رسم التسمية والوجه الخلفي
      final double backLabelTop = padding + labelHeight + frontHeight + gap;
      _drawArabicLabel(canvas, 'الوجه الخلفي للبطاقة', padding, backLabelTop, maxCardWidth);
      final backDst = Rect.fromLTWH(
        padding,
        backLabelTop + labelHeight,
        maxCardWidth,
        backHeight,
      );
      canvas.drawImageRect(
        backImg,
        Rect.fromLTWH(0, 0, backImg.width.toDouble(), backImg.height.toDouble()),
        backDst,
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.drawRect(backDst, borderPaint);

      final picture = recorder.endRecording();
      final combined = await picture.toImage(
        canvasWidth.round(),
        canvasHeight.round(),
      );
      final byteData = await combined.toByteData(format: ui.ImageByteFormat.png);
      combined.dispose();
      return byteData!.buffer.asUint8List();
    } finally {
      frontImg.dispose();
      backImg.dispose();
    }
  }

  static void _drawArabicLabel(
    Canvas canvas,
    String text,
    double left,
    double top,
    double width,
  ) {
    final paragraphStyle = ui.ParagraphStyle(
      textAlign: TextAlign.right,
      textDirection: TextDirection.rtl,
      fontSize: 24,
      fontWeight: FontWeight.bold,
    );
    final builder = ui.ParagraphBuilder(paragraphStyle)
      ..pushStyle(ui.TextStyle(color: const Color(0xFF334155)))
      ..addText(text);
    final paragraph = builder.build()
      ..layout(ui.ParagraphConstraints(width: width));
    canvas.drawParagraph(paragraph, Offset(left, top));
    paragraph.dispose();
  }

  /// معالجة صفحة واحدة بتطبيق التدوير + الفلتر + طمس البيانات + التوقيع والكتابة
  static Future<Uint8List> renderProcessedImage({
    required Uint8List sourceBytes,
    ScanFilterMode filter = ScanFilterMode.original,
    int quarterTurns = 0,
    List<InkStroke> strokes = const [],
    List<RedactionBox> redactions = const [],
    int maxDimension = 1800,
  }) async {
    final normalizedTurns = ((quarterTurns % 4) + 4) % 4;

    // إذا لم يكن هناك أي تعديلات وكان الحجم مناسباً، نعيد البايتات كما هي
    if (filter == ScanFilterMode.original &&
        normalizedTurns == 0 &&
        strokes.isEmpty &&
        redactions.isEmpty) {
      return sourceBytes;
    }

    final srcImage = await decodeImage(sourceBytes);
    try {
      final bool swapDimensions = normalizedTurns.isOdd;
      final double rawW =
          (swapDimensions ? srcImage.height : srcImage.width).toDouble();
      final double rawH =
          (swapDimensions ? srcImage.width : srcImage.height).toDouble();

      final double scale = math.min(
        1.0,
        maxDimension / math.max(rawW, rawH),
      );
      final int outW = math.max(1, (rawW * scale).round());
      final int outH = math.max(1, (rawH * scale).round());

      // 1. رسم الصورة الأساسية مع الفلتر والتدوير للحصول على صورة مرجعية بحجم الإخراج
      final baseRecorder = ui.PictureRecorder();
      final baseCanvas = Canvas(
        baseRecorder,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      );

      final imagePaint = Paint()..filterQuality = FilterQuality.high;
      final matrix = getColorFilterMatrix(filter);
      if (matrix != null) {
        imagePaint.colorFilter = ColorFilter.matrix(matrix);
      }

      baseCanvas.save();
      switch (normalizedTurns) {
        case 1:
          baseCanvas.translate(outW.toDouble(), 0);
          baseCanvas.rotate(math.pi / 2);
          break;
        case 2:
          baseCanvas.translate(outW.toDouble(), outH.toDouble());
          baseCanvas.rotate(math.pi);
          break;
        case 3:
          baseCanvas.translate(0, outH.toDouble());
          baseCanvas.rotate(-math.pi / 2);
          break;
      }
      final double drawW = swapDimensions ? outH.toDouble() : outW.toDouble();
      final double drawH = swapDimensions ? outW.toDouble() : outH.toDouble();
      baseCanvas.drawImageRect(
        srcImage,
        Rect.fromLTWH(0, 0, srcImage.width.toDouble(), srcImage.height.toDouble()),
        Rect.fromLTWH(0, 0, drawW, drawH),
        imagePaint,
      );
      baseCanvas.restore();

      final basePicture = baseRecorder.endRecording();
      final filteredImage = await basePicture.toImage(outW, outH);

      try {
        // 2. رسم الطمس (Mosaic / Blackout) وضربات التوقيع والقلم فوق الصورة
        final finalRecorder = ui.PictureRecorder();
        final finalCanvas = Canvas(
          finalRecorder,
          Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        );
        finalCanvas.drawImage(filteredImage, Offset.zero, Paint());

        if (redactions.isNotEmpty) {
          ByteData? rgbaData;
          if (redactions.any((r) => r.style == RedactionStyle.mosaic)) {
            rgbaData = await filteredImage.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
          }

          for (final box in redactions) {
            final rect = Rect.fromLTRB(
              box.normalizedRect.left.clamp(0.0, 1.0) * outW,
              box.normalizedRect.top.clamp(0.0, 1.0) * outH,
              box.normalizedRect.right.clamp(0.0, 1.0) * outW,
              box.normalizedRect.bottom.clamp(0.0, 1.0) * outH,
            );
            if (rect.width <= 1 || rect.height <= 1) continue;

            if (box.style == RedactionStyle.blackout || rgbaData == null) {
              finalCanvas.drawRect(
                rect,
                Paint()..color = const Color(0xFF0F172A),
              );
            } else {
              _drawMosaicRect(finalCanvas, rgbaData, outW, outH, rect);
            }
          }
        }

        // رسم ضربات القلم والتوقيع الإلكتروني
        for (final stroke in strokes) {
          if (stroke.points.isEmpty) continue;
          final scaledStrokeWidth =
              stroke.strokeWidth * (math.min(outW, outH) / 400.0).clamp(0.8, 4.5);
          final paint = Paint()
            ..color = stroke.color
            ..strokeWidth = scaledStrokeWidth
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke;

          if (stroke.points.length == 1) {
            final p = Offset(
              stroke.points.first.dx * outW,
              stroke.points.first.dy * outH,
            );
            finalCanvas.drawCircle(
              p,
              scaledStrokeWidth / 2,
              Paint()..color = stroke.color,
            );
          } else {
            final path = Path();
            final first = stroke.points.first;
            path.moveTo(first.dx * outW, first.dy * outH);
            for (int i = 1; i < stroke.points.length; i++) {
              final p = stroke.points[i];
              path.lineTo(p.dx * outW, p.dy * outH);
            }
            finalCanvas.drawPath(path, paint);
          }
        }

        final finalPicture = finalRecorder.endRecording();
        final finalImage = await finalPicture.toImage(outW, outH);
        final pngData = await finalImage.toByteData(
          format: ui.ImageByteFormat.png,
        );
        finalImage.dispose();
        return pngData!.buffer.asUint8List();
      } finally {
        filteredImage.dispose();
      }
    } finally {
      srcImage.dispose();
    }
  }

  /// رسم تأثير فسيفساء حقيقي (Pixelation) فوق منطقة حساسة
  static void _drawMosaicRect(
    Canvas canvas,
    ByteData rgbaData,
    int imgW,
    int imgH,
    Rect rect,
  ) {
    final int blockSize = math.max(
      10,
      (math.min(rect.width, rect.height) / 7).round(),
    );

    final int startX = rect.left.floor().clamp(0, imgW - 1);
    final int endX = rect.right.ceil().clamp(1, imgW);
    final int startY = rect.top.floor().clamp(0, imgH - 1);
    final int endY = rect.bottom.ceil().clamp(1, imgH);

    final paint = Paint()..style = PaintingStyle.fill;

    for (int y = startY; y < endY; y += blockSize) {
      for (int x = startX; x < endX; x += blockSize) {
        final int sampleX = math.min(x + blockSize ~/ 2, imgW - 1);
        final int sampleY = math.min(y + blockSize ~/ 2, imgH - 1);
        final int offset = (sampleY * imgW + sampleX) * 4;

        if (offset + 3 < rgbaData.lengthInBytes) {
          final r = rgbaData.getUint8(offset);
          final g = rgbaData.getUint8(offset + 1);
          final b = rgbaData.getUint8(offset + 2);
          final a = rgbaData.getUint8(offset + 3);
          paint.color = Color.fromARGB(a, r, g, b);
        } else {
          paint.color = const Color(0xFF94A3B8);
        }

        final double bw = math.min(blockSize.toDouble(), (endX - x).toDouble());
        final double bh = math.min(blockSize.toDouble(), (endY - y).toDouble());
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), bw, bh), paint);
      }
    }
  }

  /// إنشاء ملف PDF متعدد الصفحات من مجموعة صور ممسوحة ضوئياً
  static Future<Uint8List> createPdfFromPages(
    List<Uint8List> pageImages,
  ) async {
    if (pageImages.isEmpty) {
      throw ArgumentError('لا توجد صفحات لإنشاء ملف PDF.');
    }

    final document = PdfDocument();
    document.pageSettings.margins.all = 0;

    try {
      for (final imgBytes in pageImages) {
        final bitmap = PdfBitmap(imgBytes);
        final bool isLandscape = bitmap.width > bitmap.height;
        document.pageSettings.orientation = isLandscape
            ? PdfPageOrientation.landscape
            : PdfPageOrientation.portrait;

        final page = document.pages.add();
        final pageSize = page.getClientSize();

        final double scale = math.min(
          pageSize.width / bitmap.width,
          pageSize.height / bitmap.height,
        );
        final double drawW = bitmap.width * scale;
        final double drawH = bitmap.height * scale;
        final double dx = (pageSize.width - drawW) / 2;
        final double dy = (pageSize.height - drawH) / 2;

        page.graphics.drawImage(
          bitmap,
          Rect.fromLTWH(dx, dy, drawW, drawH),
        );
      }

      final bytes = await document.save();
      return Uint8List.fromList(bytes);
    } finally {
      document.dispose();
    }
  }
}
