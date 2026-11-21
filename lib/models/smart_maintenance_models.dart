import 'package:flutter/material.dart';

/// حالات الصيانة وفق متطلبات النظام الذكي
enum MaintenanceAlertLevel {
  green, // أخضر: الصيانة ليست قريبة (لا يزال موعد الصيانة بعيداً)
  yellow, // أصفر: اقترب موعد تغيير الزيت أو الفلتر
  orange, // برتقالي: دخلت ساعات التشغيل نطاق الصيانة المحدد
  red, // أحمر: وصل العداد إلى موعد الصيانة المحدد أو تجاوزه
  blue, // أزرق: تم تنفيذ الصيانة وتسجيلها بنجاح مؤخراً
  grey, // رمادي: لا توجد بيانات كافية لتحديد موعد الصيانة بدقة
}

extension MaintenanceAlertLevelExtension on MaintenanceAlertLevel {
  String get title {
    switch (this) {
      case MaintenanceAlertLevel.green:
        return 'طبيعي - الموعد بعيد';
      case MaintenanceAlertLevel.yellow:
        return 'تنبيه: اقتراب الموعد';
      case MaintenanceAlertLevel.orange:
        return 'تحذير: حل موعد الصيانة';
      case MaintenanceAlertLevel.red:
        return 'حرج: الصيانة مستحقة أو متأخرة!';
      case MaintenanceAlertLevel.blue:
        return 'تمت الصيانة بنجاح';
      case MaintenanceAlertLevel.grey:
        return 'رمادي: لا توجد بيانات كافية';
    }
  }

  Color get color {
    switch (this) {
      case MaintenanceAlertLevel.green:
        return const Color(0xFF10B981);
      case MaintenanceAlertLevel.yellow:
        return const Color(0xFFF59E0B);
      case MaintenanceAlertLevel.orange:
        return const Color(0xFFF97316);
      case MaintenanceAlertLevel.red:
        return const Color(0xFFEF4444);
      case MaintenanceAlertLevel.blue:
        return const Color(0xFF3B82F6);
      case MaintenanceAlertLevel.grey:
        return const Color(0xFF94A3B8);
    }
  }

  Color get lightBackgroundColor {
    switch (this) {
      case MaintenanceAlertLevel.green:
        return const Color(0xFFECFDF5);
      case MaintenanceAlertLevel.yellow:
        return const Color(0xFFFFFBEB);
      case MaintenanceAlertLevel.orange:
        return const Color(0xFFFFF7ED);
      case MaintenanceAlertLevel.red:
        return const Color(0xFFFEF2F2);
      case MaintenanceAlertLevel.blue:
        return const Color(0xFFEFF6FF);
      case MaintenanceAlertLevel.grey:
        return const Color(0xFFF8FAFC);
    }
  }

  IconData get icon {
    switch (this) {
      case MaintenanceAlertLevel.green:
        return Icons.check_circle_rounded;
      case MaintenanceAlertLevel.yellow:
        return Icons.warning_amber_rounded;
      case MaintenanceAlertLevel.orange:
        return Icons.alarm_on_rounded;
      case MaintenanceAlertLevel.red:
        return Icons.error_rounded;
      case MaintenanceAlertLevel.blue:
        return Icons.verified_rounded;
      case MaintenanceAlertLevel.grey:
        return Icons.help_outline_rounded;
    }
  }
}

/// إعدادات دورات ونطاقات الصيانة القابلة للتخصيص
class MaintenanceSettings {
  double oilCycleMin; // بداية نطاق تغيير الزيت: افتراضياً 350 ساعة
  double oilCycleMax; // نهاية نطاق تغيير الزيت: افتراضياً 400 ساعة
  double filterCycleMin; // بداية نطاق تغيير الفلاتر: افتراضياً 700 ساعة
  double filterCycleMax; // نهاية نطاق تغيير الفلاتر: افتراضياً 750 ساعة
  double timingBeltCycleMin; // بداية نطاق تغيير سير الكاتينة: افتراضياً 1700 ساعة
  double timingBeltCycleMax; // نهاية نطاق تغيير سير الكاتينة: افتراضياً 1750 ساعة
  double warningBufferHours; // النطاق التنبيهي قبل موعد الصيانة: افتراضياً 50 ساعة

