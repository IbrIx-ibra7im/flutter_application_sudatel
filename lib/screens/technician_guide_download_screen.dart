import 'dart:async';
import 'package:flutter/material.dart';
import '../models/technician_guide_model.dart';
import '../services/technician_guide_service.dart';
import '../services/theme_service.dart';
import 'technician_guide_viewer_screen.dart';

/// شاشة تحميل الملف لدليل الفني - مطابقة تماماً للصورة المرفقة
/// مع أيقونة السحابة، ونصوص الترحيب، ونسبة التحميل الدائرية
class TechnicianGuideDownloadScreen extends StatefulWidget {
  final TechnicianGuideItem guide;

  const TechnicianGuideDownloadScreen({super.key, required this.guide});

  @override
  State<TechnicianGuideDownloadScreen> createState() =>
      _TechnicianGuideDownloadScreenState();
}

class _TechnicianGuideDownloadScreenState
    extends State<TechnicianGuideDownloadScreen>
    with SingleTickerProviderStateMixin {
  double _progress = 0.0;
  Timer? _downloadTimer;
  bool _isCompleted = false;

  @override
  void initState() {
    super.initState();
    _startDownloadAnimation();
  }

  void _startDownloadAnimation() {
    // محاكاة تحميل وحفظ الملف محلياً في الذاكرة بنسبة مئوية سلسة
    _downloadTimer = Timer.periodic(const Duration(milliseconds: 40), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _progress += 0.015;
        if (_progress >= 1.0) {
          _progress = 1.0;
          timer.cancel();
          _onDownloadCompleted();
        }
      });
    });
  }

  Future<void> _onDownloadCompleted() async {
    _isCompleted = true;
    await TechnicianGuideService.markGuideAsDownloaded(widget.guide.id);
    if (!mounted) return;

    // الانتقال المباشر لشاشة العرض والتصفح بعد اكتمال التحميل
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => TechnicianGuideViewerScreen(guide: widget.guide),
      ),
    );
  }

  @override
  void dispose() {
    _downloadTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = context.appPrimaryColor;
    final int percentInt = (_progress * 100).toInt();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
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
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 1. أيقونة السحابة الكبيرة مع السهم (مطابقة للصورة 1)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: context.isDarkMode
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.grey.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.cloud_download_outlined,
                    size: 96,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 32),

                // النص التوضيحي للتحميل
                Text(
                  "لعرض الملف '${widget.guide.title}' تحتاج لتحميله\nأولاً.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.5,
                    color: context.textSecondaryColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),

                // 4. عبارة التصفح بدون انترنت
                Text(
                  'بعد التحميل يمكنك تصفحه في أي وقت بدون\nانترنت.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    color: context.textSecondaryColor,
                  ),
                ),
                const SizedBox(height: 48),

                // 5. مؤشر التقدم الدائري مع النسبة المئوية في المنتصف (مطابق للصورة 1)
                SizedBox(
                  width: 140,
                  height: 140,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // خلفية الحلقة
                      SizedBox(
                        width: 130,
                        height: 130,
                        child: CircularProgressIndicator(
                          value: 1.0,
                          strokeWidth: 8,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            context.isDarkMode
                                ? Colors.white.withValues(alpha: 0.1)
                                : const Color(0xFFF1F5F9),
                          ),
                        ),
                      ),
                      // قوس التقدم الملون
                      SizedBox(
                        width: 130,
                        height: 130,
                        child: CircularProgressIndicator(
                          value: _progress,
                          strokeWidth: 8,
                          strokeCap: StrokeCap.round,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            primaryColor,
                          ),
                        ),
                      ),
                      // النسبة المئوية الرقمية في المركز
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$percentInt%',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: context.textPrimaryColor,
                            ),
                          ),
                          if (_isCompleted)
                            const Text(
                              'اكتمل التحميل',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF10B981),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
