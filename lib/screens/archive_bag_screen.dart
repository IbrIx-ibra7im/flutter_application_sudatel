import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/technician_guide_model.dart';
import '../services/theme_service.dart';
import 'technician_guide_viewer_screen.dart';

class ArchiveBagScreen extends StatefulWidget {
  const ArchiveBagScreen({super.key});

  @override
  State<ArchiveBagScreen> createState() => _ArchiveBagScreenState();
}

class _ArchiveBagScreenState extends State<ArchiveBagScreen>
    with SingleTickerProviderStateMixin {
  static const String _itemsKey = 'archived_items_v1';
  static const List<String> _tabs = [
    'ملفات PDF',
    'الصور',
    'فيديوهات',
    'الروابط',
  ];
  static const List<String> _extensions = [
    'pdf',
    'jpg',
    'jpeg',
    'png',
    'webp',
    'mp4',
    'mov',
    'm4v',
  ];

  late final TabController _tabController;
  late final Box _box;
  List<Map<String, dynamic>> _items = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
    _box = Hive.box('archive_bag_box');
    _loadItems();
  }

  void _loadItems() {
    final saved = _box.get(_itemsKey);
    if (saved is List) {
      _items = saved
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
  }

  String _categoryFor(String extension) {
    if (extension == 'pdf') return _tabs[0];
    if (['jpg', 'jpeg', 'png', 'webp'].contains(extension)) return _tabs[1];
    if (['mp4', 'mov', 'm4v'].contains(extension)) return _tabs[2];
    return '';
  }

  Future<void> _addFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: _extensions,
      );
      if (file == null) return;
      setState(() => _isLoading = true);

      final extension = (file.extension ?? '').toLowerCase();
      final category = _categoryFor(extension);
      if (category.isEmpty) {
        throw FormatException('نوع الملف غير مدعوم.');
      }

      final bytes = await file.xFile.readAsBytes();
      if (bytes.isEmpty) throw FormatException('الملف المحدد فارغ.');
      final id = DateTime.now().microsecondsSinceEpoch.toString();

      _items.insert(0, {
        'id': id,
        'name': file.name,
        'data': base64.encode(bytes),
        'sourcePath': file.path,
        'category': category,
        'addedAt': DateTime.now().toIso8601String(),
      });
      await _box.put(_itemsKey, _items);
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تمت أرشفة "${file.name}" في الحقيبة.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذرت أرشفة الملف: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _addLink() async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة رابط إلى الحقيبة'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'الرابط',
              hintText: 'https://example.com',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty || !mounted) return;

    final parsed = Uri.tryParse(url);
    if (parsed == null ||
        !parsed.hasScheme ||
        !['https', 'http'].contains(parsed.scheme)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('أدخل رابطاً صحيحاً يبدأ بـ http أو https.'),
        ),
      );
      return;
    }

    _items.insert(0, {
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'name': parsed.host.isNotEmpty ? parsed.host : url,
      'url': parsed.toString(),
      'category': _tabs[3],
      'addedAt': DateTime.now().toIso8601String(),
    });
    await _box.put(_itemsKey, _items);
    if (mounted) setState(() {});
  }

  Future<void> _addItem() async {
    if (_tabController.index == 3) {
      await _addLink();
    } else {
      await _addFile();
    }
  }

  Future<void> _openItem(Map<String, dynamic> item) async {
    final category = item['category']?.toString();
    if (category == _tabs[3]) {
      final uri = Uri.tryParse(item['url']?.toString() ?? '');
      if (uri == null || !await launchUrl(uri)) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('تعذر فتح الرابط.')));
        }
      }
      return;
    }

    final path = item['path']?.toString();
    final encoded = item['data']?.toString();
    final file = path == null ? null : File(path);
    final Uint8List bytes;
    if (encoded != null && encoded.isNotEmpty) {
      bytes = base64.decode(encoded);
    } else if (file != null && await file.exists()) {
      bytes = await file.readAsBytes();
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('الملف غير موجود في مساحة التخزين.')),
        );
      }
      return;
    }
    if (category == _tabs[0]) {
      final guide = TechnicianGuideItem(
        id: item['id'].toString(),
        title: item['name']?.toString() ?? 'ملف PDF',
        category: 'الحقيبة',
        fileName: item['name']?.toString() ?? 'file.pdf',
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

    if (category == _tabs[1]) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: InteractiveViewer(
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
        ),
      );
      return;
    }

    final sourcePath =
        item['sourcePath']?.toString() ?? item['path']?.toString();
    if (sourcePath == null || sourcePath.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم حفظ الفيديو محلياً، لكن لا يتوفر مسار لتشغيله خارجياً.'),
          ),
        );
      }
      return;
    }
    final launched = await launchUrl(Uri.file(sourcePath));
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح الفيديو على هذا الجهاز.')),
      );
    }
  }

  Future<void> _deleteItem(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف من الحقيبة'),
        content: Text('هل تريد حذف "${item['name']}"؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final path = item['path']?.toString();
    if (path != null) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    _items.removeWhere((entry) => entry['id'] == item['id']);
    await _box.put(_itemsKey, _items);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.appPrimaryColor;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        appBar: AppBar(
          title: const Text(
            'الحقيبة',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor: primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            indicatorColor: Theme.of(context).colorScheme.onPrimary,
            labelColor: Theme.of(context).colorScheme.onPrimary,
            unselectedLabelColor: Theme.of(
              context,
            ).colorScheme.onPrimary.withValues(alpha: 0.72),
            tabs: const [
              Tab(icon: Icon(Icons.picture_as_pdf_rounded), text: 'ملفات PDF'),
              Tab(icon: Icon(Icons.image_rounded), text: 'الصور'),
              Tab(icon: Icon(Icons.video_library_rounded), text: 'فيديوهات'),
              Tab(icon: Icon(Icons.link_rounded), text: 'الروابط'),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                controller: _tabController,
                children: _tabs.map((tab) {
                  final items = _items
                      .where((item) => item['category'] == tab)
                      .toList();
                  if (items.isEmpty) {
                    return Center(
                      child: Text(
                        'لا توجد عناصر مؤرشفة هنا بعد',
                        style: TextStyle(color: context.textSecondaryColor),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final icon = switch (tab) {
                        'ملفات PDF' => Icons.picture_as_pdf_rounded,
                        'الصور' => Icons.image_rounded,
                        'فيديوهات' => Icons.video_file_rounded,
                        _ => Icons.link_rounded,
                      };
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: primary.withValues(alpha: 0.12),
                            child: Icon(icon, color: primary),
                          ),
                          title: Text(
                            item['name']?.toString() ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            DateTime.tryParse(
                                  item['addedAt']?.toString() ?? '',
                                )?.toLocal().toString().split('.').first ??
                                '',
                          ),
                          onTap: () => _openItem(item),
                          trailing: IconButton(
                            tooltip: 'حذف',
                            icon: const Icon(Icons.delete_outline_rounded),
                            color: Colors.red,
                            onPressed: () => _deleteItem(item),
                          ),
                        ),
                      );
                    },
                  );
                }).toList(),
              ),
        floatingActionButton: FloatingActionButton(
          onPressed: _isLoading ? null : _addItem,
          tooltip: _tabController.index == 3 ? 'إضافة رابط' : 'أرشفة ملف',
          child: const Icon(Icons.add_rounded),
        ),
      ),
    );
  }
}
