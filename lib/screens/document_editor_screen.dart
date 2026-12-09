import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/document_scanner_service.dart';

/// التبويبات المتاحة في محرر المستندات
enum EditorToolTab { filters, signature, redaction, pages }

/// نتيجة الحفظ المرجعة من شاشة تحرير المستند
class DocumentEditorResult {
  final String title;
  final String category;
  final bool saveAsPdf;
  final List<Uint8List> renderedPages;
  final Uint8List? pdfBytes;

  const DocumentEditorResult({
    required this.title,
    required this.category,
    required this.saveAsPdf,
    required this.renderedPages,
    this.pdfBytes,
  });
}

/// محرر مستندات متعدد الصفحات: فلاتر تحسين، تدوير، توقيع إلكتروني، وطمس فسيفسائي (Mosaic)
class DocumentEditorScreen extends StatefulWidget {
  final List<DocumentPageDraft> initialPages;
  final String initialTitle;
  final String category;
  final EditorToolTab initialTab;

  const DocumentEditorScreen({
    super.key,
    required this.initialPages,
    required this.initialTitle,
    required this.category,
    this.initialTab = EditorToolTab.filters,
  });

  @override
  State<DocumentEditorScreen> createState() => _DocumentEditorScreenState();
}

class _DocumentEditorScreenState extends State<DocumentEditorScreen> {
  final ImagePicker _picker = ImagePicker();
  late final TextEditingController _titleController;
  late List<DocumentPageDraft> _pages;
  late EditorToolTab _activeTab;

  int _currentIndex = 0;
  bool _isSaving = false;

  // حالة الرسم والتوقيع
  Color _penColor = const Color(0xFF0F172A);
  double _penWidth = 3.5;
  List<Offset>? _activeStrokePoints;

  // حالة الطمس الفسيفسائي
  RedactionStyle _redactionStyle = RedactionStyle.mosaic;
  Offset? _redactionStart;
  Offset? _redactionCurrent;

  // أبعاد الصورة الحالية لحساب AspectRatio بدقة
  final Map<String, Size> _imageSizeCache = {};

