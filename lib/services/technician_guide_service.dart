import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/technician_guide_model.dart';
import 'supabase_sync_service.dart';

/// الخدمة المركزية لإدارة ومزامنة كتب وأدلة الفني
/// تعتمد استراتيجية Offline-First: الحفظ المباشر محلياً في Hive مع مزامنة سحابية مع Supabase
class TechnicianGuideService {
  static const String boxName = 'technician_guides_box';
  static const String _guidesKey = 'all_technician_guides_v1';
  static const String _storageBucket = 'technician-guides';
  static const String _storagePathPrefix = 'technician-guides/';

  static ValueNotifier<List<TechnicianGuideItem>> guidesNotifier =
      ValueNotifier<List<TechnicianGuideItem>>([]);

  /// تهيئة الخدمة وتحميل الكتب الفعلية فقط من قاعدة البيانات المحلية في Hive
  static Future<void> initialize() async {
    try {
      final box = Hive.box(boxName);
      final raw = box.get(_guidesKey);
      List<TechnicianGuideItem> list = [];
      if (raw != null && raw is List) {
        // تصفية وحذف أي كتب وهمية سابقة والاحتفاظ فقط بالكتب الحقيقية
        list = raw
            .map((item) => TechnicianGuideItem.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ))
            .where((item) => !item.id.startsWith('default_guide_'))
            .toList();
      }

      // ضمان إضافة الكتب من مجلد lib/book في قسم دليل الفني
      await _ensureBundledBooks(list);

      // تحديث الحالة المعروضة
      guidesNotifier.value = list;

      // محاولة المزامنة مع قاعدة البيانات السحابية بالخلفية
      if (SupabaseSyncService.isConfigured) {
        syncWithDatabase().catchError((e) {
          debugPrint('Background sync technician guides error: $e');
          return 0;
        });
      }
    } catch (e) {
      debugPrint('Error initializing TechnicianGuideService: $e');
      guidesNotifier.value = [];
    }
  }

  /// حفظ قائمة الكتب كاملة محلياً في Hive
  static Future<void> saveAllGuides(List<TechnicianGuideItem> list) async {
    try {
      final box = Hive.box(boxName);
      final data = list.map((g) => g.toJson()).toList();
      await box.put(_guidesKey, data);
      guidesNotifier.value = List.from(list);
    } catch (e) {
      debugPrint('Error saving guides to Hive: $e');
    }
  }

  /// مزامنة الكتب مع قاعدة البيانات السحابية والمحلية
  static Future<int> syncWithDatabase() async {
    try {
      final box = Hive.box(boxName);
      final raw = box.get(_guidesKey);
      List<TechnicianGuideItem> localList = [];

      if (raw != null && raw is List) {
        localList = raw
            .map((item) => TechnicianGuideItem.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ))
            .where((item) => !item.id.startsWith('default_guide_'))
            .toList();
      }

      // المزامنة مع Supabase إذا كان متوفراً ومتصلاً
      if (SupabaseSyncService.isConfigured) {
        try {
          final client = Supabase.instance.client;
          final response = await client.from('technician_guides').select();
          if (response.isNotEmpty) {
            for (final remote in response) {
              final remoteMap = Map<String, dynamic>.from(remote as Map);
              final guide = TechnicianGuideItem(
                id: remoteMap['id']?.toString() ?? '',
                title: remoteMap['title']?.toString() ?? '',
                category: remoteMap['category']?.toString() ?? 'عام',
                fileName: remoteMap['file_name']?.toString() ??
                    remoteMap['fileName']?.toString() ??
                    'guide.pdf',
                fileSizeBytes: (remoteMap['file_size_bytes'] ??
                        remoteMap['fileSizeBytes'] ??
                        0) as int,
                pageCount: (remoteMap['page_count'] ??
                        remoteMap['pageCount'] ??
                        1) as int,
                lastReadPage: (remoteMap['last_read_page'] ??
                        remoteMap['lastReadPage'] ??
                        1) as int,
                isDownloaded: (remoteMap['is_downloaded'] ??
                        remoteMap['isDownloaded'] ??
                        true) as bool,
                uploadDate: remoteMap['upload_date'] != null
                    ? DateTime.tryParse(remoteMap['upload_date'].toString()) ??
                        DateTime.now()
                    : DateTime.now(),
                base64Pdf: remoteMap['base64_pdf']?.toString() ??
                    remoteMap['base64Pdf']?.toString(),
                localPath: remoteMap['local_path']?.toString() ??
                    remoteMap['localPath']?.toString(),
              );

              if (!guide.hasPdf &&
                  guide.localPath?.startsWith(_storagePathPrefix) == true) {
                try {
                  final pdfBytes = await client.storage
                      .from(_storageBucket)
                      .download(guide.localPath!);
                  guide.base64Pdf = base64Encode(pdfBytes);
                } catch (storageError) {
                  debugPrint(
                    'Supabase guide download failed for ${guide.id}: $storageError',
                  );
                }
              }

              final idx = localList.indexWhere((g) => g.id == guide.id);
              if (idx >= 0) {
                // إذا لم يكن لدى المحلي PDF ولدى السحابي PDF نحدثه
                if (!localList[idx].hasPdf && guide.hasPdf) {
                  localList[idx] = guide;
                }
              } else {
                localList.add(guide);
              }
            }
          }
        } catch (supabaseError) {
          debugPrint('Supabase technician_guides sync note: $supabaseError');
        }
      }

      await saveAllGuides(localList);
      guidesNotifier.value = localList;
      return localList.length;
    } catch (e) {
      debugPrint('Error in syncWithDatabase: $e');
      return guidesNotifier.value.length;
    }
  }

  /// رفع وحفظ ملف PDF من جهاز المستخدم محلياً في قاعدة البيانات ومزامنته
  static Future<TechnicianGuideItem?> pickAndUploadPdfFromDevice({
    String? customTitle,
    String? customCategory,
  }) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (file == null) {
        return null;
      }

      final bytes = await file.xFile.readAsBytes();
      if (bytes.isEmpty) {
        return null;
      }

      final base64String = base64Encode(bytes);
      final size = (await file.length()) ?? bytes.length;
      final fileName = file.name;
      final title = (customTitle != null && customTitle.trim().isNotEmpty)
          ? customTitle.trim()
          : fileName.replaceAll('.pdf', '').replaceAll('_', ' ');
      final category = (customCategory != null && customCategory.trim().isNotEmpty)
          ? customCategory.trim()
          : 'ملفات مرفوعة';

      final newGuide = TechnicianGuideItem(
        id: 'guide_${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        category: category,
        fileName: fileName,
        fileSizeBytes: size,
        pageCount: 1, // يتم تحديثه تلقائياً بواسطة القارئ
        lastReadPage: 1,
        isDownloaded: true, // محفوظ ومتاح محلياً على الجهاز
        uploadDate: DateTime.now(),
        base64Pdf: base64String,
        localPath: file.path,
      );

      // محاولة مزامنة الكتاب مع Supabase إذا كان متوفراً
      if (SupabaseSyncService.isConfigured) {
        final client = Supabase.instance.client;
        final storagePath =
            '$_storagePathPrefix${newGuide.id}/${DateTime.now().microsecondsSinceEpoch}.pdf';
        await client.storage
            .from(_storageBucket)
            .uploadBinary(
              storagePath,
              bytes,
              fileOptions: const FileOptions(contentType: 'application/pdf'),
            );
        newGuide.localPath = storagePath;
        try {
          await _upsertGuideMetadata(client, newGuide);
        } catch (e) {
          debugPrint('Supabase upsert guide error: $e');
          try {
            await client.storage.from(_storageBucket).remove([storagePath]);
          } catch (cleanupError) {
            debugPrint('Supabase orphan guide cleanup failed: $cleanupError');
          }
          rethrow;
        }
      }

      final list = List<TechnicianGuideItem>.from(guidesNotifier.value);
      list.insert(0, newGuide);
      await saveAllGuides(list);
      return newGuide;
    } catch (e) {
      debugPrint('Error picking and uploading PDF: $e');
      rethrow;
    }
  }

  static Future<void> _upsertGuideMetadata(
    SupabaseClient client,
    TechnicianGuideItem guide,
  ) async {
    final storedInSupabaseStorage =
        guide.localPath?.startsWith(_storagePathPrefix) == true;
    await client.from('technician_guides').upsert({
      'id': guide.id,
      'title': guide.title,
      'category': guide.category,
      'file_name': guide.fileName,
      'file_size_bytes': guide.fileSizeBytes,
      'page_count': guide.pageCount,
      'last_read_page': guide.lastReadPage,
      'is_downloaded': guide.isDownloaded,
      'upload_date': guide.uploadDate.toIso8601String(),
      'base64_pdf': storedInSupabaseStorage ? null : guide.base64Pdf,
      'local_path': storedInSupabaseStorage ? guide.localPath : null,
    });
  }

  /// تعديل بيانات دليل أو كتاب فني في قاعدة البيانات
  static Future<bool> updateGuide(TechnicianGuideItem updated) async {
    try {
      final list = List<TechnicianGuideItem>.from(guidesNotifier.value);
      final index = list.indexWhere((g) => g.id == updated.id);
      if (index >= 0) {
        list[index] = updated;
        await saveAllGuides(list);

        // تحديث في Supabase إذا كان متوفراً
        if (SupabaseSyncService.isConfigured) {
          try {
            final client = Supabase.instance.client;
            await _upsertGuideMetadata(client, updated);
          } catch (e) {
            debugPrint('Supabase update guide error: $e');
          }
        }

        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error updating guide: $e');
      return false;
    }
  }

  /// استبدال ملف الـ PDF لدليل موجود بملف جديد من الجهاز
  static Future<TechnicianGuideItem?> replacePdfForGuide(String id) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (file == null) return null;

      final bytes = await file.xFile.readAsBytes();
      if (bytes.isEmpty) return null;

      final base64String = base64Encode(bytes);
      final size = (await file.length()) ?? bytes.length;
      final fileName = file.name;

      final list = List<TechnicianGuideItem>.from(guidesNotifier.value);
      final index = list.indexWhere((g) => g.id == id);
      if (index >= 0) {
        final current = list[index];
        var updated = current.copyWith(
          fileName: fileName,
          fileSizeBytes: size,
          base64Pdf: base64String,
          localPath: file.path,
          isDownloaded: true,
          uploadDate: DateTime.now(),
        );

        if (SupabaseSyncService.isConfigured) {
          final client = Supabase.instance.client;
          final storagePath =
              '$_storagePathPrefix${updated.id}/${DateTime.now().microsecondsSinceEpoch}.pdf';
          await client.storage
              .from(_storageBucket)
              .uploadBinary(
                storagePath,
                bytes,
                fileOptions: const FileOptions(contentType: 'application/pdf'),
              );
          updated = updated.copyWith(localPath: storagePath);
          try {
            await _upsertGuideMetadata(client, updated);
          } catch (error) {
            try {
              await client.storage.from(_storageBucket).remove([storagePath]);
            } catch (cleanupError) {
              debugPrint('Supabase replaced guide cleanup failed: $cleanupError');
            }
            rethrow;
          }
        }

        list[index] = updated;
        await saveAllGuides(list);
        return updated;
      }
      return null;
    } catch (e) {
      debugPrint('Error replacing PDF for guide: $e');
      rethrow;
    }
  }

  /// حذف كتاب نهائياً من قاعدة البيانات المحلية والسحابية
  static Future<bool> deleteGuide(String id) async {
    try {
      final list = List<TechnicianGuideItem>.from(guidesNotifier.value);
      list.removeWhere((g) => g.id == id);
      await saveAllGuides(list);

      // حذف من Supabase إذا كان متوفراً
      if (SupabaseSyncService.isConfigured) {
        try {
          final client = Supabase.instance.client;
          await client.from('technician_guides').delete().eq('id', id);
        } catch (e) {
          debugPrint('Supabase delete guide error: $e');
        }
      }

      return true;
    } catch (e) {
      debugPrint('Error deleting guide: $e');
      return false;
    }
  }

  /// تحديث حالة التحميل للدليل محلياً
  static Future<void> markGuideAsDownloaded(String id) async {
    final list = List<TechnicianGuideItem>.from(guidesNotifier.value);
    final index = list.indexWhere((g) => g.id == id);
    if (index >= 0) {
      list[index].isDownloaded = true;
      await saveAllGuides(list);
    }
  }

  /// حفظ تقدم القراءة (الصفحة الحالية)
  static Future<void> saveProgress(String id, int page) async {
    final list = List<TechnicianGuideItem>.from(guidesNotifier.value);
    final index = list.indexWhere((g) => g.id == id);
    if (index >= 0) {
      list[index].lastReadPage = page;
      await saveAllGuides(list);
    }
  }

  /// حفظ ملاحظة للفني على صفحة معينة
  static Future<void> saveNote(String id, int page, String note) async {
    final list = List<TechnicianGuideItem>.from(guidesNotifier.value);
    final index = list.indexWhere((g) => g.id == id);
    if (index >= 0) {
      list[index].notes['$page'] = note;
      await saveAllGuides(list);
    }
  }

  /// تحميل وضمان وجود الكتب من مجلد lib/book في قسم دليل الفني
  static Future<void> _ensureBundledBooks(List<TechnicianGuideItem> list) async {
    final bundledDefinitions = [
      {
        'id': 'book_plc_generators',
        'title': 'مخطط عمل الـ PLC في المولدات',
        'category': 'مولدات و PLC',
        'fileName': 'في مولدات  PLC  عمل المخطط.pdf',
        'paths': [
          'lib/book/في مولدات  PLC  عمل المخطط.pdf',
          'd:/project/test_sudatel/flutter_applicationUpdet/flutter_application/lib/book/في مولدات  PLC  عمل المخطط.pdf',
        ],
      },
      {
        'id': 'book_dse7310_dse7320_mkii',
        'title': 'دليل تشغيل وضبط شاشات DSE7310 MKII & DSE7320 MKII',
        'category': 'شاشات تحكم DSE',
        'fileName': 'DSE7310-MKII-DSE7320-MKII.pdf',
        'paths': [
          'lib/book/DSE7310-MKII-DSE7320-MKII.pdf',
          'd:/project/test_sudatel/flutter_applicationUpdet/flutter_application/lib/book/DSE7310-MKII-DSE7320-MKII.pdf',
        ],
      },
    ];

    bool modified = false;

    for (final def in bundledDefinitions) {
      final id = def['id'] as String;
      final fileName = def['fileName'] as String;
      final existingIndex =
          list.indexWhere((g) => g.id == id || g.fileName == fileName);

      // إذا كان الكتاب موجوداً ومعه PDF لا داعي لإعادة تحميله
      if (existingIndex >= 0 && list[existingIndex].hasPdf) {
        continue;
      }

      Uint8List? bytes;
      String? localPath;

      // 1. محاولة القراءة من مسار الملف المباشر على النظام (Desktop/Dev)
      final paths = def['paths'] as List<String>;
      for (final p in paths) {
        try {
          final f = File(p);
          if (f.existsSync()) {
            bytes = await f.readAsBytes();
            localPath = f.path;
            break;
          }
        } catch (_) {}
      }

      // 2. محاولة القراءة من Assets (Mobile / Packaged)
      if (bytes == null) {
        try {
          final byteData = await rootBundle.load('lib/book/$fileName');
          bytes = byteData.buffer.asUint8List();
          localPath = 'lib/book/$fileName';
        } catch (e) {
          debugPrint('rootBundle error for $fileName: $e');
        }
      }

      if (bytes != null && bytes.isNotEmpty) {
        final guideItem = TechnicianGuideItem(
          id: id,
          title: def['title'] as String,
          category: def['category'] as String,
          fileName: fileName,
          fileSizeBytes: bytes.length,
          pageCount: 1,
          lastReadPage: 1,
          isDownloaded: true,
          uploadDate: DateTime.now(),
          base64Pdf: base64Encode(bytes),
          localPath: localPath,
        );

        if (existingIndex >= 0) {
          list[existingIndex] = guideItem;
        } else {
          list.add(guideItem);
        }
        modified = true;
      }
    }

    // فحص مجلد lib/book ديناميكياً لإضافة أي ملفات PDF إضافية جديدة
    try {
      final dir = Directory('lib/book');
      if (dir.existsSync()) {
        for (final entity in dir.listSync()) {
          if (entity is File && entity.path.toLowerCase().endsWith('.pdf')) {
            final fName = entity.path.split(Platform.pathSeparator).last;
            if (!list.any((g) => g.fileName == fName)) {
              final bytes = await entity.readAsBytes();
              final title = fName.replaceAll('.pdf', '').replaceAll('_', ' ');
              list.add(TechnicianGuideItem(
                id: 'book_${fName.hashCode.abs()}',
                title: title,
                category: 'كتب ومخططات فنية',
                fileName: fName,
                fileSizeBytes: bytes.length,
                pageCount: 1,
                lastReadPage: 1,
                isDownloaded: true,
                uploadDate: DateTime.now(),
                base64Pdf: base64Encode(bytes),
                localPath: entity.path,
              ));
              modified = true;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error scanning lib/book directory: $e');
    }

    if (modified) {
      await saveAllGuides(list);
    }
  }

  /// استرجاع البايتات الثنائية لملف PDF لعرضه أوفلاين دون إنترنت
  static Uint8List? getPdfBytes(TechnicianGuideItem guide) {
    if (guide.base64Pdf != null && guide.base64Pdf!.isNotEmpty) {
      try {
        return base64Decode(guide.base64Pdf!);
      } catch (e) {
        debugPrint('Error decoding base64 PDF: $e');
      }
    }
    if (guide.localPath != null && guide.localPath!.isNotEmpty) {
      try {
        final f = File(guide.localPath!);
        if (f.existsSync()) {
          return f.readAsBytesSync();
        }
      } catch (e) {
        debugPrint('Error reading local file: $e');
      }
    }
    return null;
  }
}
