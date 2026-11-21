import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/supabase_sync_service.dart';
import '../services/cache_service.dart';
import '../services/theme_service.dart';
import '../models/workshop_model.dart';
import '../services/workshop_excel_service.dart';
import 'generator_maintenance_screen.dart';
import 'technician_guide_screen.dart';

/// لوحة التحكم المركزية للمزامنة والنظام وقواعد البيانات (Hive ⇄ Supabase)
class ControlPanelScreen extends StatefulWidget {
  const ControlPanelScreen({super.key});

  @override
  State<ControlPanelScreen> createState() => _ControlPanelScreenState();
}

class _ControlPanelScreenState extends State<ControlPanelScreen> {
  static const String _regionsStorageKey = 'control_panel_regions_v1';
  static const List<String> _defaultRegions = [
    'دنقلا جنوب',
    'دنقلا شمال',
    'عبري',
  ];

  bool _isLoading = false;
  bool _isTesting = false;
  String? _statusMessage;
  bool _statusIsSuccess = true;
  bool _allowDashboardExit = false;
  bool _autoSync = true;
  bool _realtime = true;
  List<String> _regions = _defaultRegions;
  String _selectedRegionFilter = 'الكل';
  String _regionSearchQuery = '';
  final TextEditingController _regionSearchController = TextEditingController();
  String _workshopSearchQuery = '';
  final TextEditingController _workshopSearchController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _regionSearchController.dispose();
    _workshopSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final savedRegions = prefs.getStringList(_regionsStorageKey) ?? [];
    final cachedRegions = CacheService.getCachedWorkshops()
        .map((workshop) => workshop.area.trim())
        .where((area) => area.isNotEmpty);
    final regions = <String>{
      ..._defaultRegions,
      ...savedRegions
          .map((region) => region.trim())
          .where((region) => region.isNotEmpty),
      ...cachedRegions,
    }.toList()..sort();
    if (!mounted) return;
    setState(() {
      _autoSync = prefs.getBool('supabase_auto_sync_enabled') ?? true;
      _realtime = prefs.getBool('supabase_realtime_enabled') ?? true;
      _regions = regions;
    });
  }

  Future<void> _showAddRegionDialog() async {
    final controller = TextEditingController();
    final region = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة منطقة'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'اسم المنطقة',
              hintText: 'مثال: دنقلا جنوب',
              prefixIcon: Icon(Icons.location_on_outlined),
            ),
            onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();

    final normalizedRegion = region?.trim();
    if (normalizedRegion == null || normalizedRegion.isEmpty || !mounted)
      return;
    if (_regions.any(
      (savedRegion) =>
          savedRegion.toLowerCase() == normalizedRegion.toLowerCase(),
    )) {
      _showMessage('هذه المنطقة موجودة بالفعل.', success: false);
      return;
    }

    final updatedRegions = [..._regions, normalizedRegion]..sort();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_regionsStorageKey, updatedRegions);
    } catch (error) {
      debugPrint('Failed to cache region locally: $error');
    }
    if (!mounted) return;
    setState(() => _regions = updatedRegions);
    _showMessage('تم حفظ المنطقة "$normalizedRegion" بنجاح.', success: true);
  }

  /// تعديل اسم المنطقة مع تحديث كافة الورش التابعة لها في Hive و Supabase
  Future<void> _showEditRegionDialog(String oldRegion) async {
    final controller = TextEditingController(text: oldRegion);
    final newRegion = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: context.cardBgColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              Icon(Icons.edit_location_alt_rounded, color: context.appPrimaryColor),
              const SizedBox(width: 8),
              Text(
                'تعديل اسم المنطقة',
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'سيتم تحديث اسم المنطقة وتعديل كافة الورش التابعة لها تلقائياً في الذاكرة وقاعدة البيانات.',
                style: TextStyle(
                  fontSize: 12,
                  color: context.textSecondaryColor,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'اسم المنطقة الجديد',
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  filled: true,
                  fillColor: context.inputFillColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.save_rounded, size: 18),
              onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
              label: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();

    final normalizedNew = newRegion?.trim();
    if (normalizedNew == null ||
        normalizedNew.isEmpty ||
        normalizedNew == oldRegion ||
        !mounted) {
      return;
    }

    if (_regions.any((r) =>
        r.toLowerCase() == normalizedNew.toLowerCase() && r != oldRegion)) {
      _showMessage('المنطقة "$normalizedNew" موجودة بالفعل.', success: false);
      return;
    }

    setState(() => _isLoading = true);

    try {
      // 1. تحديث قائمة المناطق محليًا

      final updatedRegions = _regions
          .map((r) => r == oldRegion ? normalizedNew : r)
          .toSet()
          .toList()
        ..sort();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_regionsStorageKey, updatedRegions);

      // 2. تحديث كافة الورش التابعة في Hive و Supabase
      final allWorkshops = CacheService.getCachedWorkshops(includeDeleted: true);
      int updatedWorkshopsCount = 0;
      for (final w in allWorkshops) {
        if (w.area.trim() == oldRegion.trim()) {
          final updatedW = w.copyWith(area: normalizedNew);
          await CacheService.saveWorkshop(updatedW, markSyncPending: true);
          if (SupabaseSyncService.isConfigured) {
            try {
              await Supabase.instance.client
                  .from('workshops')
                  .upsert(updatedW.toSupabaseMap(), onConflict: 'id');
              await CacheService.markWorkshopsAsSynced([updatedW.id], DateTime.now());
            } catch (_) {}
          }
          updatedWorkshopsCount++;
        }
      }

      // 3. إذا كانت الفلترة الحالية هي المنطقة القديمة، نحدّثها
      if (_selectedRegionFilter == oldRegion) {
        _selectedRegionFilter = normalizedNew;
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _regions = updatedRegions;
      });

      _showMessage(
        'تم تعديل اسم المنطقة إلى "$normalizedNew" وتحديث $updatedWorkshopsCount ورشة تابعة بنجاح!',
        success: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showMessage('حدث خطأ أثناء تعديل المنطقة: $e', success: false);
      }
    }
  }

  /// حذف منطقة مع تأكيد المستخدم وتحويل الورش التابعة لها إلى منطقة "عام"
  Future<void> _confirmAndDeleteRegion(String region) async {
    final linkedWorkshops = CacheService.getCachedWorkshops(includeDeleted: false)
        .where((w) => w.area.trim() == region.trim())
        .toList();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: context.cardBgColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'حذف المنطقة: $region',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimaryColor,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'هل أنت متأكد من رغبتك في حذف المنطقة "$region"؟',
                style: TextStyle(
                  fontSize: 13,
                  color: context.textPrimaryColor,
                ),
              ),
              const SizedBox(height: 10),
              if (linkedWorkshops.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: Colors.amber, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'يوجد ${linkedWorkshops.length} ورشة تابعة لهذه المنطقة. سيتم تحويل منطقتها إلى "عام" لضمان عدم ضياع بياناتها.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: context.textPrimaryColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Text(
                  'لا توجد أي ورش مرتبطة بهذه المنطقة حالياً.',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.textSecondaryColor,
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('نعم، حذف المنطقة'),
            ),
          ],
        ),
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isLoading = true);

    try {
      // 1. تحويل الورش التابعة إلى "عام" في Hive و Supabase
      for (final w in linkedWorkshops) {
        final updatedW = w.copyWith(area: 'عام');
        await CacheService.saveWorkshop(updatedW, markSyncPending: true);
        if (SupabaseSyncService.isConfigured) {
          try {
            await Supabase.instance.client
                .from('workshops')
                .upsert(updatedW.toSupabaseMap(), onConflict: 'id');
            await CacheService.markWorkshopsAsSynced([updatedW.id], DateTime.now());
          } catch (_) {}
        }
      }

      // 2. حذف من القائمة المحلية وتخزينها
      final updatedRegions = _regions.where((r) => r != region).toList()..sort();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_regionsStorageKey, updatedRegions);

      if (_selectedRegionFilter == region) {
        _selectedRegionFilter = 'الكل';
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _regions = updatedRegions;
      });

      _showMessage(
        'تم حذف المنطقة "$region" بنجاح${linkedWorkshops.isNotEmpty ? " وتم تحويل ${linkedWorkshops.length} ورشة تابعة إلى منطقة (عام)" : ""}!',
        success: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showMessage('تعذر حذف المنطقة: $e', success: false);
      }
    }
  }

  Future<void> _testConnection() async {
    setState(() => _isTesting = true);
    final ok = await SupabaseSyncService.testConnection();
    setState(() => _isTesting = false);
    if (ok) {
      _showMessage('الاتصال بسيرفر Supabase يعمل بكفاءة وسرعة!', success: true);
    } else {
      _showMessage(
        'تعذر الاتصال بـ Supabase، يرجى التأكد من توفر الإنترنت.',
        success: false,
      );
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

  Future<void> _pushLocalToCloud() async {
    if (!SupabaseSyncService.isConfigured) {
      _showMessage('يرجى حفظ إعدادات Supabase أولاً.', success: false);
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('رفع كافة البيانات المحلية للسحابة'),
          content: const Text(
            'سيتم إرسال كافة الورش المخزنة محلياً في قاعدة بيانات Hive إلى خادم Supabase لملء جداول السيرفر. هل تريد المتابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: context.appPrimaryColor,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('بدء الرفع'),
            ),
          ],
        ),
      ),
    );

    if (confirm != true) return;

    setState(() => _isLoading = true);
    final allLocal = CacheService.getCachedWorkshops(includeDeleted: false);
    for (final w in allLocal) {
      await CacheService.saveWorkshop(w, markSyncPending: true);
    }
    final res = await SupabaseSyncService.syncAll();
    if (mounted) {
      setState(() {
        _isLoading = false;
        _statusMessage =
            'اكتمل الرفع: تم إرسال ${res.pushedCount} سجل إلى Supabase.';
        _statusIsSuccess = res.isSuccess;
      });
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
                color: Colors.white,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(msg)),
            ],
          ),
        ),
        backgroundColor: success
            ? const Color(0xFF10B981)
            : const Color(0xFFEF4444),
      ),
    );
  }

  void _showAddWorkshopDialog() {
    final idController = TextEditingController();
    final nameController = TextEditingController();
    final workshopController = TextEditingController();
    final guard1Controller = TextEditingController();
    final guard1PhoneController = TextEditingController();
    final guard1SecondPhoneController = TextEditingController();
    final guard2Controller = TextEditingController();
    final guard2PhoneController = TextEditingController();
    final guard2SecondPhoneController = TextEditingController();
    String? selectedArea;

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Icon(Icons.add_business_rounded, color: ctx.appPrimaryColor),
              SizedBox(width: 8),
              Text(
                'إضافة ورشة جديدة',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idController,
                  decoration: const InputDecoration(
                    labelText: 'معرف الورشة / الكود (مثال: 0100)',
                    prefixIcon: Icon(Icons.tag),
                  ),
                ),
                TextField(
                  controller: workshopController,
                  decoration: const InputDecoration(
                    labelText: 'اسم الورشة',
                    prefixIcon: Icon(Icons.storefront),
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: selectedArea,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'المنطقة',
                    prefixIcon: Icon(Icons.location_on_outlined),
                  ),
                  items: _regions
                      .map(
                        (region) => DropdownMenuItem(
                          value: region,
                          child: Text(region),
                        ),
                      )
                      .toList(),
                  onChanged: (region) => selectedArea = region,
                ),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'اسم المشرف / المسؤول',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                TextField(
                  controller: guard1Controller,
                  decoration: const InputDecoration(
                    labelText: 'اسم الحارس الأول',
                    prefixIcon: Icon(Icons.shield_outlined),
                  ),
                ),
                TextField(
                  controller: guard1PhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الأول للحارس الأول',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                TextField(
                  controller: guard1SecondPhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الثاني للحارس الأول',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                TextField(
                  controller: guard2Controller,
                  decoration: const InputDecoration(
                    labelText: 'اسم الحارس الثاني',
                    prefixIcon: Icon(Icons.shield_outlined),
                  ),
                ),
                TextField(
                  controller: guard2PhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الأول للحارس الثاني',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                TextField(
                  controller: guard2SecondPhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الثاني للحارس الثاني',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
              ],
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
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                final id = idController.text.trim();
                final wName = workshopController.text.trim();
                final area = selectedArea;
                if (id.isEmpty || wName.isEmpty || area == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'الرجاء إدخال كود الورشة واسمها واختيار المنطقة',
                      ),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                  return;
                }

                final newWorkshop = Workshop(
                  id: id,
                  name: nameController.text.trim(),
                  area: area,
                  workshop: wName,
                  guard1: guard1Controller.text.trim(),
                  guard1Phone1: guard1PhoneController.text.trim(),
                  guard1Phone2: guard1SecondPhoneController.text.trim(),
                  guard2: guard2Controller.text.trim(),
                  guard2Phone1: guard2PhoneController.text.trim(),
                  guard2Phone2: guard2SecondPhoneController.text.trim(),
                  updatedAt: DateTime.now(),
                  isSyncPending: true,
                );

                Navigator.pop(ctx);

                // 1. الحفظ الفوري محلياً في كاش Hive مع وسم syncPending
                await CacheService.saveWorkshop(
                  newWorkshop,
                  markSyncPending: true,
                );

                // 2. محاولة المزامنة الفورية للسيرفر Supabase
                bool pushed = false;
                if (SupabaseSyncService.isConfigured) {
                  pushed = await SupabaseSyncService.pushSingleWorkshop(
                    newWorkshop,
                  );
                }

                if (mounted) {
                  setState(() {});
                  if (pushed) {
                    _showMessage(
                      'تم حفظ الورشة محلياً في Hive ورفعها إلى سيرفر Supabase بنجاح!',
                      success: true,
                    );
                  } else {
                    _showMessage(
                      'تم حفظ الورشة محلياً في Hive؛ ستتم مزامنتها تلقائياً مع السحابة فور الاتصال.',
                      success: true,
                    );
                  }
                }
              },
              child: const Text('حفظ ومزامنة'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditWorkshopDialog(Workshop workshop) {
    final idController = TextEditingController(text: workshop.id);
    final workshopController = TextEditingController(text: workshop.workshop);
    final areaOptions = <String>{
      ..._regions,
      if (workshop.area.trim().isNotEmpty) workshop.area.trim(),
    }.toList()..sort();
    String? selectedArea = workshop.area.trim().isEmpty
        ? null
        : workshop.area.trim();
    final nameController = TextEditingController(text: workshop.name);
    final guard1Controller = TextEditingController(text: workshop.guard1);
    final guard1PhoneController = TextEditingController(
      text: workshop.guard1Phone1,
    );
    final guard1SecondPhoneController = TextEditingController(
      text: workshop.guard1Phone2,
    );
    final guard2Controller = TextEditingController(text: workshop.guard2);
    final guard2PhoneController = TextEditingController(
      text: workshop.guard2Phone1,
    );
    final guard2SecondPhoneController = TextEditingController(
      text: workshop.guard2Phone2,
    );

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Icon(Icons.edit_rounded, color: context.appPrimaryColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تعديل بيانات ورشة: ${workshop.workshop}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idController,
                  enabled: false,
                  decoration: InputDecoration(
                    labelText: 'كود الورشة (معرف ثابت)',
                    prefixIcon: const Icon(Icons.lock_outline),
                    filled: true,
                    fillColor: Colors.grey.shade100,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: workshopController,
                  decoration: const InputDecoration(
                    labelText: 'اسم الورشة *',
                    prefixIcon: Icon(Icons.storefront),
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: selectedArea,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'المنطقة',
                    prefixIcon: Icon(Icons.location_on_outlined),
                  ),
                  items: areaOptions
                      .map(
                        (region) => DropdownMenuItem(
                          value: region,
                          child: Text(region),
                        ),
                      )
                      .toList(),
                  onChanged: (region) => selectedArea = region,
                ),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'اسم المشرف / المسؤول',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                TextField(
                  controller: guard1Controller,
                  decoration: const InputDecoration(
                    labelText: 'اسم الحارس الأول',
                    prefixIcon: Icon(Icons.shield_outlined),
                  ),
                ),
                TextField(
                  controller: guard1PhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الأول للحارس الأول',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                TextField(
                  controller: guard1SecondPhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الثاني للحارس الأول',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                TextField(
                  controller: guard2Controller,
                  decoration: const InputDecoration(
                    labelText: 'اسم الحارس الثاني',
                    prefixIcon: Icon(Icons.shield_outlined),
                  ),
                ),
                TextField(
                  controller: guard2PhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الأول للحارس الثاني',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                TextField(
                  controller: guard2SecondPhoneController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف الثاني للحارس الثاني',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  keyboardType: TextInputType.phone,
                ),
              ],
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
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                final wName = workshopController.text.trim();
                if (wName.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('اسم الورشة مطلوب ولا يمكن تركه فارغاً'),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                  return;
                }

                final updatedWorkshop = workshop.copyWith(
                  workshop: wName,
                  area: selectedArea ?? '',
                  name: nameController.text.trim(),
                  guard1: guard1Controller.text.trim(),
                  guard1Phone1: guard1PhoneController.text.trim(),
                  guard1Phone2: guard1SecondPhoneController.text.trim(),
                  guard2: guard2Controller.text.trim(),
                  guard2Phone1: guard2PhoneController.text.trim(),
                  guard2Phone2: guard2SecondPhoneController.text.trim(),
                  updatedAt: DateTime.now(),
                  isSyncPending: true,
                );

                Navigator.pop(ctx);

                // 1. التحديث المحلي
                await CacheService.saveWorkshop(
                  updatedWorkshop,
                  markSyncPending: true,
                );

                // 2. المزامنة مع Supabase
                bool pushed = false;
                if (SupabaseSyncService.isConfigured) {
                  pushed = await SupabaseSyncService.pushSingleWorkshop(
                    updatedWorkshop,
                  );
                }

                if (mounted) {
                  setState(() {});
                  if (pushed) {
                    _showMessage(
                      'تم حفظ وتعديل بيانات ورشة "$wName" في Hive ورفعها إلى السيرفر بنجاح!',
                      success: true,
                    );
                  } else {
                    _showMessage(
                      'تم حفظ التعديل محلياً في Hive؛ ستتم المزامنة تلقائياً عند توفر الإنترنت.',
                      success: true,
                    );
                  }
                }
              },
              child: const Text('حفظ التعديلات'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmAndDeleteWorkshop(Workshop workshop) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444)),
              SizedBox(width: 8),
              Text(
                'تأكيد حذف الورشة',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'هل أنت متأكد من رغبتك في حذف الورشة التالية؟',
                style: TextStyle(fontSize: 14, color: Colors.grey.shade800),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'اسم الورشة: ${workshop.workshop}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text('الكود: ${workshop.id} | المنطقة: ${workshop.area}'),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'سيتم حذف الورشة من التخزين المحلي (Hive) ومزامنة الحذف مع سيرفر Supabase السحابي.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('نعم، حذف الورشة'),
            ),
          ],
        ),
      ),
    );

    if (confirm == true && mounted) {
      setState(() => _isLoading = true);
      try {
        await SupabaseSyncService.deleteSingleWorkshop(workshop.id);
        if (mounted) {
          setState(() => _isLoading = false);
          _showMessage(
            'تم حذف ورشة "${workshop.workshop}" بنجاح ومزامنة الحذف.',
            success: true,
          );
        }
      } catch (e) {
        if (mounted) {
          setState(() => _isLoading = false);
          _showMessage('حدث خطأ أثناء محاولة الحذف: $e', success: false);
        }
      }
    }
  }

  Future<void> _confirmLogout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.logout_rounded, color: Colors.red),
        title: const Text('تسجيل الخروج'),
        content: const Text('هل تريد الخروج من لوحة التحكم؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تسجيل الخروج'),
          ),
        ],
      ),
    );

    if (shouldLogout == true && mounted) {
      setState(() => _allowDashboardExit = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cachedCount = CacheService.getCachedWorkshops().length;
    final pendingCount = CacheService.getPendingSyncWorkshops().length;
    final isConfigured = SupabaseSyncService.isConfigured;

    return PopScope(
      canPop: _allowDashboardExit,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: context.scaffoldBgColor,
          appBar: AppBar(
            automaticallyImplyLeading: false,
            title: const Text(
              'لوحة التحكم والمزامنة المركزية',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            elevation: 0,
            backgroundColor: Colors.transparent,
            flexibleSpace: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    context.appPrimaryColor,
                    context.appPrimaryDarkColor,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'تحديث بيانات اللوحة',
                onPressed: () {
                  setState(() {});
                  _showMessage('تم تحديث بيانات لوحة التحكم', success: true);
                },
              ),
              IconButton(
                icon: const Icon(Icons.logout_rounded),
                tooltip: 'تسجيل الخروج',
                onPressed: _confirmLogout,
              ),
            ],
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1050),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. بطاقة الهيدر وحالة الاتصال السحابي
                    _buildHeaderStatusCard(
                      isConfigured,
                      cachedCount,
                      pendingCount,
                    ),
                    const SizedBox(height: 16),

                    if (_statusMessage != null) ...[
                      _buildMessageBanner(),
                      const SizedBox(height: 16),
                    ],

                    // 2. مركز العمليات والأزرار المركزية المنظم (إكسل، إضافة، تصدير، مزامنة، روابط)
                    _buildOperationsHub(isConfigured),
                    const SizedBox(height: 16),

                    // 3. قسم خاص بإدارة وتعديل وحذف المناطق
                    _buildRegionManagementCard(),
                    const SizedBox(height: 16),

                    // 4. بطاقة إدارة وتعديل وحذف وفلترة الورش
                    _buildWorkshopManagementCard(),
                    const SizedBox(height: 16),

                    // 5. خيارات المزامنة التلقائية واللحظية
                    _buildSyncPreferencesCard(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderStatusCard(
    bool isConfigured,
    int cachedCount,
    int pendingCount,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isConfigured
                      ? const Color(0xFF10B981).withValues(alpha: 0.15)
                      : const Color(0xFFF59E0B).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isConfigured
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  color: isConfigured
                      ? const Color(0xFF10B981)
                      : const Color(0xFFF59E0B),
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isConfigured
                          ? 'سيرفر Supabase السحابي متصل'
                          : 'سيرفر Supabase غير متصل',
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
                              ? 'آخر مزامنة ناجحة: ${lastSync.hour.toString().padLeft(2, '0')}:${lastSync.minute.toString().padLeft(2, '0')} (${lastSync.day}/${lastSync.month}/${lastSync.year})'
                              : 'لم تتم المزامنة بعد',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.textSecondaryColor,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _isTesting ? null : _testConnection,
                icon: _isTesting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_check_rounded, size: 16),
                label: const Text('فحص', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: ThemeService.primaryColor,
                  side: BorderSide(color: ThemeService.primaryColor),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 28, color: context.borderColor),
          Row(
            children: [
              Expanded(
                child: _buildMetric(
                  title: 'قاعدة بيانات Hive',
                  value: '$cachedCount موقع',
                  icon: Icons.inventory_2_rounded,
                  color: ThemeService.primaryColor,
                ),
              ),
              Container(height: 40, width: 1, color: context.borderColor),
              Expanded(
                child: _buildMetric(
                  title: 'معلق للرفع للسحابة',
                  value: '$pendingCount سجل',
                  icon: Icons.upload_file_rounded,
                  color: pendingCount > 0
                      ? const Color(0xFFF97316)
                      : const Color(0xFF10B981),
                ),
              ),
              Container(height: 40, width: 1, color: context.borderColor),
              Expanded(
                child: _buildMetric(
                  title: 'التحديث اللحظي',
                  value: _realtime ? 'نشط Realtime' : 'متوقف',
                  icon: Icons.bolt_rounded,
                  color: _realtime ? const Color(0xFF10B981) : Colors.grey,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetric({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Column(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          title,
          style: TextStyle(fontSize: 11, color: context.textSecondaryColor),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildMessageBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _statusIsSuccess
            ? const Color(0xFFECFDF5)
            : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _statusIsSuccess
              ? const Color(0xFF10B981).withValues(alpha: 0.3)
              : const Color(0xFFEF4444).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            _statusIsSuccess
                ? Icons.check_circle_rounded
                : Icons.error_outline_rounded,
            color: _statusIsSuccess
                ? const Color(0xFF10B981)
                : const Color(0xFFEF4444),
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
                    ? const Color(0xFF065F46)
                    : const Color(0xFF991B1B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// استيراد ورش العمل من ملف إكسل (.xlsx أو .csv)
  Future<void> _importWorkshopsFromExcel() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls', 'csv'],
      );

      if (file == null) return;

      final bytes = await file.xFile.readAsBytes();
      if (bytes.isEmpty) {
        _showMessage('الملف المختار فارغ ولا يحتوي على بيانات.', success: false);
        return;
      }

      setState(() => _isLoading = true);
      final importResult = await WorkshopExcelService.parseFileBytes(
        bytes: bytes,
        fileName: file.name,
      );
      setState(() => _isLoading = false);

      if (!mounted) return;

      if (!importResult.hasWorkshops) {
        _showMessage(
          importResult.warnings.isNotEmpty
              ? importResult.warnings.first
              : 'لم يتم العثور على أي صفوف ورش صالحة في الملف.',
          success: false,
        );
        return;
      }

      // عرض نافذة معاينة الاستيراد والتأكيد
      await _showExcelImportPreviewDialog(importResult);
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
      _showMessage('حدث خطأ أثناء فحص ملف الإكسل: $e', success: false);
    }
  }

  /// نافذة معاينة واعتماد استيراد الورش من إكسل
  Future<void> _showExcelImportPreviewDialog(
    WorkshopImportResult importResult,
  ) async {
    bool syncWithCloud = SupabaseSyncService.isConfigured;
    bool addDetectedRegions = true;

    final shouldImport = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: context.cardBgColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF107C41).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.table_chart_rounded,
                    color: Color(0xFF107C41),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'معاينة استيراد الورش من إكسل',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimaryColor,
                        ),
                      ),
                      Text(
                        'ملف: ${importResult.fileName}',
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
            content: SizedBox(
              width: 650,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // بطاقة الإحصائيات
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF107C41).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF107C41).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildDialogStat(
                            title: 'الورش الجاهزة',
                            value: '${importResult.workshops.length}',
                            color: const Color(0xFF107C41),
                          ),
                          Container(
                            height: 30,
                            width: 1,
                            color: context.borderColor,
                          ),
                          _buildDialogStat(
                            title: 'المناطق المكتشفة',
                            value: '${importResult.detectedRegions.length}',
                            color: context.appPrimaryColor,
                          ),
                          Container(
                            height: 30,
                            width: 1,
                            color: context.borderColor,
                          ),
                          _buildDialogStat(
                            title: 'إجمالي الصفوف',
                            value: '${importResult.totalRows}',
                            color: context.textPrimaryColor,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // المناطق المكتشفة
                    if (importResult.detectedRegions.isNotEmpty) ...[
                      Text(
                        'المناطق المكتشفة في الملف:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: context.textPrimaryColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: importResult.detectedRegions
                            .map(
                              (reg) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: context.chipBgColor,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: context.borderColor),
                                ),
                                child: Text(
                                  reg,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: context.textSecondaryColor,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // تنبيهات إن وجدت
                    if (importResult.warnings.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: const [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: Color(0xFFB45309),
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'تنبيهات أثناء القراءة:',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFB45309),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ...importResult.warnings.take(3).map(
                                  (w) => Text(
                                    '• $w',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // جدول عينة من الورش
                    Text(
                      'عينة من الورش المقروءة (${importResult.workshops.length > 5 ? "عرض أول 5 من ${importResult.workshops.length}" : "عرض الكل"}):',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.borderColor),
                      ),
                      child: Column(
                        children: importResult.workshops.take(5).map((w) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: context.borderColor,
                                  width: 0.5,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: const Color(0xFF107C41)
                                      .withValues(alpha: 0.12),
                                  child: const Icon(
                                    Icons.business_center_rounded,
                                    size: 14,
                                    color: Color(0xFF107C41),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        w.workshop,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: context.textPrimaryColor,
                                        ),
                                      ),
                                      Text(
                                        'كود: ${w.id} • منطقة: ${w.area}${w.name.isNotEmpty ? " • مسؤول: ${w.name}" : ""}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: context.textSecondaryColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (w.guard1.isNotEmpty)
                                  Text(
                                    'حارس: ${w.guard1}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.textSecondaryColor,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // خيارات الاستيراد
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'إضافة المناطق المكتشفة غير المسجلة تلقائياً',
                        style: TextStyle(fontSize: 12.5),
                      ),
                      value: addDetectedRegions,
                      onChanged: (val) => setDialogState(
                        () => addDetectedRegions = val ?? true,
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        SupabaseSyncService.isConfigured
                            ? 'مزامنة الورش المستوردة فوراً مع سيرفر Supabase السحابي'
                            : 'مزامنة مع السيرفر (غير متصل حالياً، ستُحفظ محلياً في Hive)',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      value: syncWithCloud && SupabaseSyncService.isConfigured,
                      onChanged: SupabaseSyncService.isConfigured
                          ? (val) => setDialogState(
                                () => syncWithCloud = val ?? true,
                              )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF107C41),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
                icon: const Icon(Icons.file_download_done_rounded, size: 18),
                label: Text(
                  'اعتماد واستيراد (${importResult.workshops.length}) ورشة',
                ),
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        ),
      ),
    );

    if (shouldImport != true) return;

    setState(() => _isLoading = true);
    try {
      // 1. الحفظ في Hive
      for (final w in importResult.workshops) {
        await CacheService.saveWorkshop(w, markSyncPending: true);
      }

      // 2. تحديث المناطق
      if (addDetectedRegions && importResult.detectedRegions.isNotEmpty) {
        final updatedRegions = <String>{
          ..._regions,
          ...importResult.detectedRegions,
        }.toList()..sort();
        setState(() => _regions = updatedRegions);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(_regionsStorageKey, updatedRegions);
      }

      // 3. المزامنة مع Supabase إذا كانت مفعلة
      bool cloudSynced = false;
      if (syncWithCloud && SupabaseSyncService.isConfigured) {
        try {
          final pending = CacheService.getPendingSyncWorkshops();
          if (pending.isNotEmpty) {
            final payloads = pending.map((w) => w.toSupabaseMap()).toList();
            await Supabase.instance.client
                .from('workshops')
                .upsert(payloads, onConflict: 'id');
            await CacheService.markWorkshopsAsSynced(
              pending.map((w) => w.id).toList(),
              DateTime.now(),
            );
            cloudSynced = true;
          }
        } catch (e) {
          debugPrint('Error syncing imported workshops to Supabase: $e');
        }
      }

      setState(() => _isLoading = false);
      if (mounted) {
        _showMessage(
          cloudSynced
              ? 'تم استيراد ${importResult.workshops.length} ورشة وحفظها في Hive ومزامنتها سحابياً بنجاح!'
              : 'تم استيراد ${importResult.workshops.length} ورشة وحفظها محلياً في Hive بنجاح!',
          success: true,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showMessage('حدث خطأ أثناء حفظ الورش المستوردة: $e', success: false);
      }
    }
  }

  /// تحميل نموذج إكسل فارغ وجاهز للتعبئة
  Future<void> _downloadExcelTemplate() async {
    try {
      final bytes = WorkshopExcelService.generateWorkshopCsvTemplate();
      final dir = await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      const fileName = 'نموذج_استيراد_الورش.csv';
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes);

      if (mounted) {
        _showMessage('تم حفظ نموذج الإكسل بنجاح في: ${file.path}', success: true);
      }

      try {
        // ignore: deprecated_member_use
        await Share.shareXFiles(
          [XFile(file.path)],
          text: 'قالب إكسل فارغ جاهز لتعبئة بيانات الورش واستيرادها',
        );
      } catch (_) {}
    } catch (e) {
      if (mounted) {
        _showMessage('تعذر حفظ نموذج الإكسل: $e', success: false);
      }
    }
  }

  /// تصدير كافة الورش الحالية في قاعدة البيانات إلى ملف إكسل متوافق
  Future<void> _exportWorkshopsToExcel() async {
    final workshops = CacheService.getCachedWorkshops(includeDeleted: false);
    if (workshops.isEmpty) {
      _showMessage('لا توجد أي ورش مسجلة لتصديرها.', success: false);
      return;
    }
    try {
      final bytes = WorkshopExcelService.exportWorkshopsToCsv(workshops);
      final now = DateTime.now();
      final dateStr = '${now.year}_${now.month}_${now.day}';
      final fileName = 'ورش_العمل_$dateStr.csv';
      final dir = await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes);

      if (mounted) {
        _showMessage(
          'تم تصدير ${workshops.length} ورشة كملف إكسل بنجاح إلى: ${file.path}',
          success: true,
        );
      }

      try {
        // ignore: deprecated_member_use
        await Share.shareXFiles(
          [XFile(file.path)],
          text: 'تقرير ورش العمل والمواقع (${workshops.length} ورشة)',
        );
      } catch (_) {}
    } catch (e) {
      if (mounted) {
        _showMessage('تعذر تصدير الورش: $e', success: false);
      }
    }
  }

  Widget _buildDialogStat({
    required String title,
    required String value,
    required Color color,
  }) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          title,
          style: TextStyle(fontSize: 11, color: context.textSecondaryColor),
        ),
      ],
    );
  }

  /// مركز العمليات والأزرار المركزية المنظم باحترافية
  Widget _buildOperationsHub(bool isConfigured) {
    final primary = context.appPrimaryColor;

    return Container(
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // رأس مركز العمليات
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.hub_rounded, color: primary, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مركز العمليات والأزرار المركزية',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    Text(
                      'إدارة الورش، استيراد وتصدير الإكسل، والمزامنة السحابية',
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
          const SizedBox(height: 18),

          // 1. قسم إدارة الورش وملفات الإكسل
          Text(
            '📊 إدارة الورش وملفات الإكسل (Excel):',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 600;
              final colWidth3 = isNarrow ? constraints.maxWidth : (constraints.maxWidth - 20) / 3;
              final colWidth2 = isNarrow ? constraints.maxWidth : (constraints.maxWidth - 10) / 2;

              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  // زر استيراد من إكسل (أخضر مميز بلون إكسل)
                  _buildActionHubTile(
                    title: 'استيراد من إكسل',
                    subtitle: 'ملفات xlsx / csv',
                    icon: Icons.table_chart_rounded,
                    color: const Color(0xFF107C41),
                    isFeatured: true,
                    onTap: _importWorkshopsFromExcel,
                    width: colWidth3,
                  ),
                  // زر إضافة ورشة جديدة يدوياً
                  _buildActionHubTile(
                    title: 'إضافة ورشة يدوياً',
                    subtitle: 'تسجيل ورشة وحراسها',
                    icon: Icons.add_business_rounded,
                    color: primary,
                    onTap: _showAddWorkshopDialog,
                    width: colWidth3,
                  ),
                  // زر تصدير كملف إكسل
                  _buildActionHubTile(
                    title: 'تصدير إلى إكسل',
                    subtitle: 'حفظ جميع الورش كملف',
                    icon: Icons.file_download_rounded,
                    color: const Color(0xFF0D9488),
                    onTap: _exportWorkshopsToExcel,
                    width: colWidth3,
                  ),
                  // زر تحميل نموذج إكسل فارغ
                  _buildActionHubTile(
                    title: 'قالب إكسل فارغ',
                    subtitle: 'نموذج جاهز للتعبئة',
                    icon: Icons.description_outlined,
                    color: const Color(0xFF0284C7),
                    onTap: _downloadExcelTemplate,
                    width: colWidth2,
                  ),
                  // زر إضافة منطقة جديدة
                  _buildActionHubTile(
                    title: 'إضافة منطقة جديدة',
                    subtitle: 'تسجيل إقليم / موقع',
                    icon: Icons.add_location_alt_rounded,
                    color: const Color(0xFFD97706),
                    onTap: _showAddRegionDialog,
                    width: colWidth2,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          Divider(height: 1, color: context.borderColor),
          const SizedBox(height: 16),

          // 2. قسم المزامنة السحابية
          Text(
            '☁️ عمليات المزامنة والسيرفر (Supabase ⇄ Hive):',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          const SizedBox(height: 10),
          // زر المزامنة الثنائية الكاملة
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: (_isLoading || !isConfigured)
                  ? null
                  : () => _performSync(full: false),
              icon: _isLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : const Icon(Icons.sync_rounded, size: 22),
              label: Text(
                _isLoading
                    ? 'جاري تنفيذ المزامنة...'
                    : 'مزامنة ثنائية كاملة الآن (Hive ⇄ Supabase)',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 1,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (_isLoading || !isConfigured)
                      ? null
                      : () => _performSync(full: true),
                  icon: const Icon(Icons.cloud_download_rounded, size: 18),
                  label: const Text(
                    'سحب شامل من السيرفر',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primary,
                    side: BorderSide(color: primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (_isLoading || !isConfigured)
                      ? null
                      : _pushLocalToCloud,
                  icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                  label: const Text(
                    'رفع الكاش للسيرفر',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF10B981),
                    side: const BorderSide(color: Color(0xFF10B981)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Divider(height: 1, color: context.borderColor),
          const SizedBox(height: 16),

          // 3. قسم الوصول المباشر للأنظمة
          Text(
            '⚡ روابط الأنظمة والخدمات المترابطة:',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildSystemNavigationCard(
                  title: 'صيانة المولدات',
                  subtitle: 'ساعات التشغيل والزيوت والفلاتر',
                  icon: Icons.electric_bolt_rounded,
                  color: const Color(0xFF10B981),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            const GeneratorMaintenanceScreen(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildSystemNavigationCard(
                  title: 'دليل الفني والمكتبة',
                  subtitle: 'تصفح الكتالوجات وقراءة PDF',
                  icon: Icons.menu_book_rounded,
                  color: const Color(0xFFD97706),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const TechnicianGuideScreen(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// زر بطاقة داخلية أنيقة لمركز العمليات
  Widget _buildActionHubTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    required double width,
    bool isFeatured = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isFeatured
              ? color.withValues(alpha: 0.1)
              : context.inputFillColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isFeatured ? color.withValues(alpha: 0.4) : context.borderColor,
            width: isFeatured ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: context.textPrimaryColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: context.textSecondaryColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// بطاقة انتقال لنظام فرعي
  Widget _buildSystemNavigationCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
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
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: context.textSecondaryColor,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: color),
          ],
        ),
      ),
    );
  }

  Widget _buildSyncPreferencesCard() {
    final primary = ThemeService.primaryColor;

    return Container(
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, color: primary, size: 22),
              const SizedBox(width: 8),
              Text(
                'خيارات المزامنة التلقائية واللحظية',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: context.textPrimaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'المزامنة التلقائية بالخلفية',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: context.textPrimaryColor,
              ),
            ),
            subtitle: Text(
              'المزامنة كل 5 دقائق وعند تشغيل التطبيق',
              style: TextStyle(fontSize: 12, color: context.textSecondaryColor),
            ),
            value: _autoSync,
            activeThumbColor: primary,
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
          Divider(height: 8, color: context.borderColor),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'التحديث اللحظي (Supabase Realtime)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: context.textPrimaryColor,
              ),
            ),
            subtitle: Text(
              'انعكاس أي تغيير يطرأ على السيرفر مباشرة في التطبيق',
              style: TextStyle(fontSize: 12, color: context.textSecondaryColor),
            ),
            value: _realtime,
            activeThumbColor: const Color(0xFF10B981),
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
        ],
      ),
    );
  }

  /// بطاقة إدارة وتعديل وحذف المناطق (Regions Management Card)
  Widget _buildRegionManagementCard() {
    final primary = context.appPrimaryColor;
    final allWorkshops = CacheService.getCachedWorkshops(includeDeleted: false);

    // فلترة المناطق بحسب استعلام البحث
    final filteredRegions = _regions.where((region) {
      if (_regionSearchQuery.isEmpty) return true;
      return region.toLowerCase().contains(_regionSearchQuery.toLowerCase());
    }).toList();

    return Container(
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // رأس البطاقة
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.location_city_rounded,
                  color: Color(0xFFD97706),
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إدارة وتعديل وحذف المناطق',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    Text(
                      'إضافة أقاليم ومواقع جديدة، تعديل أسمائها مع مزامنة الورش التابعة، وحذفها',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.textSecondaryColor,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFFD97706).withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  '${_regions.length} مناطق',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFD97706),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // شريط البحث وزر إضافة منطقة جديدة
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _regionSearchController,
                  style: TextStyle(color: context.textPrimaryColor),
                  decoration: InputDecoration(
                    hintText: 'بحث في المناطق المسجلة...',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: context.textSecondaryColor,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 20,
                      color: context.textSecondaryColor,
                    ),
                    suffixIcon: _regionSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.clear,
                              size: 18,
                              color: context.textSecondaryColor,
                            ),
                            onPressed: () {
                              _regionSearchController.clear();
                              setState(() => _regionSearchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: context.chipBgColor,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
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
                        color: Color(0xFFD97706),
                        width: 1.5,
                      ),
                    ),
                  ),
                  onChanged: (val) {
                    setState(() => _regionSearchQuery = val);
                  },
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                onPressed: _showAddRegionDialog,
                icon: const Icon(Icons.add_location_alt_rounded, size: 18),
                label: const Text(
                  'إضافة منطقة',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // قائمة المناطق
          if (filteredRegions.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24),
              alignment: Alignment.center,
              child: Column(
                children: [
                  Icon(
                    Icons.location_off_rounded,
                    size: 36,
                    color: context.textSecondaryColor.withValues(alpha: 0.4),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _regionSearchQuery.isEmpty
                        ? 'لا توجد أي مناطق مسجلة حالياً'
                        : 'لا توجد نتائج مطابقة للبحث "$_regionSearchQuery"',
                    style: TextStyle(
                      color: context.textSecondaryColor,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: filteredRegions.length,
                separatorBuilder: (ctx, i) => Divider(
                  height: 1,
                  indent: 8,
                  endIndent: 8,
                  color: context.borderColor,
                ),
                itemBuilder: (ctx, index) {
                  final reg = filteredRegions[index];
                  final linkedCount = allWorkshops
                      .where((w) => w.area.trim() == reg.trim())
                      .length;

                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor:
                              const Color(0xFFD97706).withValues(alpha: 0.12),
                          foregroundColor: const Color(0xFFD97706),
                          child: const Icon(Icons.location_on_rounded, size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                reg,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: context.textPrimaryColor,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                linkedCount > 0
                                    ? '$linkedCount ورشة تابعة لهذه المنطقة'
                                    : 'لا توجد ورش مسجلة بها حالياً',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: linkedCount > 0
                                      ? context.textSecondaryColor
                                      : context.textSecondaryColor
                                          .withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // زر تصفية الورش بهذه المنطقة مباشرة
                            IconButton(
                              icon: const Icon(Icons.filter_alt_outlined, size: 19),
                              color: primary,
                              tooltip: 'عرض ورش هذه المنطقة في جدول الورش',
                              onPressed: () {
                                setState(() => _selectedRegionFilter = reg);
                                _showMessage(
                                  'تم تطبيق فلتر الورش على منطقة "$reg"',
                                  success: true,
                                );
                              },
                            ),
                            // زر تعديل المنطقة
                            IconButton(
                              icon: const Icon(Icons.edit_rounded, size: 19),
                              color: primary,
                              tooltip: 'تعديل اسم المنطقة',
                              onPressed: () => _showEditRegionDialog(reg),
                            ),
                            // زر حذف المنطقة
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                              ),
                              color: const Color(0xFFEF4444),
                              tooltip: 'حذف المنطقة',
                              onPressed: () => _confirmAndDeleteRegion(reg),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWorkshopManagementCard() {
    final allWorkshops = CacheService.getCachedWorkshops(includeDeleted: false);
    final query = _workshopSearchQuery.trim().toLowerCase();

    final filtered = allWorkshops.where((w) {
      final matchesQuery = query.isEmpty ||
          w.workshop.toLowerCase().contains(query) ||
          w.id.toLowerCase().contains(query) ||
          w.area.toLowerCase().contains(query) ||
          w.name.toLowerCase().contains(query) ||
          w.guard1.toLowerCase().contains(query) ||
          w.guard2.toLowerCase().contains(query);
      final matchesRegion = _selectedRegionFilter == 'الكل' ||
          w.area.trim() == _selectedRegionFilter;
      return matchesQuery && matchesRegion;
    }).toList();

    final primary = ThemeService.primaryColor;

    return Container(
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // رأس بطاقة إدارة الورش
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.business_center_rounded,
                  color: primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إدارة وتعديل وحذف الورش',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    Text(
                      'التحكم الكامل بجميع ورش العمل والمواقع ومزامنتها سحابياً ومحلياً',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.textSecondaryColor,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: primary.withValues(alpha: 0.3)),
                ),
                child: Text(
                  '${allWorkshops.length} ورشة',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // شرائح فلترة المناطق (Region Filter Chips)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildRegionChip(
                  label: 'الكل (${allWorkshops.length})',
                  isSelected: _selectedRegionFilter == 'الكل',
                  onTap: () => setState(() => _selectedRegionFilter = 'الكل'),
                ),
                const SizedBox(width: 6),
                ..._regions.map((region) {
                  final count = allWorkshops
                      .where((w) => w.area.trim() == region)
                      .length;
                  final isSelected = _selectedRegionFilter == region;
                  return Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _buildRegionChip(
                      label: '$region ($count)',
                      isSelected: isSelected,
                      onTap: () => setState(() => _selectedRegionFilter = region),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // شريط البحث وأزرار العمليات السريعة للورش
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _workshopSearchController,
                  style: TextStyle(color: context.textPrimaryColor),
                  decoration: InputDecoration(
                    hintText: 'بحث باسم الورشة، الكود، المنطقة، أو الحارس...',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: context.textSecondaryColor,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 20,
                      color: context.textSecondaryColor,
                    ),
                    suffixIcon: _workshopSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.clear,
                              size: 18,
                              color: context.textSecondaryColor,
                            ),
                            onPressed: () {
                              _workshopSearchController.clear();
                              setState(() => _workshopSearchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: context.chipBgColor,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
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
                      borderSide: BorderSide(color: primary, width: 1.5),
                    ),
                  ),
                  onChanged: (val) {
                    setState(() => _workshopSearchQuery = val);
                  },
                ),
              ),
              const SizedBox(width: 8),
              // زر استيراد إكسل سريع
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFF107C41).withValues(alpha: 0.12),
                  foregroundColor: const Color(0xFF107C41),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFF107C41), width: 1),
                  ),
                  padding: const EdgeInsets.all(12),
                ),
                icon: const Icon(Icons.table_chart_rounded, size: 20),
                tooltip: 'استيراد ورش من ملف إكسل (Excel/CSV)',
                onPressed: _importWorkshopsFromExcel,
              ),
              const SizedBox(width: 6),
              // زر إضافة ورشة جديدة
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                onPressed: _showAddWorkshopDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text(
                  'إضافة',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // قائمة الورش مع أزرار التعديل والحذف
          if (filtered.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24),
              alignment: Alignment.center,
              child: Column(
                children: [
                  Icon(
                    Icons.search_off_rounded,
                    size: 40,
                    color: context.textSecondaryColor.withValues(alpha: 0.4),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _workshopSearchQuery.isEmpty
                        ? (_selectedRegionFilter != 'الكل'
                            ? 'لا توجد ورش مسجلة في منطقة "$_selectedRegionFilter"'
                            : 'لا توجد أي ورش مسجلة حالياً')
                        : 'لا توجد ورش مطابقة للبحث "$_workshopSearchQuery"',
                    style: TextStyle(
                      color: context.textSecondaryColor,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: filtered.length,
                separatorBuilder: (ctx, i) => Divider(
                  height: 1,
                  indent: 8,
                  endIndent: 8,
                  color: context.borderColor,
                ),
                itemBuilder: (ctx, index) {
                  final w = filtered[index];
                  final isSynced = !w.isSyncPending;

                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          backgroundColor: primary.withValues(alpha: 0.12),
                          foregroundColor: primary,
                          child: Text(
                            w.id.length > 3
                                ? w.id.substring(w.id.length - 3)
                                : w.id,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      w.workshop,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: context.textPrimaryColor,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (w.area.isNotEmpty)
                                    Container(
                                      margin: const EdgeInsets.only(right: 6),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.chipBgColor,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: context.borderColor,
                                        ),
                                      ),
                                      child: Text(
                                        w.area,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: context.textSecondaryColor,
                                        ),
                                      ),
                                    ),
                                  Container(
                                    margin: const EdgeInsets.only(right: 4),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSynced
                                          ? const Color(0xFF10B981)
                                              .withValues(alpha: 0.12)
                                          : const Color(0xFFF97316)
                                              .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          isSynced
                                              ? Icons.cloud_done_rounded
                                              : Icons.cloud_upload_outlined,
                                          size: 11,
                                          color: isSynced
                                              ? const Color(0xFF10B981)
                                              : const Color(0xFFF97316),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          isSynced ? 'مُزامن' : 'معلق',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.bold,
                                            color: isSynced
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFFF97316),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'كود: ${w.id}${w.name.isNotEmpty ? ' • مسؤول: ${w.name}' : ''}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: context.textSecondaryColor,
                                ),
                              ),
                              if (w.guard1.isNotEmpty || w.guard2.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    if (w.guard1.isNotEmpty)
                                      'حارس 1: ${w.guard1}${w.guard1Phone1.isNotEmpty ? " (${w.guard1Phone1})" : ""}',
                                    if (w.guard2.isNotEmpty)
                                      'حارس 2: ${w.guard2}${w.guard2Phone1.isNotEmpty ? " (${w.guard2Phone1})" : ""}',
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: context.textSecondaryColor
                                        .withValues(alpha: 0.8),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_rounded, size: 19),
                              color: primary,
                              tooltip: 'تعديل بيانات الورشة',
                              onPressed: () => _showEditWorkshopDialog(w),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                              ),
                              color: const Color(0xFFEF4444),
                              tooltip: 'حذف الورشة ومزامنة الحذف',
                              onPressed: () => _confirmAndDeleteWorkshop(w),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// شريحة تصفية المنطقة
  Widget _buildRegionChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final primary = context.appPrimaryColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? primary : context.chipBgColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? primary : context.borderColor,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected
                ? Theme.of(context).colorScheme.onPrimary
                : context.textSecondaryColor,
          ),
        ),
      ),
    );
  }
}