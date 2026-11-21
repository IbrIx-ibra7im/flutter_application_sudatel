import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/supabase_sync_service.dart';
import '../services/cache_service.dart';
import '../services/theme_service.dart';

class SupabaseSyncScreen extends StatefulWidget {
  const SupabaseSyncScreen({super.key});

  @override
  State<SupabaseSyncScreen> createState() => _SupabaseSyncScreenState();
}

class _SupabaseSyncScreenState extends State<SupabaseSyncScreen> {
  final _urlController = TextEditingController();
  final _keyController = TextEditingController();
  bool _obscureKey = true;
  bool _isLoading = false;
  bool _isTesting = false;
  String? _statusMessage;
  bool _statusIsSuccess = true;
  bool _autoSync = true;
  bool _realtime = true;

  @override
  void initState() {
    super.initState();
    _loadCurrentSettings();
  }

  Future<void> _loadCurrentSettings() async {
    final creds = await SupabaseSyncService.loadSavedCredentials();
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _urlController.text = creds['url'] ?? '';
      _keyController.text = creds['key'] ?? '';
      _autoSync = prefs.getBool('supabase_auto_sync_enabled') ?? true;
      _realtime = prefs.getBool('supabase_realtime_enabled') ?? true;
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest() async {
    final rawUrl = _urlController.text.trim();
    final cleanUrl = SupabaseSyncService.sanitizeUrl(rawUrl);
    _urlController.text = cleanUrl;
    final key = _keyController.text.trim();

    if (cleanUrl.isEmpty || key.isEmpty) {
      _showMessage('الرجاء إدخال رابط المشروع والمفتاح معاً.', success: false);
      return;
    }

    setState(() => _isTesting = true);

    try {
      final successInit = await SupabaseSyncService.saveCredentials(
        url: cleanUrl,
        anonKey: key,
      );

      if (!successInit) {
        _showMessage('تعذر الاتصال بـ Supabase. تأكد من صحة الرابط والمفتاح.', success: false);
        setState(() => _isTesting = false);
        return;
      }

      final canConnect = await SupabaseSyncService.testConnection();
      setState(() => _isTesting = false);

      if (canConnect) {
        _showMessage('تم الاتصال بسيرفر Supabase بنجاح!', success: true);
      } else {
        _showMessage(
          'تم حفظ الإعدادات، لكن تعذر قراءة جدول الورش. يرجى تشغيل سكريبت الـ SQL في Supabase أولاً.',
          success: false,
        );
      }
    } catch (e) {
      setState(() => _isTesting = false);
      _showMessage('حدث خطأ أثناء الاختبار: $e', success: false);
    }
  }

  Future<void> _performSync({bool full = false}) async {
    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    final result = await SupabaseSyncService.syncAll(fullSync: full);

    if (mounted) {
      setState(() {
        _isLoading = false;
        _statusMessage = result.toString();
        _statusIsSuccess = result.isSuccess;
      });
    }
  }

  /// رفع كافة البيانات المحلية إلى Supabase كـ Seed أولي
  Future<void> _seedLocalToSupabase() async {
    if (!SupabaseSyncService.isConfigured) {
      _showMessage('يرجى حفظ إعدادات الاتصال بسيرفر Supabase أولاً.', success: false);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('رفع كافة البيانات المحلية'),
          content: const Text(
            'سيتم إرسال كافة الورش المخزنة محلياً في Hive إلى سيرفر Supabase لملء قاعدة البيانات السحابية. هل تريد المتابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: context.appPrimaryColor,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('بدء الرفع'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    setState(() => _isLoading = true);

    try {
      final allLocal = CacheService.getCachedWorkshops(includeDeleted: false);
      for (final w in allLocal) {
        await CacheService.saveWorkshop(w, markSyncPending: true);
      }
      final result = await SupabaseSyncService.syncAll();
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = 'تم رفع البيانات بنجاح: تم إرسال ${result.pushedCount} سجل إلى Supabase.';
          _statusIsSuccess = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = 'خطأ أثناء الرفع: $e';
          _statusIsSuccess = false;
        });
      }
    }
  }

