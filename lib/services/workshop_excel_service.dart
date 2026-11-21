import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';
import '../models/workshop_model.dart';

/// نتيجة استيراد ملف الإكسل
class WorkshopImportResult {
  final List<Workshop> workshops;
  final List<String> warnings;
  final List<String> detectedRegions;
  final String fileName;
  final int totalRows;

  WorkshopImportResult({
    required this.workshops,
    required this.warnings,
    required this.detectedRegions,
    required this.fileName,
    required this.totalRows,
  });

  bool get hasWorkshops => workshops.isNotEmpty;
}

/// خدمة معالجة واستيراد وتصدير بيانات الورش عبر ملفات Excel (.xlsx) و CSV
class WorkshopExcelService {
  /// قراءة ملف (xlsx أو csv) واستخراج قائمة الورش
  static Future<WorkshopImportResult> parseFileBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final lowerName = fileName.toLowerCase();
    List<List<dynamic>> rows = [];
    final List<String> warnings = [];

    if (lowerName.endsWith('.xlsx')) {
      rows = _parseXlsxBytes(bytes, warnings);
    } else if (lowerName.endsWith('.csv') || lowerName.endsWith('.txt')) {
      rows = _parseCsvBytes(bytes, warnings);
    } else {
      // محاولة فتح كـ xlsx أولاً ثم fallback إلى csv
      try {
        rows = _parseXlsxBytes(bytes, warnings);
      } catch (_) {
        rows = _parseCsvBytes(bytes, warnings);
      }
    }

    if (rows.isEmpty) {
      warnings.add('الملف فارغ أو لا يحتوي على صفوف بيانات مقروءة.');
      return WorkshopImportResult(
        workshops: [],
        warnings: warnings,
        detectedRegions: [],
        fileName: fileName,
        totalRows: 0,
      );
    }

    // الصف الأول يعتبر الترويسة (Headers)
    final headerRow = rows.first.map((e) => e?.toString().trim() ?? '').toList();
    final headerMap = _mapHeaders(headerRow);

