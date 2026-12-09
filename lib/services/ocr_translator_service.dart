import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'document_scanner_service.dart';

/// لغات استخراج النص من الصور (OCR)
enum OcrLanguageMode {
  auto('تلقائي (عربي + إنجليزي)'),
  arabic('العربية'),
  english('الإنجليزية');

  final String label;
  const OcrLanguageMode(this.label);
}

/// اتجاه الترجمة بين العربية والإنجليزية
enum TranslationDirection {
  enToAr('en', 'ar', 'الإنجليزي ➔ العربي'),
  arToEn('ar', 'en', 'العربي ➔ الإنجليزي');

  final String sourceCode;
  final String targetCode;
  final String label;
  const TranslationDirection(this.sourceCode, this.targetCode, this.label);

  TranslationDirection get swapped =>
      this == enToAr ? arToEn : enToAr;
}

/// نتيجة استخراج النص من الصورة
class OcrExtractionResult {
  final String text;
  final String engineUsed;

  const OcrExtractionResult({
    required this.text,
    required this.engineUsed,
  });
}

/// خدمة استخراج النص من الصور (OCR) والترجمة بين الإنجليزية والعربية
class OcrTranslatorService {
  static const String _settingsBoxName = 'app_settings_box';
  static const String _ocrApiKeyPref = 'ocr_space_api_key_v1';
  static const String _defaultOcrApiKey = 'helloworld';
  static const String _ocrEndpoint = 'https://api.ocr.space/parse/image';

  /// حفظ مفتاح OCR.space المخصص محلياً في Hive
  static Future<void> saveCustomOcrApiKey(String apiKey) async {
    try {
      final box = Hive.isBoxOpen(_settingsBoxName)
          ? Hive.box(_settingsBoxName)
          : await Hive.openBox(_settingsBoxName);
      final trimmed = apiKey.trim();
      if (trimmed.isEmpty) {
        await box.delete(_ocrApiKeyPref);
      } else {
        await box.put(_ocrApiKeyPref, trimmed);
      }
    } catch (_) {}
  }

  /// استرجاع مفتاح OCR المعتمد
  static Future<String> getOcrApiKey() async {
    try {
      if (Hive.isBoxOpen(_settingsBoxName)) {
        final saved = Hive.box(_settingsBoxName).get(_ocrApiKeyPref) as String?;
        if (saved != null && saved.trim().isNotEmpty) {
          return saved.trim();
        }
      }
    } catch (_) {}
    return _defaultOcrApiKey;
  }

  /// اكتشاف اتجاه الترجمة الأنسب تلقائياً من النص
  static TranslationDirection detectDirectionForText(String text) {
    final arabicMatches = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latinMatches = RegExp(r'[A-Za-z]').allMatches(text).length;
    if (arabicMatches > latinMatches) {
      return TranslationDirection.arToEn;
    }
    return TranslationDirection.enToAr;
  }

  /// تجهيز الصورة للاستخراج بتحسين التباين وتقليل الأبعاد لضمان سرعة الرفع ودقة القراءة
  static Future<Uint8List> prepareImageForOcr(
    Uint8List sourceBytes, {
    int maxDimension = 1400,
    bool enhance = true,
  }) async {
    final img = await DocumentScannerService.decodeImage(sourceBytes);
    try {
      final double maxSide = math.max(img.width, img.height).toDouble();
      final double scale = maxSide > maxDimension ? maxDimension / maxSide : 1.0;
      final int outW = math.max(1, (img.width * scale).round());
      final int outH = math.max(1, (img.height * scale).round());

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      );
      final paint = ui.Paint()..filterQuality = ui.FilterQuality.high;
      if (enhance) {
        final matrix = DocumentScannerService.getColorFilterMatrix(
          ScanFilterMode.autoEnhance,
        );
        if (matrix != null) {
          paint.colorFilter = ui.ColorFilter.matrix(matrix);
        }
      }

      canvas.drawImageRect(
        img,
        ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        paint,
      );

      final picture = recorder.endRecording();
      final outImg = await picture.toImage(outW, outH);
      final pngData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      outImg.dispose();
      return pngData!.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }

