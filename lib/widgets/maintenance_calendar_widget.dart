import 'package:flutter/material.dart';
import '../models/smart_maintenance_models.dart';
import '../services/smart_maintenance_service.dart';
import '../services/theme_service.dart';

/// تقويم الصيانة الذكي لغيار الزيت والفلاتر
/// يعرض التواريخ التاريخية لعمليات الصيانة والمواعيد المتوقعة القادمة لغيار الزيت والفلاتر
class MaintenanceCalendarWidget extends StatefulWidget {
  final List<MaintenanceRecord> records;
  final MaintenanceSettings settings;
  final String siteName;
  final Function(MaintenanceRecord record)? onRecordTap;

  const MaintenanceCalendarWidget({
    super.key,
    required this.records,
    required this.settings,
    required this.siteName,
    this.onRecordTap,
  });

  @override
  State<MaintenanceCalendarWidget> createState() =>
      _MaintenanceCalendarWidgetState();
}

class _MaintenanceCalendarWidgetState extends State<MaintenanceCalendarWidget> {
  late DateTime _focusedMonth;
  DateTime? _selectedDate;

  final List<String> _weekDays = [
    'السبت',
    'الأحد',
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
  ];

  final List<String> _monthNames = [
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

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
  }

  /// تجميع السجلات حسب اليوم التاريخي
  Map<String, List<MaintenanceRecord>> _groupRecordsByDate() {
    final Map<String, List<MaintenanceRecord>> map = {};
    for (final r in widget.records) {
      final dt = SmartMaintenanceService.parseDate(r.date);
      final key =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      map.putIfAbsent(key, () => []).add(r);
    }
    return map;
  }

  /// حساب متوسط ساعات التشغيل اليومية وتقدير موعد الزيت والفلاتر القادم
  Map<String, dynamic> _calculateEstimations() {
    final oilCalc = SmartMaintenanceService.calculateOilStatus(
      records: widget.records,
      settings: widget.settings,
    );
    final filterCalc = SmartMaintenanceService.calculateFilterStatus(
      records: widget.records,
      settings: widget.settings,
    );

    double dailyRate =
        12.0; // معدل افتراضي 12 ساعة يومياً في حال عدم توفر قراءات متعددة
    if (widget.records.length >= 2) {
      final first = widget.records.first;
      final last = widget.records.last;
      final dtFirst = SmartMaintenanceService.parseDate(first.date);
      final dtLast = SmartMaintenanceService.parseDate(last.date);
      final diffDays = dtLast.difference(dtFirst).inDays;
      final diffHours = last.runningHours - first.runningHours;
      if (diffDays > 0 && diffHours > 0) {
        dailyRate = (diffHours / diffDays).clamp(1.0, 24.0);
      }
    }

    final daysToOil = (oilCalc.remainingHoursToMax / dailyRate).round().clamp(
      -365,
      365,
    );
    final daysToFilter = (filterCalc.remainingHoursToMax / dailyRate)
        .round()
        .clamp(-365, 365);

    final now = DateTime.now();
    final estimatedOilDate = now.add(Duration(days: daysToOil));
    final estimatedFilterDate = now.add(Duration(days: daysToFilter));

    return {
      'oilCalc': oilCalc,
      'filterCalc': filterCalc,
      'dailyRate': dailyRate,
      'estimatedOilDate': estimatedOilDate,
      'daysToOil': daysToOil,
      'estimatedFilterDate': estimatedFilterDate,
      'daysToFilter': daysToFilter,
    };
  }

