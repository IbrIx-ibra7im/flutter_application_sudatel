import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../services/update_service.dart';

/// نافذة منبثقة تفاعلية واحترافية لنظام التحديث التلقائي والتنزيل المباشر
class UpdateDialog extends StatefulWidget {
  final AppUpdateInfo updateInfo;
  final Future<void> Function()? onRemindLater;

  const UpdateDialog({
    super.key,
    required this.updateInfo,
    this.onRemindLater,
  });

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog>
    with SingleTickerProviderStateMixin {
  late final UpdateDownloader _downloader;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;
  bool get _isWindows => !kIsWeb && Platform.isWindows;

  @override
  void initState() {
    super.initState();
    _downloader = UpdateDownloader(updateInfo: widget.updateInfo);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.94, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _startDownload() {
    _downloader.startDownload();
  }

  void _cancelDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'إلغاء التنزيل',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: const Text('هل أنت متأكد من رغبتك في إلغاء تنزيل التحديث؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('متابعة التنزيل'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('نعم، إلغاء'),
            ),
          ],
        ),
      ),
    );

    if (confirm == true) {
      await _downloader.cancelDownload();
      if (mounted && !widget.updateInfo.isMandatory) {
        Navigator.of(context).pop();
      }
    }
  }

  void _installUpdate() {
    _downloader.installUpdate(context);
  }

  Future<void> _dismissUpdate() async {
    await widget.onRemindLater?.call();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.colorScheme.primary;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (widget.updateInfo.isMandatory) return;
        final currentStatus = _downloader.progressNotifier.value.status;
        if (currentStatus == UpdateStatus.downloading ||
            currentStatus == UpdateStatus.verifying ||
            currentStatus == UpdateStatus.installing) {
          _cancelDownload();
        } else {
          _dismissUpdate();
        }
      },
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
          ),
          elevation: 16,
          backgroundColor: Colors.transparent,
          child: Stack(
            alignment: Alignment.topCenter,
            clipBehavior: Clip.none,
            children: [
              Container(
                constraints: const BoxConstraints(maxWidth: 480),
                padding: const EdgeInsets.fromLTRB(22, 58, 22, 22),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 30,
                      offset: const Offset(0, 12),
                    ),
                  ],
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : Colors.grey.shade200,
                    width: 1.2,
                  ),
                ),
                child: ValueListenableBuilder<DownloadProgress>(
                  valueListenable: _downloader.progressNotifier,
                  builder: (context, progress, _) {
                    return SingleChildScrollView(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: _buildContentByStatus(
                          context,
                          progress,
                          isDark,
                          primaryColor,
                        ),
                      ),
                    );
                  },
                ),
              ),

              // الأيقونة العلوية المنبثقة
              Positioned(
                top: -34,
                child: ValueListenableBuilder<DownloadProgress>(
                  valueListenable: _downloader.progressNotifier,
                  builder: (context, progress, _) {
                    return _buildTopHeaderIcon(
                      progress.status,
                      primaryColor,
                      isDark,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// أيقونة رأس النافذة المنبثقة بحسب الحالة
  Widget _buildTopHeaderIcon(
    UpdateStatus status,
    Color primaryColor,
    bool isDark,
  ) {
    Color iconBgColor = primaryColor;
    IconData iconData = Icons.system_update_rounded;

    if (status == UpdateStatus.readyToInstall ||
        status == UpdateStatus.completed) {
      iconBgColor = const Color(0xFF10B981); // Green
      iconData = Icons.check_circle_rounded;
    } else if (status == UpdateStatus.error) {
      iconBgColor = const Color(0xFFEF4444); // Red
      iconData = Icons.error_outline_rounded;
    } else if (status == UpdateStatus.downloading ||
        status == UpdateStatus.verifying) {
      iconBgColor = const Color(0xFF3B82F6); // Blue
      iconData = Icons.downloading_rounded;
    }

    return ScaleTransition(
      scale:
          (status == UpdateStatus.downloading ||
              status == UpdateStatus.verifying)
          ? _pulseAnimation
          : const AlwaysStoppedAnimation(1.0),
      child: Container(
        height: 68,
        width: 68,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [iconBgColor, iconBgColor.withValues(alpha: 0.82)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: iconBgColor.withValues(alpha: 0.45),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
          border: Border.all(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            width: 3.5,
          ),
        ),
        child: Icon(iconData, color: Colors.white, size: 34),
      ),
    );
  }

  /// بناء المحتوى بحسب حالة التنزيل الحالية
  Widget _buildContentByStatus(
    BuildContext context,
    DownloadProgress progress,
    bool isDark,
    Color primaryColor,
  ) {
    switch (progress.status) {
      case UpdateStatus.downloading:
        return _buildDownloadingView(context, progress, isDark, primaryColor);
      case UpdateStatus.verifying:
        return _buildVerifyingView(context, isDark, primaryColor);
      case UpdateStatus.readyToInstall:
        return _buildReadyToInstallView(context, isDark, primaryColor);
      case UpdateStatus.installing:
        return _buildInstallingView(context, isDark, primaryColor);
      case UpdateStatus.completed:
        return _buildCompletedView(context, isDark, primaryColor);
      case UpdateStatus.error:
        return _buildErrorView(context, progress, isDark, primaryColor);
      case UpdateStatus.idle:
      default:
        return _buildOverviewView(context, isDark, primaryColor);
    }
  }

  /// 1. واجهة استعراض تفاصيل التحديث قبل البدء
  Widget _buildOverviewView(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      key: const ValueKey('overview_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // عنوان التحديث
        const Text(
          'يتوفر تحديث جديد لتطبيق دليل المواقع',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        if (widget.updateInfo.isMandatory) ...[
          const SizedBox(height: 8),
          const Text(
            'هذا التحديث إلزامي للاستمرار في استخدام التطبيق.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFDC2626),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          widget.updateInfo.isMandatory
              ? 'هذا التحديث مطلوب للاستمرار في استخدام التطبيق.'
              : 'يمكنك التحديث الآن للحصول على أحدث التحسينات والإصلاحات.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 18),

        // بطاقة مقارنة الإصدار الحالي بالإصدار الجديد
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // الإصدار الحالي
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      'الإصدار الحالي',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'v${widget.updateInfo.currentVersion}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? Colors.white70
                              : const Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // سهم الانتقال
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: primaryColor,
                  size: 22,
                ),
              ),

              // الإصدار الجديد
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      'الإصدار الجديد',
                      style: TextStyle(
                        fontSize: 11,
                        color: primaryColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: primaryColor.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        'v${widget.updateInfo.version}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: primaryColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // قسم معلومات الحجم والملاحظات
        Row(
          children: [
            Icon(
              Icons.format_list_bulleted_rounded,
              size: 16,
              color: primaryColor,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'تفاصيل التحديث:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                ),
              ),
            ),
            if (widget.updateInfo.fileSizeBytes != null &&
                widget.updateInfo.fileSizeBytes! > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.sd_storage_outlined,
                      size: 12,
                      color: primaryColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      widget.updateInfo.formattedFileSize,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: primaryColor,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),

        // صندوق ملاحظات التحديث
        Container(
          constraints: const BoxConstraints(maxHeight: 140),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: SingleChildScrollView(
            child: widget.updateInfo.releaseNotesList.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (
                        var index = 0;
                        index < widget.updateInfo.releaseNotesList.length;
                        index++
                      )
                        Padding(
                          padding: EdgeInsets.only(
                            bottom:
                                index ==
                                    widget.updateInfo.releaseNotesList.length -
                                        1
                                ? 0
                                : 10,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                size: 18,
                                color: primaryColor,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  widget.updateInfo.releaseNotesList[index],
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.45,
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  )
                : Text(
                    widget.updateInfo.releaseNotes.trim().isNotEmpty
                        ? widget.updateInfo.releaseNotes.trim()
                        : 'يتضمن هذا التحديث تحسينات وإصلاحات جديدة.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF334155),
                    ),
                  ),
          ),
        ),

        const SizedBox(height: 20),

        // زر "تنزيل وتثبيت التحديث داخل التطبيق"
        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            onPressed: kIsWeb
                ? () async => UpdateService.openDownloadUrl(
                    context,
                    url: widget.updateInfo.downloadUrl,
                  )
                : _startDownload,
            icon: const Icon(
              Icons.download_rounded,
              color: Colors.white,
              size: 20,
            ),
            label: Text(
              kIsWeb
                  ? 'تنزيل التحديث مباشرة من GitHub'
                  : _isWindows
                  ? 'تنزيل التحديث وتثبيته الآن'
                  : 'تنزيل تحديث APK وتثبيته',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 2,
            ),
          ),
        ),

        const SizedBox(height: 8),

        // زر الانتقال إلى صفحة الإصدار المحدد على GitHub
        SizedBox(
          height: 44,
          child: OutlinedButton.icon(
            onPressed: () => UpdateService.openReleasesPage(
              context,
              url: widget.updateInfo.releaseTagUrl,
            ),
            icon: Icon(
              Icons.open_in_new_rounded,
              size: 18,
              color: primaryColor,
            ),
            label: Text(
              'فتح صفحة التحديث (${widget.updateInfo.tagName})',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: primaryColor,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: primaryColor.withValues(alpha: 0.45)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),

        const SizedBox(height: 6),

        // زر الإلغاء / لاحقاً
        if (!widget.updateInfo.isMandatory)
          TextButton(
            onPressed: _dismissUpdate,
            child: Text(
              'تذكيري لاحقاً',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white54 : Colors.grey.shade600,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  /// 2. واجهة التحميل المباشر مع شريط التقدم والسرعة
  Widget _buildDownloadingView(
    BuildContext context,
    DownloadProgress progress,
    bool isDark,
    Color primaryColor,
  ) {
    final double value = (progress.percentage / 100.0).clamp(0.0, 1.0);

    return Column(
      key: const ValueKey('downloading_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'جاري تنزيل التحديث...',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          'يتم جلب ملف التحديث مباشرة من صفحة الإصدارات الرسمية',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 24),

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF334155)
                : const Color(0xFFE5E7EB),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.downloading_rounded,
                size: 19,
                color: Color(0xFF64748B),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'جارٍ التحميل... ${progress.percentage.toStringAsFixed(0)}%',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFF8FAFC)
                        : const Color(0xFF475569),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // بطاقة شريط التقدم والنسبة المئوية
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // النسبة المئوية وحجم البيانات
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${progress.percentage.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: primaryColor,
                    ),
                  ),
                  Text(
                    '${progress.formattedDownloadedSize} / ${progress.formattedTotalSize}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF475569),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // شريط التحميل Progress Bar
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  height: 12,
                  child: LinearProgressIndicator(
                    value: value > 0 ? value : null,
                    backgroundColor: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF45B38A),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // السرعة والوقت المتبقي
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.speed_rounded,
                        size: 15,
                        color: isDark ? Colors.white60 : Colors.grey.shade700,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'السرعة: ${progress.formattedSpeed}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.white70 : Colors.grey.shade800,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Icon(
                        Icons.timer_outlined,
                        size: 15,
                        color: isDark ? Colors.white60 : Colors.grey.shade700,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'المتبقي: ${progress.formattedRemainingTime}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.white70 : Colors.grey.shade800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        // زر إلغاء التنزيل
        SizedBox(
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _cancelDownload,
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text(
              'إلغاء التنزيل',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
              side: const BorderSide(color: Color(0xFFEF4444)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 3. واجهة التحقق من سلامة الملف
  Widget _buildVerifyingView(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      key: const ValueKey('verifying_view'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'التحقق من سلامة التحديث...',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'يتم فحص توقيع التشفير (SHA-256) للتأكد من عدم تلف أو تعديل الملف',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 36,
          width: 36,
          child: CircularProgressIndicator(strokeWidth: 3, color: primaryColor),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  /// 4. واجهة اكتمال التنزيل وجاهزية التثبيت
  Widget _buildReadyToInstallView(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      key: const ValueKey('ready_to_install_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '✅ اكتمل التنزيل بنجاح!',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          'تم فحص التحديث والتحقق من سلامة وصحة الملف، وهو جاهز للتثبيت الآن.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 20),

        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.security_rounded,
                color: Color(0xFF10B981),
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  kIsWeb
                      ? 'لتحديث التطبيق، افتح صفحة الإصدارات ونزّل النسخة المناسبة لجهازك.'
                      : _isWindows
                      ? 'سيتم إطلاق مثبت التحديث تلقائياً وإعادة تشغيل التطبيق بالنسخة الجديدة مع الحفاظ على كافة بياناتك.'
                      : 'سيتم فتح مثبت الحزم لتثبيت الإصدار الجديد مباشرة على جهازك دون فقدان أي بيانات.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: isDark ? Colors.white70 : const Color(0xFF065F46),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        // زر التثبيت
        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            onPressed: _installUpdate,
            icon: const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
              size: 20,
            ),
            label: Text(
              _isWindows
                  ? 'إعادة تشغيل التطبيق وتثبيت التحديث'
                  : 'تثبيت التحديث الآن',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 2,
            ),
          ),
        ),

        const SizedBox(height: 8),

        if (!widget.updateInfo.isMandatory)
          TextButton(
            onPressed: _dismissUpdate,
            child: Text(
              'تثبيت لاحقاً',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white54 : Colors.grey.shade600,
              ),
            ),
          ),
      ],
    );
  }

  /// 5. واجهة جاري التثبيت
  Widget _buildInstallingView(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      key: const ValueKey('installing_view'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'جاري تثبيت التحديث...',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          _isWindows
              ? 'يتم تشغيل برنامج التثبيت وإغلاق التطبيق للمتابعة...'
              : 'يتم تشغيل مثبت الحزم لتأكيد التثبيت...',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 24),
        const SizedBox(
          height: 38,
          width: 38,
          child: CircularProgressIndicator(
            strokeWidth: 3.5,
            color: Color(0xFF10B981),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  /// 6. واجهة نجاح التثبيت
  Widget _buildCompletedView(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      key: const ValueKey('completed_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'تم التحديث بنجاح! 🎉',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'تم بدء تثبيت التحديث بنجاح. شكراً لاستخدامك تطبيق دليل المواقع.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 44,
          child: ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'إغلاق',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  /// 7. واجهة حدوث خطأ أثناء التنزيل أو التثبيت
  Widget _buildErrorView(
    BuildContext context,
    DownloadProgress progress,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      key: const ValueKey('error_view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'فشل التحديث ⚠️',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
            color: Color(0xFFEF4444),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'تعذر إتمام عملية تنزيل أو تثبيت التحديث.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 16),

        // تفاصيل الخطأ
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFEF4444).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFFEF4444).withValues(alpha: 0.25),
            ),
          ),
          child: Text(
            progress.errorMessage ?? 'حدث خطأ غير متوقع أثناء الاتصال بالخادم.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFFEF4444),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),

        const SizedBox(height: 20),

        // أزرار إعادة المحاولة والانتقال لصفحة الإصدارات والإغلاق
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: ElevatedButton.icon(
                  onPressed: _startDownload,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text(
                    'إعادة المحاولة',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (!widget.updateInfo.isMandatory) ...[
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('إلغاء'),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 42,
          child: OutlinedButton.icon(
            onPressed: () => UpdateService.openReleasesPage(
              context,
              url: widget.updateInfo.releaseTagUrl,
            ),
            icon: Icon(
              Icons.open_in_new_rounded,
              size: 17,
              color: primaryColor,
            ),
            label: Text(
              'فتح صفحة التحديث للتحميل اليدوي',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: primaryColor,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: primaryColor.withValues(alpha: 0.45)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
