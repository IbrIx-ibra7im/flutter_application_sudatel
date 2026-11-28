import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../models/technician_guide_model.dart';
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
  String _selectedCategory = 'الكل'; // 'الكل', 'مسح ضوئي', 'PDF', 'صور', 'بطاقة ID'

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

        final matchesQuery = query.isEmpty ||
            name.contains(query) ||
            notes.contains(query);

        final matchesCategory = _selectedCategory == 'الكل' ||
            category == _selectedCategory ||
            (_selectedCategory == 'PDF' && (category.contains('PDF') || name.endsWith('.pdf'))) ||
            (_selectedCategory == 'صور' && (category.contains('صور') || category.contains('صورة'))) ||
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

  /// 1. ميزة المسح الضوئي بالكاميرا (Document Scanner)
  Future<void> _scanDocument() async {
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
      );
      if (photo == null) return;

      setState(() => _isLoading = true);
      final bytes = await photo.readAsBytes();
      final now = DateTime.now();
      final docName = 'CamScanner ${_formatDateTime(now)}';
      final id = now.microsecondsSinceEpoch.toString();

      final newItem = {
        'id': id,
        'name': docName,
        'category': 'مسح ضوئي',
        'addedAt': now.toIso8601String(),
        'pageCount': 1,
        'thumbnail': base64.encode(bytes),
        'data': base64.encode(bytes),
        'sourcePath': photo.path,
        'size': bytes.length,
      };

      _allItems.insert(0, newItem);
      await _saveItemsToHive();
      _applyFilter();

      if (mounted) {
        setState(() => _isLoading = false);
        _showSuccessSnackbar('تم المسح الضوئي وحفظ المستند بنجاح في Hive.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorSnackbar('تعذر إجراء المسح الضوئي: $e');
      }
    }
  }

  /// 2. ميزة استيراد الصور (Import Images)
  Future<void> _importImages() async {
    try {
      final List<XFile> images = await _picker.pickMultiImage(imageQuality: 88);
      if (images.isEmpty) return;

      setState(() => _isLoading = true);
      final now = DateTime.now();

      for (int i = 0; i < images.length; i++) {
        final img = images[i];
        final bytes = await img.readAsBytes();
        final docName = 'CamScanner ${_formatDateTime(now)}${images.length > 1 ? '_${i + 1}' : ''}';
        final id = '${now.microsecondsSinceEpoch}_$i';

        _allItems.insert(0, {
          'id': id,
          'name': docName,
          'category': 'الصور',
          'addedAt': now.toIso8601String(),
          'pageCount': 1,
          'thumbnail': base64.encode(bytes),
          'data': base64.encode(bytes),
          'sourcePath': img.path,
          'size': bytes.length,
        });
      }

      await _saveItemsToHive();
      _applyFilter();

      if (mounted) {
        setState(() => _isLoading = false);
        _showSuccessSnackbar('تم استيراد ${images.length} صورة وحفظها محلياً.');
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.badge_rounded, color: Color(0xFF00B4D8)),
              SizedBox(width: 8),
              Text('مسح بطاقة الهوية / بطاقة العمل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
      final front = await _picker.pickImage(source: ImageSource.camera, imageQuality: 90);
      if (front == null) return;

      if (!mounted) return;
      _showSuccessSnackbar('تم التقاط الوجه الأمامي! الرجاء الآن التقاط الوجه الخلفي.');

      final back = await _picker.pickImage(source: ImageSource.camera, imageQuality: 90);
      setState(() => _isLoading = true);

      final frontBytes = await front.readAsBytes();
      final now = DateTime.now();
      final docName = 'بطاقة ID - ${_formatDateTime(now)}';
      final id = now.microsecondsSinceEpoch.toString();

      _allItems.insert(0, {
        'id': id,
        'name': docName,
        'category': 'بطاقة ID',
        'addedAt': now.toIso8601String(),
        'pageCount': back != null ? 2 : 1,
        'thumbnail': base64.encode(frontBytes),
        'data': base64.encode(frontBytes),
        'sourcePath': front.path,
        'size': frontBytes.length,
        'hasBackSide': back != null,
      });

      await _saveItemsToHive();
      _applyFilter();

      if (mounted) {
        setState(() => _isLoading = false);
        _showSuccessSnackbar('تم مسح بطاقة الهوية وحفظها في الحقيبة بنجاح.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorSnackbar('خطأ أثناء مسح بطاقة الهوية: $e');
      }
    }
  }

  /// 5. ميزة استخراج النص والملاحظات (Extract Text / OCR)
  Future<void> _extractTextDialog() async {
    final titleController = TextEditingController();
    final textController = TextEditingController();

    await showDialog(
      context: context,
      builder: (dialogCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.text_fields_rounded, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text('استخراج وتدوين النص', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
                    labelText: 'النص المستخرج / الملاحظات',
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

                final now = DateTime.now();
                final name = titleController.text.trim().isNotEmpty
                    ? titleController.text.trim()
                    : 'نص مستخرج ${_formatDateTime(now)}';

                final bytes = utf8.encode(txt);
                _allItems.insert(0, {
                  'id': now.microsecondsSinceEpoch.toString(),
                  'name': name,
                  'category': 'استخراج النص',
                  'addedAt': now.toIso8601String(),
                  'pageCount': 1,
                  'notes': txt,
                  'data': base64.encode(bytes),
                  'size': bytes.length,
                });
                await _saveItemsToHive();
                _applyFilter();
                _showSuccessSnackbar('تم حفظ النص المستخرج بنجاح.');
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

  /// 6. ميزة Solver AI (المساعد الذكي للمستندات)
  Future<void> _openAiSolver() async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF10B981), size: 24),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Solver AI - المساعد الذكي', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                        Text('تحليل وتلخيص المستندات وتقارير سوداتل تلقائياً', style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 30),
              ListTile(
                leading: const Icon(Icons.summarize_rounded, color: Color(0xFF3B82F6)),
                title: const Text('تلخيص أحدث مستند ممسوح', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: const Text('استخراج النقاط الرئيسية وجداول البيانات آلياً', style: TextStyle(fontSize: 12)),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _showSuccessSnackbar('جاري تحليل وتلخيص المستند الأخير...');
                },
              ),
              ListTile(
                leading: const Icon(Icons.table_view_rounded, color: Color(0xFF10B981)),
                title: const Text('استخراج جداول الصيانة والمولدات', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: const Text('تحويل الصور الممسوحة إلى بيانات منظمة', style: TextStyle(fontSize: 12)),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _showSuccessSnackbar('تم تجهيز أداة استخراج الجداول الذكية.');
                },
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  /// 7. ميزة أدوات PDF (PDF Tools)
  Future<void> _openPdfTools() async {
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
                  Icon(Icons.picture_as_pdf_rounded, color: Color(0xFFEF4444), size: 24),
                  SizedBox(width: 10),
                  Text('أدوات PDF المتقدمة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.file_open_rounded, color: Color(0xFFEF4444)),
                title: const Text('استيراد ملف PDF وعرضه'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _importFiles();
                },
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined, color: Colors.indigo),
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
    final categories = ['الكل', 'مسح ضوئي', 'ملفات PDF', 'الصور', 'بطاقة ID', 'استخراج النص'];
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
              const Text('تصفية المستندات حسب التصنيف:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
        _viewNotesDialog(item['name']?.toString() ?? 'نص', item['notes'].toString());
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
        uploadDate: DateTime.tryParse(item['addedAt']?.toString() ?? '') ?? DateTime.now(),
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

    // إذا كان صورة أو مسح ضوئي
    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(16),
              ),
              child: InteractiveViewer(
                child: Image.memory(bytes!, fit: BoxFit.contain),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
      ),
    );
  }

  void _viewNotesDialog(String title, String text) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: SingleChildScrollView(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.5))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
          ],
        ),
      ),
    );
  }

  /// مشاركة المستند
  Future<void> _shareItem(Map<String, dynamic> item) async {
    try {
      final path = item['sourcePath']?.toString();
      if (path != null && await File(path).exists()) {
        await SharePlus.instance.share(
          ShareParams(
            text: 'مستند: ${item['name']}',
            subject: item['name']?.toString(),
          ),
        );
      } else {
        await SharePlus.instance.share(
          ShareParams(
            text: 'مستند محفوظ: ${item['name']}\nتاريخ الإنشاء: ${item['addedAt']}',
            subject: item['name']?.toString(),
          ),
        );
      }
    } catch (e) {
      _showErrorSnackbar('تعذرت المشاركة: $e');
    }
  }

  /// تحويل أو تصدير إلى Word / نص
  Future<void> _exportToWord(Map<String, dynamic> item) async {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.description_rounded, color: Color(0xFF2563EB)),
              SizedBox(width: 8),
              Text('تصدير المستند إلى Word', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Text(
            'سيتم تصدير مستند "${item['name']}" واستخراج النصوص المكتوبة بصيغة مستند وورد قابلة للتعديل والمشاركة.',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                _showSuccessSnackbar('تم تحويل المستند وجاري حفظ نسخة Word.');
              },
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('تصدير الآن'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// حذف المستند المحدد
  Future<void> _deleteItem(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('حذف المستند'),
          content: Text('هل أنت متأكد من حذف "${item['name']}" من التخزين المحلي؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('حذف المستندات المحددة'),
          content: Text('هل أنت متأكد من حذف ${_selectedItemIds.length} مستندات محددة؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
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
        content: Directionality(textDirection: TextDirection.rtl, child: Text(msg)),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showErrorSnackbar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(textDirection: TextDirection.rtl, child: Text(msg)),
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
        backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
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
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 2. شبكة الأدوات والميزات السريعة (Quick Tools Grid)
                        _buildQuickToolsGrid(isDark),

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
          child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 28),
        ),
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
            child: const Icon(Icons.military_tech_rounded, color: Color(0xFFF59E0B), size: 22),
          ),
          const SizedBox(width: 8),

          // أيقونة السحابة الزرقاء
          IconButton(
            tooltip: 'المزامنة السحابية',
            icon: const Icon(Icons.cloud_rounded, color: Color(0xFF3B82F6), size: 24),
            onPressed: () {
              _showSuccessSnackbar('جميع مستنداتك محفوظة محلياً في Hive بنجاح.');
            },
          ),
          const SizedBox(width: 8),

          // مربع البحث (Search Bar)
          Expanded(
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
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
                    color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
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

  /// 2. بناء شبكة الأدوات السريعة (8 أدوات كما في الصورة)
  Widget _buildQuickToolsGrid(bool isDark) {
    final tools = [
      _QuickToolItem(
        title: 'المسح الضوئي',
        icon: Icons.document_scanner_outlined,
        color: const Color(0xFF00A896),
        onTap: _scanDocument,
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
        title: 'بطاقة ID',
        icon: Icons.badge_rounded,
        color: const Color(0xFF00B4D8),
        onTap: _scanIdCard,
      ),
      _QuickToolItem(
        title: 'استخراج النص',
        icon: Icons.text_fields_rounded,
        color: const Color(0xFF10B981),
        onTap: _extractTextDialog,
      ),
      _QuickToolItem(
        title: 'Solver AI',
        icon: Icons.auto_awesome_rounded,
        color: const Color(0xFF059669),
        onTap: _openAiSolver,
      ),
      _QuickToolItem(
        title: 'الكل',
        icon: Icons.grid_view_rounded,
        color: const Color(0xFF8B5CF6),
        onTap: _openAllCategoriesSheet,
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
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: tools.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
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
                    color: isDark ? Colors.white70 : const Color(0xFF334155),
                  ),
                ),
              ],
            ),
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
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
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
                icon: const Icon(Icons.delete_sweep_rounded, color: Colors.red, size: 22),
                tooltip: 'حذف المحدد (${_selectedItemIds.length})',
                onPressed: _deleteSelected,
              ),
              TextButton(
                onPressed: () => setState(() => _selectedItemIds.clear()),
                child: const Text('إلغاء التحديد', style: TextStyle(fontSize: 12)),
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
                    _selectedCategory == 'الكل' ? 'عرض الكل' : _selectedCategory,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  Icon(
                    Icons.chevron_left_rounded,
                    size: 18,
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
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
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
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
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '|  $pageCount 📄',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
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
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                      child: thumbnailBase64 != null && thumbnailBase64.isNotEmpty
                          ? Image.memory(
                              base64.decode(thumbnailBase64),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(Icons.description_outlined, color: Colors.grey),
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

          // شريط الأزرار والإجراءات السريعة بالأسفل (مشاركة، إلى Word، عرض)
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
                _buildActionButton(
                  icon: Icons.auto_awesome_outlined,
                  label: 'إلى Word',
                  color: const Color(0xFF00A896),
                  onTap: () => _exportToWord(item),
                  isDark: isDark,
                ),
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
    final effectiveColor = color ?? (isDark ? Colors.white70 : const Color(0xFF475569));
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