  void _previousMonth() {
    setState(() {
      _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month - 1, 1);
    });
  }

  void _nextMonth() {
    setState(() {
      _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 1);
    });
  }

  void _goToToday() {
    final now = DateTime.now();
    setState(() {
      _focusedMonth = DateTime(now.year, now.month, 1);
      _selectedDate = DateTime(now.year, now.month, now.day);
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupedRecords = _groupRecordsByDate();
    final estimations = _calculateEstimations();
    final ComponentMaintenanceCalculation oilCalc = estimations['oilCalc'];
    final ComponentMaintenanceCalculation filterCalc =
        estimations['filterCalc'];
    final DateTime estimatedOilDate = estimations['estimatedOilDate'];
    final DateTime estimatedFilterDate = estimations['estimatedFilterDate'];
    final int daysToOil = estimations['daysToOil'];
    final int daysToFilter = estimations['daysToFilter'];

    return Container(
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. العنوان والهيدر
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.appPrimaryColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.calendar_month_rounded,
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
                      'تقويم صيانة الزيت والفلاتر',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    Text(
                      'المواعيد التاريخية والمواعيد المتوقعة القادمة لموقع: ${widget.siteName}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _goToToday,
                icon: const Icon(Icons.today_rounded, size: 16),
                label: const Text('اليوم', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: context.appPrimaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. بطاقات المواعيد القادمة المقدرة
          _buildUpcomingDuesBar(
            oilCalc: oilCalc,
            filterCalc: filterCalc,
            estimatedOilDate: estimatedOilDate,
            estimatedFilterDate: estimatedFilterDate,
            daysToOil: daysToOil,
            daysToFilter: daysToFilter,
          ),
          const SizedBox(height: 16),

          // 3. شريط التنقل بين الشهور
          _buildMonthNavigator(),
          const SizedBox(height: 12),

          // 4. دليل الألوان (Legend)
          _buildLegend(),
          const SizedBox(height: 12),

          // 5. شبكة أيام التقويم
          _buildCalendarGrid(
            groupedRecords: groupedRecords,
            estimatedOilDate: estimatedOilDate,
            estimatedFilterDate: estimatedFilterDate,
          ),

          // 6. تفاصيل اليوم المحدد (عند النقر)
          if (_selectedDate != null) ...[
            const SizedBox(height: 16),
            _buildSelectedDateDetails(groupedRecords),
          ],
        ],
      ),
    );
  }

  /// كروت التنبيه بالمواعيد القادمة المقدرة
  Widget _buildUpcomingDuesBar({
    required ComponentMaintenanceCalculation oilCalc,
    required ComponentMaintenanceCalculation filterCalc,
    required DateTime estimatedOilDate,
    required DateTime estimatedFilterDate,
    required int daysToOil,
    required int daysToFilter,
  }) {
    return Row(
      children: [
        // كرت الزيت
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: oilCalc.alertLevel.lightBackgroundColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: oilCalc.alertLevel.color.withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.oil_barrel_rounded,
                      color: oilCalc.alertLevel.color,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'موعد غيار الزيت',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  daysToOil <= 0
                      ? 'مستحق الآن!'
                      : '${SmartMaintenanceService.formatMediumDateArabic(estimatedOilDate)} (${daysToOil > 0 ? "بعد $daysToOil يوم" : "مستحق"})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: oilCalc.alertLevel.color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'المتبقي: ${oilCalc.remainingHoursToMax.toInt()} ساعة',
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade700),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),

        // كرت الفلاتر
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: filterCalc.alertLevel.lightBackgroundColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: filterCalc.alertLevel.color.withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.filter_alt_rounded,
                      color: filterCalc.alertLevel.color,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'موعد غيار الفلاتر',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  daysToFilter <= 0
                      ? 'مستحق الآن!'
                      : '${SmartMaintenanceService.formatMediumDateArabic(estimatedFilterDate)} (${daysToFilter > 0 ? "بعد $daysToFilter يوم" : "مستحق"})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: filterCalc.alertLevel.color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'المتبقي: ${filterCalc.remainingHoursToMax.toInt()} ساعة',
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade700),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// شريط التنقل بين الأشهر
  Widget _buildMonthNavigator() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.chipBgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
            tooltip: 'الشهر السابق',
            onPressed: _previousMonth,
          ),
          Text(
            '${_monthNames[_focusedMonth.month - 1]} ${_focusedMonth.year}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_rounded, size: 16),
            tooltip: 'الشهر التالي',
            onPressed: _nextMonth,
          ),
        ],
      ),
    );
  }

  /// دليل الألوان
  Widget _buildLegend() {
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        _buildLegendItem(
          'تغيير زيت',
          const Color(0xFF2563EB),
          Icons.oil_barrel_rounded,
        ),
        _buildLegendItem(
          'تغيير فلاتر',
          const Color(0xFFF97316),
          Icons.filter_alt_rounded,
        ),
        _buildLegendItem(
          'فحص دوري',
          const Color(0xFF10B981),
          Icons.check_circle_rounded,
        ),
        _buildLegendItem(
          'موعد متوقع',
          const Color(0xFFEAB308),
          Icons.alarm_rounded,
        ),
      ],
    );
  }

  Widget _buildLegendItem(String title, Color color, IconData icon) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 4),
        Text(
          title,
          style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
        ),
      ],
    );
  }

  /// شبكة التقويم
  Widget _buildCalendarGrid({
    required Map<String, List<MaintenanceRecord>> groupedRecords,
    required DateTime estimatedOilDate,
    required DateTime estimatedFilterDate,
  }) {
    final daysInMonth = DateTime(
      _focusedMonth.year,
      _focusedMonth.month + 1,
      0,
    ).day;
    // السبت = 6 في نظام دارت (الاثنين = 1، الأحد = 7)
    final firstDayWeekday = _focusedMonth.weekday; // 1 = Monday, 7 = Sunday
    // نريد أن يبدأ الأسبوع بالسبت (Saturday index = 0)
    final startingOffset = (firstDayWeekday + 1) % 7;

    final today = DateTime.now();

    return Column(
      children: [
        // صف أسماء أيام الأسبوع
        Row(
          children: _weekDays
              .map(
                (d) => Expanded(
                  child: Center(
                    child: Text(
                      d,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),

        // خلايا الأيام
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 0.95,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemCount: startingOffset + daysInMonth,
          itemBuilder: (context, index) {
            if (index < startingOffset) {
              return const SizedBox.shrink(); // أيام فارغة قبل بداية الشهر
            }

            final dayNumber = index - startingOffset + 1;
            final currentDay = DateTime(
              _focusedMonth.year,
              _focusedMonth.month,
              dayNumber,
            );
            final key =
                '${currentDay.year}-${currentDay.month.toString().padLeft(2, '0')}-${currentDay.day.toString().padLeft(2, '0')}';
            final dayRecords = groupedRecords[key] ?? [];

            final isToday =
                currentDay.year == today.year &&
                currentDay.month == today.month &&
                currentDay.day == today.day;

            final isSelected =
                _selectedDate != null &&
                _selectedDate!.year == currentDay.year &&
                _selectedDate!.month == currentDay.month &&
                _selectedDate!.day == currentDay.day;

            // هل هذا اليوم هو موعد غيار الزيت أو الفلاتر المقدر؟
            final isPredictedOil =
                currentDay.year == estimatedOilDate.year &&
                currentDay.month == estimatedOilDate.month &&
                currentDay.day == estimatedOilDate.day;

            final isPredictedFilter =
                currentDay.year == estimatedFilterDate.year &&
                currentDay.month == estimatedFilterDate.month &&
                currentDay.day == estimatedFilterDate.day;

            final hasOil = dayRecords.any((r) => r.isOilChanged);
            final hasFilter = dayRecords.any((r) => r.isFilterChanged);
            final hasVisit = dayRecords.isNotEmpty && !hasOil && !hasFilter;

            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                setState(() => _selectedDate = currentDay);
                if (dayRecords.isNotEmpty && widget.onRecordTap != null) {
                  widget.onRecordTap!(dayRecords.first);
                }
              },
              child: Container(
                decoration: BoxDecoration(
                  color: isSelected
                      ? context.appPrimaryColor.withValues(alpha: 0.15)
                      : (isToday
                            ? context.appPrimaryColor.withValues(alpha: 0.1)
                            : context.inputFillColor),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected
                        ? context.appPrimaryColor
                        : (isToday
                              ? context.appPrimaryColor
                              : (isPredictedOil || isPredictedFilter
                                    ? const Color(0xFFEAB308)
                                    : Colors.grey.shade200)),
                    width:
                        (isSelected ||
                            isToday ||
                            isPredictedOil ||
                            isPredictedFilter)
                        ? 1.5
                        : 1,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$dayNumber',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: (isToday || isSelected)
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: isSelected
                            ? context.appPrimaryColor
                            : (isToday
                                  ? context.appPrimaryColor
                                  : context.textPrimaryColor),
                      ),
                    ),
                    const SizedBox(height: 2),
                    // شارات العمليات المنفذة في هذا اليوم
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (hasOil)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: const BoxDecoration(
                              color: Color(0xFF2563EB),
                              shape: BoxShape.circle,
                            ),
                          ),
                        if (hasFilter)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF97316),
                              shape: BoxShape.circle,
                            ),
                          ),
                        if (hasVisit)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                          ),
                        if (isPredictedOil || isPredictedFilter)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: const BoxDecoration(
                              color: Color(0xFFEAB308),
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  /// تفاصيل اليوم المحدد
  Widget _buildSelectedDateDetails(
    Map<String, List<MaintenanceRecord>> groupedRecords,
  ) {
    if (_selectedDate == null) return const SizedBox.shrink();
    final key =
        '${_selectedDate!.year}-${_selectedDate!.month.toString().padLeft(2, '0')}-${_selectedDate!.day.toString().padLeft(2, '0')}';
    final dayRecords = groupedRecords[key] ?? [];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.chipBgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: context.appPrimaryColor,
              ),
              const SizedBox(width: 8),
              Text(
                'تفاصيل يوم: ${SmartMaintenanceService.formatFullDateArabic(_selectedDate!)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: context.textPrimaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (dayRecords.isEmpty)
            Text(
              'لا توجد زيارة صيانة مسجلة في هذا اليوم.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            )
          else
            ...dayRecords.map((r) => _buildRecordDetailRow(r)),
        ],
      ),
    );
  }

  Widget _buildRecordDetailRow(MaintenanceRecord r) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'عداد التشغيل: ${r.runningHours.toInt()} ساعة',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              Text(
                'الفني: ${r.technicianName}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (r.isOilChanged)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF3B82F6)),
                  ),
                  child: const Text(
                    '🛢️ تم تغيير الزيت',
                    style: TextStyle(
                      fontSize: 10,
                      color: Color(0xFF1D4ED8),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              if (r.isFilterChanged)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFF97316)),
                  ),
                  child: const Text(
                    '⚙️ تم تغيير الفلاتر',
                    style: TextStyle(
                      fontSize: 10,
                      color: Color(0xFFC2410C),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              if (r.problemAndSpares.isNotEmpty && r.problemAndSpares != '-')
                Text(
                  'الملاحظات: ${r.problemAndSpares}',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