  MaintenanceSettings({
    this.oilCycleMin = 350.0,
    this.oilCycleMax = 400.0,
    this.filterCycleMin = 700.0,
    this.filterCycleMax = 750.0,
    this.timingBeltCycleMin = 1700.0,
    this.timingBeltCycleMax = 1750.0,
    this.warningBufferHours = 50.0,
  });

  Map<String, dynamic> toJson() => {
        'oilCycleMin': oilCycleMin,
        'oilCycleMax': oilCycleMax,
        'filterCycleMin': filterCycleMin,
        'filterCycleMax': filterCycleMax,
        'timingBeltCycleMin': timingBeltCycleMin,
        'timingBeltCycleMax': timingBeltCycleMax,
        'warningBufferHours': warningBufferHours,
      };

  factory MaintenanceSettings.fromJson(Map<String, dynamic> json) =>
      MaintenanceSettings(
        oilCycleMin: (json['oilCycleMin'] as num?)?.toDouble() ?? 350.0,
        oilCycleMax: (json['oilCycleMax'] as num?)?.toDouble() ?? 400.0,
        filterCycleMin: (json['filterCycleMin'] as num?)?.toDouble() ?? 700.0,
        filterCycleMax: (json['filterCycleMax'] as num?)?.toDouble() ?? 750.0,
        timingBeltCycleMin:
            (json['timingBeltCycleMin'] as num?)?.toDouble() ?? 1700.0,
        timingBeltCycleMax:
            (json['timingBeltCycleMax'] as num?)?.toDouble() ?? 1750.0,
        warningBufferHours:
            (json['warningBufferHours'] as num?)?.toDouble() ?? 50.0,
      );
}

/// نموذج الموقع والمعدة
class EquipmentSite {
  final String id; // رقم تعريف الموقع/المعدة
  final String name; // اسم الموقع (مثل: NTH-Dongola-02)
  final String equipmentName; // اسم أو موديل المولد/المعدة (مثل: FG Wilson 60kVA)
  final String area; // المنطقة

  EquipmentSite({
    required this.id,
    required this.name,
    required this.equipmentName,
    this.area = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'equipmentName': equipmentName,
        'area': area,
      };

  factory EquipmentSite.fromJson(Map<String, dynamic> json) => EquipmentSite(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        equipmentName: json['equipmentName']?.toString() ?? 'مولد كهربائي',
        area: json['area']?.toString() ?? '',
      );
}

/// سجل زيارة الصيانة الفردي
class MaintenanceRecord {
  String id;
  String date; // تاريخ الزيارة (مثال: 11.10.2026)
  double runningHours; // ساعات تشغيل المولد وقت الزيارة
  bool isOilChanged; // هل تم تغيير الزيت في هذه الزيارة؟
  bool isFilterChanged; // هل تم تغيير الفلاتر في هذه الزيارة؟
  bool oilFilter; // فلتر الزيت
  bool fuelFilter; // فلتر الوقود
  bool airFilter; // فلتر الهواء
  bool timingBelt; // سير الكاتينة
  String engineOil; // زيت المحرك "L"
  String radiatorCoolant; // ماء الرديتر "L" (✓ أو - أو كمية)
  String batteryVoltage; // فولتية البطارية
  String fuelQuantity; // كمية الوقود
  String cpMeterReading; // حالة/قراءة عداد الشبكة CP (شغال، قاطع، لا يوجد)
  String technicianName; // اسم الفني المسؤول
  String problemAndSpares; // ملاحظات الفني والقطع المستبدلة

