import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../services/ocr_translator_service.dart';

/// شاشة متكاملة لاستخراج النص من الصور (OCR) والترجمة الثنائية (عربي ⇄ إنجليزي)
class OcrTranslatorScreen extends StatefulWidget {
  final int initialTabIndex; // 0 = استخراج النص، 1 = المترجم
  final Uint8List? initialImageBytes;
  final String? initialText;
  final bool autoRunOcr;
  final bool autoTranslateAfterOcr;
  final TranslationDirection initialDirection;
  final Future<void> Function(String title, String category, String content)?
      onSaveToArchive;

  const OcrTranslatorScreen({
    super.key,
    this.initialTabIndex = 0,
    this.initialImageBytes,
    this.initialText,
    this.autoRunOcr = false,
    this.autoTranslateAfterOcr = false,
    this.initialDirection = TranslationDirection.enToAr,
    this.onSaveToArchive,
  });

  @override
  State<OcrTranslatorScreen> createState() => _OcrTranslatorScreenState();
}

class _OcrTranslatorScreenState extends State<OcrTranslatorScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final ImagePicker _picker = ImagePicker();

  final TextEditingController _ocrTextController = TextEditingController();
  final TextEditingController _sourceTranslateController =
      TextEditingController();

  Uint8List? _selectedImageBytes;
  OcrLanguageMode _ocrLanguageMode = OcrLanguageMode.auto;
  bool _enhanceBeforeOcr = true;
  bool _isExtracting = false;
  String? _ocrStatusMessage;

  TranslationDirection _direction = TranslationDirection.enToAr;
  String _translatedText = '';
  bool _isTranslating = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    _direction = widget.initialDirection;
    _selectedImageBytes = widget.initialImageBytes;

    if (widget.initialText != null && widget.initialText!.trim().isNotEmpty) {
      _ocrTextController.text = widget.initialText!.trim();
      _sourceTranslateController.text = widget.initialText!.trim();
      _direction = OcrTranslatorService.detectDirectionForText(
        widget.initialText!,
      );
    }

    if (widget.initialImageBytes != null && widget.autoRunOcr) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _extractFromBytes(
          widget.initialImageBytes!,
          autoTranslate: widget.autoTranslateAfterOcr,
        );
      });
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _ocrTextController.dispose();
    _sourceTranslateController.dispose();
    super.dispose();
  }

  Future<void> _pickAndExtract({
    required ImageSource source,
    bool autoTranslate = false,
  }) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        imageQuality: 92,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;

      await _extractFromBytes(bytes, autoTranslate: autoTranslate);
    } catch (e) {
      _showSnack('تعذر الوصول للصورة أو الكاميرا: $e', isError: true);
    }
  }

  Future<void> _extractFromBytes(
    Uint8List bytes, {
    bool autoTranslate = false,
  }) async {
    setState(() {
      _selectedImageBytes = bytes;
      _isExtracting = true;
      _ocrStatusMessage = 'جاري تحليل الصورة واستخراج النص...';
    });

    try {
      final result = await OcrTranslatorService.extractTextFromImage(
        bytes,
        languageMode: _ocrLanguageMode,
        enhanceImage: _enhanceBeforeOcr,
      );

      if (!mounted) return;
      setState(() {
        _isExtracting = false;
        _ocrTextController.text = result.text;
        _sourceTranslateController.text = result.text;
        _ocrStatusMessage = result.text.isEmpty
            ? 'لم يتم العثور على نص واضح في الصورة.'
            : 'تم استخراج النص بنجاح (${result.text.length} حرف).';
      });

      if (result.text.isNotEmpty) {
        _direction = OcrTranslatorService.detectDirectionForText(result.text);
        if (autoTranslate) {
          _tabController.animateTo(1);
          await _translateCurrentText();
        }
      } else {
        _showSnack('لم يتم العثور على نص واضح في الصورة.', isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isExtracting = false;
        _ocrStatusMessage = e.toString().replaceFirst('Exception:', '').trim();
      });
      _showSnack(_ocrStatusMessage!, isError: true);
    }
  }

  Future<void> _translateCurrentText() async {
    final sourceText = _sourceTranslateController.text.trim();
    if (sourceText.isEmpty) {
      _showSnack('أدخل نصاً أو التقط صورة أولاً للترجمة.', isError: true);
      return;
    }

    setState(() {
      _isTranslating = true;
    });

    try {
      final translated = await OcrTranslatorService.translateText(
        sourceText,
        direction: _direction,
      );
      if (!mounted) return;
      setState(() {
        _isTranslating = false;
        _translatedText = translated;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTranslating = false;
      });
      _showSnack(
        e.toString().replaceFirst('Exception:', '').trim(),
        isError: true,
      );
    }
  }

  Future<void> _copyText(String text, String label) async {
    if (text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text.trim()));
    _showSnack('تم نسخ $label إلى الحافظة.');
  }

  Future<void> _shareText(String text) async {
    if (text.trim().isEmpty) return;
    await SharePlus.instance.share(ShareParams(text: text.trim()));
  }

  Future<void> _saveToArchive({
    required String defaultTitle,
    required String category,
    required String content,
  }) async {
    if (content.trim().isEmpty) return;
    if (widget.onSaveToArchive != null) {
      await widget.onSaveToArchive!(defaultTitle, category, content.trim());
      _showSnack('تم الحفظ في الحقيبة بنجاح.');
      return;
    }
    if (mounted) {
      Navigator.pop(context, {
        'title': defaultTitle,
        'category': category,
        'notes': content.trim(),
      });
    }
  }

  Future<void> _openApiKeySettingsDialog() async {
    final currentKey = await OcrTranslatorService.getOcrApiKey();
    final controller = TextEditingController(
      text: currentKey == 'helloworld' ? '' : currentKey,
    );
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.vpn_key_rounded, color: Color(0xFF0369A1)),
              SizedBox(width: 8),
              Text(
                'إعداد مفتاح OCR (اختياري)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'يعمل الاستخراج بالمفتاح الافتراضي تلقائياً. إذا ظهرت رسالة حد الاستخدام، يمكنك إدخال مفتاح مجاني خاص من ocr.space:',
                style: TextStyle(fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: 'مفتاح API (اتركه فارغاً للافتراضي)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () async {
                await OcrTranslatorService.saveCustomOcrApiKey(controller.text);
                if (ctx.mounted) Navigator.pop(ctx);
                _showSnack('تم حفظ إعدادات مفتاح OCR.');
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(textDirection: TextDirection.rtl, child: Text(msg)),
        backgroundColor:
            isError ? const Color(0xFFEF4444) : const Color(0xFF10B981),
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
        appBar: AppBar(
          title: const Text(
            'استخراج النص والمترجم',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: 'مفتاح OCR (اختياري)',
              onPressed: _openApiKeySettingsDialog,
              icon: const Icon(Icons.vpn_key_outlined),
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(
                icon: Icon(Icons.document_scanner_rounded, size: 20),
                text: 'استخراج النص (OCR)',
              ),
              Tab(
                icon: Icon(Icons.translate_rounded, size: 20),
                text: 'مترجم (عربي ⇄ إنجليزي)',
              ),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildOcrTab(isDark, primary),
            _buildTranslatorTab(isDark, primary),
          ],
        ),
      ),
    );
  }

  Widget _buildOcrTab(bool isDark, Color primary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // أزرار الالتقاط المباشر أو اختيار صورة من الجهاز
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isExtracting
                      ? null
                      : () => _pickAndExtract(source: ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_rounded, size: 19),
                  label: const Text('تصوير مباشر'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00A896),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isExtracting
                      ? null
                      : () => _pickAndExtract(source: ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_rounded, size: 19),
                  label: const Text('اختيار من الجهاز'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // خيارات لغة الاستخراج وتحسين الصورة
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'لغة النص داخل الصورة:',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: OcrLanguageMode.values.map((mode) {
                    return ChoiceChip(
                      label: Text(mode.label, style: const TextStyle(fontSize: 11.5)),
                      selected: _ocrLanguageMode == mode,
                      onSelected: (_) => setState(() => _ocrLanguageMode = mode),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'تحسين وضوح الصورة تلقائياً قبل القراءة',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  value: _enhanceBeforeOcr,
                  onChanged: (v) => setState(() => _enhanceBeforeOcr = v),
                ),
              ],
            ),
          ),

          if (_selectedImageBytes != null) ...[
            const SizedBox(height: 12),
            Container(
              height: 170,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                ),
              ),
              child: Stack(
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.memory(
                        _selectedImageBytes!,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: FilledButton.tonalIcon(
                      onPressed: _isExtracting
                          ? null
                          : () => _extractFromBytes(_selectedImageBytes!),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('إعادة قراءة', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (_isExtracting) ...[
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 8),
          ],

          if (_ocrStatusMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _ocrStatusMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.white70 : Colors.grey.shade700,
              ),
            ),
          ],

          const SizedBox(height: 14),

          // حقل النص المستخرج القابل للتعديل
          TextField(
            controller: _ocrTextController,
            maxLines: 7,
            decoration: InputDecoration(
              labelText: 'النص المستخرج (يمكنك التعديل عليه)',
              hintText: 'سيظهر النص المستخرج من الصورة هنا، أو يمكنك الكتابة مباشرة...',
              filled: true,
              fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // أزرار الإجراءات السريعة
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  final text = _ocrTextController.text.trim();
                  if (text.isEmpty) {
                    _showSnack('لا يوجد نص للترجمة.', isError: true);
                    return;
                  }
                  setState(() {
                    _sourceTranslateController.text = text;
                    _direction = OcrTranslatorService.detectDirectionForText(text);
                  });
                  _tabController.animateTo(1);
                  _translateCurrentText();
                },
                icon: const Icon(Icons.translate_rounded, size: 18),
                label: const Text('ترجمة النص'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _copyText(_ocrTextController.text, 'النص'),
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: const Text('نسخ'),
              ),
              OutlinedButton.icon(
                onPressed: () => _saveToArchive(
                  defaultTitle: 'نص مستخرج',
                  category: 'استخراج النص',
                  content: _ocrTextController.text,
                ),
                icon: const Icon(Icons.save_outlined, size: 17),
                label: const Text('حفظ في الحقيبة'),
              ),
              OutlinedButton.icon(
                onPressed: () => _shareText(_ocrTextController.text),
                icon: const Icon(Icons.share_outlined, size: 17),
                label: const Text('مشاركة'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTranslatorTab(bool isDark, Color primary) {
    final bool targetIsArabic = _direction == TranslationDirection.enToAr;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // شريط اختيار اتجاه الترجمة (من الإنجليزي للعربي / من العربي للإنجليزي)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(
                      child: Text(
                        'إنجليزي ➔ عربي',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    selected: _direction == TranslationDirection.enToAr,
                    onSelected: (_) => setState(
                      () => _direction = TranslationDirection.enToAr,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'تبديل اللغة',
                  onPressed: () {
                    setState(() {
                      _direction = _direction.swapped;
                      if (_translatedText.trim().isNotEmpty) {
                        final prevTarget = _translatedText;
                        _translatedText = _sourceTranslateController.text;
                        _sourceTranslateController.text = prevTarget;
                      }
                    });
                  },
                  icon: Icon(Icons.swap_horiz_rounded, color: primary),
                ),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(
                      child: Text(
                        'عربي ➔ إنجليزي',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    selected: _direction == TranslationDirection.arToEn,
                    onSelected: (_) => setState(
                      () => _direction = TranslationDirection.arToEn,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // أزرار ترجمة الصور والتصوير المباشر
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isExtracting || _isTranslating
                      ? null
                      : () => _pickAndExtract(
                            source: ImageSource.camera,
                            autoTranslate: true,
                          ),
                  icon: const Icon(Icons.camera_alt_rounded, size: 18),
                  label: const Text('تصوير مباشر وترجمة', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isExtracting || _isTranslating
                      ? null
                      : () => _pickAndExtract(
                            source: ImageSource.gallery,
                            autoTranslate: true,
                          ),
                  icon: const Icon(Icons.image_search_rounded, size: 18),
                  label: const Text('ترجمة صورة من الجهاز', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // مربع النص الأصلي
          TextField(
            controller: _sourceTranslateController,
            maxLines: 5,
            textDirection: _direction == TranslationDirection.enToAr
                ? TextDirection.ltr
                : TextDirection.rtl,
            decoration: InputDecoration(
              labelText: _direction == TranslationDirection.enToAr
                  ? 'النص الإنجليزي'
                  : 'النص العربي',
              hintText: _direction == TranslationDirection.enToAr
                  ? 'Enter or paste English text here...'
                  : 'اكتب أو الصق النص العربي هنا...',
              filled: true,
              fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              suffixIcon: IconButton(
                tooltip: 'مسح النص',
                onPressed: () {
                  _sourceTranslateController.clear();
                  setState(() => _translatedText = '');
                },
                icon: const Icon(Icons.clear_rounded, size: 18),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // زر الترجمة الرئيسي
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _isTranslating ? null : _translateCurrentText,
              icon: _isTranslating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.translate_rounded, size: 20),
              label: Text(
                _isTranslating ? 'جاري الترجمة...' : 'ترجمة النص الآن',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),

          if (_translatedText.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: primary.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        targetIsArabic ? 'الترجمة بالعربية:' : 'English Translation:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: primary,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'نسخ الترجمة',
                            onPressed: () => _copyText(_translatedText, 'الترجمة'),
                            icon: const Icon(Icons.copy_rounded, size: 18),
                          ),
                          IconButton(
                            tooltip: 'مشاركة الترجمة',
                            onPressed: () => _shareText(_translatedText),
                            icon: const Icon(Icons.share_outlined, size: 18),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  SelectableText(
                    _translatedText,
                    textDirection:
                        targetIsArabic ? TextDirection.rtl : TextDirection.ltr,
                    style: const TextStyle(fontSize: 14.5, height: 1.6),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _saveToArchive(
                      defaultTitle: 'مستند مترجم',
                      category: 'استخراج النص',
                      content:
                          '--- النص الأصلي ---\n${_sourceTranslateController.text.trim()}\n\n--- الترجمة ---\n$_translatedText',
                    ),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('حفظ النص والترجمة في الحقيبة'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
