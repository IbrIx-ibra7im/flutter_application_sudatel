import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/theme_service.dart';
import '../services/update_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _whatsappMsgController = TextEditingController();
  String _appVersion = '1.2.0';
  bool _isCheckingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      setState(() {
        _appVersion = info.version;
      });
    } catch (_) {}
  }

  Future<void> _checkForUpdates() async {
    if (_isCheckingUpdate) return;
    setState(() {
      _isCheckingUpdate = true;
    });
    try {
      await UpdateService.checkAndPromptUpdate(context, isManual: true);
    } finally {
      if (mounted) {
        setState(() {
          _isCheckingUpdate = false;
        });
      }
    }
  }

  Future<void> _sendWhatsAppMessage() async {
    final msg = _whatsappMsgController.text.trim();
    if (msg.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الرجاء كتابة رسالة أولاً!'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final url = 'https://wa.me/249127848683?text=${Uri.encodeComponent(msg)}';
    final uri = Uri.parse(url);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        _whatsappMsgController.clear();
        if (mounted) setState(() {});
      } else {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('تعذر فتح تطبيق واتساب.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('خطأ أثناء محاولة فتح واتساب: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  void dispose() {
    _whatsappMsgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        appBar: AppBar(
          title: const Text('الإعدادات والمظهر والدعم'),
          elevation: 0,
          backgroundColor: Colors.transparent,
          flexibleSpace: ValueListenableBuilder<Color>(
            valueListenable: ThemeService.primaryColorNotifier,
            builder: (context, primary, _) {
              return Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [primary, primary.withValues(alpha: 0.85)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              );
            },
          ),
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // بطاقة تخصيص الثيمات والمظهر ومجموعة الألوان
                  _buildThemeCard(),
                  const SizedBox(height: 16),

                  // بطاقة فحص تحديثات التطبيق من GitHub
                  _buildUpdatesSettingsCard(),
                  const SizedBox(height: 16),

                  // بطاقة إعدادات وتفعيل الإشعارات بالخلفية
                  _buildNotificationsSettingsCard(),
                  const SizedBox(height: 16),

                  // بطاقة نبذة عن البرنامج والميزات
                  _buildAboutAppCard(),
                  const SizedBox(height: 16),

                  // WhatsApp Contact Card
                  _buildWhatsAppCard(),
                  const SizedBox(height: 16),

                  // Technical Support Numbers Card
                  _buildSupportNumbersCard(),
                  const SizedBox(height: 30),

                  // Version display footer
                  _buildVersionFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildThemeCard() {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeModeNotifier,
      builder: (context, currentMode, _) {
        return ValueListenableBuilder<Color>(
          valueListenable: ThemeService.primaryColorNotifier,
          builder: (context, currentColor, _) {
            final isDark = Theme.of(context).brightness == Brightness.dark;

            return Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : Colors.grey.shade100,
                  width: 1,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // العنوان
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: currentColor.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.palette_rounded,
                            color: currentColor,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'مظهر وثيمات التطبيق',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'التبديل بين النمط الفاتح والداكن واختيار ألوان الواجهة',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 24, thickness: 1),

                    // نمط العرض: فاتح / داكن / تلقائي
                    const Text(
                      'نمط العرض:',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildThemeModeButton(
                            title: 'وضع فاتح',
                            icon: Icons.light_mode_rounded,
                            isSelected: currentMode == ThemeMode.light,
                            activeColor: currentColor,
                            onTap: () =>
                                ThemeService.setThemeMode(ThemeMode.light),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildThemeModeButton(
                            title: 'وضع داكن',
                            icon: Icons.dark_mode_rounded,
                            isSelected: currentMode == ThemeMode.dark,
                            activeColor: currentColor,
                            onTap: () =>
                                ThemeService.setThemeMode(ThemeMode.dark),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildThemeModeButton(
                            title: 'تلقائي النظام',
                            icon: Icons.brightness_auto_rounded,
                            isSelected: currentMode == ThemeMode.system,
                            activeColor: currentColor,
                            onTap: () =>
                                ThemeService.setThemeMode(ThemeMode.system),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),
                    const Divider(height: 1, thickness: 1),
                    const SizedBox(height: 14),

                    // مجموعة الألوان
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'مجموعة ألوان التطبيق:',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: currentColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: currentColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'اللون المعتمد',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: currentColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // مربعات الألوان الاحترافية
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: ThemeService.presetColors.map((item) {
                        final color = item['color'] as Color;
                        final name = item['name'] as String;
                        final isSelected =
                            currentColor.toARGB32() == color.toARGB32();

                        return Tooltip(
                          message: name,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => ThemeService.setPrimaryColor(color),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? color.withValues(alpha: 0.15)
                                    : (isDark
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFFF8FAFC)),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? color
                                      : Colors.grey.withValues(alpha: 0.2),
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: color.withValues(alpha: 0.35),
                                          blurRadius: 4,
                                          offset: const Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                    child: isSelected
                                        ? const Icon(
                                            Icons.check,
                                            size: 12,
                                            color: Colors.white,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    name,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color: isSelected ? color : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildThemeModeButton({
    required String title,
    required IconData icon,
    required bool isSelected,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : activeColor.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? activeColor
                : activeColor.withValues(alpha: 0.15),
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? Colors.white : activeColor,
            ),
            const SizedBox(height: 4),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isSelected ? Colors.white : activeColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdatesSettingsCard() {
    final primary = Theme.of(context).colorScheme.primary;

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
            // ترويسة البطاقة
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.system_update_rounded,
                    color: primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تحديثات التطبيق والتنزيل المباشر',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimaryColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'البحث عن آخر إصدار وتنزيل التحديثات المباشرة',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.textSecondaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24, thickness: 1),

            // شريط عرض الإصدار المثبت
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: context.inputFillColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.borderColor),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_rounded,
                    color: primary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'الإصدار المثبت حالياً:',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.textSecondaryColor,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'v$_appVersion',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // خيار التبديل للتحقق التلقائي عند بدء التشغيل
            ValueListenableBuilder<bool>(
              valueListenable: UpdateService.autoCheckEnabledNotifier,
              builder: (context, autoCheck, _) {
                return Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'التحقق التلقائي عند التشغيل',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: context.textPrimaryColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'فحص الإصدارات الجديدة تلقائياً عند فتح التطبيق',
                            style: TextStyle(
                              fontSize: 12,
                              color: context.textSecondaryColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: autoCheck,
                      onChanged: (val) async {
                        await UpdateService.setAutoCheckEnabled(val);
                      },
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            // زر البحث عن تحديثات
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _isCheckingUpdate ? null : _checkForUpdates,
                icon: _isCheckingUpdate
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 20),
                label: Text(
                  _isCheckingUpdate
                      ? 'جاري فحص المستودع...'
                      : 'البحث عن تحديثات الآن',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton.icon(
                onPressed: () => UpdateService.openReleasesPage(context),
                icon: Icon(Icons.open_in_new_rounded, size: 18, color: primary),
                label: Text(
                  'الانتقال إلى صفحة الإصدارات (Releases)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: primary,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: primary.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationsSettingsCard() {
    return ValueListenableBuilder<bool>(
      valueListenable: ThemeService.notificationsEnabledNotifier,
      builder: (context, notifsEnabled, _) {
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
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color:
                            (notifsEnabled
                                    ? const Color(0xFF10B981)
                                    : Colors.grey)
                                .withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        notifsEnabled
                            ? Icons.notifications_active_rounded
                            : Icons.notifications_off_rounded,
                        color: notifsEnabled
                            ? const Color(0xFF10B981)
                            : Colors.grey,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'الإشعارات والتنبيهات الميدانية',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: context.textPrimaryColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            notifsEnabled
                                ? 'التنبيهات تعمل في خلفية التطبيق وعند التشغيل'
                                : 'التنبيهات متوقفة حالياً',
                            style: TextStyle(
                              fontSize: 12,
                              color: context.textSecondaryColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: notifsEnabled,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (val) async {
                        await ThemeService.setNotificationsEnabled(val);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                val
                                    ? 'تم تفعيل التنبيهات في خلفية التطبيق وحفظها محلياً'
                                    : 'تم إيقاف ظهور التنبيهات',
                              ),
                              backgroundColor: val
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF64748B),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
                const Divider(height: 24, thickness: 1),
                Text(
                  'عند تفعيل هذا الخيار، يقوم النظام بفحص دورات صيانة المولدات (تغيير الزيوت والفلاتر) في خلفية التطبيق وتنبيهك فور استحقاق أي موقع للصيانة، بالإضافة لرسائل وتنبيهات الإدارة.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: context.textSecondaryColor,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAboutAppCard() {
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
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: context.appPrimaryColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.info_outline_rounded,
                    color: context.appPrimaryColor,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'نبذة عن البرنامج',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimaryColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'دليل المواقع — إدارة الورش والحراسة وصيانة المولدات',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.textSecondaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24, thickness: 1),
            Text(
              'نظام تقني متقدم صُمم خصيصاً لتنظيم وإدارة مواقع العمل الميدانية ومتابعة طواقم الحراسة وصيانة المولدات الكهربائية بأعلى كفاءة وسرعة، مع دعم التشغيل دون اتصال والمزامنة السحابية اللحظية.',
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: context.textSecondaryColor,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'أهم مميزات وركائز النظام:',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
                color: context.textPrimaryColor,
              ),
            ),
            const SizedBox(height: 12),
            _buildAboutFeatureItem(
              icon: Icons.storefront_rounded,
              title: 'دليل الورش والمواقع الميدانية',
              desc:
                  'بحث فوري وفلترة جغرافية للمناطق واستعراض سريع لكافة المواقع.',
            ),
            _buildAboutFeatureItem(
              icon: Icons.shield_rounded,
              title: 'إدارة الحراسة والاتصال المباشر',
              desc:
                  'بيانات كاملة للحراس مع إمكانية الاتصال الهاتفي والمراسلة النصية بلمسة واحدة.',
            ),
            _buildAboutFeatureItem(
              icon: Icons.electric_bolt_rounded,
              title: 'نظام صيانة المولدات الذكي',
              desc:
                  'حساب تلقائي لساعات التشغيل واستحقاق الزيوت والفلاتر وفق معيار الألوان الخمسة.',
            ),
            _buildAboutFeatureItem(
              icon: Icons.compare_arrows_rounded,
              title: 'مقارنة الزيارات وكشف التباين',
              desc:
                  'متابعة دقيقة لقراءات العداد السابقة ومقارنتها بالزيارة الحالية لكشف أي تباين في التشغيل.',
            ),
            _buildAboutFeatureItem(
              icon: Icons.offline_bolt_rounded,
              title: 'قاعدة بيانات محلية Offline-First',
              desc:
                  'حفظ وتخزين محلي فوري عبر Hive مع المزامنة التلقائية مع سيرفر Supabase.',
            ),
            _buildAboutFeatureItem(
              icon: Icons.palette_rounded,
              title: 'تخصيص كامل للمظهر والثيمات',
              desc:
                  'دعم الوضع الليلي الداكن والوضع الفاتح مع 8 لوحات ألوان راقية منتقاة.',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAboutFeatureItem({
    required IconData icon,
    required String title,
    required String desc,
  }) {
    final primary = Theme.of(context).primaryColor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimaryColor,
                  ),
                ),
                Text(
                  desc,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: context.textSecondaryColor,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWhatsAppCard() {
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
                  decoration: const BoxDecoration(
                    color: Color(0xFFDCF8C6), // WhatsApp light green
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chat,
                    color: Color(0xFF25D366),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'تواصل معنا عبر واتساب',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimaryColor,
                  ),
                ),
              ],
            ),
            const Divider(height: 24, thickness: 1),
            Text(
              'يمكنك إرسال استفساراتك أو اقتراحاتك مباشرة إلى الدعم الفني عبر رقم الواتساب المخصص:',
              style: TextStyle(
                fontSize: 13,
                color: context.textSecondaryColor,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _whatsappMsgController,
              maxLines: 3,
              style: TextStyle(color: context.textPrimaryColor),
              decoration: InputDecoration(
                hintText: 'اكتب رسالتك هنا للتواصل مع الدعم الفني...',
                hintStyle: TextStyle(
                  color: context.textSecondaryColor.withValues(alpha: 0.6),
                  fontSize: 13,
                ),
                filled: true,
                fillColor: context.inputFillColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.borderColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: Color(0xFF25D366),
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.all(14),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _sendWhatsAppMessage,
                icon: const Icon(Icons.send, size: 18),
                label: const Text(
                  'إرسال عبر الواتساب',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVersionFooter() {
    return Center(
      child: Column(
        children: [
          // صور المصمم بشكل دائري احترافي
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [
                  Theme.of(context).colorScheme.primary,
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.82),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.2),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: CircleAvatar(
              radius: 36,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: ClipOval(
                child: Image.asset(
                  'lib/assets/ibrahim.jpeg',
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Icon(
                    Icons.person,
                    color: Theme.of(context).colorScheme.primary,
                    size: 36,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'تصميم وبرمجة',
            style: TextStyle(
              fontSize: 11,
              color: context.textSecondaryColor,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'ابراهيم اسامة ابراهيم',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'إصدار التطبيق الحالي: $_appVersion',
            style: TextStyle(
              fontSize: 12,
              color: context.textSecondaryColor,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'جميع الحقوق محفوظة © 2026',
            style: TextStyle(
              fontSize: 10,
              color: context.textSecondaryColor.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _callNumber(String number) async {
    final Uri url = Uri.parse('tel:$number');
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        _showSnackBar('تعذر إجراء المكالمة للهاتف: $number', isError: true);
      }
    } catch (_) {
      _showSnackBar('خطأ أثناء محاولة الاتصال بالهاتف', isError: true);
    }
  }

  Future<void> _smsNumber(String number) async {
    final Uri url = Uri.parse('sms:$number');
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        _showSnackBar('تعذر إرسال رسالة للهاتف: $number', isError: true);
      }
    } catch (_) {
      _showSnackBar('خطأ أثناء محاولة إرسال الرسالة', isError: true);
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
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

  Widget _buildSupportNumbersCard() {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDarkMode ? const Color(0xFF1E293B) : Colors.white;
    final titleColor = isDarkMode ? Colors.white : const Color(0xFF1E293B);
    final subtitleColor = isDarkMode ? Colors.white60 : Colors.grey.shade600;

    return Card(
      elevation: 0,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isDarkMode ? Colors.white12 : Colors.grey.shade100,
          width: 1,
        ),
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
                    color: context.appPrimaryColor.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.support_agent,
                    color: Theme.of(context).colorScheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'أرقام الدعم الفني المباشر',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: titleColor,
                  ),
                ),
              ],
            ),
            const Divider(height: 24, thickness: 1),
            Text(
              'يمكنك التواصل مع الدعم الفني مباشرة عبر الاتصال الهاتفي أو الرسائل النصية القصيرة:',
              style: TextStyle(fontSize: 13, color: subtitleColor, height: 1.4),
            ),
            const SizedBox(height: 16),

            // Support Phone 1: Call 0120121921
            _buildContactRow(
              title: 'رقم الاتصال المباشر والدعم الفني',
              number: '0120121921',
              onCallPressed: () => _callNumber('0120121921'),
              onSmsPressed: () => _smsNumber('0120121921'),
            ),
            const SizedBox(height: 12),

            // Support Phone 2: SMS & Call 0906840981
            _buildContactRow(
              title: 'رقم الطوارئ والرسائل النصية القصيرة',
              number: '0906840981',
              onCallPressed: () => _callNumber('0906840981'),
              onSmsPressed: () => _smsNumber('0906840981'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactRow({
    required String title,
    required String number,
    required VoidCallback onCallPressed,
    required VoidCallback onSmsPressed,
  }) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDarkMode ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDarkMode ? Colors.white10 : Colors.grey.shade100,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                ),
                const SizedBox(height: 2),
                Text(
                  number,
                  style: TextStyle(
                    fontSize: 16,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                    color: isDarkMode ? Colors.white : const Color(0xFF334155),
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // SMS Button
              Tooltip(
                message: 'إرسال رسالة SMS',
                child: InkWell(
                  onTap: onSmsPressed,
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: const BoxDecoration(
                      color: Color(0xFFEFF6FF),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.sms_outlined,
                      color: Color(0xFF3B82F6),
                      size: 20,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Call Button
              Tooltip(
                message: 'اتصال هاتفى مباشر',
                child: InkWell(
                  onTap: onCallPressed,
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: const BoxDecoration(
                      color: Color(0xFFECFDF5),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.phone_forwarded,
                      color: Color(0xFF10B981),
                      size: 20,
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
}