  MaintenanceRecord({
    required this.id,
    required this.date,
    required this.runningHours,
    this.isOilChanged = false,
    this.isFilterChanged = false,
    this.oilFilter = false,
    this.fuelFilter = false,
    this.airFilter = false,
    this.timingBelt = false,
    this.engineOil = '-',
    this.radiatorCoolant = '-',
    this.batteryVoltage = '-',
    this.fuelQuantity = '-',
    this.cpMeterReading = '-',
    this.technicianName = '-',
    this.problemAndSpares = '-',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'runningHours': runningHours,
        'isOilChanged': isOilChanged,
        'isFilterChanged': isFilterChanged,
        'oilFilter': oilFilter,
        'fuelFilter': fuelFilter,
        'airFilter': airFilter,
        'timingBelt': timingBelt,
        'engineOil': engineOil,
        'radiatorCoolant': radiatorCoolant,
        'batteryVoltage': batteryVoltage,
        'fuelQuantity': fuelQuantity,
        'cpMeterReading': cpMeterReading,
        'technicianName': technicianName,
        'problemAndSpares': problemAndSpares,
      };

  factory MaintenanceRecord.fromJson(Map<String, dynamic> json) =>
      MaintenanceRecord(
        id: json['id']?.toString() ?? UniqueKey().toString(),
        date: json['date']?.toString() ?? '',
        runningHours: (json['runningHours'] as num?)?.toDouble() ?? 0.0,
        isOilChanged: json['isOilChanged'] == true ||
            (json['engineOil']?.toString().contains('✓') == true),
        isFilterChanged: json['isFilterChanged'] == true,
        oilFilter: json['oilFilter'] == true,
        fuelFilter: json['fuelFilter'] == true,
        airFilter: json['airFilter'] == true,
        timingBelt: json['timingBelt'] == true,
        engineOil: json['engineOil']?.toString() ?? '-',
        radiatorCoolant: json['radiatorCoolant']?.toString() ?? '-',
        batteryVoltage: json['batteryVoltage']?.toString() ?? '-',
        fuelQuantity: json['fuelQuantity']?.toString() ?? '-',
        cpMeterReading: json['cpMeterReading']?.toString() ?? '-',
        technicianName: json['technicianName']?.toString() ?? '-',
        problemAndSpares: json['problemAndSpares']?.toString() ?? '-',
      );
}

/// نتيجة الحساب الذكي لعنصر الصيانة (زيت أو فلاتر)
class ComponentMaintenanceCalculation {
  final String title; // "زيت المحرك" أو "الفلاتر"
  final double currentHours; // ساعات التشغيل الحالية
  final double lastChangedHours; // ساعات التشغيل عند آخر تغيير مسجل
  final double hoursElapsedSinceChange; // عدد الساعات المنقضية منذ آخر تغيير
  final double cycleMin; // بداية النطاق
  final double cycleMax; // نهاية النطاق
  final double nextWindowStart; // قراءة العداد لبداية الموعد القادم
  final double nextWindowEnd; // قراءة العداد لنهاية الموعد القادم
  final double remainingHoursToMax; // الساعات المتبقية حتى الحد الأعلى
  final double overdueHours; // ساعات التجاوز (إن وجدت)
  final MaintenanceAlertLevel alertLevel; // مستوى التنبيه
  final String requiredAction; // الإجراء المطلوب من الفني

  ComponentMaintenanceCalculation({
    required this.title,
    required this.currentHours,
    required this.lastChangedHours,
    required this.hoursElapsedSinceChange,
    required this.cycleMin,
    required this.cycleMax,
    required this.nextWindowStart,
    required this.nextWindowEnd,
    required this.remainingHoursToMax,
    required this.overdueHours,
    required this.alertLevel,
    required this.requiredAction,
  });

  bool get isOverdue => overdueHours > 0;
  bool get isInWindow =>
      hoursElapsedSinceChange >= cycleMin && hoursElapsedSinceChange <= cycleMax;
}

/// حساب الصيانة المستقل لكل فلتر على حدة
class IndividualFilterCalculation {
  final String filterName; // فلتر الزيت، فلتر الوقود، فلتر الهواء، سير الكاتينة
  final double currentHours;
  final double lastChangedHours;
  final String lastChangedDate;
  final double hoursElapsed;
  final double cycleMin;
  final double cycleMax;
  final double nextWindowStart;
  final double nextWindowEnd;
  final double remainingHours;
  final double overdueHours;
  final MaintenanceAlertLevel alertLevel;
  final bool wasChangedInLastVisit;