  void _showMessage(String msg, {required bool success}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _statusIsSuccess = success;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Row(
            children: [
              Icon(
                success ? Icons.check_circle : Icons.error_outline,
                color: context.cardBgColor,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(msg)),
            ],
          ),
        ),
        backgroundColor: success ? const Color(0xFF10B981) : const Color(0xFFEF4444),
      ),
    );
  }

  void _copySqlScript() {
    Clipboard.setData(ClipboardData(text: SupabaseSyncService.getSqlMigrationScript()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Text('تم نسخ سكريبت SQL إلى الحافظة بنجاح!'),
        ),
        backgroundColor: context.appPrimaryColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cachedCount = CacheService.getCachedWorkshops().length;
    final pendingCount = CacheService.getPendingSyncWorkshops().length;
    final isConfigured = SupabaseSyncService.isConfigured;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        appBar: AppBar(
          title: const Text(
            'مزامنة البيانات (Hive ⇄ Supabase)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          elevation: 0,
          backgroundColor: Colors.transparent,
          flexibleSpace: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [context.appPrimaryColor, context.appPrimaryDarkColor],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. بطاقة لوحة حالة المزامنة والاتصال
              _buildStatusCard(isConfigured, cachedCount, pendingCount),
              const SizedBox(height: 16),

              // رسالة الحالة الأخيرة (إن وجدت)
              if (_statusMessage != null) ...[
                _buildStatusBanner(),
                const SizedBox(height: 16),
              ],

              // 2. أزرار إجراء المزامنة الفورية
              _buildSyncActionButtons(isConfigured),
              const SizedBox(height: 20),

              // 3. بطاقة بيانات الاتصال بـ Supabase
              _buildCredentialsCard(),
              const SizedBox(height: 20),

              // 4. بطاقة سكريبت الـ SQL
              _buildSqlScriptCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusCard(bool isConfigured, int cachedCount, int pendingCount) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isConfigured ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isConfigured ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                  color: isConfigured ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isConfigured ? 'متصل بسيرفر Supabase' : 'سيرفر Supabase غير مهيأ',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    ValueListenableBuilder<DateTime?>(
                      valueListenable: SupabaseSyncService.lastSyncNotifier,
                      builder: (context, lastSync, _) {
                        return Text(
                          lastSync != null
                              ? 'آخر مزامنة: ${lastSync.hour.toString().padLeft(2, '0')}:${lastSync.minute.toString().padLeft(2, '0')} (${lastSync.day}/${lastSync.month}/${lastSync.year})'
                              : 'لم تتم المزامنة بعد',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: _buildMetricItem(
                  title: 'المخزن محلياً (Hive)',
                  value: '$cachedCount',
                  icon: Icons.inventory_2_outlined,
                  color: context.appPrimaryColor,
                ),
              ),
              Container(height: 35, width: 1, color: context.borderColor),
              Expanded(
                child: _buildMetricItem(
                  title: 'معلق للرفع للسيرفر',
                  value: '$pendingCount',
                  icon: Icons.upload_file_rounded,
                  color: pendingCount > 0 ? const Color(0xFFF97316) : const Color(0xFF10B981),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricItem({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              title,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatusBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _statusIsSuccess
            ? (context.isDarkMode
                ? const Color(0xFF064E3B)
                : const Color(0xFFECFDF5))
            : (context.isDarkMode
                ? const Color(0xFF7F1D1D)
                : const Color(0xFFFEF2F2)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _statusIsSuccess ? const Color(0xFF10B981).withValues(alpha: 0.3) : const Color(0xFFEF4444).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            _statusIsSuccess ? Icons.check_circle_rounded : Icons.info_outline_rounded,
            color: _statusIsSuccess ? const Color(0xFF10B981) : const Color(0xFFEF4444),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _statusIsSuccess
                    ? (context.isDarkMode
                        ? const Color(0xFFD1FAE5)
                        : const Color(0xFF065F46))
                    : (context.isDarkMode
                        ? const Color(0xFFFEE2E2)
                        : const Color(0xFF991B1B)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncActionButtons(bool isConfigured) {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            onPressed: (_isLoading || !isConfigured) ? null : () => _performSync(full: false),
            icon: _isLoading
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  )
                : const Icon(Icons.sync_rounded, size: 22),
            label: Text(
              _isLoading ? 'جاري المزامنة الثنائية...' : 'مزامنة ثنائية الآن (Hive ⇄ Supabase)',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.appPrimaryColor,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (_isLoading || !isConfigured) ? null : () => _performSync(full: true),
                icon: const Icon(Icons.download_for_offline_rounded, size: 18),
                label: const Text('مزامنة كاملة من السيرفر', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.appPrimaryColor,
                  side: BorderSide(color: context.appPrimaryColor),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (_isLoading || !isConfigured) ? null : _seedLocalToSupabase,
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: const Text('رفع الكاش المحلي للسيرفر', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF10B981),
                  side: const BorderSide(color: Color(0xFF10B981)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCredentialsCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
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
                child: Icon(Icons.settings_suggest_rounded, color: context.appPrimaryColor, size: 20),
              ),
              const SizedBox(width: 10),
              Text(
                'إعدادات الاتصال بـ Supabase',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: context.textPrimaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'رابط المشروع (Project URL)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.textSecondaryColor,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _urlController,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              hintText: 'https://xyzcompany.supabase.co',
              hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
              prefixIcon: const Icon(Icons.link, size: 20),
              filled: true,
              fillColor: context.inputFillColor,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'مفتاح الوصول العام (Anon / Public Key)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.textSecondaryColor,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _keyController,
            obscureText: _obscureKey,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              hintText: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...',
              hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
              prefixIcon: const Icon(Icons.key, size: 20),
              suffixIcon: IconButton(
                icon: Icon(_obscureKey ? Icons.visibility : Icons.visibility_off, size: 20),
                onPressed: () => setState(() => _obscureKey = !_obscureKey),
              ),
              filled: true,
              fillColor: context.inputFillColor,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('المزامنة التلقائية بالخلفية', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            subtitle: const Text('المزامنة كل 5 دقائق وعند تشغيل التطبيق', style: TextStyle(fontSize: 12)),
            value: _autoSync,
            activeThumbColor: context.appPrimaryColor,
            onChanged: (val) async {
              setState(() => _autoSync = val);
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('supabase_auto_sync_enabled', val);
              if (val) {
                SupabaseSyncService.startAutoSyncTimer();
              } else {
                SupabaseSyncService.stopAutoSyncTimer();
              }
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('المزامنة بالوقت الفعلي (Realtime)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            subtitle: const Text('استقبال أي تعديل على Supabase لحظياً', style: TextStyle(fontSize: 12)),
            value: _realtime,
            activeThumbColor: context.appPrimaryColor,
            onChanged: (val) async {
              setState(() => _realtime = val);
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('supabase_realtime_enabled', val);
              if (val) {
                SupabaseSyncService.startRealtimeSubscription();
              } else {
                SupabaseSyncService.stopRealtimeSubscription();
              }
            },
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isTesting ? null : _saveAndTest,
              icon: _isTesting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : const Icon(Icons.save_rounded, size: 18),
              label: Text(_isTesting ? 'جاري التحقق...' : 'حفظ واختبار الاتصال'),
              style: ElevatedButton.styleFrom(
                backgroundColor: context.appPrimaryColor,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSqlScriptCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF3C7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.code_rounded, color: Color(0xFFD97706), size: 20),
              ),
              const SizedBox(width: 10),
              Text(
                'سكريبت جداول Supabase SQL',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: context.textPrimaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'إذا كنت تقوم بإنشاء مشروع Supabase جديد، انسخ هذا الكود والصقه في لوحة تحكم Supabase داخل SQL Editor واضغط RUN:',
            style: TextStyle(
              fontSize: 12,
              color: context.textSecondaryColor,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              SupabaseSyncService.getSqlMigrationScript(),
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                color: Color(0xFF38BDF8),
                height: 1.3,
              ),
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _copySqlScript,
              icon: const Icon(Icons.copy_all_rounded, size: 18),
              label: const Text('نسخ كود الـ SQL كاملاً'),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.appPrimaryColor,
                side: BorderSide(color: context.appPrimaryColor),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