  /// تنظيف النص المستخرج من ملاحظات المفتاح التجريبي والفراغات الزائدة
  static String cleanExtractedOcrText(String raw) {
    var cleaned = raw.replaceAll(
      RegExp(
        r"\[Note:\s*the\s*'helloworld'\s*demo\s*key[^\]]*\]",
        caseSensitive: false,
      ),
      '',
    );
    cleaned = cleaned.replaceAll('\r\n', '\n').trim();
    return cleaned;
  }

  /// استخراج النص من ملف PDF محلياً دون إنترنت
  static Future<String> extractTextFromPdfBytes(Uint8List pdfBytes) async {
    final document = PdfDocument(inputBytes: pdfBytes);
    try {
      final text = PdfTextExtractor(document).extractText().trim();
      return text;
    } finally {
      document.dispose();
    }
  }

  /// استخراج النص من صورة (التقاط مباشر أو من المعرض) مع دعم العربية والإنجليزية
  static Future<OcrExtractionResult> extractTextFromImage(
    Uint8List imageBytes, {
    OcrLanguageMode languageMode = OcrLanguageMode.auto,
    bool enhanceImage = true,
    http.Client? httpClient,
  }) async {
    final preparedBytes = await prepareImageForOcr(
      imageBytes,
      enhance: enhanceImage,
    );
    final apiKey = await getOcrApiKey();
    final base64Image = 'data:image/png;base64,${base64Encode(preparedBytes)}';

    final client = httpClient ?? http.Client();
    final bool ownsClient = httpClient == null;

    try {
      if (languageMode == OcrLanguageMode.arabic) {
        final text = await _callOcrSpace(
          client: client,
          apiKey: apiKey,
          base64Image: base64Image,
          language: 'ara',
          ocrEngine: '3',
        );
        return OcrExtractionResult(text: text, engineUsed: 'OCR-AR');
      }

      if (languageMode == OcrLanguageMode.english) {
        final text = await _callOcrSpace(
          client: client,
          apiKey: apiKey,
          base64Image: base64Image,
          language: 'eng',
          ocrEngine: '2',
        );
        return OcrExtractionResult(text: text, engineUsed: 'OCR-EN');
      }

      // الوضع التلقائي: يدعم العربية والإنجليزية معاً عبر المحرك 2، ثم يجرب المحرك 3 للعربية عند الحاجة
      final autoText = await _callOcrSpace(
        client: client,
        apiKey: apiKey,
        base64Image: base64Image,
        language: 'auto',
        ocrEngine: '2',
      );
      if (autoText.isNotEmpty) {
        return OcrExtractionResult(text: autoText, engineUsed: 'OCR-AUTO');
      }

      final fallbackAr = await _callOcrSpace(
        client: client,
        apiKey: apiKey,
        base64Image: base64Image,
        language: 'ara',
        ocrEngine: '3',
      );
      return OcrExtractionResult(text: fallbackAr, engineUsed: 'OCR-AR');
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static Future<String> _callOcrSpace({
    required http.Client client,
    required String apiKey,
    required String base64Image,
    required String language,
    required String ocrEngine,
  }) async {
    final response = await client
        .post(
          Uri.parse(_ocrEndpoint),
          body: {
            'apikey': apiKey,
            'language': language,
            'OCREngine': ocrEngine,
            'isOverlayRequired': 'false',
            'scale': 'true',
            'base64Image': base64Image,
          },
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode == 403 || response.statusCode == 429) {
      throw Exception(
        'تم تجاوز حد الطلبات المؤقت لخدمة الاستخراج المجانية. يمكنك المحاولة بعد قليل أو إدخال مفتاح OCR مجاني خاص بك.',
      );
    }
    if (response.statusCode != 200) {
      throw Exception(
        'تعذر الاتصال بخدمة استخراج النص (رمز الاستجابة: ${response.statusCode}).',
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw Exception('استجابة غير متوقعة من خدمة استخراج النص.');
    }

    if (decoded['IsErroredOnProcessing'] == true) {
      final errMsg = decoded['ErrorMessage']?.toString() ?? 'فشل استخراج النص';
      if (errMsg.contains('E584')) {
        throw Exception(
          'تم بلوغ حد الطلبات المؤقت للمفتاح المشترك. انتظر دقيقة أو أضف مفتاح OCR مجاني من زر المفتاح بالأعلى.',
        );
      }
      throw Exception('تعذر قراءة النص من الصورة: $errMsg');
    }

    final parsedResults = decoded['ParsedResults'] as List?;
    if (parsedResults == null || parsedResults.isEmpty) {
      return '';
    }

    final buffer = StringBuffer();
    for (final item in parsedResults) {
      if (item is Map) {
        final rawText = (item['ParsedText'] ?? '').toString();
        final cleaned = cleanExtractedOcrText(rawText);
        if (cleaned.isNotEmpty) {
          if (buffer.isNotEmpty) buffer.writeln();
          buffer.write(cleaned);
        }
      }
    }
    return buffer.toString().trim();
  }

  /// ترجمة النصوص بين الإنجليزية والعربية مع تقسيم النصوص الطويلة ودعم مزود بديل
  static Future<String> translateText(
    String text, {
    required TranslationDirection direction,
    http.Client? httpClient,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';

    final client = httpClient ?? http.Client();
    final bool ownsClient = httpClient == null;

    try {
      final chunks = _splitTextIntoChunks(trimmed, maxChunkLength: 1400);
      final translatedParts = <String>[];

      for (final chunk in chunks) {
        String? translatedChunk;
        try {
          translatedChunk = await _translateViaGoogle(
            client: client,
            text: chunk,
            source: direction.sourceCode,
            target: direction.targetCode,
          );
        } catch (_) {}

        if (translatedChunk == null || translatedChunk.trim().isEmpty) {
          translatedChunk = await _translateViaMyMemory(
            client: client,
            text: chunk,
            source: direction.sourceCode,
            target: direction.targetCode,
          );
        }

        translatedParts.add(translatedChunk.trim());
      }

      return translatedParts.where((e) => e.isNotEmpty).join('\n');
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static Future<String> _translateViaGoogle({
    required http.Client client,
    required String text,
    required String source,
    required String target,
  }) async {
    final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
      'client': 'gtx',
      'sl': source,
      'tl': target,
      'dt': 't',
      'q': text,
    });

    final response = await client.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('فشل الاتصال بخدمة الترجمة (${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is List && decoded.isNotEmpty && decoded.first is List) {
      final segments = decoded.first as List;
      final buffer = StringBuffer();
      for (final seg in segments) {
        if (seg is List && seg.isNotEmpty && seg.first != null) {
          buffer.write(seg.first.toString());
        }
      }
      return buffer.toString();
    }
    throw Exception('تعذر قراءة نتيجة الترجمة.');
  }

  static Future<String> _translateViaMyMemory({
    required http.Client client,
    required String text,
    required String source,
    required String target,
  }) async {
    // MyMemory يدعم حتى 500 بايت تقريباً لكل طلب
    final subChunks = _splitTextIntoChunks(text, maxChunkLength: 420);
    final buffer = <String>[];

    for (final sub in subChunks) {
      final uri = Uri.https('api.mymemory.translated.net', '/get', {
        'q': sub,
        'langpair': '$source|$target',
      });
      final response = await client.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('تعذر إتمام الترجمة عبر الخادم البديل (${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final data = decoded['responseData'];
        if (data is Map && data['translatedText'] != null) {
          buffer.add(data['translatedText'].toString());
        }
      }
    }

    if (buffer.isEmpty) {
      throw Exception('لم يتم الحصول على نص مترجم.');
    }
    return buffer.join('\n');
  }

  /// تقسيم النص الطويل على حدود الأسطر والمسافات
  static List<String> _splitTextIntoChunks(
    String text, {
    int maxChunkLength = 1400,
  }) {
    if (text.length <= maxChunkLength) return [text];

    final chunks = <String>[];
    final lines = text.split('\n');
    final current = StringBuffer();

    for (final line in lines) {
      if (current.length + line.length + 1 > maxChunkLength && current.isNotEmpty) {
        chunks.add(current.toString().trimRight());
        current.clear();
      }
      if (line.length > maxChunkLength) {
        // تقسيم السطر الطويل جداً
        int offset = 0;
        while (offset < line.length) {
          final end = math.min(offset + maxChunkLength, line.length);
          chunks.add(line.substring(offset, end));
          offset = end;
        }
      } else {
        if (current.isNotEmpty) current.writeln();
        current.write(line);
      }
    }

    if (current.isNotEmpty) {
      chunks.add(current.toString().trimRight());
    }
    return chunks;
  }
}