    final List<Workshop> parsedWorkshops = [];
    final Set<String> detectedRegions = {};

    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty || row.every((c) => c == null || c.toString().trim().isEmpty)) {
        continue; // تجاهل الصفوف الفارغة تماماً
      }

      String getVal(String key) {
        final colIndex = headerMap[key];
        if (colIndex != null && colIndex < row.length) {
          final cell = row[colIndex];
          if (cell != null) {
            String str = cell.toString().trim();
            // إزالة الأصفار العشرية الزائدة إذا تحول الرقم إلى 123.0 في إكسل
            if (str.endsWith('.0') && double.tryParse(str) != null) {
              str = str.substring(0, str.length - 2);
            }
            return str;
          }
        }
        return '';
      }

      // قراءة الحقول
      String workshopName = getVal('workshop');
      String id = getVal('id');
      String area = getVal('area');
      String name = getVal('name');
      String guard1 = getVal('guard1');
      String guard1Phone1 = getVal('guard1_phone1');
      String guard1Phone2 = getVal('guard1_phone2');
      String guard2 = getVal('guard2');
      String guard2Phone1 = getVal('guard2_phone1');
      String guard2Phone2 = getVal('guard2_phone2');

      // إذا كان اسم الورشة فارغاً، نحاول استخدام حقل name أو id
      if (workshopName.isEmpty) {
        if (name.isNotEmpty) {
          workshopName = name;
        } else if (id.isNotEmpty) {
          workshopName = 'ورشة $id';
        } else {
          warnings.add('تم تخطي الصف رقم ${i + 1} لعدم وجود اسم للورشة أو كود.');
          continue;
        }
      }

      // إذا كان الكود فارغاً، نولّد كود تلقائي
      if (id.isEmpty) {
        id = 'WS_${i}_${DateTime.now().millisecondsSinceEpoch % 10000}';
      }

      if (area.isNotEmpty) {
        detectedRegions.add(area);
      }

      final workshop = Workshop(
        id: id,
        workshop: workshopName,
        area: area.isNotEmpty ? area : 'عام',
        name: name,
        guard1: guard1,
        guard1Phone1: guard1Phone1,
        guard1Phone2: guard1Phone2,
        guard2: guard2,
        guard2Phone1: guard2Phone1,
        guard2Phone2: guard2Phone2,
        updatedAt: DateTime.now(),
        isSyncPending: true,
      );

      parsedWorkshops.add(workshop);
    }

    return WorkshopImportResult(
      workshops: parsedWorkshops,
      warnings: warnings,
      detectedRegions: detectedRegions.toList()..sort(),
      fileName: fileName,
      totalRows: rows.length - 1,
    );
  }

  /// تحليل ملف OpenXML Excel (.xlsx) عبر فك ضغط الأرشيف وقراءة XML
  static List<List<dynamic>> _parseXlsxBytes(Uint8List bytes, List<String> warnings) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);

      // 1. قراءة النصوص المشتركة (sharedStrings.xml)
      final List<String> sharedStrings = [];
      final sharedStringsFile = archive.findFile('xl/sharedStrings.xml');
      if (sharedStringsFile != null) {
        final content = utf8.decode(sharedStringsFile.content as List<int>, allowMalformed: true);
        final doc = XmlDocument.parse(content);
        for (final si in doc.findAllElements('si')) {
          final texts = si.findAllElements('t').map((e) => e.innerText).join();
          sharedStrings.add(texts);
        }
      }

      // 2. البحث عن ورقة العمل الأولى (sheet1.xml أو أول ملف في xl/worksheets/)
      ArchiveFile? sheetFile = archive.findFile('xl/worksheets/sheet1.xml');
      if (sheetFile == null) {
        for (final file in archive) {
          if (file.name.startsWith('xl/worksheets/') && file.name.endsWith('.xml')) {
            sheetFile = file;
            break;
          }
        }
      }

      if (sheetFile == null) {
        warnings.add('لم يتم العثور على ورقة عمل في ملف الإكسل.');
        return [];
      }

      final sheetXml = utf8.decode(sheetFile.content as List<int>, allowMalformed: true);
      final sheetDoc = XmlDocument.parse(sheetXml);

      final List<List<dynamic>> sheetRows = [];

      for (final rowElem in sheetDoc.findAllElements('row')) {
        final Map<int, dynamic> rowMap = {};
        int maxCol = -1;

        for (final cellElem in rowElem.findAllElements('c')) {
          final cellRef = cellElem.getAttribute('r') ?? '';
          final colIndex = _columnLetterToIndex(cellRef);
          final cellType = cellElem.getAttribute('t');

          String value = '';
          final valElem = cellElem.findElements('v').firstOrNull;
          final inlineStrElem = cellElem.findAllElements('t').firstOrNull;

          if (cellType == 's' && valElem != null) {
            final index = int.tryParse(valElem.innerText);
            if (index != null && index >= 0 && index < sharedStrings.length) {
              value = sharedStrings[index];
            }
          } else if (cellType == 'inlineStr' && inlineStrElem != null) {
            value = inlineStrElem.innerText;
          } else if (valElem != null) {
            value = valElem.innerText;
          }

          if (colIndex >= 0) {
            rowMap[colIndex] = value;
            if (colIndex > maxCol) maxCol = colIndex;
          }
        }

        if (maxCol >= 0) {
          final List<dynamic> fullRow = List.filled(maxCol + 1, '');
          rowMap.forEach((idx, val) {
            fullRow[idx] = val;
          });
          sheetRows.add(fullRow);
        }
      }

      return sheetRows;
    } catch (e) {
      warnings.add('تعذر قراءة تنسيق .xlsx بشكل مباشر: $e');
      return [];
    }
  }

  /// تحويل كود الخلية (مثل "B4" أو "AA12") إلى رقم العمود (0-indexed)
  static int _columnLetterToIndex(String cellRef) {
    if (cellRef.isEmpty) return -1;
    final letters = cellRef.replaceAll(RegExp(r'[0-9]'), '').toUpperCase();
    if (letters.isEmpty) return -1;
    int index = 0;
    for (int i = 0; i < letters.length; i++) {
      index = index * 26 + (letters.codeUnitAt(i) - 64);
    }
    return index - 1;
  }

  /// قراءة ملف CSV ومعالجة الفواصل والتشفير وعلامات الاقتباس في Dart نقي
  static List<List<dynamic>> _parseCsvBytes(Uint8List bytes, List<String> warnings) {
    try {
      Uint8List cleanBytes = bytes;
      if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
        cleanBytes = bytes.sublist(3);
      }

      String content;
      try {
        content = utf8.decode(cleanBytes);
      } catch (_) {
        content = latin1.decode(cleanBytes);
      }

      return _parseCsvString(content);
    } catch (e) {
      warnings.add('تعذر قراءة ملف CSV: $e');
      return [];
    }
  }

  /// محلل CSV احترافي يتعامل مع الفواصل (، أو ;) وعلامات الاقتباس والأسطر المتعددة
  static List<List<String>> _parseCsvString(String csv) {
    final List<List<String>> rows = [];
    if (csv.trim().isEmpty) return rows;

    // تحديد الفاصل الأكثر شيوعاً في السطر الأول
    final firstLine = csv.split('\n').firstOrNull ?? '';
    final String delimiter = (firstLine.contains(';') && !firstLine.contains(','))
        ? ';'
        : (firstLine.contains('\t') ? '\t' : ',');

    List<String> currentRow = [];
    final StringBuffer currentCell = StringBuffer();
    bool insideQuotes = false;

    for (int i = 0; i < csv.length; i++) {
      final char = csv[i];

      if (char == '"') {
        if (insideQuotes && i + 1 < csv.length && csv[i + 1] == '"') {
          currentCell.write('"');
          i++; // تخطي الاقتباس المزدوج
        } else {
          insideQuotes = !insideQuotes;
        }
      } else if (char == delimiter && !insideQuotes) {
        currentRow.add(currentCell.toString().trim());
        currentCell.clear();
      } else if ((char == '\n' || char == '\r') && !insideQuotes) {
        if (char == '\r' && i + 1 < csv.length && csv[i + 1] == '\n') {
          i++;
        }
        currentRow.add(currentCell.toString().trim());
        currentCell.clear();
        if (currentRow.any((c) => c.isNotEmpty)) {
          rows.add(currentRow);
        }
        currentRow = [];
      } else {
        currentCell.write(char);
      }
    }

    if (currentCell.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(currentCell.toString().trim());
      if (currentRow.any((c) => c.isNotEmpty)) {
        rows.add(currentRow);
      }
    }

    return rows;
  }

  /// ربط أسماء الأعمدة العربية والإنجليزية بالحقول البرمجية
  static Map<String, int> _mapHeaders(List<String> headers) {
    final Map<String, int> mapping = {};

    for (int i = 0; i < headers.length; i++) {
      final h = headers[i].trim().toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');

      // الكود / المعرف
      if (h == 'id' || h == 'code' || h.contains('كود') || h.contains('رقم') || h == 'معرف') {
        mapping['id'] ??= i;
      }
      // اسم الورشة
      else if (h.contains('ورشة') || h.contains('workshop') || h == 'اسم' || h == 'الورشة') {
        mapping['workshop'] ??= i;
      }
      // المنطقة / الإقليم
      else if (h.contains('منطقة') || h.contains('اقليم') || h.contains('إقليم') || h.contains('area') || h.contains('region') || h.contains('موقع')) {
        mapping['area'] ??= i;
      }
      // اسم المشرف / المسؤول
      else if (h.contains('مسؤول') || h.contains('مشرف') || h.contains('supervisor') || h.contains('manager') || h == 'name') {
        mapping['name'] ??= i;
      }
      // الحارس الأول
      else if (h.contains('حارس1') || h.contains('حارساول') || h.contains('حارسأول') || h.contains('guard1')) {
        if (h.contains('هاتف') || h.contains('تلفون') || h.contains('phone') || h.contains('جوال')) {
          if (h.contains('2') || h.contains('ثاني')) {
            mapping['guard1_phone2'] ??= i;
          } else {
            mapping['guard1_phone1'] ??= i;
          }
        } else {
          mapping['guard1'] ??= i;
        }
      }
      // الحارس الثاني
      else if (h.contains('حارس2') || h.contains('حارسثاني') || h.contains('guard2')) {
        if (h.contains('هاتف') || h.contains('تلفون') || h.contains('phone') || h.contains('جوال')) {
          if (h.contains('2') || h.contains('ثاني')) {
            mapping['guard2_phone2'] ??= i;
          } else {
            mapping['guard2_phone1'] ??= i;
          }
        } else {
          mapping['guard2'] ??= i;
        }
      }
      // هواتف عامة إذا لم تقترن باسم حارس محدد
      else if (h.contains('هاتف1') || h.contains('تلفون1') || h == 'phone1') {
        mapping['guard1_phone1'] ??= i;
      } else if (h.contains('هاتف2') || h.contains('تلفون2') || h == 'phone2') {
        mapping['guard1_phone2'] ??= i;
      }
    }

    if (!mapping.containsKey('workshop') && mapping.containsKey('name')) {
      mapping['workshop'] = mapping['name']!;
    } else if (!mapping.containsKey('workshop') && headers.isNotEmpty) {
      mapping['workshop'] = 0;
    }

    return mapping;
  }

  /// تحويل قائمة صفوف إلى نص CSV متوافق مع Excel
  static String _rowsToCsv(List<List<dynamic>> rows) {
    final buffer = StringBuffer();
    for (final row in rows) {
      final line = row.map((cell) {
        final str = cell?.toString() ?? '';
        final escaped = str.replaceAll('"', '""');
        return '"$escaped"';
      }).join(',');
      buffer.writeln(line);
    }
    return buffer.toString();
  }

  /// توليد نموذج ملف إكسل CSV فارغ وجاهز للتعبئة بالعربية مع UTF-8 BOM
  static Uint8List generateWorkshopCsvTemplate() {
    final List<List<dynamic>> rows = [
      [
        'كود الورشة',
        'اسم الورشة',
        'المنطقة',
        'المشرف / المسؤول',
        'الحارس الأول',
        'هاتف الحارس الأول (1)',
        'هاتف الحارس الأول (2)',
        'الحارس الثاني',
        'هاتف الحارس الثاني (1)',
        'هاتف الحارس الثاني (2)',
      ],
      [
        'WS101',
        'ورشة عبري المركزية',
        'عبري',
        'م. أحمد علي',
        'عثمان محمد',
        '0912345678',
        '0123456789',
        'طارق إبراهيم',
        '0923456789',
        '',
      ],
      [
        'WS102',
        'ورشة دنقلا جنوب',
        'دنقلا جنوب',
        'م. حسام الدين',
        'ياسر عبد الله',
        '0918765432',
        '',
        '',
        '',
        '',
      ],
    ];

    final csvString = _rowsToCsv(rows);
    // BOM لفتح Excel باللغة العربية مباشرة
    final bom = [0xEF, 0xBB, 0xBF];
    return Uint8List.fromList([...bom, ...utf8.encode(csvString)]);
  }

  /// تصدير قائمة الورش الحالية في قاعدة البيانات إلى ملف إكسل CSV متوافق
  static Uint8List exportWorkshopsToCsv(List<Workshop> workshops) {
    final List<List<dynamic>> rows = [
      [
        'كود الورشة',
        'اسم الورشة',
        'المنطقة',
        'المشرف / المسؤول',
        'الحارس الأول',
        'هاتف الحارس الأول (1)',
        'هاتف الحارس الأول (2)',
        'الحارس الثاني',
        'هاتف الحارس الثاني (1)',
        'هاتف الحارس الثاني (2)',
        'تاريخ التحديث',
      ],
      ...workshops.map((w) => [
            w.id,
            w.workshop,
            w.area,
            w.name,
            w.guard1,
            w.guard1Phone1,
            w.guard1Phone2,
            w.guard2,
            w.guard2Phone1,
            w.guard2Phone2,
            '${w.updatedAt.year}-${w.updatedAt.month.toString().padLeft(2, '0')}-${w.updatedAt.day.toString().padLeft(2, '0')}',
          ]),
    ];

    final csvString = _rowsToCsv(rows);
    final bom = [0xEF, 0xBB, 0xBF];
    return Uint8List.fromList([...bom, ...utf8.encode(csvString)]);
  }
}
