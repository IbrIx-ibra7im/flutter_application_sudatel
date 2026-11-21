import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import '../models/technician_guide_model.dart';
import '../services/technician_guide_service.dart';
import '../services/theme_service.dart';

/// شاشة تصفح وقراءة دليل الفني - مطابقة تماماً للصورة 2
/// تحتوي على بادج "موجود بالجهاز"، عارض الصفحات، عداد الصفحات العائم < 3 / 104 >،
/// وزري "احفظ تقدمك" و"أضف ملاحظة"
class TechnicianGuideViewerScreen extends StatefulWidget {
  final TechnicianGuideItem guide;

  const TechnicianGuideViewerScreen({
    super.key,
    required this.guide,
  });

  @override
  State<TechnicianGuideViewerScreen> createState() =>
      _TechnicianGuideViewerScreenState();
}

class _TechnicianGuideViewerScreenState
    extends State<TechnicianGuideViewerScreen> {
  late int _currentPage;
  late int _totalPages;
  PdfViewerController? _pdfViewerController;
  Uint8List? _pdfBytes;
  bool _isReadingMode = false;
  double _textFontSize = 15.0;

  @override
  void initState() {
    super.initState();
    _currentPage = widget.guide.lastReadPage > 0 ? widget.guide.lastReadPage : 1;
    _totalPages = widget.guide.pageCount > 0 ? widget.guide.pageCount : 10;

    if (widget.guide.hasPdf) {
      _pdfBytes = TechnicianGuideService.getPdfBytes(widget.guide);
      _pdfViewerController = PdfViewerController();
      if (_pdfBytes == null) {
        _loadPdfFromAssetOrPath();
      }
    } else if (widget.guide.chapters.isNotEmpty) {
      _totalPages = widget.guide.chapters.length;
      if (_currentPage > _totalPages) _currentPage = 1;
    }
  }

  Future<void> _loadPdfFromAssetOrPath() async {
    final fileName = widget.guide.fileName;
    Uint8List? bytes;

    // 1. محاولة القراءة من المسار المحلي إذا كان متوفراً
    if (widget.guide.localPath != null && widget.guide.localPath!.isNotEmpty) {
      try {
        final f = File(widget.guide.localPath!);
        if (f.existsSync()) {
          bytes = await f.readAsBytes();
        }
      } catch (_) {}
    }

    // 2. محاولة القراءة من مسار الملف المباشر (Desktop/Dev)
    if (bytes == null) {
      try {
        final f = File('lib/book/$fileName');
        if (f.existsSync()) {
          bytes = await f.readAsBytes();
        }
      } catch (_) {}
    }

    // 3. محاولة القراءة من Assets (Mobile / Packaged)
    if (bytes == null) {
      try {
        final byteData = await rootBundle.load('lib/book/$fileName');
        bytes = byteData.buffer.asUint8List();
      } catch (e) {
        debugPrint('Failed to load PDF from assets: $e');
      }
    }

    if (bytes != null && bytes.isNotEmpty && mounted) {
      setState(() {
        _pdfBytes = bytes;
        _pdfViewerController = PdfViewerController();
      });
    }
  }

  void _nextPage() {
    if (_currentPage < _totalPages) {
      setState(() => _currentPage++);
      _pdfViewerController?.nextPage();
    }
  }

  void _previousPage() {
    if (_currentPage > 1) {
      setState(() => _currentPage--);
      _pdfViewerController?.previousPage();
    }
  }

  void _jumpToPage(int page) {
    if (page >= 1 && page <= _totalPages) {
      setState(() => _currentPage = page);
      _pdfViewerController?.jumpToPage(page);
    }
  }

  Future<void> _saveProgress() async {
    await TechnicianGuideService.saveProgress(widget.guide.id, _currentPage);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Row(
            children: [
              const Icon(Icons.bookmark_added_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تم حفظ تقدمك بنجاح عند الصفحة $_currentPage من $_totalPages',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(12),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _openAddNoteDialog() {
    final noteController = TextEditingController(
      text: widget.guide.notes['$_currentPage'] ?? '',
    );

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: context.cardBgColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Icon(Icons.edit_note_rounded, color: context.appPrimaryColor),
              const SizedBox(width: 8),
              Text(
                'ملاحظة على الصفحة $_currentPage',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: context.textPrimaryColor,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: noteController,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: 'اكتب ملاحظتك الفنية هنا...',
                  filled: true,
                  fillColor: context.inputFillColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: context.borderColor),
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
              style: ElevatedButton.styleFrom(
                backgroundColor: context.appPrimaryColor,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                final text = noteController.text.trim();
                await TechnicianGuideService.saveNote(
                  widget.guide.id,
                  _currentPage,
                  text,
                );
                setState(() {});
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('تم حفظ الملاحظة بنجاح'),
                      backgroundColor: Color(0xFF10B981),
                      behavior: SnackBarBehavior.floating,
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              },
              child: const Text('حفظ الملاحظة'),
            ),
          ],
        ),
      ),
    );
  }

  void _openJumpPageDialog() {
    final ctrl = TextEditingController(text: '$_currentPage');
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: context.cardBgColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            'الانتقال إلى صفحة',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'رقم الصفحة (1 - $_totalPages)',
              filled: true,
              fillColor: context.inputFillColor,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: context.appPrimaryColor,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () {
                final page = int.tryParse(ctrl.text);
                if (page != null && page >= 1 && page <= _totalPages) {
                  Navigator.pop(ctx);
                  _jumpToPage(page);
                }
              },
              child: const Text('انتقال'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = context.appPrimaryColor;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        // شريط العنوان (دليل الفني) مطابق للصورة 2
        appBar: AppBar(
          title: const Text(
            'دليل الفني',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 20,
            ),
          ),
          centerTitle: true,
          elevation: 0,
          backgroundColor: primaryColor,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
          actions: [
            // أيقونة العين لتبديل وضع القراءة الكامل
            IconButton(
              icon: Icon(
                _isReadingMode
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
              ),
              tooltip: _isReadingMode ? 'إظهار الأشرطة' : 'وضع القراءة المريح',
              onPressed: () {
                setState(() => _isReadingMode = !_isReadingMode);
              },
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              // 1. الشريط الفرعي: اسم الملف وبادج "موجود بالجهاز" مطابق للصورة 2
              if (!_isReadingMode)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: context.cardBgColor,
                    border: Border(
                      bottom: BorderSide(
                        color: context.borderColor,
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      // بادج "موجود بالجهاز" الأخضر مع علامة الصح
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.check_circle,
                              size: 16,
                              color: Color(0xFF10B981),
                            ),
                            SizedBox(width: 6),
                            Text(
                              'موجود بالجهاز',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF047857),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      // اسم الملف وأيقونة الكتاب الأحمر
                      Expanded(
                        flex: 3,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Flexible(
                              child: Text(
                                widget.guide.title,
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: context.textPrimaryColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.menu_book_rounded,
                              color: primaryColor,
                              size: 24,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              // 2. إطار محتوى الوثيقة والصفحات (مطابق للصورة 2)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Stack(
                    children: [
                      // البطاقة البيضاء ذات الإطار المنحني والحدود
                      Container(
                        width: double.infinity,
                        height: double.infinity,
                        decoration: BoxDecoration(
                          color: context.isDarkMode
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: context.isDarkMode
                                ? const Color(0xFF334155)
                                : const Color(0xFF0F172A),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: _buildDocumentContent(),
                        ),
                      ),

                      // 3. شريط التحكم في الصفحات العائم بالأسفل < 3 / 104 > مطابق للصورة 2
                      Positioned(
                        bottom: 16,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: context.cardBgColor,
                              borderRadius: BorderRadius.circular(30),
                              border: Border.all(
                                color: context.borderColor,
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.12),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // زر الصفحة السابقة
                                InkWell(
                                  onTap: _previousPage,
                                  borderRadius: BorderRadius.circular(20),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4.0),
                                    child: Icon(
                                      Icons.chevron_right_rounded,
                                      size: 24,
                                      color: _currentPage > 1
                                          ? context.textPrimaryColor
                                          : Colors.grey.shade400,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),

                                // مؤشر الصفحة الحالي (قابل للنقر للانتقال المباشر)
                                InkWell(
                                  onTap: _openJumpPageDialog,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '$_currentPage / $_totalPages',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: context.textPrimaryColor,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),

                                // زر الصفحة التالية
                                InkWell(
                                  onTap: _nextPage,
                                  borderRadius: BorderRadius.circular(20),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4.0),
                                    child: Icon(
                                      Icons.chevron_left_rounded,
                                      size: 24,
                                      color: _currentPage < _totalPages
                                          ? context.textPrimaryColor
                                          : Colors.grey.shade400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 4. أزرار الإجراءات السفلية: "احفظ تقدمك" و"أضف ملاحظة" مطابق للصورة 2
              if (!_isReadingMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: Row(
                    children: [
                      // زر احفظ تقدمك (أحمر / لون الثيم الرئيسي)
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Theme.of(context).colorScheme.onPrimary,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(30),
                            ),
                            elevation: 0,
                          ),
                          onPressed: _saveProgress,
                          child: const Text(
                            'احفظ تقدمك',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),

                      // زر أضف ملاحظة (أبيض بإطار ملون)
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primaryColor,
                            side: BorderSide(color: primaryColor, width: 1.5),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(30),
                            ),
                          ),
                          icon: Icon(Icons.edit_note_rounded, color: primaryColor, size: 20),
                          label: const Text(
                            'أضف ملاحظة',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: _openAddNoteDialog,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// بناء محتوى الوثيقة (عارض PDF عند وجود ملف ثنائي، أو فصول الدليل المنسقة)
  Widget _buildDocumentContent() {
    // 1. إذا كان الملف PDF ثنائي تم رفعه من جهاز المستخدم
    if (_pdfBytes != null) {
      return SfPdfViewer.memory(
        _pdfBytes!,
        controller: _pdfViewerController,
        canShowScrollHead: true,
        canShowScrollStatus: true,
        pageLayoutMode: PdfPageLayoutMode.continuous,
        scrollDirection: PdfScrollDirection.vertical,
        onDocumentLoaded: (PdfDocumentLoadedDetails details) {
          setState(() {
            _totalPages = details.document.pages.count;
          });
          // الانتقال للصفحة المحفوظة سابقاً
          if (_currentPage > 1 && _currentPage <= _totalPages) {
            _pdfViewerController?.jumpToPage(_currentPage);
          }
        },
        onPageChanged: (PdfPageChangedDetails details) {
          setState(() {
            _currentPage = details.newPageNumber;
          });
        },
      );
    }

    // 2. إذا كان دليلاً مدمجاً مقسماً لفصول ومحتوى تعليمي منسق
    final chapters = widget.guide.chapters;
    GuideChapter currentChapter;
    if (chapters.isNotEmpty && _currentPage <= chapters.length) {
      currentChapter = chapters[_currentPage - 1];
    } else {
      currentChapter = GuideChapter(
        pageNumber: _currentPage,
        title: 'صفحة $_currentPage',
        badge: 'قسم تقني',
        content:
            'تفاصيل وتعليمات الصيانة الميدانية للصفحة $_currentPage من دليل ${widget.guide.title}.\n\n'
            'يحتوي هذا القسم على التوجيهات القياسية المعتمدة من قطاع التشغيل والصيانة بشركة سوداتل، بما يضمن دقة الفحص واستيفاء شروط السلامة الفنية للمعدات.\n\n'
            'يمكنك تصفح الصفحات التالية أو السابقة باستخدام مفاتيح التوجيه العائمة أدناه، كما يمكنك كتابة ملاحظاتك الخاصة وحفظها محلياً على جهازك.',
      );
    }

    final hasNote = widget.guide.notes['$_currentPage'] != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // شريط رأس الصفحة مطابق للصورة 2 (رقم الصفحة + وسم مقدمة/وحدة)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // بادج الوحدة أو الفصل (مقدمة)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFCCFBF1),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  currentChapter.badge.isNotEmpty
                      ? currentChapter.badge
                      : 'الصفحة $_currentPage',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F766E),
                  ),
                ),
              ),

              // دائرة رقم الصفحة أعلى اليمين مطابق للصورة 2
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$_currentPage',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // عنوان الفصل
          Text(
            currentChapter.title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          const Divider(height: 20),

          // الملاحظة المسجلة لهذه الصفحة إن وجدت
          if (hasNote) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.sticky_note_2_rounded,
                    color: Color(0xFFD97706),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'ملاحظتك المسجلة لهذه الصفحة:',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.guide.notes['$_currentPage']!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF78350F),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          // نص المحتوى الفني المنظم
          Text(
            currentChapter.content,
            textAlign: TextAlign.justify,
            style: TextStyle(
              fontSize: _textFontSize,
              height: 1.8,
              color: context.textPrimaryColor,
            ),
          ),
          const SizedBox(height: 60), // مساحة للأزرار العائمة
        ],
      ),
    );
  }
}
