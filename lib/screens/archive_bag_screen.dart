import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/technician_guide_model.dart';
import '../services/document_scanner_service.dart';
import '../services/ocr_translator_service.dart';
import 'document_editor_screen.dart';
import 'ocr_translator_screen.dart';
import 'technician_guide_viewer_screen.dart';

/// شاشة الحقيبة والمسح الضوئي وإدارة المستندات محلياً في Hive (مثل CamScanner)
class ArchiveBagScreen extends StatefulWidget {
  const ArchiveBagScreen({super.key});

  @override
  State<ArchiveBagScreen> createState() => _ArchiveBagScreenState();
}

class _ArchiveBagScreenState extends State<ArchiveBagScreen> {
  static const String _itemsKey = 'archived_items_v1';
  late final Box _box;
  final ImagePicker _picker = ImagePicker();

  List<Map<String, dynamic>> _allItems = [];
  List<Map<String, dynamic>> _filteredItems = [];
  final Set<String> _selectedItemIds = {};

  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = false;
  String _selectedCategory =
      'الكل'; // 'الكل', 'مسح ضوئي', 'PDF', 'صور', 'بطاقة ID'

  @override
  void initState() {
    super.initState();
    _box = Hive.box('archive_bag_box');
    _loadItems();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _loadItems() {
    final saved = _box.get(_itemsKey);
    if (saved is List) {
      _allItems = saved
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } else {
      _allItems = [];
    }
    _applyFilter();
  }

  void _onSearchChanged() {
    _applyFilter();
  }

  void _applyFilter() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      _filteredItems = _allItems.where((item) {
        final name = (item['name'] ?? '').toString().toLowerCase();
        final notes = (item['notes'] ?? '').toString().toLowerCase();
        final category = (item['category'] ?? '').toString();

        final matchesQuery =
            query.isEmpty || name.contains(query) || notes.contains(query);

        final matchesCategory =
            _selectedCategory == 'الكل' ||
            category == _selectedCategory ||
            (_selectedCategory == 'PDF' &&
                (category.contains('PDF') || name.endsWith('.pdf'))) ||
            (_selectedCategory == 'ملفات PDF' &&
                (category.contains('PDF') || name.endsWith('.pdf'))) ||
            (_selectedCategory == 'صور' &&
                (category.contains('صور') || category.contains('صورة'))) ||
            (_selectedCategory == 'مسح ضوئي' && category.contains('مسح'));

        return matchesQuery && matchesCategory;
      }).toList();
    });
  }

  Future<void> _saveItemsToHive() async {
    await _box.put(_itemsKey, _allItems);
  }

  String _formatDateTime(DateTime dt) {
    final y = dt.year;
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  /// استخراج جميع بايتات الصفحات من عنصر محفوظ
  List<Uint8List> _extractItemPageBytes(Map<String, dynamic> item) {
    final pagesRaw = item['pages'];
    if (pagesRaw is List && pagesRaw.isNotEmpty) {
      final result = <Uint8List>[];
      for (final p in pagesRaw) {
        if (p != null && p.toString().isNotEmpty) {
          try {
            result.add(base64.decode(p.toString()));
          } catch (_) {}
        }
      }
      if (result.isNotEmpty) return result;
    }
    final single = item['data']?.toString() ?? item['thumbnail']?.toString();
    if (single != null && single.isNotEmpty) {
      try {
        return [base64.decode(single)];
      } catch (_) {}
    }
    return const [];
  }

  /// فتح محرر المستندات وحفظ النتيجة في Hive (كصور متعددة الصفحات أو PDF)
  Future<void> _openEditorAndSave({
    required List<DocumentPageDraft> initialPages,
    required String initialTitle,
    required String category,
    EditorToolTab initialTab = EditorToolTab.filters,
    String? replaceItemId,
  }) async {
    if (initialPages.isEmpty || !mounted) return;

    final result = await Navigator.push<DocumentEditorResult>(
      context,
      MaterialPageRoute(
        builder: (_) => DocumentEditorScreen(
          initialPages: initialPages,
          initialTitle: initialTitle,
          category: category,
          initialTab: initialTab,
        ),
      ),
    );

    if (result == null || !mounted) return;

    final now = DateTime.now();
    final Map<String, dynamic> newItem;

    if (result.saveAsPdf && result.pdfBytes != null) {
      final pdfName = result.title.toLowerCase().endsWith('.pdf')
          ? result.title
          : '${result.title}.pdf';
      newItem = {
        'id': replaceItemId ?? now.microsecondsSinceEpoch.toString(),
        'name': pdfName,
        'category': 'ملفات PDF',
        'addedAt': now.toIso8601String(),
        'pageCount': result.renderedPages.length,
        'thumbnail': result.renderedPages.isNotEmpty
            ? base64.encode(result.renderedPages.first)
            : null,
        'data': base64.encode(result.pdfBytes!),
        'extension': 'pdf',
        'size': result.pdfBytes!.length,
      };
    } else {
      final encodedPages = result.renderedPages.map(base64.encode).toList();
      final totalBytes = result.renderedPages.fold<int>(
        0,
        (sum, b) => sum + b.length,
      );
      newItem = {
        'id': replaceItemId ?? now.microsecondsSinceEpoch.toString(),
        'name': result.title,
        'category': result.category,
        'addedAt': now.toIso8601String(),
        'pageCount': encodedPages.length,
        'thumbnail': encodedPages.first,
        'data': encodedPages.first,
        'pages': encodedPages,
        'size': totalBytes,
      };
    }

    if (replaceItemId != null) {
      final idx = _allItems.indexWhere((e) => e['id'] == replaceItemId);
      if (idx >= 0) {
        _allItems[idx] = newItem;
      } else {
        _allItems.insert(0, newItem);
      }
    } else {
      _allItems.insert(0, newItem);
    }

    await _saveItemsToHive();
    _applyFilter();
    _showSuccessSnackbar(
      result.saveAsPdf
          ? 'تم حفظ المستند بصيغة PDF بنجاح.'
          : 'تم حفظ المستند (${result.renderedPages.length} صفحة) بنجاح.',
    );
  }

  /// 1. ميزة المسح الضوئي بالكاميرا مع الفلاتر والتوقيع والطمس
  Future<void> _scanDocument() async {
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
      );
      if (photo == null) return;

      final bytes = await photo.readAsBytes();
      final now = DateTime.now();
      await _openEditorAndSave(
        initialPages: [
          DocumentPageDraft(
            id: now.microsecondsSinceEpoch.toString(),
            sourceBytes: bytes,
            filter: ScanFilterMode.autoEnhance,
          ),
        ],
        initialTitle: 'مستند ممسوح ${_formatDateTime(now)}',
        category: 'مسح ضوئي',
      );
    } catch (e) {
      if (mounted) {
        _showErrorSnackbar('تعذر إجراء المسح الضوئي: $e');
      }
    }
  }

  /// 1ب. ميزة المسح متعدد الصفحات (Batch Scan)
  Future<void> _batchScanDocuments() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.collections_rounded, color: Color(0xFF0284C7)),
                  SizedBox(width: 8),
                  Text(
                    'المسح متعدد الصفحات (Batch Scan)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'التقط أو استورد عدة صفحات لدمجها وترتيبها في مستند واحد أو ملف PDF.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const Icon(
                  Icons.camera_alt_rounded,
                  color: Color(0xFF00A896),
                ),
                title: const Text('التقاط صفحات متتالية بالكاميرا'),
                onTap: () => Navigator.pop(sheetCtx, 'camera'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.photo_library_rounded,
                  color: Color(0xFF3B82F6),
                ),
                title: const Text('اختيار عدة صور من المعرض'),
                onTap: () => Navigator.pop(sheetCtx, 'gallery'),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == null || !mounted) return;

    final drafts = <DocumentPageDraft>[];
    final now = DateTime.now();

    if (choice == 'camera') {
      bool captureMore = true;
      int index = 0;
      while (captureMore && mounted) {
        final XFile? photo = await _picker.pickImage(
          source: ImageSource.camera,
          imageQuality: 90,
        );
        if (photo == null) break;
        final bytes = await photo.readAsBytes();
        if (bytes.isNotEmpty) {
          drafts.add(
            DocumentPageDraft(
              id: '${now.microsecondsSinceEpoch}_$index',
              sourceBytes: bytes,
              filter: ScanFilterMode.autoEnhance,
            ),
          );
          index++;
        }
        if (!mounted) break;
        captureMore =
            await showDialog<bool>(
              context: context,
              builder: (ctx) => Directionality(
                textDirection: TextDirection.rtl,
                child: AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  title: Text('تم التقاط ${drafts.length} صفحة'),
                  content: const Text(
                    'هل تريد التقاط صفحة إضافية أم الانتقال للمحرر؟',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('الانتقال للمحرر'),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => Navigator.pop(ctx, true),
                      icon: const Icon(Icons.add_a_photo_rounded, size: 18),
                      label: const Text('التقاط صفحة أخرى'),
                    ),
                  ],
                ),
              ),
            ) ??
            false;
      }
    } else {
      final List<XFile> images = await _picker.pickMultiImage(imageQuality: 88);
      for (int i = 0; i < images.length; i++) {
        final bytes = await images[i].readAsBytes();
        if (bytes.isNotEmpty) {
          drafts.add(
            DocumentPageDraft(
              id: '${now.microsecondsSinceEpoch}_$i',
              sourceBytes: bytes,
              filter: ScanFilterMode.autoEnhance,
            ),
          );
        }
      }
    }

    if (drafts.isEmpty || !mounted) return;

    await _openEditorAndSave(
      initialPages: drafts,
      initialTitle: 'مستند متعدد ${_formatDateTime(now)}',
      category: 'مسح متعدد',
      initialTab: drafts.length > 1
          ? EditorToolTab.pages
          : EditorToolTab.filters,
    );
  }

  /// 2. ميزة استيراد الصور مع خيار التحرير والفلاتر أو الدمج متعدد الصفحات
  Future<void> _importImages() async {
    try {
      final List<XFile> images = await _picker.pickMultiImage(imageQuality: 88);
      if (images.isEmpty) return;

      final now = DateTime.now();

      if (images.length == 1) {
        final bytes = await images.first.readAsBytes();
        await _openEditorAndSave(
          initialPages: [
            DocumentPageDraft(
              id: now.microsecondsSinceEpoch.toString(),
              sourceBytes: bytes,
              filter: ScanFilterMode.original,
            ),
          ],
          initialTitle: 'صورة ${_formatDateTime(now)}',
          category: 'الصور',
        );
        return;
      }

      if (!mounted) return;
      final groupAsOne = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: Text('تم اختيار ${images.length} صور'),
            content: const Text(
              'هل تريد دمجها في مستند واحد متعدد الصفحات أم حفظ كل صورة بشكل منفصل؟',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('حفظ كل صورة منفصلة'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('دمج في مستند واحد'),
              ),
            ],
          ),
        ),
      );

      if (groupAsOne == null || !mounted) return;

      if (groupAsOne) {
        final drafts = <DocumentPageDraft>[];
        for (int i = 0; i < images.length; i++) {
          final bytes = await images[i].readAsBytes();
          if (bytes.isNotEmpty) {
            drafts.add(
              DocumentPageDraft(
                id: '${now.microsecondsSinceEpoch}_$i',
                sourceBytes: bytes,
                filter: ScanFilterMode.original,
              ),
            );
          }
        }
        await _openEditorAndSave(
          initialPages: drafts,
          initialTitle: 'صور مجمعة ${_formatDateTime(now)}',
          category: 'مسح متعدد',
        );
      } else {
        setState(() => _isLoading = true);
        for (int i = 0; i < images.length; i++) {
          final img = images[i];
          final bytes = await img.readAsBytes();
          final docName = 'صورة ${_formatDateTime(now)}_${i + 1}';
          final id = '${now.microsecondsSinceEpoch}_$i';

          _allItems.insert(0, {
            'id': id,
            'name': docName,
            'category': 'الصور',
            'addedAt': now.toIso8601String(),
            'pageCount': 1,
            'thumbnail': base64.encode(bytes),
            'data': base64.encode(bytes),
            'pages': [base64.encode(bytes)],
            'sourcePath': img.path,
            'size': bytes.length,
          });
        }

        await _saveItemsToHive();
        _applyFilter();

        if (mounted) {
          setState(() => _isLoading = false);
          _showSuccessSnackbar(
            'تم استيراد ${images.length} صورة وحفظها محلياً.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorSnackbar('خطأ أثناء استيراد الصور: $e');
      }
    }
  }

  /// 3. ميزة استيراد الملفات وPDF (Import Files)
  Future<void> _importFiles() async {
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'doc', 'docx', 'txt', 'png', 'jpg', 'jpeg'],
      );
      if (pickedFiles.isEmpty) return;

      setState(() => _isLoading = true);
      final now = DateTime.now();

      for (int i = 0; i < pickedFiles.length; i++) {
        final file = pickedFiles[i];
        final bytes = await file.xFile.readAsBytes();
        if (bytes.isEmpty) continue;

        final ext = (file.extension ?? '').toLowerCase();
        final isPdf = ext == 'pdf';
        final isImage = ['png', 'jpg', 'jpeg'].contains(ext);
        final category = isPdf ? 'ملفات PDF' : (isImage ? 'الصور' : 'مستندات');

        _allItems.insert(0, {
          'id': '${now.microsecondsSinceEpoch}_$i',
          'name': file.name,
          'category': category,
          'addedAt': now.toIso8601String(),
          'pageCount': isPdf ? 1 : 1,
          'thumbnail': isImage ? base64.encode(bytes) : null,
          'data': base64.encode(bytes),
          'sourcePath': file.path,
          'size': bytes.length,
          'extension': ext,
        });
      }

      await _saveItemsToHive();
      _applyFilter();

      if (mounted) {
        setState(() => _isLoading = false);
        _showSuccessSnackbar('تم استيراد الملفات وحفظها محلياً بنجاح.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorSnackbar('تعذر استيراد الملف: $e');
      }
    }
  }

  /// 4. ميزة بطاقة ID (ID Card Scanner)
  Future<void> _scanIdCard() async {
    await showDialog(
      context: context,
      builder: (dialogCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.badge_rounded, color: Color(0xFF00B4D8)),
              SizedBox(width: 8),
              Text(
                'مسح بطاقة الهوية / بطاقة العمل',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: const Text(
            'سيتم توجيهك لالتقاط صورة للوجه الأمامي ثم الوجه الخلفي لبطاقة الهوية ودمجهما في مستند رسمي واحد محفوظ محلياً.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogCtx);
                _performIdCardCapture();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00B4D8),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('بدء المسح الآن'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _performIdCardCapture() async {
    try {
      final front = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
      );
      if (front == null) return;

      if (!mounted) return;
      _showSuccessSnackbar(
        'تم التقاط الوجه الأمامي! الرجاء الآن التقاط الوجه الخلفي.',
      );

      final back = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
      );
      setState(() => _isLoading = true);

      final frontBytes = await front.readAsBytes();
      final Uint8List cardBytes;
      if (back != null) {
        final backBytes = await back.readAsBytes();
        cardBytes = await DocumentScannerService.combineIdCardImages(
          frontBytes,
          backBytes,
        );
      } else {
        cardBytes = frontBytes;
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      final now = DateTime.now();
      await _openEditorAndSave(
        initialPages: [
          DocumentPageDraft(
            id: now.microsecondsSinceEpoch.toString(),
            sourceBytes: cardBytes,
            filter: ScanFilterMode.autoEnhance,
          ),
        ],
        initialTitle: 'بطاقة ID - ${_formatDateTime(now)}',
        category: 'بطاقة ID',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorSnackbar('خطأ أثناء مسح بطاقة الهوية: $e');
      }
    }
  }

  Future<void> _saveTextItemToArchive(
    String title,
    String category,
    String content,
  ) async {
    final now = DateTime.now();
    final name = title.trim().isNotEmpty
        ? title.trim()
        : 'نص ${_formatDateTime(now)}';
    final bytes = utf8.encode(content);
    _allItems.insert(0, {
      'id': now.microsecondsSinceEpoch.toString(),
      'name': name,
      'category': category,
      'addedAt': now.toIso8601String(),
      'pageCount': 1,
      'notes': content,
      'data': base64.encode(bytes),
      'size': bytes.length,
    });
    await _saveItemsToHive();
    _applyFilter();
  }

  Future<void> _openOcrTranslator({
    int initialTabIndex = 0,
    Uint8List? initialImageBytes,
    String? initialText,
    bool autoRunOcr = false,
    bool autoTranslateAfterOcr = false,
  }) async {
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OcrTranslatorScreen(
          initialTabIndex: initialTabIndex,
          initialImageBytes: initialImageBytes,
          initialText: initialText,
          autoRunOcr: autoRunOcr,
          autoTranslateAfterOcr: autoTranslateAfterOcr,
          onSaveToArchive: _saveTextItemToArchive,
        ),
      ),
    );
  }

  Future<void> _captureAndOpenOcrTranslator({
    required ImageSource source,
    required int tabIndex,
    required bool autoTranslate,
  }) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        imageQuality: 92,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;

      await _openOcrTranslator(
        initialTabIndex: tabIndex,
        initialImageBytes: bytes,
        autoRunOcr: true,
        autoTranslateAfterOcr: autoTranslate,
      );
    } catch (e) {
      _showErrorSnackbar('تعذر فتح الكاميرا أو اختيار الصورة: $e');
    }
  }

  /// 5. ميزة استخراج النص من الصور (تصوير مباشر / من الجهاز / PDF / يدوي)
  Future<void> _extractTextDialog() async {
    final latestDoc = _allItems.isNotEmpty ? _allItems.first : null;

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.text_fields_rounded,
                    color: Color(0xFF10B981),
                    size: 24,
                  ),
                  SizedBox(width: 10),
                  Text(
                    'استخراج النص (OCR)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'استخرج النص العربي أو الإنجليزي مباشرة من الصور أو المستندات مع إمكانية الترجمة الفورية.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(
                  Icons.camera_alt_rounded,
                  color: Color(0xFF00A896),
                ),
                title: const Text('تصوير مباشر بالكاميرا واستخراج النص'),
                onTap: () => Navigator.pop(sheetCtx, 'camera'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.photo_library_rounded,
                  color: Color(0xFF3B82F6),
                ),
                title: const Text('اختيار صورة من الجهاز واستخراج النص'),
                onTap: () => Navigator.pop(sheetCtx, 'gallery'),
              ),
              if (latestDoc != null)
                ListTile(
                  leading: const Icon(
                    Icons.description_outlined,
                    color: Color(0xFF4F46E5),
                  ),
                  title: const Text('استخراج من أحدث مستند في الحقيبة'),
                  subtitle: Text(latestDoc['name']?.toString() ?? ''),
                  onTap: () => Navigator.pop(sheetCtx, 'latest'),
                ),
              ListTile(
                leading: const Icon(
                  Icons.edit_note_rounded,
                  color: Color(0xFF10B981),
                ),
                title: const Text('كتابة أو لصق نص يدوياً'),
                onTap: () => Navigator.pop(sheetCtx, 'manual'),
              ),
            ],
          ),
        ),
      ),
    );

    if (action == null || !mounted) return;

    if (action == 'camera') {
      await _captureAndOpenOcrTranslator(
        source: ImageSource.camera,
        tabIndex: 0,
        autoTranslate: false,
      );
    } else if (action == 'gallery') {
      await _captureAndOpenOcrTranslator(
        source: ImageSource.gallery,
        tabIndex: 0,
        autoTranslate: false,
      );
    } else if (action == 'latest' && latestDoc != null) {
      final cat = (latestDoc['category'] ?? '').toString();
      final name = (latestDoc['name'] ?? '').toString().toLowerCase();
      if (cat.contains('PDF') || name.endsWith('.pdf')) {
        final raw = latestDoc['data']?.toString();
        if (raw != null && raw.isNotEmpty) {
          try {
            final pdfBytes = base64.decode(raw);
            final extracted =
                await OcrTranslatorService.extractTextFromPdfBytes(pdfBytes);
            await _openOcrTranslator(
              initialTabIndex: 0,
              initialText: extracted,
            );
            return;
          } catch (e) {
            _showErrorSnackbar('تعذر استخراج النص من PDF: $e');
            return;
          }
        }
      }
      final pages = _extractItemPageBytes(latestDoc);
      if (pages.isNotEmpty) {
        await _openOcrTranslator(
          initialTabIndex: 0,
          initialImageBytes: pages.first,
          autoRunOcr: true,
        );
      } else {
        await _openOcrTranslator(
          initialTabIndex: 0,
          initialText: latestDoc['notes']?.toString() ?? '',
        );
      }
    } else if (action == 'manual') {
      await _showManualTextDialog();
    }
  }

  Future<void> _showManualTextDialog() async {
    final titleController = TextEditingController();
    final textController = TextEditingController();

    await showDialog(
      context: context,
      builder: (dialogCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.text_fields_rounded, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text(
                'تدوين النص والملاحظات',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'عنوان المستند النصي',
                    hintText: 'مثال: ملاحظات كشف الصيانة الميدانية',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: textController,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'النص / الملاحظات',
                    hintText: 'اكتب أو الصق النص هنا ليتم حفظه محلياً...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () async {
                final txt = textController.text.trim();
                if (txt.isEmpty) return;
                Navigator.pop(dialogCtx);
                await _saveTextItemToArchive(
                  titleController.text.trim(),
                  'استخراج النص',
                  txt,
                );
                _showSuccessSnackbar('تم حفظ النص بنجاح.');
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              child: const Text('حفظ محلياً'),
            ),
          ],
        ),
      ),
    );
  }

  /// 6. ميزة التوقيع الإلكتروني وطمس البيانات الحساسة (Mosaic)
  Future<void> _openSignatureAndRedactionSheet() async {
    final imageDocs = _allItems.where((item) {
      final cat = (item['category'] ?? '').toString();
      final name = (item['name'] ?? '').toString().toLowerCase();
      return !cat.contains('PDF') &&
          !name.endsWith('.pdf') &&
          _extractItemPageBytes(item).isNotEmpty;
    }).toList();

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.draw_rounded, color: Color(0xFF0369A1), size: 24),
                  SizedBox(width: 10),
                  Text(
                    'التوقيع الإلكتروني وطمس البيانات',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (imageDocs.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.edit_document,
                    color: Color(0xFF0284C7),
                  ),
                  title: const Text('توقيع أو طمس أحدث مستند محفوظ'),
                  subtitle: Text(imageDocs.first['name']?.toString() ?? ''),
                  onTap: () => Navigator.pop(sheetCtx, 'latest'),
                ),
              ListTile(
                leading: const Icon(
                  Icons.photo_library_rounded,
                  color: Color(0xFF10B981),
                ),
                title: const Text('اختيار صورة من المعرض للتوقيع والطمس'),
                onTap: () => Navigator.pop(sheetCtx, 'gallery'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.note_add_rounded,
                  color: Color(0xFF8B5CF6),
                ),
                title: const Text('إنشاء صفحة توقيع بيضاء جديدة'),
                onTap: () => Navigator.pop(sheetCtx, 'blank'),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == null || !mounted) return;
    final now = DateTime.now();

    if (choice == 'latest' && imageDocs.isNotEmpty) {
      await _editExistingImageItem(
        imageDocs.first,
        initialTab: EditorToolTab.signature,
      );
    } else if (choice == 'gallery') {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      await _openEditorAndSave(
        initialPages: [
          DocumentPageDraft(
            id: now.microsecondsSinceEpoch.toString(),
            sourceBytes: bytes,
            filter: ScanFilterMode.original,
          ),
        ],
        initialTitle: 'مستند موقع ${_formatDateTime(now)}',
        category: 'توقيع ومستند',
        initialTab: EditorToolTab.signature,
      );
    } else if (choice == 'blank') {
      final blank = await DocumentScannerService.createBlankSignatureCanvas();
      await _openEditorAndSave(
        initialPages: [
          DocumentPageDraft(
            id: now.microsecondsSinceEpoch.toString(),
            sourceBytes: blank,
            filter: ScanFilterMode.original,
          ),
        ],
        initialTitle: 'توقيع ${_formatDateTime(now)}',
        category: 'توقيع ومستند',
        initialTab: EditorToolTab.signature,
      );
    }
  }

  Future<void> _editExistingImageItem(
    Map<String, dynamic> item, {
    EditorToolTab initialTab = EditorToolTab.filters,
  }) async {
    final pageBytesList = _extractItemPageBytes(item);
    if (pageBytesList.isEmpty) {
      _showErrorSnackbar('هذا العنصر لا يحتوي على صور قابلة للتحرير.');
      return;
    }

    final drafts = <DocumentPageDraft>[];
    for (int i = 0; i < pageBytesList.length; i++) {
      drafts.add(
        DocumentPageDraft(
          id: '${item['id']}_$i',
          sourceBytes: pageBytesList[i],
          filter: ScanFilterMode.original,
        ),
      );
    }

    await _openEditorAndSave(
      initialPages: drafts,
      initialTitle: item['name']?.toString() ?? 'مستند',
      category: item['category']?.toString() ?? 'مسح ضوئي',
      initialTab: initialTab,
      replaceItemId: item['id']?.toString(),
    );
  }

  /// تحويل أي مستند صور إلى ملف PDF حقيقي وحفظه في الحقيبة
  Future<void> _convertItemToPdf(Map<String, dynamic> item) async {
    final pages = _extractItemPageBytes(item);
    if (pages.isEmpty) {
      _showErrorSnackbar('لا توجد صور لتحويلها إلى PDF.');
      return;
    }
    setState(() => _isLoading = true);
    try {
      final pdfBytes = await DocumentScannerService.createPdfFromPages(pages);
      final now = DateTime.now();
      final baseName = (item['name']?.toString() ?? 'مستند').replaceAll(
        RegExp(r'\.(png|jpg|jpeg|pdf)$', caseSensitive: false),
        '',
      );
      _allItems.insert(0, {
        'id': now.microsecondsSinceEpoch.toString(),
        'name': '$baseName.pdf',
        'category': 'ملفات PDF',
        'addedAt': now.toIso8601String(),
        'pageCount': pages.length,
        'thumbnail': base64.encode(pages.first),
        'data': base64.encode(pdfBytes),
        'extension': 'pdf',
        'size': pdfBytes.length,
      });
      await _saveItemsToHive();
      _applyFilter();
      if (mounted) {
        setState(() => _isLoading = false);
        _showSuccessSnackbar(
          'تم تحويل المستند إلى PDF (${pages.length} صفحة) وحفظه.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorSnackbar('تعذر التحويل إلى PDF: $e');
      }
    }
  }

  /// 7. ميزة أدوات PDF (PDF Tools)
  Future<void> _openPdfTools() async {
    final convertibleDocs = _allItems.where((item) {
      final cat = (item['category'] ?? '').toString();
      final name = (item['name'] ?? '').toString().toLowerCase();
      return !cat.contains('PDF') &&
          !name.endsWith('.pdf') &&
          _extractItemPageBytes(item).isNotEmpty;
    }).toList();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.picture_as_pdf_rounded,
                    color: Color(0xFFEF4444),
                    size: 24,
                  ),
                  SizedBox(width: 10),
                  Text(
                    'أدوات PDF',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (convertibleDocs.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.picture_as_pdf_rounded,
                    color: Color(0xFF00A896),
                  ),
                  title: const Text('تحويل أحدث مستند ممسوح إلى PDF'),
                  subtitle: Text(
                    convertibleDocs.first['name']?.toString() ?? '',
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _convertItemToPdf(convertibleDocs.first);
                  },
                ),
              ListTile(
                leading: const Icon(
                  Icons.file_open_rounded,
                  color: Color(0xFFEF4444),
                ),
                title: const Text('استيراد ملف PDF وعرضه'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _importFiles();
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.picture_as_pdf_outlined,
                  color: Colors.indigo,
                ),
                title: const Text('عرض ملفات PDF المؤرشفة فقط'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  setState(() => _selectedCategory = 'PDF');
                  _applyFilter();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 8. عرض الكل وفلترة الفئات
  Future<void> _openAllCategoriesSheet() async {
    final categories = [
      'الكل',
      'مسح ضوئي',
      'مسح متعدد',
      'ملفات PDF',
      'الصور',
      'بطاقة ID',
      'توقيع ومستند',
      'استخراج النص',
    ];
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'تصفية المستندات حسب التصنيف:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: categories.map((cat) {
                  final isSelected = _selectedCategory == cat;
                  return ChoiceChip(
                    label: Text(cat),
                    selected: isSelected,
                    onSelected: (val) {
                      Navigator.pop(sheetCtx);
                      setState(() => _selectedCategory = val ? cat : 'الكل');
                      _applyFilter();
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  /// فتح واستعراض المستند
  Future<void> _openItem(Map<String, dynamic> item) async {
    final encoded = item['data']?.toString() ?? item['thumbnail']?.toString();
    final path = item['sourcePath']?.toString() ?? item['path']?.toString();
    Uint8List? bytes;

    if (encoded != null && encoded.isNotEmpty) {
      try {
        bytes = base64.decode(encoded);
      } catch (_) {}
    } else if (path != null && await File(path).exists()) {
      bytes = await File(path).readAsBytes();
    }

    if (bytes == null || bytes.isEmpty) {
      if (item['notes'] != null && item['notes'].toString().isNotEmpty) {
        _viewNotesDialog(
          item['name']?.toString() ?? 'نص',
          item['notes'].toString(),
        );
        return;
      }
      _showErrorSnackbar('الملف غير متوفر في مساحة التخزين.');
      return;
    }

    final cat = (item['category'] ?? '').toString();
    final name = (item['name'] ?? '').toString().toLowerCase();

    // إذا كان ملف PDF
    if (cat.contains('PDF') || name.endsWith('.pdf')) {
      final guide = TechnicianGuideItem(
        id: item['id'].toString(),
        title: item['name']?.toString() ?? 'مستند PDF',
        category: 'الحقيبة',
        fileName: item['name']?.toString() ?? 'doc.pdf',
        fileSizeBytes: bytes.length,
        isDownloaded: true,
        uploadDate:
            DateTime.tryParse(item['addedAt']?.toString() ?? '') ??
            DateTime.now(),
        base64Pdf: base64.encode(bytes),
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TechnicianGuideViewerScreen(guide: guide),
        ),
      );
      return;
    }

    // إذا كان صورة أو مستند متعدد الصفحات
    final pageList = _extractItemPageBytes(item);
    final displayPages = pageList.isNotEmpty ? pageList : [bytes];
    int activePage = 0;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(14),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Container(
                constraints: const BoxConstraints(
                  maxWidth: 640,
                  maxHeight: 680,
                ),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            displayPages.length > 1
                                ? 'صفحة ${activePage + 1} من ${displayPages.length}'
                                : (item['name']?.toString() ??
                                      'معاينة المستند'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _editExistingImageItem(item);
                              },
                              icon: const Icon(
                                Icons.edit_rounded,
                                color: Colors.lightBlueAccent,
                                size: 18,
                              ),
                              label: const Text(
                                'تحرير / توقيع',
                                style: TextStyle(
                                  color: Colors.lightBlueAccent,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Expanded(
                      child: PageView.builder(
                        itemCount: displayPages.length,
                        onPageChanged: (idx) =>
                            setDialogState(() => activePage = idx),
                        itemBuilder: (_, idx) => InteractiveViewer(
                          child: Image.memory(
                            displayPages[idx],
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _viewNotesDialog(String title, String text) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: SingleChildScrollView(
            child: Text(
              text,
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  /// مشاركة المستند (كمرفق ملف حقيقي عند توفره)
  Future<void> _shareItem(Map<String, dynamic> item) async {
    try {
      final path = item['sourcePath']?.toString();
      if (path != null && await File(path).exists()) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path)],
            text: 'مستند: ${item['name']}',
            subject: item['name']?.toString(),
          ),
        );
        return;
      }

      final encoded = item['data']?.toString();
      if (encoded != null && encoded.isNotEmpty) {
        final bytes = base64.decode(encoded);
        final tempDir = await getTemporaryDirectory();
        final isPdf =
            (item['category'] ?? '').toString().contains('PDF') ||
            (item['name'] ?? '').toString().toLowerCase().endsWith('.pdf');
        final ext = isPdf ? 'pdf' : 'png';
        final safeName = (item['name']?.toString() ?? 'document').replaceAll(
          RegExp(r'[^\w\u0600-\u06FF\-\. ]'),
          '_',
        );
        final fileName = safeName.toLowerCase().endsWith('.$ext')
            ? safeName
            : '$safeName.$ext';
        final tempFile = File(
          '${tempDir.path}${Platform.pathSeparator}$fileName',
        );
        await tempFile.writeAsBytes(bytes, flush: true);

        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(tempFile.path)],
            text: 'مستند: ${item['name']}',
            subject: item['name']?.toString(),
          ),
        );
        return;
      }

      await SharePlus.instance.share(
        ShareParams(
          text: 'مستند محفوظ: ${item['name']}\n${item['notes'] ?? ''}',
          subject: item['name']?.toString(),
        ),
      );
    } catch (e) {
      _showErrorSnackbar('تعذرت المشاركة: $e');
    }
  }

  /// حذف المستند المحدد
  Future<void> _deleteItem(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('حذف المستند'),
          content: Text(
            'هل أنت متأكد من حذف "${item['name']}" من التخزين المحلي؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      _allItems.removeWhere((e) => e['id'] == item['id']);
      _selectedItemIds.remove(item['id']);
      await _saveItemsToHive();
      _applyFilter();
      _showSuccessSnackbar('تم حذف المستند بنجاح.');
    }
  }

  /// حذف العناصر المحددة
  Future<void> _deleteSelected() async {
    if (_selectedItemIds.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('حذف المستندات المحددة'),
          content: Text(
            'هل أنت متأكد من حذف ${_selectedItemIds.length} مستندات محددة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('حذف الكل'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      _allItems.removeWhere((e) => _selectedItemIds.contains(e['id']));
      _selectedItemIds.clear();
      await _saveItemsToHive();
      _applyFilter();
      _showSuccessSnackbar('تم حذف المستندات المحددة.');
    }
  }

  void _showSuccessSnackbar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(msg),
        ),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showErrorSnackbar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(msg),
        ),
        backgroundColor: const Color(0xFFEF4444),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFF8FAFC),
        body: SafeArea(
          child: Column(
            children: [
              // 1. شريط البحث والأيقونات العلوية (Top Header Bar)
              _buildTopHeaderBar(isDark),

              // المحتوى القابل للتمرير
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async => _loadItems(),
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 2. شبكة الأدوات والميزات السريعة (Quick Tools Grid)
                        _buildQuickToolsGrid(isDark),

                        const SizedBox(height: 14),

                        // 2ب. بطاقة المترجم الفوري (إنجليزي ⇄ عربي: نصوص، صور، تصوير مباشر)
                        _buildQuickTranslatorCard(isDark, primary),

                        const SizedBox(height: 20),

                        // 3. قسم "الأخيرة" مع زر "عرض الكل >"
                        _buildRecentHeader(isDark, primary),

                        const SizedBox(height: 10),

                        // 4. قائمة المستندات الأخيرة المحفوظة في Hive
                        _buildRecentDocumentsList(isDark, primary),

                        const SizedBox(height: 80), // فراغ لزر الكاميرا العائم
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // الزر العائم للكاميرا والمسح الضوئي (Floating Action Button)
        floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
        floatingActionButton: FloatingActionButton(
          onPressed: _scanDocument,
          backgroundColor: const Color(0xFF00A896),
          elevation: 6,
          shape: const CircleBorder(),
          tooltip: 'المسح الضوئي بالكاميرا',
          child: const Icon(
            Icons.camera_alt_rounded,
            color: Colors.white,
            size: 28,
          ),
        ),
      ),
    );
  }

  /// بطاقة المترجم الفوري السريع (إنجليزي ⇄ عربي)
  Widget _buildQuickTranslatorCard(bool isDark, Color primary) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.translate_rounded,
                  color: Color(0xFF4F46E5),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'المترجم الفوري (إنجليزي ⇄ عربي)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'ترجمة النصوص والصور والتصوير المباشر',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark ? Colors.white60 : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _captureAndOpenOcrTranslator(
                    source: ImageSource.camera,
                    tabIndex: 1,
                    autoTranslate: true,
                  ),
                  icon: const Icon(Icons.camera_alt_rounded, size: 16),
                  label: const Text(
                    'تصوير وترجمة',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _captureAndOpenOcrTranslator(
                    source: ImageSource.gallery,
                    tabIndex: 1,
                    autoTranslate: true,
                  ),
                  icon: const Icon(Icons.image_search_rounded, size: 16),
                  label: const Text(
                    'ترجمة صورة',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _openOcrTranslator(initialTabIndex: 1),
                  icon: const Icon(Icons.text_fields_rounded, size: 16),
                  label: const Text(
                    'ترجمة نص',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 1. بناء الشريط العلوي (التاج، السحابة، مربع البحث)
  Widget _buildTopHeaderBar(bool isDark) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // أيقونة التاج الذهبي
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.military_tech_rounded,
              color: Color(0xFFF59E0B),
              size: 22,
            ),
          ),
          const SizedBox(width: 8),

          // أيقونة السحابة الزرقاء
          IconButton(
            tooltip: 'المزامنة السحابية',
            icon: const Icon(
              Icons.cloud_rounded,
              color: Color(0xFF3B82F6),
              size: 24,
            ),
            onPressed: () {
              _showSuccessSnackbar(
                'جميع مستنداتك محفوظة محلياً في Hive بنجاح.',
              );
            },
          ),
          const SizedBox(width: 8),

          // مربع البحث (Search Bar)
          Expanded(
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: TextField(
                controller: _searchController,
                textAlignVertical: TextAlignVertical.center,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'بحث في المستندات...',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: isDark
                        ? const Color(0xFF64748B)
                        : const Color(0xFF94A3B8),
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 16),
                          onPressed: () => _searchController.clear(),
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 2. بناء شبكة الأدوات السريعة (8 أدوات متكاملة)
  Widget _buildQuickToolsGrid(bool isDark) {
    final tools = [
      _QuickToolItem(
        title: 'مسح ضوئي',
        icon: Icons.document_scanner_outlined,
        color: const Color(0xFF00A896),
        onTap: _scanDocument,
      ),
      _QuickToolItem(
        title: 'مسح متعدد',
        icon: Icons.collections_rounded,
        color: const Color(0xFF0284C7),
        onTap: _batchScanDocuments,
      ),
      _QuickToolItem(
        title: 'بطاقة ID',
        icon: Icons.badge_rounded,
        color: const Color(0xFF00B4D8),
        onTap: _scanIdCard,
      ),
      _QuickToolItem(
        title: 'توقيع وطمس',
        icon: Icons.draw_rounded,
        color: const Color(0xFF8B5CF6),
        onTap: _openSignatureAndRedactionSheet,
      ),
      _QuickToolItem(
        title: 'أدوات PDF',
        icon: Icons.picture_as_pdf_rounded,
        color: const Color(0xFFEF4444),
        onTap: _openPdfTools,
      ),
      _QuickToolItem(
        title: 'استيراد صور',
        icon: Icons.image_rounded,
        color: const Color(0xFF3B82F6),
        onTap: _importImages,
      ),
      _QuickToolItem(
        title: 'استيراد ملفات',
        icon: Icons.drive_folder_upload_rounded,
        color: const Color(0xFF4F46E5),
        onTap: _importFiles,
      ),
      _QuickToolItem(
        title: 'استخراج النص',
        icon: Icons.text_fields_rounded,
        color: const Color(0xFF10B981),
        onTap: _extractTextDialog,
      ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final crossAxisCount = (constraints.maxWidth / 90).floor().clamp(
            2,
            8,
          );
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tools.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              mainAxisSpacing: 14,
              crossAxisSpacing: 8,
              childAspectRatio: 0.9,
            ),
            itemBuilder: (context, index) {
              final tool = tools[index];
              return InkWell(
                onTap: tool.onTap,
                borderRadius: BorderRadius.circular(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      height: 48,
                      width: 48,
                      decoration: BoxDecoration(
                        color: tool.color.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(tool.icon, color: tool.color, size: 24),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tool.title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// 3. ترويسة قسم "الأخيرة"
  Widget _buildRecentHeader(bool isDark, Color primary) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            const Text(
              'الأخيرة',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${_filteredItems.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: primary,
                ),
              ),
            ),
          ],
        ),

        // أزرار التحكم الجماعي أو عرض الكل
        if (_selectedItemIds.isNotEmpty)
          Row(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.delete_sweep_rounded,
                  color: Colors.red,
                  size: 22,
                ),
                tooltip: 'حذف المحدد (${_selectedItemIds.length})',
                onPressed: _deleteSelected,
              ),
              TextButton(
                onPressed: () => setState(() => _selectedItemIds.clear()),
                child: const Text(
                  'إلغاء التحديد',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          )
        else
          InkWell(
            onTap: _openAllCategoriesSheet,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  Text(
                    _selectedCategory == 'الكل'
                        ? 'عرض الكل'
                        : _selectedCategory,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  Icon(
                    Icons.chevron_left_rounded,
                    size: 18,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// 4. بناء قائمة المستندات الأخيرة
  Widget _buildRecentDocumentsList(bool isDark, Color primary) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_filteredItems.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(36),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          children: [
            Icon(
              Icons.folder_open_rounded,
              size: 54,
              color: isDark ? Colors.white30 : Colors.grey.shade300,
            ),
            const SizedBox(height: 12),
            Text(
              'لا توجد مستندات بعد في الحقيبة',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white70 : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'اضغط على زر الكاميرا لمسح مستند أو استورد من الأدوات بالأعلى',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.white38 : Colors.grey.shade500,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _filteredItems.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = _filteredItems[index];
        final id = item['id']?.toString() ?? '$index';
        final isSelected = _selectedItemIds.contains(id);
        return _buildDocumentCard(item, id, isSelected, isDark, primary);
      },
    );
  }

  /// بطاقة المستند الفردية (كما في تصميم الصورة)
  Widget _buildDocumentCard(
    Map<String, dynamic> item,
    String id,
    bool isSelected,
    bool isDark,
    Color primary,
  ) {
    final title = item['name']?.toString() ?? 'مستند بدون اسم';
    final pageCount = item['pageCount'] ?? 1;
    final addedAtStr = item['addedAt']?.toString() ?? '';
    final addedAt = DateTime.tryParse(addedAtStr) ?? DateTime.now();
    final formattedDate = _formatDateTime(addedAt);
    final thumbnailBase64 = item['thumbnail']?.toString();

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
        border: Border.all(
          color: isSelected
              ? primary
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: isSelected ? 1.8 : 1.0,
        ),
      ),
      child: Column(
        children: [
          // الجزء العلوي: خانة الاختيار + العنوان والتاريخ + الصورة المصغرة
          InkWell(
            onTap: () => _openItem(item),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // مربع الاختيار (Checkbox)
                  Checkbox(
                    value: isSelected,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                    activeColor: primary,
                    onChanged: (val) {
                      setState(() {
                        if (val == true) {
                          _selectedItemIds.add(id);
                        } else {
                          _selectedItemIds.remove(id);
                        }
                      });
                    },
                  ),

                  const SizedBox(width: 4),

                  // العنوان والتفاصيل
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              formattedDate,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '|  $pageCount 📄',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 10),

                  // الصورة المصغرة (Thumbnail)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      height: 64,
                      width: 52,
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      child:
                          thumbnailBase64 != null && thumbnailBase64.isNotEmpty
                          ? Image.memory(
                              base64.decode(thumbnailBase64),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.description_outlined,
                                color: Colors.grey,
                              ),
                            )
                          : Center(
                              child: Icon(
                                (item['category'] == 'ملفات PDF')
                                    ? Icons.picture_as_pdf_rounded
                                    : Icons.description_rounded,
                                color: primary,
                                size: 28,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const Divider(height: 1, thickness: 0.8),

          // شريط الأزرار والإجراءات السريعة بالأسفل
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildActionButton(
                  icon: Icons.share_outlined,
                  label: 'مشاركة',
                  onTap: () => _shareItem(item),
                  isDark: isDark,
                ),
                if (!(item['category'] ?? '').toString().contains('PDF') &&
                    !(item['name'] ?? '').toString().toLowerCase().endsWith(
                      '.pdf',
                    ) &&
                    _extractItemPageBytes(item).isNotEmpty) ...[
                  _buildActionButton(
                    icon: Icons.draw_rounded,
                    label: 'تحرير',
                    color: const Color(0xFF0284C7),
                    onTap: () => _editExistingImageItem(item),
                    isDark: isDark,
                  ),
                  _buildActionButton(
                    icon: Icons.picture_as_pdf_rounded,
                    label: 'PDF',
                    color: const Color(0xFF00A896),
                    onTap: () => _convertItemToPdf(item),
                    isDark: isDark,
                  ),
                ],
                _buildActionButton(
                  icon: Icons.visibility_outlined,
                  label: 'عرض',
                  onTap: () => _openItem(item),
                  isDark: isDark,
                ),
                _buildActionButton(
                  icon: Icons.delete_outline_rounded,
                  label: 'حذف',
                  color: Colors.red.shade400,
                  onTap: () => _deleteItem(item),
                  isDark: isDark,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required bool isDark,
    Color? color,
  }) {
    final effectiveColor =
        color ?? (isDark ? Colors.white70 : const Color(0xFF475569));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: effectiveColor),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: effectiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickToolItem {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  _QuickToolItem({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}
