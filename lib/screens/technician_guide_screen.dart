import 'package:flutter/material.dart';
import '../models/technician_guide_model.dart';
import '../services/technician_guide_service.dart';
import '../services/theme_service.dart';
import 'technician_guide_viewer_screen.dart';

/// الشاشة الرئيسية لقسم "دليل الفني"
/// تعرض شبكة البطاقات (2 عمود) مطابقة تماماً للصورة 3 المرفقة
/// عند الضغط على الدليل: إذا كان محملاً يُفتح مباشرة، وإذا لم يكن محملاً يفتح شاشة التحميل (الصورة 1)
class TechnicianGuideScreen extends StatefulWidget {
  const TechnicianGuideScreen({super.key});

  @override
  State<TechnicianGuideScreen> createState() => _TechnicianGuideScreenState();
}

class _TechnicianGuideScreenState extends State<TechnicianGuideScreen> {
  String _searchQuery = '';
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadGuides();
  }

  Future<void> _loadGuides() async {
    setState(() => _isLoading = true);
    await TechnicianGuideService.initialize();
    if (mounted) setState(() => _isLoading = false);
  }

  void _onGuideTap(TechnicianGuideItem guide) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => TechnicianGuideViewerScreen(guide: guide),
      ),
    ).then((_) => setState(() {}));
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = context.appPrimaryColor;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        // شريط العنوان مطابقة للصورة 3 مع استبدال اسم ذاكر بـ "دليل الفني"
        appBar: AppBar(
          title: const Text(
            'دليل الفني',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          centerTitle: true,
          elevation: 0,
          backgroundColor: primaryColor,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ValueListenableBuilder<List<TechnicianGuideItem>>(
                valueListenable: TechnicianGuideService.guidesNotifier,
                builder: (context, allGuides, _) {
                  final filtered = allGuides.where((g) {
                    if (_searchQuery.isEmpty) return true;
                    return g.title.toLowerCase().contains(
                          _searchQuery.toLowerCase(),
                        ) ||
                        g.category.toLowerCase().contains(
                          _searchQuery.toLowerCase(),
                        );
                  }).toList();

                  return Column(
                    children: [
                      // شريط البحث المباشر
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                        child: TextField(
                          onChanged: (val) =>
                              setState(() => _searchQuery = val),
                          decoration: InputDecoration(
                            hintText: 'بحث في أدلة وكتالوجات الفني...',
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () =>
                                        setState(() => _searchQuery = ''),
                                  )
                                : null,
                            filled: true,
                            fillColor: context.cardBgColor,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: context.borderColor,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: context.borderColor,
                              ),
                            ),
                          ),
                        ),
                      ),

                      // تتكيف شبكة الأدلة مع عرض الشاشة ومساحة النافذة.
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: () async {
                            await TechnicianGuideService.syncWithDatabase();
                            if (mounted) setState(() {});
                          },
                          child: filtered.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    SizedBox(
                                      height:
                                          MediaQuery.of(context).size.height *
                                          0.45,
                                      child: Center(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 32,
                                          ),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.all(
                                                  18,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: primaryColor
                                                      .withValues(alpha: 0.1),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Icon(
                                                  Icons.menu_book_rounded,
                                                  size: 52,
                                                  color: primaryColor,
                                                ),
                                              ),
                                              const SizedBox(height: 16),
                                              Text(
                                                _searchQuery.isEmpty
                                                    ? 'لا توجد كتب أو أدلة مضافة حالياً'
                                                    : 'لا توجد أدلة مطابقة للبحث',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.bold,
                                                  color:
                                                      context.textPrimaryColor,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                _searchQuery.isEmpty
                                                    ? 'أضف ملفات PDF إلى مجلد lib/book وأعد بناء التطبيق.'
                                                    : 'جرّب البحث بكلمة أو تصنيف آخر.',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: context
                                                      .textSecondaryColor,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : LayoutBuilder(
                                  builder: (context, _) {
                                    return GridView.builder(
                                      padding: const EdgeInsets.all(14),
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      gridDelegate:
                                          const SliverGridDelegateWithMaxCrossAxisExtent(
                                            maxCrossAxisExtent: 420,
                                            mainAxisExtent: 230,
                                            crossAxisSpacing: 14,
                                            mainAxisSpacing: 14,
                                          ),
                                      itemCount: filtered.length,
                                      itemBuilder: (context, index) {
                                        final guide = filtered[index];
                                        return _buildGuideCard(
                                          guide,
                                          primaryColor,
                                        );
                                      },
                                    );
                                  },
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  /// بناء بطاقة الدليل (مطابقة تماماً للصورة 3)
  Widget _buildGuideCard(TechnicianGuideItem guide, Color primaryColor) {
    return InkWell(
      onTap: () => _onGuideTap(guide),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: context.isDarkMode ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: context.isDarkMode
                ? const Color(0xFF334155)
                : const Color(0xFF1E293B),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // أيقونة الحالة (موجود بالجهاز أو بحاجة لتحميل)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (guide.isDownloaded)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle,
                          size: 12,
                          color: Color(0xFF10B981),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'محمل',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Icon(
                    Icons.cloud_download_outlined,
                    size: 16,
                    color: Colors.grey.shade500,
                  ),
                if (guide.hasPdf)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'PDF',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: Colors.red,
                      ),
                    ),
                  ),
              ],
            ),
            const Spacer(),

            // اسم الدليل بالخط العربي العريض في المنتصف (مطابق للصورة 3)
            Text(
              guide.title,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.bold,
                height: 1.4,
                color: context.textPrimaryColor,
              ),
            ),
            const Spacer(),

            // الحجم أو عدد الصفحات
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 13,
                  color: context.textSecondaryColor,
                ),
                const SizedBox(width: 4),
                Text(
                  guide.hasPdf
                      ? guide.formattedSize
                      : '${guide.pageCount} صفحة',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.textSecondaryColor,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
