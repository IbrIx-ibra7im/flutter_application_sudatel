import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/smart_maintenance_models.dart';
import '../models/workshop_model.dart';
import 'cache_service.dart';
import 'supabase_sync_service.dart';

/// الخدمة الذكية المركزية لإدارة وحسابات صيانة المولدات والمعدات
/// تقوم بحساب دورات تغيير الزيت والفلاتر آلياً استناداً لقراءات العداد الفعلية،
/// ومقارنة الزيارات، وإصدار التنبيهات اللونية الخمسة، وحفظ الإعدادات والسجلات.
class SmartMaintenanceService {
  static const String _settingsStorageKey = 'smart_maintenance_settings_v1';
  static const String _customSitesStorageKey =
      'smart_maintenance_custom_sites_v1';
  static const String _readNotificationIdsKey =
      'smart_maintenance_read_notifications_v1';

  // --- 1. إدارة إعدادات دورات ونطاقات الصيانة ---

  /// تحميل إعدادات الصيانة المخزنة أو القيم الافتراضية
  static Future<MaintenanceSettings> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_settingsStorageKey);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final Map<String, dynamic> map = jsonDecode(jsonStr);
        return MaintenanceSettings.fromJson(map);
      }
    } catch (e) {
      debugPrint('Error loading maintenance settings: $e');
    }
    return MaintenanceSettings(); // القيم الافتراضية: زيت 350-400، فلاتر 700-750، تنبيه 50
  }

  /// حفظ إعدادات الصيانة المخصصة
  static Future<bool> saveSettings(MaintenanceSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
        _settingsStorageKey,
        jsonEncode(settings.toJson()),
      );
    } catch (e) {
      debugPrint('Error saving maintenance settings: $e');
      return false;
    }
  }

  // --- 2. إدارة المواقع والمعدات من قاعدة البيانات ---

  /// الحصول على قائمة المواقع والمولدات المستخرجة مباشرة من قاعدة بيانات الورش (Hive & Supabase)
  static Future<List<EquipmentSite>> loadSites() async {
    final List<EquipmentSite> sites = [];
    final Set<String> siteNames = {};

    // 1. أولاً: التحميل من قاعدة البيانات المحلية في Hive
    List<Workshop> dbWorkshops = CacheService.getCachedWorkshops();

    // 2. إذا كانت قاعدة البيانات المحلية فارغة، نحاول الجلب الفوري من Supabase
    if (dbWorkshops.isEmpty && SupabaseSyncService.isConfigured) {
      try {
        dbWorkshops = await SupabaseSyncService.fetchWorkshops();
        if (dbWorkshops.isNotEmpty) {
          await CacheService.cacheWorkshops(dbWorkshops);
        }
      } catch (e) {
        debugPrint('Error fetching workshops for maintenance: $e');
      }
    }

    // 3. تحويل ورش قاعدة البيانات إلى مواقع صيانة معتمدة مطابقة تماماً للأسماء المسجلة
    for (final w in dbWorkshops) {
      final name = w.workshop.trim();
      if (name.isNotEmpty && !siteNames.contains(name)) {
        siteNames.add(name);
        sites.add(
          EquipmentSite(
            id: w.id.isNotEmpty ? w.id : 'WS-${sites.length + 1}',
            name: name,
            equipmentName: 'مولد $name',
            area: w.area.isNotEmpty ? w.area : 'الموقع الميداني',
          ),
        );
      }
    }

    // 4. دمج المواقع المخصصة التي أضافها المستخدم محلياً إن وجدت
    try {
      final prefs = await SharedPreferences.getInstance();
      final customJson = prefs.getString(_customSitesStorageKey);
      if (customJson != null && customJson.isNotEmpty) {
        final List<dynamic> list = jsonDecode(customJson);
        for (final item in list) {
          final s = EquipmentSite.fromJson(item);
          if (!siteNames.contains(s.name)) {
            siteNames.add(s.name);
            sites.add(s);
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading custom sites: $e');
    }

    // 5. إذا كانت قاعدة البيانات فارغة تماماً، نستخدم الورش الافتراضية
    if (sites.isEmpty) {
      for (final w in Workshop.mockWorkshops) {
        final name = w.workshop.trim();
        if (name.isNotEmpty && !siteNames.contains(name)) {
          siteNames.add(name);
          sites.add(
            EquipmentSite(
              id: w.id,
              name: name,
              equipmentName: 'مولد $name',
              area: w.area,
            ),
          );
        }
      }
    }

    return sites;
  }

  /// القائمة المتوافقة المستخرجة من الورش المخزنة في قاعدة البيانات
  static List<EquipmentSite> get masterSystemSites {
    final dbWorkshops = CacheService.getCachedWorkshops();
    final source = dbWorkshops.isNotEmpty
        ? dbWorkshops
        : Workshop.mockWorkshops;
    return source.map((w) {
      final name = w.workshop.trim();
      return EquipmentSite(
        id: w.id,
        name: name,
        equipmentName: 'مولد $name',
        area: w.area.isNotEmpty ? w.area : 'الموقع الميداني',
      );
    }).toList();
  }

  /// حفظ موقع ومعدة جديدة
  static Future<bool> addCustomSite(EquipmentSite site) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existingSites = await loadSites();
      final customSites = existingSites.where((s) => s.id.isNotEmpty).toList();
      customSites.add(site);
      return await prefs.setString(
        _customSitesStorageKey,
        jsonEncode(customSites.map((s) => s.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('Error adding site: $e');
      return false;
    }
  }

  // --- 3. سجلات الصيانة والتخزين ---

  static String getStorageKey(String siteName) => 'genset_records_v2_$siteName';

  /// تحويل النص إلى تاريخ للترتيب الدقيق (يدعم DD.MM.YYYY و YYYY-MM-DD و DD/MM/YYYY)
  static DateTime parseDate(String dateStr) {
    try {
      final cleaned = dateStr.replaceAll('/', '.').replaceAll('-', '.').trim();
      final parts = cleaned.split('.');
      if (parts.length == 3) {
        if (parts[0].length == 4) {
          // YYYY.MM.DD
          final y = int.parse(parts[0]);
          final m = int.parse(parts[1]);
          final d = int.parse(parts[2]);
          return DateTime(y, m, d);
        } else {
          // DD.MM.YYYY
          final d = int.parse(parts[0]);
          final m = int.parse(parts[1]);
          var y = int.parse(parts[2]);
          if (y < 100) y += 2000;
          return DateTime(y, m, d);
        }
      }
    } catch (_) {}
    return DateTime(2000, 1, 1);
  }

  static const List<String> arabicMonths = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  static const List<String> arabicDays = [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];

  /// اسم يوم الأسبوع بالعربية من DateTime
  static String getArabicDayName(DateTime dt) {
    return arabicDays[(dt.weekday - 1) % 7];
  }

  /// اسم الشهر بالعربية من DateTime
  static String getArabicMonthName(DateTime dt) {
    return arabicMonths[(dt.month - 1) % 12];
  }

  /// تنسيق كامل احترافي: "السبت، 17 أكتوبر 2026"
  static String formatFullDateArabic(dynamic dateInput) {
    if (dateInput == null ||
        dateInput.toString().trim().isEmpty ||
        dateInput.toString() == '-') {
      return '-';
    }
    final dt = dateInput is DateTime
        ? dateInput
        : parseDate(dateInput.toString());
    if (dt.year < 2000) return dateInput.toString();
    final dayName = getArabicDayName(dt);
    final monthName = getArabicMonthName(dt);
    return '$dayName، ${dt.day} $monthName ${dt.year}';
  }

  /// تنسيق متوسط احترافي: "17 أكتوبر 2026"
  static String formatMediumDateArabic(dynamic dateInput) {
    if (dateInput == null ||
        dateInput.toString().trim().isEmpty ||
        dateInput.toString() == '-') {
      return '-';
    }
    final dt = dateInput is DateTime
        ? dateInput
        : parseDate(dateInput.toString());
    if (dt.year < 2000) return dateInput.toString();
    final monthName = getArabicMonthName(dt);
    return '${dt.day} $monthName ${dt.year}';
  }

  /// تنسيق رقمي موحد مع أصفار بادئة: "17 / 10 / 2026"
  static String formatStandardDate(dynamic dateInput) {
    if (dateInput == null ||
        dateInput.toString().trim().isEmpty ||
        dateInput.toString() == '-') {
      return '-';
    }
    final dt = dateInput is DateTime
        ? dateInput
        : parseDate(dateInput.toString());
    if (dt.year < 2000) return dateInput.toString();
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$d / $m / ${dt.year}';
  }

  /// وصف زمني نسبي احترافي (مثل: "اليوم", "أمس", "منذ 3 أيام")
  static String getRelativeTimeSpan(dynamic dateInput) {
    if (dateInput == null ||
        dateInput.toString().trim().isEmpty ||
        dateInput.toString() == '-') {
      return '';
    }
    final dt = dateInput is DateTime
        ? dateInput
        : parseDate(dateInput.toString());
    if (dt.year < 2000) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dateOnly = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(dateOnly).inDays;

    if (diffDays == 0) return 'اليوم';
    if (diffDays == 1) return 'أمس';
    if (diffDays == 2) return 'قبل يومين';
    if (diffDays > 2 && diffDays <= 10) return 'منذ $diffDays أيام';
    if (diffDays > 10 && diffDays < 30) return 'منذ $diffDays يوماً';
    if (diffDays >= 30 && diffDays < 60) return 'منذ شهر';
    if (diffDays >= 60 && diffDays < 365) {
      return 'منذ ${(diffDays / 30).floor()} أشهر';
    }
    if (diffDays >= 365) return 'منذ أكثر من عام';
    if (diffDays < 0) {
      final futureDays = -diffDays;
      if (futureDays == 1) return 'غداً';
      if (futureDays == 2) return 'بعد يومين';
      return 'بعد $futureDays يوم';
    }
    return '';
  }

  /// ترتيب الزيارات حسب التاريخ تصاعدياً (أو تنازلياً) مع ساعات التشغيل كترتيب فرعي
  static void sortRecordsByDate(
    List<MaintenanceRecord> records, {
    bool ascending = true,
  }) {
    records.sort((a, b) {
      final dateA = parseDate(a.date);
      final dateB = parseDate(b.date);
      final cmp = dateA.compareTo(dateB);
      if (cmp != 0) {
        return ascending ? cmp : -cmp;
      }
      return ascending
          ? a.runningHours.compareTo(b.runningHours)
          : b.runningHours.compareTo(a.runningHours);
    });
  }

  /// تحميل سجلات موقع معين مرتبة تاريخياً
  static Future<List<MaintenanceRecord>> loadRecordsForSite(
    String siteName,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = getStorageKey(siteName);
      final jsonStr = prefs.getString(key);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final List<dynamic> list = jsonDecode(jsonStr);
        final records = list.map((e) => MaintenanceRecord.fromJson(e)).toList();
        sortRecordsByDate(records, ascending: true);
        return records;
      }
    } catch (e) {
      debugPrint('Error loading records for $siteName: $e');
    }
    return [];
  }

  /// حفظ سجلات موقع معين مرتبة تاريخياً
  static Future<bool> saveRecordsForSite(
    String siteName,
    List<MaintenanceRecord> records,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = getStorageKey(siteName);
      sortRecordsByDate(records, ascending: true);
      final jsonStr = jsonEncode(records.map((r) => r.toJson()).toList());
      return await prefs.setString(key, jsonStr);
    } catch (e) {
      debugPrint('Error saving records for $siteName: $e');
      return false;
    }
  }

  // --- 4. الحسابات الذكية الدقيقة لدورة الزيت ودورة الفلاتر ---

  /// حساب حالة تغيير الزيت بدقة بناءً على آخر تغيير فعلي مسجل
  /// حساب حالة تغيير الزيت بدقة تاريخية بناءً على آخر عملية تغيير فعلية مسجلة فقط
  static ComponentMaintenanceCalculation calculateOilStatus({
    required List<MaintenanceRecord> records,
    required MaintenanceSettings settings,
  }) {
    if (records.isEmpty) {
      return ComponentMaintenanceCalculation(
        title: 'زيت المحرك',
        currentHours: 0.0,
        lastChangedHours: 0.0,
        hoursElapsedSinceChange: 0.0,
        cycleMin: settings.oilCycleMin,
        cycleMax: settings.oilCycleMax,
        nextWindowStart: settings.oilCycleMin,
        nextWindowEnd: settings.oilCycleMax,
        remainingHoursToMax: settings.oilCycleMax,
        overdueHours: 0.0,
        alertLevel: MaintenanceAlertLevel.grey,
        requiredAction: 'لا توجد بيانات كافية مسجلة بعد لهذا الموقع.',
      );
    }

    final double currentHours = records.last.runningHours;

    // البحث العكسي في كامل السجل عن آخر تغيير فعلي مسجل للزيت صراحة
    // ملاحظة: لا يعتبر تغيير الفلتر تغييراً للزيت
    MaintenanceRecord? lastOilRecord;
    for (int i = records.length - 1; i >= 0; i--) {
      final r = records[i];
      final oil = r.engineOil.trim();
      final bool hasExplicitOilChange =
          r.isOilChanged ||
          oil == '✓' ||
          oil.contains('نعم') ||
          (oil.contains('L') && !oil.contains('-')) ||
          oil.contains('لتر');
      if (hasExplicitOilChange) {
        lastOilRecord = r;
        break;
      }
    }

    // إذا لم يُسجل أي تغيير زيت مسبقاً، نعتبر بداية الحساب من أول قراءة مسجلة
    final double lastOilHours =
        lastOilRecord?.runningHours ?? records.first.runningHours;
    final double hoursElapsed = (currentHours - lastOilHours).clamp(
      0.0,
      999999.0,
    );

    // حساب الموعد القادم استناداً إلى ساعات التشغيل الفعلية عند التغيير
    final double nextStart = lastOilHours + settings.oilCycleMin;
    final double nextEnd = lastOilHours + settings.oilCycleMax;
    final double remainingToMax = nextEnd - currentHours;
    final double overdueHours = currentHours > nextEnd
        ? currentHours - nextEnd
        : 0.0;

    // تحديد اللون والمستوى وفق الحالات المعتمدة
    final MaintenanceAlertLevel alertLevel;
    final String requiredAction;

    // هل تم التغيير الفعلي للزيت في الزيارة الحالية الأخيرة؟
    final bool isJustMaintained =
        records.last == lastOilRecord &&
        (records.last.isOilChanged ||
            records.last.engineOil == '✓' ||
            records.last.engineOil.contains('نعم') ||
            records.last.engineOil.contains('L'));

    if (isJustMaintained && hoursElapsed <= 5.0) {
      alertLevel = MaintenanceAlertLevel.blue;
      requiredAction =
          'تم تغيير الزيت بنجاح في الزيارة الحالية. الموعد القادم يبدأ عند ${nextStart.toInt()} ساعة.';
    } else if (hoursElapsed > settings.oilCycleMax) {
      alertLevel = MaintenanceAlertLevel.red;
      requiredAction =
          'حرج: تم تجاوز الحد الأقصى لتغيير الزيت بمقدار ${overdueHours.toInt()} ساعة! يجب إيقاف المولد وتغيير الزيت فوراً لمنع تلف المحرك.';
    } else if (hoursElapsed >= settings.oilCycleMin) {
      alertLevel =
          MaintenanceAlertLevel.red; // وصل العداد إلى موعد الصيانة المحدد
      requiredAction =
          'تنبيه أحمر: وصل العداد إلى نطاق تغيير الزيت (${nextStart.toInt()} - ${nextEnd.toInt()} ساعة). يتوجب تغيير الزيت خلال هذه الزيارة.';
    } else if (hoursElapsed >=
        (settings.oilCycleMin - settings.warningBufferHours)) {
      alertLevel = MaintenanceAlertLevel.yellow;
      requiredAction =
          'اقترب موعد تغيير الزيت (متبقي ${(nextStart - currentHours).toInt()} ساعة حتى بداية النطاق). جهّز عبوات الزيت المطلوبة.';
    } else {
      alertLevel = MaintenanceAlertLevel.green;
      requiredAction =
          'حالة الزيت ممتازة وآمنة. لا يزال موعد الصيانة بعيداً (متبقي ${remainingToMax.toInt()} ساعة).';
    }

    return ComponentMaintenanceCalculation(
      title: 'زيت المحرك',
      currentHours: currentHours,
      lastChangedHours: lastOilHours,
      hoursElapsedSinceChange: hoursElapsed,
      cycleMin: settings.oilCycleMin,
      cycleMax: settings.oilCycleMax,
      nextWindowStart: nextStart,
      nextWindowEnd: nextEnd,
      remainingHoursToMax: remainingToMax,
      overdueHours: overdueHours,
      alertLevel: alertLevel,
      requiredAction: requiredAction,
    );
  }

  /// حساب حالة تغيير الفلاتر بدقة وبشكل منفصل تماماً عن الزيت
  static ComponentMaintenanceCalculation calculateFilterStatus({
    required List<MaintenanceRecord> records,
    required MaintenanceSettings settings,
  }) {
    if (records.isEmpty) {
      return ComponentMaintenanceCalculation(
        title: 'فلتر المولد',
        currentHours: 0.0,
        lastChangedHours: 0.0,
        hoursElapsedSinceChange: 0.0,
        cycleMin: settings.filterCycleMin,
        cycleMax: settings.filterCycleMax,
        nextWindowStart: settings.filterCycleMin,
        nextWindowEnd: settings.filterCycleMax,
        remainingHoursToMax: settings.filterCycleMax,
        overdueHours: 0.0,
        alertLevel: MaintenanceAlertLevel.grey,
        requiredAction: 'لا توجد بيانات كافية مسجلة بعد لهذا الموقع.',
      );
    }

    final double currentHours = records.last.runningHours;

    // البحث العكسي عن آخر عملية تغيير فعلية للفلاتر صراحةً
    // ملاحظة: لا يعتبر تغيير الزيت أو فحص فلتر الزيت وحده تغييراً عاماً للفلاتر
    MaintenanceRecord? lastFilterRecord;
    for (int i = records.length - 1; i >= 0; i--) {
      final r = records[i];
      final bool hasExplicitFilterChange =
          r.isFilterChanged || (r.oilFilter && r.fuelFilter && r.airFilter);
      if (hasExplicitFilterChange) {
        lastFilterRecord = r;
        break;
      }
    }

    final double lastFilterHours =
        lastFilterRecord?.runningHours ?? records.first.runningHours;
    final double hoursElapsed = (currentHours - lastFilterHours).clamp(
      0.0,
      999999.0,
    );

    // حساب الموعد القادم استناداً إلى ساعات التشغيل الفعلية عند تغيير الفلتر
    final double nextStart = lastFilterHours + settings.filterCycleMin;
    final double nextEnd = lastFilterHours + settings.filterCycleMax;
    final double remainingToMax = nextEnd - currentHours;
    final double overdueHours = currentHours > nextEnd
        ? currentHours - nextEnd
        : 0.0;

    // تحديد اللون والمستوى
    final MaintenanceAlertLevel alertLevel;
    final String requiredAction;

    final bool isJustMaintained =
        records.last == lastFilterRecord &&
        (records.last.isFilterChanged ||
            (records.last.oilFilter &&
                records.last.fuelFilter &&
                records.last.airFilter));

    if (isJustMaintained && hoursElapsed <= 5.0) {
      alertLevel = MaintenanceAlertLevel.blue;
      requiredAction =
          'تم استبدال الفلاتر بنجاح في الزيارة الحالية. الموعد القادم يبدأ عند ${nextStart.toInt()} ساعة.';
    } else if (hoursElapsed > settings.filterCycleMax) {
      alertLevel = MaintenanceAlertLevel.red;
      requiredAction =
          'حرج: تجاوز الحد الأقصى للفلاتر بمقدار ${overdueHours.toInt()} ساعة! استبدل الفلاتر فوراً لمنع انسداد دورة الوقود وتلف الطلمبة.';
    } else if (hoursElapsed >= settings.filterCycleMin) {
      alertLevel = MaintenanceAlertLevel.red; // وصل العداد إلى موعد الصيانة
      requiredAction =
          'تنبيه أحمر: وصل العداد إلى نطاق تغيير الفلاتر (${nextStart.toInt()} - ${nextEnd.toInt()} ساعة). يتوجب استبدال الفلاتر في هذه الزيارة.';
    } else if (hoursElapsed >=
        (settings.filterCycleMin - settings.warningBufferHours)) {
      alertLevel = MaintenanceAlertLevel.yellow;
      requiredAction =
          'اقترب موعد استبدال الفلاتر (متبقي ${(nextStart - currentHours).toInt()} ساعة حتى بداية النطاق). تأكد من توفر الفلاتر في المخزن.';
    } else {
      alertLevel = MaintenanceAlertLevel.green;
      requiredAction =
          'حالة الفلاتر ممتازة. لا يزال موعد الصيانة بعيداً (متبقي ${remainingToMax.toInt()} ساعة).';
    }

    return ComponentMaintenanceCalculation(
      title: 'فلتر المولد',
      currentHours: currentHours,
      lastChangedHours: lastFilterHours,
      hoursElapsedSinceChange: hoursElapsed,
      cycleMin: settings.filterCycleMin,
      cycleMax: settings.filterCycleMax,
      nextWindowStart: nextStart,
      nextWindowEnd: nextEnd,
      remainingHoursToMax: remainingToMax,
      overdueHours: overdueHours,
      alertLevel: alertLevel,
      requiredAction: requiredAction,
    );
  }

  /// حساب وتتبع كل فلتر على حدة وبصورة مستقلة تماماً وفق متطلبات الصيانة
  static List<IndividualFilterCalculation> calculateAllIndividualFilters({
    required List<MaintenanceRecord> records,
    required MaintenanceSettings settings,
  }) {
    if (records.isEmpty) return [];

    final double currentHours = records.last.runningHours;

    IndividualFilterCalculation calcSingle({
      required String name,
      required bool Function(MaintenanceRecord r) checkChanged,
      required double cycleMin,
      required double cycleMax,
    }) {
      MaintenanceRecord? lastRecord;
      for (int i = records.length - 1; i >= 0; i--) {
        if (checkChanged(records[i])) {
          lastRecord = records[i];
          break;
        }
      }

      final double lastHours =
          lastRecord?.runningHours ?? records.first.runningHours;
      final String lastDate = lastRecord?.date ?? records.first.date;
      final double elapsed = (currentHours - lastHours).clamp(0.0, 999999.0);
      final double nextStart = lastHours + cycleMin;
      final double nextEnd = lastHours + cycleMax;
      final double remaining = nextEnd - currentHours;
      final double overdue = currentHours > nextEnd
          ? currentHours - nextEnd
          : 0.0;

      final bool justChanged =
          records.last == lastRecord && checkChanged(records.last);

      final MaintenanceAlertLevel level;
      if (justChanged && elapsed <= 5.0) {
        level = MaintenanceAlertLevel.blue;
      } else if (elapsed > cycleMax) {
        level = MaintenanceAlertLevel.red;
      } else if (elapsed >= cycleMin) {
        level = MaintenanceAlertLevel.red;
      } else if (elapsed >= (cycleMin - settings.warningBufferHours)) {
        level = MaintenanceAlertLevel.yellow;
      } else {
        level = MaintenanceAlertLevel.green;
      }

      return IndividualFilterCalculation(
        filterName: name,
        currentHours: currentHours,
        lastChangedHours: lastHours,
        lastChangedDate: lastDate,
        hoursElapsed: elapsed,
        cycleMin: cycleMin,
        cycleMax: cycleMax,
        nextWindowStart: nextStart,
        nextWindowEnd: nextEnd,
        remainingHours: remaining,
        overdueHours: overdue,
        alertLevel: level,
        wasChangedInLastVisit: justChanged,
      );
    }

    return [
      calcSingle(
        name: 'فلتر الزيت (Oil Filter)',
        checkChanged: (r) => r.oilFilter,
        cycleMin: settings.oilCycleMin,
        cycleMax: settings.oilCycleMax,
      ),
      calcSingle(
        name: 'فلتر الوقود (Fuel Filter)',
        checkChanged: (r) => r.fuelFilter,
        cycleMin: settings.filterCycleMin,
        cycleMax: settings.filterCycleMax,
      ),
      calcSingle(
        name: 'فلتر الهواء (Air Filter)',
        checkChanged: (r) => r.airFilter,
        cycleMin: settings.filterCycleMin,
        cycleMax: settings.filterCycleMax,
      ),
      calcSingle(
        name: 'سير الكاتينة (Timing Belt)',
        checkChanged: (r) => r.timingBelt,
        cycleMin: settings.timingBeltCycleMin,
        cycleMax: settings.timingBeltCycleMax,
      ),
    ];
  }

  /// فحص وتحليل كافة الزيارات تاريخياً لكشف القراءات المكررة أو غير المنطقية
  static Map<String, dynamic> validateVisitsHistory(
    List<MaintenanceRecord> records,
  ) {
    if (records.length < 2) {
      return {
        'isValid': true,
        'hasDuplicates': false,
        'hasDecreasing': false,
        'issues': <String>[],
      };
    }

    final List<String> issues = [];
    bool hasDuplicates = false;
    bool hasDecreasing = false;

    for (int i = 1; i < records.length; i++) {
      final prev = records[i - 1];
      final curr = records[i];

      if (curr.runningHours == prev.runningHours) {
        hasDuplicates = true;
        issues.add(
          '⚠️ قراءة مكررة (${curr.runningHours.toInt()} س) بين الزيارة ${i} (${prev.date}) والزيارة ${i + 1} (${curr.date}).',
        );
      } else if (curr.runningHours < prev.runningHours) {
        hasDecreasing = true;
        issues.add(
          '⚠️ قراءة غير منطقية: تناقص العداد من ${prev.runningHours.toInt()} س إلى ${curr.runningHours.toInt()} س بين الزيارتين (${prev.date}) و (${curr.date}).',
        );
      }
    }

    return {
      'isValid': issues.isEmpty,
      'hasDuplicates': hasDuplicates,
      'hasDecreasing': hasDecreasing,
      'issues': issues,
    };
  }

  // --- 5. مقارنة الزيارة السابقة بالزيارة الحالية والتحقق من العداد ---

  /// مقارنة آخر زيارة بآخر تغيير فعلي للزيت والفلاتر وبكافة التواريخ اللاحقة
  static Map<String, dynamic> compareLastVisits(
    List<MaintenanceRecord> records,
  ) {
    if (records.isEmpty) {
      return {
        'hasComparison': false,
        'currentHours': 0.0,
        'previousHours': 0.0,
        'hoursDiff': 0.0,
        'hasDiscrepancy': false,
        'message': 'لا توجد زيارات مسجلة',
        'lastOilHours': 0.0,
        'lastOilDate': '-',
        'hoursSinceOil': 0.0,
        'visitsSinceOil': 0,
        'lastFilterHours': 0.0,
        'lastFilterDate': '-',
        'hoursSinceFilter': 0.0,
        'visitsSinceFilter': 0,
      };
    }

    final double current = records.last.runningHours;
    final double previous = records.length > 1
        ? records[records.length - 2].runningHours
        : current;
    final double diff = current - previous;
    final bool hasDiscrepancy = records.length > 1 && current < previous;

    // تتبع آخر تغيير زيت فعلي صراحة
    MaintenanceRecord? lastOilRecord;
    int lastOilIndex = -1;
    for (int i = records.length - 1; i >= 0; i--) {
      final r = records[i];
      final oil = r.engineOil.trim();
      final bool hasOil =
          r.isOilChanged ||
          oil == '✓' ||
          oil.contains('نعم') ||
          (oil.contains('L') && !oil.contains('-')) ||
          oil.contains('لتر');
      if (hasOil) {
        lastOilRecord = r;
        lastOilIndex = i;
        break;
      }
    }

    // تتبع آخر تغيير فلاتر فعلي صراحة
    MaintenanceRecord? lastFilterRecord;
    int lastFilterIndex = -1;
    for (int i = records.length - 1; i >= 0; i--) {
      final r = records[i];
      final bool hasFilter =
          r.isFilterChanged || (r.oilFilter && r.fuelFilter && r.airFilter);
      if (hasFilter) {
        lastFilterRecord = r;
        lastFilterIndex = i;
        break;
      }
    }

    final double lastOilHours =
        lastOilRecord?.runningHours ?? records.first.runningHours;
    final String lastOilDate = lastOilRecord?.date ?? records.first.date;
    final double hoursSinceOil = (current - lastOilHours).clamp(0.0, 999999.0);
    final int visitsSinceOil = lastOilIndex >= 0
        ? (records.length - 1 - lastOilIndex)
        : (records.length - 1);

    final double lastFilterHours =
        lastFilterRecord?.runningHours ?? records.first.runningHours;
    final String lastFilterDate = lastFilterRecord?.date ?? records.first.date;
    final double hoursSinceFilter = (current - lastFilterHours).clamp(
      0.0,
      999999.0,
    );
    final int visitsSinceFilter = lastFilterIndex >= 0
        ? (records.length - 1 - lastFilterIndex)
        : (records.length - 1);

    final String message;
    if (hasDiscrepancy) {
      message =
          '⚠️ تنبيه: قراءة العداد الحالية (${current.toInt()} س) أقل من الزيارة السابقة (${previous.toInt()} س)! تحقق من الإدخال أو احتمال استبدال العداد.';
    } else if (records.length == 1) {
      message =
          'هذه هي الزيارة الوحيدة المسجلة حتى الآن (${current.toInt()} ساعة).';
    } else {
      final buffer = StringBuffer();
      buffer.write(
        'عمل المولد ${diff.toInt()} س منذ الزيارة السابقة (${records[records.length - 2].date}). ',
      );
      if (visitsSinceFilter > 0) {
        buffer.write(
          '• الفلاتر: آخر تغيير في $lastFilterDate ($lastFilterHours س)، ومضت $visitsSinceFilter زيارة ($hoursSinceFilter س) دون تغيير!',
        );
      }
      message = buffer.toString();
    }

    return {
      'hasComparison': records.length > 1,
      'currentHours': current,
      'previousHours': previous,
      'hoursDiff': diff,
      'hasDiscrepancy': hasDiscrepancy,
      'message': message,
      'lastOilHours': lastOilHours,
      'lastOilDate': lastOilDate,
      'hoursSinceOil': hoursSinceOil,
      'visitsSinceOil': visitsSinceOil,
      'lastFilterHours': lastFilterHours,
      'lastFilterDate': lastFilterDate,
      'hoursSinceFilter': hoursSinceFilter,
      'visitsSinceFilter': visitsSinceFilter,
    };
  }

  // --- 6. نظام الإشعارات الذكي (منع التكرار وحفظ المقروء) ---

  /// الحصول على معرّفات الإشعارات التي تم تمييزها كمقروءة
  static Future<Set<String>> getReadNotificationIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_readNotificationIdsKey) ?? [];
      return list.toSet();
    } catch (_) {
      return {};
    }
  }

  /// تمييز إشعار كمقروء
  static Future<void> markNotificationAsRead(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.getStringList(_readNotificationIdsKey) ?? [];
      if (!current.contains(id)) {
        current.add(id);
        await prefs.setStringList(_readNotificationIdsKey, current);
      }
    } catch (e) {
      debugPrint('Error marking notification as read: $e');
    }
  }

  /// تمييز جميع الإشعارات كمقروءة
  static Future<void> markAllNotificationsAsRead(List<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.getStringList(_readNotificationIdsKey) ?? [];
      current.addAll(ids);
      await prefs.setStringList(
        _readNotificationIdsKey,
        current.toSet().toList(),
      );
    } catch (e) {
      debugPrint('Error marking all notifications as read: $e');
    }
  }

  /// إنشاء وتوليد قائمة الإشعارات الذكية لموقع أو لكافة المواقع
  static Future<List<MaintenanceNotificationItem>>
  generateNotificationsForSite({
    required String siteName,
    required String equipmentName,
    required List<MaintenanceRecord> records,
    required MaintenanceSettings settings,
    required Set<String> readIds,
  }) async {
    if (records.isEmpty) return [];

    final List<MaintenanceNotificationItem> items = [];
    final oilCalc = calculateOilStatus(records: records, settings: settings);
    final filterCalc = calculateFilterStatus(
      records: records,
      settings: settings,
    );
    final lastVisitDate = records.last.date;

    // إشعار الزيت
    if (oilCalc.alertLevel != MaintenanceAlertLevel.green) {
      final id =
          '${siteName}_oil_${oilCalc.alertLevel.name}_${oilCalc.lastChangedHours.toInt()}';
      items.add(
        MaintenanceNotificationItem(
          id: id,
          siteName: siteName,
          equipmentName: equipmentName,
          maintenanceType: 'زيت المحرك',
          alertLevel: oilCalc.alertLevel,
          currentHours: oilCalc.currentHours,
          lastChangeHours: oilCalc.lastChangedHours,
          remainingOrOverdueHours: oilCalc.isOverdue
              ? oilCalc.overdueHours
              : oilCalc.remainingHoursToMax,
          requiredWindow:
              '${oilCalc.nextWindowStart.toInt()} - ${oilCalc.nextWindowEnd.toInt()} ساعة',
          lastVisitDate: lastVisitDate,
          requiredAction: oilCalc.requiredAction,
          isRead: readIds.contains(id),
        ),
      );
    }

    // إشعار الفلاتر
    if (filterCalc.alertLevel != MaintenanceAlertLevel.green) {
      final id =
          '${siteName}_filter_${filterCalc.alertLevel.name}_${filterCalc.lastChangedHours.toInt()}';
      items.add(
        MaintenanceNotificationItem(
          id: id,
          siteName: siteName,
          equipmentName: equipmentName,
          maintenanceType: 'فلتر المولد',
          alertLevel: filterCalc.alertLevel,
          currentHours: filterCalc.currentHours,
          lastChangeHours: filterCalc.lastChangedHours,
          remainingOrOverdueHours: filterCalc.isOverdue
              ? filterCalc.overdueHours
              : filterCalc.remainingHoursToMax,
          requiredWindow:
              '${filterCalc.nextWindowStart.toInt()} - ${filterCalc.nextWindowEnd.toInt()} ساعة',
          lastVisitDate: lastVisitDate,
          requiredAction: filterCalc.requiredAction,
          isRead: readIds.contains(id),
        ),
      );
    }

    // إشعار سير الكاتينة
    final individualFilters = calculateAllIndividualFilters(
      records: records,
      settings: settings,
    );
    final katinaCalc = individualFilters.firstWhere(
      (f) => f.filterName.contains('الكاتينة'),
      orElse: () => individualFilters.last,
    );
    if (katinaCalc.alertLevel != MaintenanceAlertLevel.green) {
      final id =
          '${siteName}_katina_${katinaCalc.alertLevel.name}_${katinaCalc.lastChangedHours.toInt()}';
      items.add(
        MaintenanceNotificationItem(
          id: id,
          siteName: siteName,
          equipmentName: equipmentName,
          maintenanceType: 'سير الكاتينة',
          alertLevel: katinaCalc.alertLevel,
          currentHours: katinaCalc.currentHours,
          lastChangeHours: katinaCalc.lastChangedHours,
          remainingOrOverdueHours: katinaCalc.isOverdue
              ? katinaCalc.overdueHours
              : katinaCalc.remainingHours,
          requiredWindow:
              '${katinaCalc.nextWindowStart.toInt()} - ${katinaCalc.nextWindowEnd.toInt()} ساعة',
          lastVisitDate: lastVisitDate,
          requiredAction: katinaCalc.isOverdue
              ? 'حرج: تجاوز موعد استبدال سير الكاتينة بمقدار ${katinaCalc.overdueHours.toInt()} ساعة! استبدل السير فوراً لتفادي توقف المولد.'
              : 'اقترب موعد استبدال سير الكاتينة (متبقي ${katinaCalc.remainingHours.toInt()} ساعة). جهّز السير المطلوب للموقع.',
          isRead: readIds.contains(id),
        ),
      );
    }

    return items;
  }

  // --- 7. توليد تقرير الصيانة الشامل وتصديره ---

  /// تصدير سجل الموقع إلى صيغة نصية منسقة أو CSV للمشاركة
  static String exportSiteReportText({
    required EquipmentSite site,
    required List<MaintenanceRecord> records,
    required MaintenanceSettings settings,
  }) {
    final oilCalc = calculateOilStatus(records: records, settings: settings);
    final filterCalc = calculateFilterStatus(
      records: records,
      settings: settings,
    );
    final visitComp = compareLastVisits(records);

    final buffer = StringBuffer();
    buffer.writeln('===========================================');
    buffer.writeln('📋 تقرير متابعة الصيانة الدورية الذكية للمولدات');
    buffer.writeln('===========================================');
    buffer.writeln('الموقع: ${site.name}');
    buffer.writeln('المعدة: ${site.equipmentName}');
    buffer.writeln('كود الموقع: ${site.id}');
    buffer.writeln('المنطقة: ${site.area}');
    buffer.writeln('-------------------------------------------');
    buffer.writeln('📊 ملخص ساعات التشغيل والصيانة الحالية:');
    buffer.writeln(
      '• ساعات التشغيل الحالية: ${oilCalc.currentHours.toInt()} ساعة',
    );
    buffer.writeln(
      '• تاريخ آخر زيارة: ${records.isNotEmpty ? records.last.date : '-'}',
    );
    buffer.writeln(
      '• فرق الساعات عن الزيارة السابقة: ${visitComp['hoursDiff']?.toInt() ?? 0} ساعة',
    );
    buffer.writeln('');
    buffer.writeln('🛢️ زيت المحرك:');
    buffer.writeln(
      '  - آخر تغيير عند: ${oilCalc.lastChangedHours.toInt()} ساعة',
    );
    buffer.writeln(
      '  - الساعات المستهلكة: ${oilCalc.hoursElapsedSinceChange.toInt()} ساعة',
    );
    buffer.writeln(
      '  - النطاق المطلوب: ${oilCalc.nextWindowStart.toInt()} - ${oilCalc.nextWindowEnd.toInt()} ساعة',
    );
    buffer.writeln('  - الحالة: ${oilCalc.alertLevel.title}');
    buffer.writeln('  - الإجراء المطلوب: ${oilCalc.requiredAction}');
    buffer.writeln('');
    buffer.writeln('⚙️ فلتر المولد:');
    buffer.writeln(
      '  - آخر تغيير عند: ${filterCalc.lastChangedHours.toInt()} ساعة',
    );
    buffer.writeln(
      '  - الساعات المستهلكة: ${filterCalc.hoursElapsedSinceChange.toInt()} ساعة',
    );
    buffer.writeln(
      '  - النطاق المطلوب: ${filterCalc.nextWindowStart.toInt()} - ${filterCalc.nextWindowEnd.toInt()} ساعة',
    );
    buffer.writeln('  - الحالة: ${filterCalc.alertLevel.title}');
    buffer.writeln('  - الإجراء المطلوب: ${filterCalc.requiredAction}');
    buffer.writeln('-------------------------------------------');
    buffer.writeln('📝 سجل الزيارات (${records.length} زيارة):');
    buffer.writeln(
      'التاريخ | الساعات | الزيت | الفلاتر | البطارية | الوقود | CP | الفني',
    );
    for (final r in records.reversed) {
      buffer.writeln(
        '${r.date} | ${r.runningHours.toInt()} س | ${r.isOilChanged ? "تم التغيير" : r.engineOil} | ${r.isFilterChanged ? "تم التغيير" : (r.oilFilter ? "فلتر زيت" : "-")} | ${r.batteryVoltage}V | ${r.fuelQuantity} | ${r.cpMeterReading} | ${r.technicianName}',
      );
    }
    buffer.writeln('===========================================');
    buffer.writeln('تم التصدير بواسطة النظام الذكي لمتابعة الصيانة');
    return buffer.toString();
  }

  /// إنشاء محتوى ملف CSV متوافق مع Excel
  static String generateCsvReport({
    required EquipmentSite site,
    required List<MaintenanceRecord> records,
    required MaintenanceSettings settings,
  }) {
    final buffer = StringBuffer();
    // رأس الملف CSV بترميز UTF-8
    buffer.writeln(
      'التاريخ,ساعات التشغيل,تغيير الزيت,تغيير الفلاتر,فلتر الزيت,فلتر الوقود,فلتر الهواء,سير الكاتينة,ماء اللديتر,فولتية البطارية,كمية الوقود,عداد CP,اسم الفني,الملاحظات',
    );
    for (final r in records) {
      buffer.writeln(
        '"${r.date}","${r.runningHours}","${r.isOilChanged ? "نعم" : "لا"}","${r.isFilterChanged ? "نعم" : "لا"}","${r.oilFilter ? "✓" : "-"}","${r.fuelFilter ? "✓" : "-"}","${r.airFilter ? "✓" : "-"}","${r.timingBelt ? "✓" : "-"}","${r.radiatorCoolant}","${r.batteryVoltage}","${r.fuelQuantity}","${r.cpMeterReading}","${r.technicianName}","${r.problemAndSpares.replaceAll('"', '""')}"',
      );
    }
    return buffer.toString();
  }
}
