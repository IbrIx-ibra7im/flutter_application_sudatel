import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application/screens/document_editor_screen.dart';
import 'package:flutter_application/services/document_scanner_service.dart';

void main() {
  group('DocumentScannerService Tests', () {
    test('getColorFilterMatrix returns null for original and 20-element matrix for filters', () {
      expect(DocumentScannerService.getColorFilterMatrix(ScanFilterMode.original), isNull);
      for (final mode in ScanFilterMode.values) {
        if (mode == ScanFilterMode.original) continue;
        final matrix = DocumentScannerService.getColorFilterMatrix(mode);
        expect(matrix, isNotNull);
        expect(matrix!.length, 20);
      }
    });

    test('createBlankSignatureCanvas generates a valid PNG image', () async {
      final pngBytes = await DocumentScannerService.createBlankSignatureCanvas(
        width: 200,
        height: 100,
      );
      expect(pngBytes.length, greaterThan(8));
      // PNG magic bytes: 89 50 4E 47
      expect(pngBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

      final decoded = await DocumentScannerService.decodeImage(pngBytes);
      expect(decoded.width, 200);
      expect(decoded.height, 100);
      decoded.dispose();
    });

    test('combineIdCardImages merges front and back into a single vertical layout', () async {
      final front = await DocumentScannerService.createBlankSignatureCanvas(
        width: 400,
        height: 250,
      );
      final back = await DocumentScannerService.createBlankSignatureCanvas(
        width: 400,
        height: 250,
      );

      final combined = await DocumentScannerService.combineIdCardImages(front, back);
      expect(combined.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

      final decoded = await DocumentScannerService.decodeImage(combined);
      expect(decoded.width, 1240);
      expect(decoded.height, greaterThan(1000));
      decoded.dispose();
    });

    test('renderProcessedImage applies rotation, filter, strokes, and mosaic redactions', () async {
      final src = await DocumentScannerService.createBlankSignatureCanvas(
        width: 200,
        height: 100,
      );

      final processed = await DocumentScannerService.renderProcessedImage(
        sourceBytes: src,
        filter: ScanFilterMode.grayscale,
        quarterTurns: 1,
        strokes: const [
          InkStroke(
            points: [Offset(0.2, 0.2), Offset(0.8, 0.8)],
            color: Color(0xFF1D4ED8),
            strokeWidth: 4.0,
          ),
        ],
        redactions: const [
          RedactionBox(
            normalizedRect: Rect.fromLTRB(0.1, 0.1, 0.5, 0.4),
            style: RedactionStyle.mosaic,
          ),
          RedactionBox(
            normalizedRect: Rect.fromLTRB(0.5, 0.5, 0.9, 0.8),
            style: RedactionStyle.blackout,
          ),
        ],
      );

      expect(processed.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      final decoded = await DocumentScannerService.decodeImage(processed);
      // 90-degree rotation swaps 200x100 -> 100x200
      expect(decoded.width, 100);
      expect(decoded.height, 200);
      decoded.dispose();
    });

    test('createPdfFromPages generates valid multi-page PDF bytes', () async {
      final page1 = await DocumentScannerService.createBlankSignatureCanvas(
        width: 200,
        height: 300,
      );
      final page2 = await DocumentScannerService.createBlankSignatureCanvas(
        width: 300,
        height: 200,
      );

      final pdfBytes = await DocumentScannerService.createPdfFromPages([page1, page2]);
      expect(pdfBytes.length, greaterThan(100));
      final header = ascii.decode(pdfBytes.sublist(0, 5));
      expect(header, '%PDF-');
    });
  });

  group('DocumentEditorScreen Widget Tests', () {
    testWidgets('Displays multi-page tabs, filters, signature, and redaction controls', (WidgetTester tester) async {
      late final List<int> raw1;
      late final List<int> raw2;
      await tester.runAsync(() async {
        raw1 = await DocumentScannerService.createBlankSignatureCanvas(
          width: 120,
          height: 160,
        );
        raw2 = await DocumentScannerService.createBlankSignatureCanvas(
          width: 120,
          height: 160,
        );
      });
      final page1 = Uint8List.fromList(raw1);
      final page2 = Uint8List.fromList(raw2);

      await tester.pumpWidget(
        MaterialApp(
          home: DocumentEditorScreen(
            initialPages: [
              DocumentPageDraft(id: 'p1', sourceBytes: page1),
              DocumentPageDraft(id: 'p2', sourceBytes: page2),
            ],
            initialTitle: 'مستند اختبار',
            category: 'مسح متعدد',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('تحرير المستند (1/2)'), findsOneWidget);
      expect(find.text('صفحة 1'), findsOneWidget);
      expect(find.text('صفحة 2'), findsOneWidget);
      expect(find.text('فلاتر وتدوير'), findsOneWidget);
      expect(find.text('توقيع وقلم'), findsOneWidget);
      expect(find.text('طمس حساس'), findsOneWidget);
      expect(find.text('الصفحات'), findsOneWidget);

      // التحقق من تبويب التوقيع
      await tester.tap(find.text('توقيع وقلم'));
      await tester.pump();
      expect(find.text('لوحة توقيع'), findsOneWidget);

      // التحقق من تبويب الطمس الحساس (Mosaic)
      await tester.tap(find.text('طمس حساس'));
      await tester.pump();
      expect(find.text('فسيفساء (Mosaic)'), findsOneWidget);
      expect(find.text('إخفاء أسود'), findsOneWidget);
    });
  });
}
