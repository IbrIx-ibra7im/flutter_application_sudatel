import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/workshop_model.dart';
import '../services/theme_service.dart';

class DetailScreen extends StatelessWidget {
  final Workshop workshop;

  const DetailScreen({super.key, required this.workshop});

  Future<void> _callNumber(BuildContext context, String number) async {
    final Uri url = Uri.parse('tel:$number');
    final messenger = ScaffoldMessenger.of(context);
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        _showSnackBarMessenger(
          messenger,
          'تعذر إجراء المكالمة للهاتف: $number',
          isError: true,
        );
      }
    } catch (_) {
      _showSnackBarMessenger(
        messenger,
        'خطأ أثناء محاولة الاتصال بالهاتف',
        isError: true,
      );
    }
  }

  Future<void> _smsNumber(BuildContext context, String number) async {
    final Uri url = Uri.parse('sms:$number');
    final messenger = ScaffoldMessenger.of(context);
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        _showSnackBarMessenger(
          messenger,
          'تعذر إرسال رسالة للهاتف: $number',
          isError: true,
        );
      }
    } catch (_) {
      _showSnackBarMessenger(
        messenger,
        'خطأ أثناء محاولة إرسال الرسالة',
        isError: true,
      );
    }
  }

  void _copyToClipboard(BuildContext context, String number) {
    Clipboard.setData(ClipboardData(text: number));
    _showSnackBar(context, 'تم نسخ الرقم $number إلى الحافظة بنجاح');
  }

  void _showSnackBar(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    _showSnackBarMessenger(
      ScaffoldMessenger.of(context),
      message,
      isError: isError,
    );
  }

  void _showSnackBarMessenger(
    ScaffoldMessengerState messenger,
    String message, {
    bool isError = false,
  }) {
    messenger.showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Row(
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.check_circle_outline,
                color: Colors.white,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(message, style: const TextStyle(fontSize: 14)),
              ),
            ],
          ),
        ),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(12),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = ThemeService.primaryColor;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        appBar: AppBar(
          title: const Text('تفاصيل الورشة والخدمة'),
          elevation: 0,
          backgroundColor: Colors.transparent,
          flexibleSpace: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [primary, primary.withValues(alpha: 0.85)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          actions: [
            IconButton(
              icon: const Icon(Icons.share_outlined),
              tooltip: 'مشاركة التفاصيل',
              onPressed: () => _shareWorkshopDetails(context),
            ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header Card Visual representation
                  _buildTopVisualCard(context),

                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Workshop Core Info Card
                        _buildWorkshopInfoCard(context),
                        const SizedBox(height: 16),

                        // Guard 1 Details
                        if (workshop.guard1.isNotEmpty)
                          _buildGuardCard(
                            context,
                            title: 'الحارس الأول (الرئيسي)',
                            guardName: workshop.guard1,
                            phone1: workshop.guard1Phone1,
                            phone2: workshop.guard1Phone2,
                            avatarColor: primary.withValues(alpha: 0.12),
                            iconColor: primary,
                          ),
                        const SizedBox(height: 16),

                        // Guard 2 Details
                        if (workshop.guard2.isNotEmpty)
                          _buildGuardCard(
                            context,
                            title: 'الحارس الثاني (الاحتياطي)',
                            guardName: workshop.guard2,
                            phone1: workshop.guard2Phone1,
                            phone2: workshop.guard2Phone2,
                            avatarColor: primary.withValues(alpha: 0.12),
                            iconColor: primary,
                          ),

                        const SizedBox(height: 24),

                        // Premium Share Button
                        _buildShareButton(context),
                        const SizedBox(height: 30),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopVisualCard(BuildContext context) {
    final primary = ThemeService.primaryColor;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primary, primary.withValues(alpha: 0.85)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: onPrimary.withValues(alpha: 0.15),
              shape: BoxShape.circle,
              border: Border.all(
                color: onPrimary.withValues(alpha: 0.3),
                width: 2,
              ),
            ),
            child: Icon(Icons.storefront, color: onPrimary, size: 50),
          ),
          const SizedBox(height: 16),
          Text(
            workshop.workshop,
            style: TextStyle(
              color: onPrimary,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.location_on,
                color: onPrimary.withValues(alpha: 0.7),
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(
                workshop.area,
                style: TextStyle(
                  color: onPrimary.withValues(alpha: 0.7),
                  fontSize: 15,
                ),
              ),
              const SizedBox(width: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: onPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'معرف: ${workshop.id}',
                  style: TextStyle(
                    color: onPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWorkshopInfoCard(BuildContext context) {
    final primary = ThemeService.primaryColor;

    return Card(
      elevation: 0,
      color: context.cardBgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: context.borderColor, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, color: primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  'بيانات العميل والورشة',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimaryColor,
                  ),
                ),
              ],
            ),
            Divider(height: 24, thickness: 1, color: context.borderColor),
            _buildInfoRow(
              context,
              Icons.person,
              'اسم العميل / المستفيد:',
              workshop.name,
            ),
            _buildInfoRow(
              context,
              Icons.storefront,
              'اسم الورشة المسجلة:',
              workshop.workshop,
            ),
            _buildInfoRow(
              context,
              Icons.location_city,
              'المنطقة الجغرافية:',
              workshop.area,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.textSecondaryColor),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(color: context.textSecondaryColor, fontSize: 14),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value.isNotEmpty ? value : 'غير متوفر',
              style: TextStyle(
                color: context.textPrimaryColor,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuardCard(
    BuildContext context, {
    required String title,
    required String guardName,
    required String phone1,
    required String phone2,
    required Color avatarColor,
    required Color iconColor,
  }) {
    return Card(
      elevation: 0,
      color: context.cardBgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: context.borderColor, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: avatarColor,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.shield, color: iconColor, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimaryColor,
                  ),
                ),
              ],
            ),
            Divider(height: 24, thickness: 1, color: context.borderColor),
            Row(
              children: [
                Icon(Icons.badge, size: 18, color: context.textSecondaryColor),
                const SizedBox(width: 12),
                Text(
                  'الاسم الكامل:',
                  style: TextStyle(
                    color: context.textSecondaryColor,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    guardName,
                    style: TextStyle(
                      color: context.textPrimaryColor,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            if (phone1.isNotEmpty || phone2.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'أرقام الهواتف للاتصال السريع:',
                style: TextStyle(
                  color: context.textSecondaryColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              if (phone1.isNotEmpty)
                _buildPhoneActionRow(context, phone1, 'رقم رئيسي'),
              if (phone2.isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildPhoneActionRow(context, phone2, 'رقم بديل'),
              ],
            ] else ...[
              const SizedBox(height: 12),
              Text(
                'لا توجد أرقام هواتف مسجلة لهذا الحارس.',
                style: TextStyle(
                  color: context.textSecondaryColor,
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneActionRow(
    BuildContext context,
    String number,
    String label,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.chipBgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.textSecondaryColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  number,
                  style: TextStyle(
                    fontSize: 15,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                    color: context.textPrimaryColor,
                  ),
                ),
              ],
            ),
          ),

          // Action Buttons
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Copy
              _buildMiniActionBtn(
                icon: Icons.copy_outlined,
                color: context.textSecondaryColor,
                bgColor: context.isDarkMode
                    ? const Color(0xFF334155)
                    : Colors.grey.shade200,
                tooltip: 'نسخ الرقم',
                onPressed: () => _copyToClipboard(context, number),
              ),
              const SizedBox(width: 8),

              // SMS
              _buildMiniActionBtn(
                icon: Icons.sms_outlined,
                color: const Color(0xFF3B82F6),
                bgColor: const Color(0xFFEFF6FF),
                tooltip: 'إرسال رسالة SMS',
                onPressed: () => _smsNumber(context, number),
              ),
              const SizedBox(width: 8),

              // Call
              _buildMiniActionBtn(
                icon: Icons.phone_forwarded,
                color: const Color(0xFF10B981),
                bgColor: const Color(0xFFECFDF5),
                tooltip: 'اتصال هاتفى مباشر',
                onPressed: () => _callNumber(context, number),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniActionBtn({
    required IconData icon,
    required Color color,
    required Color bgColor,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(30),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 18),
        ),
      ),
    );
  }

  void _shareWorkshopDetails(BuildContext context) {
    final buffer = StringBuffer();
    buffer.writeln('📋 *تفاصيل الورشة والخدمة* 📋');
    buffer.writeln();
    buffer.writeln('🔹 *معرف الورشة:* #${workshop.id}');
    buffer.writeln('🔹 *اسم الورشة:* ${workshop.workshop}');
    buffer.writeln('🔹 *المنطقة الجغرافية:* ${workshop.area}');
    buffer.writeln('🔹 *المستفيد / العميل:* ${workshop.name}');

    if (workshop.guard1.isNotEmpty || workshop.guard2.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('🛡️ *بيانات الحراسة والتواصل:*');

      if (workshop.guard1.isNotEmpty) {
        buffer.writeln();
        buffer.writeln('1️⃣ *الحارس الأول (الرئيسي):* ${workshop.guard1}');
        if (workshop.guard1Phone1.isNotEmpty) {
          buffer.writeln(' 📞 رقم رئيسي: ${workshop.guard1Phone1}');
        }
        if (workshop.guard1Phone2.isNotEmpty) {
          buffer.writeln(' 📞 رقم بديل: ${workshop.guard1Phone2}');
        }
      }

      if (workshop.guard2.isNotEmpty) {
        buffer.writeln();
        buffer.writeln('2️⃣ *الحارس الثاني (الاحتياطي):* ${workshop.guard2}');
        if (workshop.guard2Phone1.isNotEmpty) {
          buffer.writeln(' 📞 رقم رئيسي: ${workshop.guard2Phone1}');
        }
        if (workshop.guard2Phone2.isNotEmpty) {
          buffer.writeln(' 📞 رقم بديل: ${workshop.guard2Phone2}');
        }
      }
    }

    buffer.writeln();
    buffer.writeln('📱 تمت المشاركة من *نظام إدارة الورش والحراسة*');

    SharePlus.instance.share(
      ShareParams(
        text: buffer.toString(),
        subject: 'تفاصيل ورشة: ${workshop.workshop}',
      ),
    );
  }

  Widget _buildShareButton(BuildContext context) {
    final isDarkMode = context.isDarkMode;
    final primary = ThemeService.primaryColor;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          colors: [primary, primary.withValues(alpha: 0.85)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: isDarkMode ? 0.2 : 0.35),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ElevatedButton.icon(
        onPressed: () => _shareWorkshopDetails(context),
        icon: const Icon(Icons.share, size: 20),
        label: const Text(
          'مشاركة كافة تفاصيل الورشة',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}