  @override
  void initState() {
    super.initState();
    _pages = List<DocumentPageDraft>.from(widget.initialPages);
    _titleController = TextEditingController(text: widget.initialTitle);
    _activeTab = widget.initialTab;
    for (final p in _pages) {
      _resolveImageSize(p);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  DocumentPageDraft get _currentPage => _pages[_currentIndex];

  Future<void> _resolveImageSize(DocumentPageDraft page) async {
    if (_imageSizeCache.containsKey(page.id)) return;
    try {
      final img = await DocumentScannerService.decodeImage(page.sourceBytes);
      final size = Size(img.width.toDouble(), img.height.toDouble());
      img.dispose();
      if (mounted) {
        setState(() {
          _imageSizeCache[page.id] = size;
        });
      }
    } catch (_) {}
  }

  void _updateCurrentPage(DocumentPageDraft updated) {
    setState(() {
      _pages[_currentIndex] = updated;
    });
  }

  /// تدوير الصفحة 90° مع تدوير إحداثيات التوقيع والطمس المرسومة مسبقاً
  void _rotateCurrentPage() {
    final page = _currentPage;
    final rotatedStrokes = page.strokes
        .map(
          (s) => s.copyWith(
            points: s.points.map((pt) => Offset(1.0 - pt.dy, pt.dx)).toList(),
          ),
        )
        .toList();

    final rotatedRedactions = page.redactions.map((r) {
      final rect = r.normalizedRect;
      final newLeft = 1.0 - rect.bottom;
      final newTop = rect.left;
      final newRight = 1.0 - rect.top;
      final newBottom = rect.right;
      return RedactionBox(
        normalizedRect: Rect.fromLTRB(newLeft, newTop, newRight, newBottom),
        style: r.style,
      );
    }).toList();

    _updateCurrentPage(
      page.copyWith(
        quarterTurns: (page.quarterTurns + 1) % 4,
        strokes: rotatedStrokes,
        redactions: rotatedRedactions,
      ),
    );
  }

  void _applyFilterToAllPages() {
    final activeFilter = _currentPage.filter;
    setState(() {
      _pages = _pages.map((p) => p.copyWith(filter: activeFilter)).toList();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(
            'تم تطبيق فلتر "${activeFilter.label}" على جميع الصفحات (${_pages.length}).',
          ),
        ),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _addPageFromCamera() async {
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
      );
      if (photo == null) return;
      final bytes = await photo.readAsBytes();
      final newPage = DocumentPageDraft(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        sourceBytes: bytes,
        filter: _currentPage.filter,
      );
      await _resolveImageSize(newPage);
      if (mounted) {
        setState(() {
          _pages.add(newPage);
          _currentIndex = _pages.length - 1;
        });
      }
    } catch (e) {
      _showError('تعذر التقاط صفحة جديدة: $e');
    }
  }

  Future<void> _addPagesFromGallery() async {
    try {
      final List<XFile> images = await _picker.pickMultiImage(imageQuality: 88);
      if (images.isEmpty) return;
      final now = DateTime.now().microsecondsSinceEpoch;
      final added = <DocumentPageDraft>[];
      for (int i = 0; i < images.length; i++) {
        final bytes = await images[i].readAsBytes();
        if (bytes.isEmpty) continue;
        final draft = DocumentPageDraft(
          id: '${now}_$i',
          sourceBytes: bytes,
          filter: _currentPage.filter,
        );
        await _resolveImageSize(draft);
        added.add(draft);
      }
      if (added.isNotEmpty && mounted) {
        setState(() {
          _pages.addAll(added);
          _currentIndex = _pages.length - 1;
        });
      }
    } catch (e) {
      _showError('تعذر إضافة صور من المعرض: $e');
    }
  }

  void _deleteCurrentPage() {
    if (_pages.length <= 1) {
      _showError('يجب أن يحتوي المستند على صفحة واحدة على الأقل.');
      return;
    }
    setState(() {
      _pages.removeAt(_currentIndex);
      if (_currentIndex >= _pages.length) {
        _currentIndex = _pages.length - 1;
      }
    });
  }

  void _movePage(int delta) {
    final target = _currentIndex + delta;
    if (target < 0 || target >= _pages.length) return;
    setState(() {
      final item = _pages.removeAt(_currentIndex);
      _pages.insert(target, item);
      _currentIndex = target;
    });
  }

  /// فتح لوحة التوقيع الإلكتروني المخصصة وإدراج التوقيع في المستند
  Future<void> _openSignaturePadDialog() async {
    final List<InkStroke> sigStrokes = [];
    List<Offset>? activeSigPoints;
    Color sigColor = _penColor;

    final inserted = await showDialog<List<InkStroke>>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                title: const Row(
                  children: [
                    Icon(Icons.draw_rounded, color: Color(0xFF0369A1)),
                    SizedBox(width: 8),
                    Text(
                      'لوحة التوقيع الإلكتروني',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: double.infinity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'ارسم توقيعك داخل الإطار ليتم إدراجه أسفل المستند:',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        height: 190,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.grey.shade300,
                            width: 1.5,
                          ),
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final boxSize = Size(
                              constraints.maxWidth,
                              constraints.maxHeight,
                            );
                            return GestureDetector(
                              onPanStart: (details) {
                                final norm = Offset(
                                  (details.localPosition.dx / boxSize.width)
                                      .clamp(0.0, 1.0),
                                  (details.localPosition.dy / boxSize.height)
                                      .clamp(0.0, 1.0),
                                );
                                setDialogState(() {
                                  activeSigPoints = [norm];
                                });
                              },
                              onPanUpdate: (details) {
                                if (activeSigPoints == null) return;
                                final norm = Offset(
                                  (details.localPosition.dx / boxSize.width)
                                      .clamp(0.0, 1.0),
                                  (details.localPosition.dy / boxSize.height)
                                      .clamp(0.0, 1.0),
                                );
                                setDialogState(() {
                                  activeSigPoints!.add(norm);
                                });
                              },
                              onPanEnd: (_) {
                                if (activeSigPoints != null &&
                                    activeSigPoints!.isNotEmpty) {
                                  setDialogState(() {
                                    sigStrokes.add(
                                      InkStroke(
                                        points: List<Offset>.from(
                                          activeSigPoints!,
                                        ),
                                        color: sigColor,
                                        strokeWidth: 4.0,
                                      ),
                                    );
                                    activeSigPoints = null;
                                  });
                                }
                              },
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: CustomPaint(
                                  size: boxSize,
                                  painter: _OverlayAnnotationPainter(
                                    strokes: [
                                      ...sigStrokes,
                                      if (activeSigPoints != null)
                                        InkStroke(
                                          points: activeSigPoints!,
                                          color: sigColor,
                                          strokeWidth: 4.0,
                                        ),
                                    ],
                                    redactions: const [],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              for (final color in const [
                                Color(0xFF0F172A),
                                Color(0xFF1D4ED8),
                                Color(0xFFDC2626),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: InkWell(
                                    onTap: () =>
                                        setDialogState(() => sigColor = color),
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: color,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: sigColor == color
                                              ? Colors.amber
                                              : Colors.transparent,
                                          width: 2.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          TextButton.icon(
                            onPressed: () {
                              setDialogState(() {
                                sigStrokes.clear();
                                activeSigPoints = null;
                              });
                            },
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: const Text('مسح'),
                          ),
                        ],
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
                    onPressed: sigStrokes.isEmpty
                        ? null
                        : () => Navigator.pop(dialogCtx, sigStrokes),
                    child: const Text('إدراج التوقيع'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (inserted != null && inserted.isNotEmpty) {
      // وضع التوقيع في الربع السفلي الأيمن من الصفحة بشكل متناسق
      final mapped = inserted.map((s) {
        return s.copyWith(
          points: s.points
              .map((pt) => Offset(0.58 + (pt.dx * 0.34), 0.74 + (pt.dy * 0.18)))
              .toList(),
        );
      }).toList();

      _updateCurrentPage(
        _currentPage.copyWith(strokes: [..._currentPage.strokes, ...mapped]),
      );
    }
  }

  /// إظهار خيارات الحفظ (صور متعددة الصفحات في الحقيبة أو تصدير كـ PDF)
  Future<void> _showSaveOptions() async {
    final saveChoice = await showModalBottomSheet<bool>(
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
              const Text(
                'حفظ المستند',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: 'اسم المستند',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(sheetCtx, false),
                icon: const Icon(Icons.save_rounded),
                label: Text(
                  _pages.length > 1
                      ? 'حفظ كمستند متعدد الصفحات (${_pages.length} صفحات)'
                      : 'حفظ في الحقيبة',
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(sheetCtx, true),
                icon: const Icon(
                  Icons.picture_as_pdf_rounded,
                  color: Color(0xFFEF4444),
                ),
                label: const Text(
                  'حفظ وتصدير كملف PDF',
                  style: TextStyle(
                    color: Color(0xFFEF4444),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: const BorderSide(color: Color(0xFFEF4444)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );

    if (saveChoice == null) return;
    await _renderAndFinish(saveAsPdf: saveChoice);
  }

  Future<void> _renderAndFinish({required bool saveAsPdf}) async {
    setState(() => _isSaving = true);
    try {
      final rendered = <Uint8List>[];
      for (final page in _pages) {
        final outBytes = await DocumentScannerService.renderProcessedImage(
          sourceBytes: page.sourceBytes,
          filter: page.filter,
          quarterTurns: page.quarterTurns,
          strokes: page.strokes,
          redactions: page.redactions,
        );
        rendered.add(outBytes);
      }

      Uint8List? pdfBytes;
      if (saveAsPdf) {
        pdfBytes = await DocumentScannerService.createPdfFromPages(rendered);
      }

      if (!mounted) return;
      final finalTitle = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : widget.initialTitle;

      Navigator.pop(
        context,
        DocumentEditorResult(
          title: finalTitle,
          category: saveAsPdf ? 'ملفات PDF' : widget.category,
          saveAsPdf: saveAsPdf,
          renderedPages: rendered,
          pdfBytes: pdfBytes,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        _showError('تعذر حفظ المستند: $e');
      }
    }
  }

  void _showError(String msg) {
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
    final page = _currentPage;
    final rawSize = _imageSizeCache[page.id] ?? const Size(3, 4);
    final aspectRatio = page.quarterTurns.isOdd
        ? rawSize.height / rawSize.width
        : rawSize.width / rawSize.height;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFF1F5F9),
        appBar: AppBar(
          title: Text(
            'تحرير المستند (${_currentIndex + 1}/${_pages.length})',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          actions: [
            if (_isSaving)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              TextButton.icon(
                onPressed: _showSaveOptions,
                icon: const Icon(Icons.check_circle_rounded),
                label: const Text(
                  'حفظ',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            // شريط الصفحات العلوي عند وجود أكثر من صفحة
            if (_pages.length > 1)
              SizedBox(
                height: 64,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  scrollDirection: Axis.horizontal,
                  itemCount: _pages.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final selected = idx == _currentIndex;
                    return InkWell(
                      onTap: () => setState(() => _currentIndex = idx),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? primary
                              : (isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected ? primary : Colors.grey.shade400,
                          ),
                        ),
                        child: Text(
                          'صفحة ${idx + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: selected ? Colors.white : null,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

            // منطقة المعاينة التفاعلية
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: AspectRatio(
                    aspectRatio: aspectRatio,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final canvasSize = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return GestureDetector(
                          onPanStart: (details) =>
                              _handlePanStart(details, canvasSize),
                          onPanUpdate: (details) =>
                              _handlePanUpdate(details, canvasSize),
                          onPanEnd: (_) => _handlePanEnd(),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.14),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  _buildFilteredImage(page),
                                  CustomPaint(
                                    size: canvasSize,
                                    painter: _OverlayAnnotationPainter(
                                      strokes: [
                                        ...page.strokes,
                                        if (_activeStrokePoints != null)
                                          InkStroke(
                                            points: _activeStrokePoints!,
                                            color: _penColor,
                                            strokeWidth: _penWidth,
                                          ),
                                      ],
                                      redactions: [
                                        ...page.redactions,
                                        if (_redactionStart != null &&
                                            _redactionCurrent != null)
                                          RedactionBox(
                                            normalizedRect: Rect.fromPoints(
                                              _redactionStart!,
                                              _redactionCurrent!,
                                            ),
                                            style: _redactionStyle,
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),

            // لوحة أدوات التبويب النشط
            _buildActiveToolPanel(isDark, primary),

            // شريط التبويبات السفلي
            _buildBottomTabBar(isDark, primary),
          ],
        ),
      ),
    );
  }

  Widget _buildFilteredImage(DocumentPageDraft page) {
    final matrix = DocumentScannerService.getColorFilterMatrix(page.filter);
    Widget img = Image.memory(
      page.sourceBytes,
      fit: BoxFit.fill,
      gaplessPlayback: true,
    );
    if (matrix != null) {
      img = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: img);
    }
    return RotatedBox(quarterTurns: page.quarterTurns, child: img);
  }

  void _handlePanStart(DragStartDetails details, Size size) {
    final norm = Offset(
      (details.localPosition.dx / size.width).clamp(0.0, 1.0),
      (details.localPosition.dy / size.height).clamp(0.0, 1.0),
    );
    if (_activeTab == EditorToolTab.signature) {
      setState(() {
        _activeStrokePoints = [norm];
      });
    } else if (_activeTab == EditorToolTab.redaction) {
      setState(() {
        _redactionStart = norm;
        _redactionCurrent = norm;
      });
    }
  }

  void _handlePanUpdate(DragUpdateDetails details, Size size) {
    final norm = Offset(
      (details.localPosition.dx / size.width).clamp(0.0, 1.0),
      (details.localPosition.dy / size.height).clamp(0.0, 1.0),
    );
    if (_activeTab == EditorToolTab.signature && _activeStrokePoints != null) {
      setState(() {
        _activeStrokePoints!.add(norm);
      });
    } else if (_activeTab == EditorToolTab.redaction &&
        _redactionStart != null) {
      setState(() {
        _redactionCurrent = norm;
      });
    }
  }

  void _handlePanEnd() {
    if (_activeTab == EditorToolTab.signature &&
        _activeStrokePoints != null &&
        _activeStrokePoints!.isNotEmpty) {
      final newStroke = InkStroke(
        points: List<Offset>.from(_activeStrokePoints!),
        color: _penColor,
        strokeWidth: _penWidth,
      );
      _activeStrokePoints = null;
      _updateCurrentPage(
        _currentPage.copyWith(strokes: [..._currentPage.strokes, newStroke]),
      );
    } else if (_activeTab == EditorToolTab.redaction &&
        _redactionStart != null &&
        _redactionCurrent != null) {
      final rect = Rect.fromPoints(_redactionStart!, _redactionCurrent!);
      _redactionStart = null;
      _redactionCurrent = null;
      if (rect.width > 0.01 && rect.height > 0.01) {
        _updateCurrentPage(
          _currentPage.copyWith(
            redactions: [
              ..._currentPage.redactions,
              RedactionBox(normalizedRect: rect, style: _redactionStyle),
            ],
          ),
        );
      } else {
        setState(() {});
      }
    }
  }

  Widget _buildActiveToolPanel(bool isDark, Color primary) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    switch (_activeTab) {
      case EditorToolTab.filters:
        return Container(
          color: cardBg,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: ScanFilterMode.values.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final mode = ScanFilterMode.values[i];
                    final selected = _currentPage.filter == mode;
                    return ChoiceChip(
                      avatar: Icon(
                        mode.icon,
                        size: 16,
                        color: selected ? Colors.white : primary,
                      ),
                      label: Text(
                        mode.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: selected,
                      onSelected: (_) {
                        _updateCurrentPage(_currentPage.copyWith(filter: mode));
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  TextButton.icon(
                    onPressed: _rotateCurrentPage,
                    icon: const Icon(Icons.rotate_right_rounded, size: 18),
                    label: const Text('تدوير 90°'),
                  ),
                  if (_pages.length > 1)
                    TextButton.icon(
                      onPressed: _applyFilterToAllPages,
                      icon: const Icon(Icons.done_all_rounded, size: 18),
                      label: const Text('تطبيق على الكل'),
                    ),
                ],
              ),
            ],
          ),
        );

      case EditorToolTab.signature:
        return Container(
          color: cardBg,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      for (final color in const [
                        Color(0xFF0F172A),
                        Color(0xFF1D4ED8),
                        Color(0xFFDC2626),
                        Color(0xFF059669),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: InkWell(
                            onTap: () => setState(() => _penColor = color),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _penColor == color
                                      ? Colors.amber
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: _openSignaturePadDialog,
                    icon: const Icon(Icons.draw_rounded, size: 16),
                    label: const Text(
                      'لوحة توقيع',
                      style: TextStyle(fontSize: 12),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Slider(
                      value: _penWidth,
                      min: 1.5,
                      max: 9.0,
                      onChanged: (v) => setState(() => _penWidth = v),
                    ),
                  ),
                  IconButton(
                    tooltip: 'تراجع',
                    onPressed: _currentPage.strokes.isEmpty
                        ? null
                        : () {
                            final next = List<InkStroke>.from(
                              _currentPage.strokes,
                            )..removeLast();
                            _updateCurrentPage(
                              _currentPage.copyWith(strokes: next),
                            );
                          },
                    icon: const Icon(Icons.undo_rounded),
                  ),
                  IconButton(
                    tooltip: 'مسح التوقيعات',
                    onPressed: _currentPage.strokes.isEmpty
                        ? null
                        : () => _updateCurrentPage(
                            _currentPage.copyWith(strokes: []),
                          ),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.red,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

      case EditorToolTab.redaction:
        return Container(
          color: cardBg,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'اسحب بإصبعك فوق البيانات الحساسة لطمسها وحمايتها قبل المشاركة',
                style: TextStyle(fontSize: 11.5, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: 8,
                    children: RedactionStyle.values.map((style) {
                      return ChoiceChip(
                        label: Text(
                          style.label,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: _redactionStyle == style,
                        onSelected: (_) =>
                            setState(() => _redactionStyle = style),
                      );
                    }).toList(),
                  ),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'تراجع',
                        onPressed: _currentPage.redactions.isEmpty
                            ? null
                            : () {
                                final next = List<RedactionBox>.from(
                                  _currentPage.redactions,
                                )..removeLast();
                                _updateCurrentPage(
                                  _currentPage.copyWith(redactions: next),
                                );
                              },
                        icon: const Icon(Icons.undo_rounded),
                      ),
                      IconButton(
                        tooltip: 'مسح الطمس',
                        onPressed: _currentPage.redactions.isEmpty
                            ? null
                            : () => _updateCurrentPage(
                                _currentPage.copyWith(redactions: []),
                              ),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );

      case EditorToolTab.pages:
        return Container(
          color: cardBg,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton.icon(
                onPressed: _addPageFromCamera,
                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                label: const Text('إضافة بالكاميرا'),
              ),
              TextButton.icon(
                onPressed: _addPagesFromGallery,
                icon: const Icon(Icons.photo_library_rounded, size: 18),
                label: const Text('إضافة من المعرض'),
              ),
              IconButton(
                tooltip: 'تقديم الصفحة',
                onPressed: _currentIndex > 0 ? () => _movePage(-1) : null,
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
              IconButton(
                tooltip: 'تأخير الصفحة',
                onPressed: _currentIndex < _pages.length - 1
                    ? () => _movePage(1)
                    : null,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              IconButton(
                tooltip: 'حذف الصفحة',
                onPressed: _pages.length > 1 ? _deleteCurrentPage : null,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.red,
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildBottomTabBar(bool isDark, Color primary) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            _buildTabItem(
              EditorToolTab.filters,
              Icons.tune_rounded,
              'فلاتر وتدوير',
              primary,
            ),
            _buildTabItem(
              EditorToolTab.signature,
              Icons.draw_rounded,
              'توقيع وقلم',
              primary,
            ),
            _buildTabItem(
              EditorToolTab.redaction,
              Icons.blur_on_rounded,
              'طمس حساس',
              primary,
            ),
            _buildTabItem(
              EditorToolTab.pages,
              Icons.collections_rounded,
              'الصفحات',
              primary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabItem(
    EditorToolTab tab,
    IconData icon,
    String label,
    Color primary,
  ) {
    final selected = _activeTab == tab;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeTab = tab),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: selected ? primary : Colors.grey),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? primary : Colors.grey,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// رسام المعاينة المباشرة للتوقيعات ومربعات الطمس الفسيفسائي فوق الصفحة
class _OverlayAnnotationPainter extends CustomPainter {
  final List<InkStroke> strokes;
  final List<RedactionBox> redactions;

  const _OverlayAnnotationPainter({
    required this.strokes,
    required this.redactions,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // رسم مربعات الطمس الحساس
    for (final box in redactions) {
      final rect = Rect.fromLTRB(
        box.normalizedRect.left * size.width,
        box.normalizedRect.top * size.height,
        box.normalizedRect.right * size.width,
        box.normalizedRect.bottom * size.height,
      );

      if (box.style == RedactionStyle.blackout) {
        canvas.drawRect(rect, Paint()..color = const Color(0xFF0F172A));
      } else {
        // شبكة معاينة فسيفسائية واضحة
        const double cell = 8.0;
        bool toggle = false;
        for (double y = rect.top; y < rect.bottom; y += cell) {
          bool rowToggle = toggle;
          for (double x = rect.left; x < rect.right; x += cell) {
            final cellRect = Rect.fromLTWH(
              x,
              y,
              (x + cell <= rect.right) ? cell : rect.right - x,
              (y + cell <= rect.bottom) ? cell : rect.bottom - y,
            );
            canvas.drawRect(
              cellRect,
              Paint()
                ..color = rowToggle
                    ? const Color(0xCC94A3B8)
                    : const Color(0xCC475569),
            );
            rowToggle = !rowToggle;
          }
          toggle = !toggle;
        }
        canvas.drawRect(
          rect,
          Paint()
            ..color = const Color(0xFF0EA5E9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    }

    // رسم ضربات القلم والتوقيع
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (stroke.points.length == 1) {
        final p = Offset(
          stroke.points.first.dx * size.width,
          stroke.points.first.dy * size.height,
        );
        canvas.drawCircle(
          p,
          stroke.strokeWidth / 2,
          Paint()..color = stroke.color,
        );
      } else {
        final path = Path();
        path.moveTo(
          stroke.points.first.dx * size.width,
          stroke.points.first.dy * size.height,
        );
        for (int i = 1; i < stroke.points.length; i++) {
          path.lineTo(
            stroke.points[i].dx * size.width,
            stroke.points[i].dy * size.height,
          );
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OverlayAnnotationPainter oldDelegate) => true;
}