  IndividualFilterCalculation({
    required this.filterName,
    required this.currentHours,
    required this.lastChangedHours,
    required this.lastChangedDate,
    required this.hoursElapsed,
    required this.cycleMin,
    required this.cycleMax,
    required this.nextWindowStart,
    required this.nextWindowEnd,
    required this.remainingHours,
    required this.overdueHours,
    required this.alertLevel,
    this.wasChangedInLastVisit = false,
  });

  bool get isOverdue => overdueHours > 0;
}

/// إشعار صيانة للموقع
class MaintenanceNotificationItem {
  final String id;
  final String siteName;
  final String equipmentName;
  final String maintenanceType; // زيت أو فلاتر
  final MaintenanceAlertLevel alertLevel;
  final double currentHours;
  final double lastChangeHours;
  final double remainingOrOverdueHours;
  final String requiredWindow;
  final String lastVisitDate;
  final String requiredAction;
  bool isRead;

  MaintenanceNotificationItem({
    required this.id,
    required this.siteName,
    required this.equipmentName,
    required this.maintenanceType,
    required this.alertLevel,
    required this.currentHours,
    required this.lastChangeHours,
    required this.remainingOrOverdueHours,
    required this.requiredWindow,
    required this.lastVisitDate,
    required this.requiredAction,
    this.isRead = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'siteName': siteName,
        'equipmentName': equipmentName,
        'maintenanceType': maintenanceType,
        'alertLevel': alertLevel.index,
        'currentHours': currentHours,
        'lastChangeHours': lastChangeHours,
        'remainingOrOverdueHours': remainingOrOverdueHours,
        'requiredWindow': requiredWindow,
        'lastVisitDate': lastVisitDate,
        'requiredAction': requiredAction,
        'isRead': isRead,
      };

  factory MaintenanceNotificationItem.fromJson(Map<String, dynamic> json) =>
      MaintenanceNotificationItem(
        id: json['id']?.toString() ?? UniqueKey().toString(),
        siteName: json['siteName']?.toString() ?? '',
        equipmentName: json['equipmentName']?.toString() ?? '',
        maintenanceType: json['maintenanceType']?.toString() ?? '',
        alertLevel: MaintenanceAlertLevel.values[
            (json['alertLevel'] as int?)?.clamp(0, 4) ?? 0],
        currentHours: (json['currentHours'] as num?)?.toDouble() ?? 0.0,
        lastChangeHours: (json['lastChangeHours'] as num?)?.toDouble() ?? 0.0,
        remainingOrOverdueHours:
            (json['remainingOrOverdueHours'] as num?)?.toDouble() ?? 0.0,
        requiredWindow: json['requiredWindow']?.toString() ?? '',
        lastVisitDate: json['lastVisitDate']?.toString() ?? '',
        requiredAction: json['requiredAction']?.toString() ?? '',
        isRead: json['isRead'] == true,
      );
}

/// معلومات وتصنيف الفلتر التلقائي السريع للموقع
/// يشمل: غيار الزيت، فلتر الزيت، فلتر الجاز/الوقود، فلتر الهواء، وسير الكاتينة
class SiteQuickMaintenanceInfo {
  final bool needsOil;
  final bool needsOilFilter;
  final bool needsFuelFilter;
  final bool needsAirFilter;
  final bool needsTimingBelt;
  final bool isOverdue;
  final bool isApproaching;
  final List<String> dueItemsNames;

  SiteQuickMaintenanceInfo({
    this.needsOil = false,
    this.needsOilFilter = false,
    this.needsFuelFilter = false,
    this.needsAirFilter = false,
    this.needsTimingBelt = false,
    this.isOverdue = false,
    this.isApproaching = false,
    this.dueItemsNames = const [],
  });

  bool get needsAnyMaintenance =>
      needsOil ||
      needsOilFilter ||
      needsFuelFilter ||
      needsAirFilter ||
      needsTimingBelt ||
      isOverdue;

  bool get isSafe => !needsAnyMaintenance && !isApproaching;
}

