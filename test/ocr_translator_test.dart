import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_application/screens/ocr_translator_screen.dart';
import 'package:flutter_application/services/document_scanner_service.dart';
import 'package:flutter_application/services/ocr_translator_service.dart';

void main() {
  group('OcrTranslatorService Tests', () {
    test('detectDirectionForText detects Arabic vs English text correctly', () {
      expect(
        OcrTranslatorService.detectDirectionForText('Generator maintenance'),
        TranslationDirection.enToAr,
      );
      expect(
        OcrTranslatorService.detectDirectionForText('صيانة المولدات في دليل المواقع'),
        TranslationDirection.arToEn,
      );
    });

    test('cleanExtractedOcrText removes demo key notice', () {
      const raw =
          "[Note: the 'helloworld' demo key is for testing only, not for production. Get your own free OCR API key at https://ocr.space/ocrapi/freekey]\r\n\r\nدليل المواقع";
      expect(OcrTranslatorService.cleanExtractedOcrText(raw), 'دليل المواقع');
    });

    test('extractTextFromImage parses OCR.space response for auto/arabic/english', () async {
      final imgBytes = await DocumentScannerService.createBlankSignatureCanvas(
        width: 120,
        height: 60,
      );

      final mockClient = MockClient((request) async {
        expect(request.url.host, 'api.ocr.space');
        final lang = request.bodyFields['language'];
        final engine = request.bodyFields['OCREngine'];
        if (lang == 'ara') {
          expect(engine, '3');
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'IsErroredOnProcessing': false,
              'ParsedResults': [
                {'ParsedText': 'نص عربي مستخرج'},
              ],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({
            'IsErroredOnProcessing': false,
            'ParsedResults': [
              {'ParsedText': 'Extracted English Text'},
            ],
          }),
          200,
        );
      });

      final autoRes = await OcrTranslatorService.extractTextFromImage(
        imgBytes,
        languageMode: OcrLanguageMode.auto,
        httpClient: mockClient,
      );
      expect(autoRes.text, 'Extracted English Text');

      final arRes = await OcrTranslatorService.extractTextFromImage(
        imgBytes,
        languageMode: OcrLanguageMode.arabic,
        httpClient: mockClient,
      );
      expect(arRes.text, 'نص عربي مستخرج');
    });

    test('translateText translates en->ar and ar->en with MyMemory fallback', () async {
      final googleClient = MockClient((request) async {
        expect(request.url.host, 'translate.googleapis.com');
        final sl = request.url.queryParameters['sl'];
        final tl = request.url.queryParameters['tl'];
        if (sl == 'en' && tl == 'ar') {
          return http.Response.bytes(
            utf8.encode(jsonEncode([
              [
                ['صيانة المولد', 'Generator maintenance'],
              ],
            ])),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode([
            [
              ['Site Directory', 'دليل المواقع'],
            ],
          ])),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final enToAr = await OcrTranslatorService.translateText(
        'Generator maintenance',
        direction: TranslationDirection.enToAr,
        httpClient: googleClient,
      );
      expect(enToAr, 'صيانة المولد');

      final arToEn = await OcrTranslatorService.translateText(
        'دليل المواقع',
        direction: TranslationDirection.arToEn,
        httpClient: googleClient,
      );
      expect(arToEn, 'Site Directory');

      // Fallback to MyMemory when Google fails
      final fallbackClient = MockClient((request) async {
        if (request.url.host == 'translate.googleapis.com') {
          return http.Response('error', 503);
        }
        expect(request.url.host, 'api.mymemory.translated.net');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'responseData': {'translatedText': 'محطة رئيسية'},
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final fallbackRes = await OcrTranslatorService.translateText(
        'Main Station',
        direction: TranslationDirection.enToAr,
        httpClient: fallbackClient,
      );
      expect(fallbackRes, 'محطة رئيسية');
    });
  });

  group('OcrTranslatorScreen Widget Tests', () {
    testWidgets('Renders OCR camera/gallery buttons and Translator AR<->EN controls', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: OcrTranslatorScreen(),
        ),
      );
      await tester.pump();

      expect(find.text('استخراج النص والمترجم'), findsOneWidget);
      expect(find.text('تصوير مباشر'), findsOneWidget);
      expect(find.text('اختيار من الجهاز'), findsOneWidget);
      expect(find.text('تلقائي (عربي + إنجليزي)'), findsOneWidget);

      // التبديل إلى تبويب المترجم
      await tester.tap(find.text('مترجم (عربي ⇄ إنجليزي)'));
      await tester.pumpAndSettle();

      expect(find.text('إنجليزي ➔ عربي'), findsOneWidget);
      expect(find.text('عربي ➔ إنجليزي'), findsOneWidget);
      expect(find.text('تصوير مباشر وترجمة'), findsOneWidget);
      expect(find.text('ترجمة صورة من الجهاز'), findsOneWidget);
      expect(find.text('ترجمة النص الآن'), findsOneWidget);
    });
  });
}
