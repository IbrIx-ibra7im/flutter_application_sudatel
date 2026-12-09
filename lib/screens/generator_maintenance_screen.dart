import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../models/smart_maintenance_models.dart';
import '../services/smart_maintenance_service.dart';
import '../services/supabase_sync_service.dart';
import '../services/cache_service.dart';
import '../services/theme_service.dart';

/// شاشة المتابعة الذكية لصيانة المولدات والمعدات حسب ساعات التشغيل
/// تدعم إدارة المواقع، الحساب التلقائي لدورات الزيت وفلتر فلاتر، الإشعارات اللونية الخمسة،
/// مقارنة الزيارات، والتحقق من العداد، وتصدير التقارير.
class GeneratorMaintenanceScreen extends StatefulWidget {
  final String? initialSite;

  const GeneratorMaintenanceScreen({super.key, this.initialSite});

  @override
  State<GeneratorMaintenanceScreen> createState() =>
      _GeneratorMaintenanceScreenState();
}

class _GeneratorMaintenanceScreenState
    extends State<GeneratorMaintenanceScreen> {
  // البيانات الأساسية
  List<EquipmentSite> _allSites = [];
  String? _selectedSiteName;
  List<MaintenanceRecord> _records = [];
  MaintenanceSettings _settings = MaintenanceSettings();
  List<MaintenanceNotificationItem> _notifications = [];
  Set<String> _readNotificationIds = {};
  int _approachingSitesCount = 0;
  int _needsOilSitesCount = 0;
  int _needsOilFilterSitesCount = 0;
  int _needsFuelFilterSitesCount = 0;
  int _needsAirFilterSitesCount = 0;
  int _needsTimingBeltSitesCount = 0;
  int _overdueSitesCount = 0;
  int _safeSitesCount = 0;
  final Map<String, SiteQuickMaintenanceInfo> _siteStatusMap = {};

  // حالات الواجهة والتحكم
  bool _isLoading = true;
  bool _isTableView = true;
  String _searchQuery = '';
  String _selectedStatusFilter =
      'all'; // all, oil, oil_filter, fuel_filter, air_filter, timing_belt, overdue, safe
  final Set<String> _selectedRecordIds = {};
  bool _sortDateAscending = true;

  @override
  void initState() {
    super.initState();
    _initSystem();
  }

  // --- تهيئة النظام وتحميل البيانات ---
  Future<void> _initSystem() async {
    setState(() => _isLoading = true);
    try {
      // 1. تحميل إعدادات دورات الصيانة
      _settings = await SmartMaintenanceService.loadSettings();

      // 2. تحميل معرّفات الإشعارات المقروءة
      _readNotificationIds =
          await SmartMaintenanceService.getReadNotificationIds();

      // محاولة تحديث الورش من السيرفر إذا لم تكن في الكاش
      try {
        if (!CacheService.hasCache()) {
          final online = await SupabaseSyncService.fetchWorkshops();
          if (online.isNotEmpty) {
            await CacheService.cacheWorkshops(online);
          }
        }
      } catch (_) {}

      // 3. تحميل قائمة كافة المواقع والمولدات في النظام
      _allSites = await SmartMaintenanceService.loadSites();

      if (widget.initialSite != null &&
          _allSites.any((s) => s.name == widget.initialSite)) {
        _selectedSiteName = widget.initialSite;
      } else if (_allSites.isNotEmpty) {
        _selectedSiteName = _allSites.first.name;
      }

      // 4. تحميل سجلات الموقع المحدد
      if (_selectedSiteName != null) {
        _records = await SmartMaintenanceService.loadRecordsForSite(
          _selectedSiteName!,
        );
      }

      // 5. توليد وتحديث الإشعارات لجميع المواقع
      await _refreshAllNotifications();
    } catch (e) {
      debugPrint('Error initializing smart maintenance system: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // --- تحديث ومزامنة كافة المواقع من السيرفر ---
  Future<void> _syncAllSitesFromServer() async {
    setState(() => _isLoading = true);
    try {
      final online = await SupabaseSyncService.fetchWorkshops();
      if (online.isNotEmpty) {
        await CacheService.cacheWorkshops(online);
      }
    } catch (e) {
      debugPrint('Sync online error: $e');
    }

    _allSites = await SmartMaintenanceService.loadSites();
    if (_selectedSiteName != null &&
        !_allSites.any((s) => s.name == _selectedSiteName) &&
        _allSites.isNotEmpty) {
      _selectedSiteName = _allSites.first.name;
      _records = await SmartMaintenanceService.loadRecordsForSite(
        _selectedSiteName!,
      );
    }
    await _refreshAllNotifications();
    setState(() => _isLoading = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ تمت مزامنة وتحديث كافة المواقع (${_allSites.length} موقع) بنجاح',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    }
  }

  // --- تحميل سجلات موقع محدد ---
  Future<void> _switchSite(String siteName) async {
    setState(() {
      _selectedSiteName = siteName;
      _selectedRecordIds.clear();
      _isLoading = true;
    });

    try {
      _records = await SmartMaintenanceService.loadRecordsForSite(siteName);
      await _refreshAllNotifications();
    } catch (e) {
      debugPrint('Error switching site: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // --- حفظ سجلات الموقع المحدد ---
  Future<void> _saveCurrentRecords() async {
    if (_selectedSiteName == null) return;
    SmartMaintenanceService.sortRecordsByDate(
      _records,
      ascending: _sortDateAscending,
    );
    await SmartMaintenanceService.saveRecordsForSite(
      _selectedSiteName!,
      _records,
    );
    await _refreshAllNotifications();
  }

  // --- توليد الإشعارات وحساب الفلاتر التلقائية لكافة المواقع ---
  Future<void> _refreshAllNotifications() async {
    final List<MaintenanceNotificationItem> allNotifs = [];
    _readNotificationIds =
        await SmartMaintenanceService.getReadNotificationIds();

    int approaching = 0;
    int needsOil = 0;
    int needsOilFilter = 0;
    int needsFuelFilter = 0;
    int needsAirFilter = 0;
    int needsTimingBelt = 0;
    int overdue = 0;
    int safe = 0;

    _siteStatusMap.clear();

    for (final site in _allSites) {
      final siteRecords = site.name == _selectedSiteName
          ? _records
          : await SmartMaintenanceService.loadRecordsForSite(site.name);

      if (siteRecords.isNotEmpty) {
        final oilCalc = SmartMaintenanceService.calculateOilStatus(
          records: siteRecords,
          settings: _settings,
        );
        final filterCalc = SmartMaintenanceService.calculateFilterStatus(
          records: siteRecords,
          settings: _settings,
        );
        final individualFilters =
            SmartMaintenanceService.calculateAllIndividualFilters(
              records: siteRecords,
              settings: _settings,
            );

        // فحص كل عنصر صيانة بدقة وتحديد استحقاقه
        IndividualFilterCalculation? findFilter(String key) {
          try {
            return individualFilters.firstWhere(
              (f) => f.filterName.toLowerCase().contains(key.toLowerCase()),
            );
          } catch (_) {
            return null;
          }
        }

        final oilFilterItem = findFilter('الزيت');
        final fuelFilterItem = findFilter('الوقود') ?? findFilter('الجاز');
        final airFilterItem = findFilter('الهواء');
        final timingBeltItem = findFilter('الكاتينة');

        final bool isOilDue =
            oilCalc.alertLevel == MaintenanceAlertLevel.orange ||
            oilCalc.alertLevel == MaintenanceAlertLevel.red ||
            oilCalc.isInWindow ||
            oilCalc.isOverdue;

        final bool isOilFilterDue =
            oilFilterItem != null &&
            (oilFilterItem.alertLevel == MaintenanceAlertLevel.orange ||
                oilFilterItem.alertLevel == MaintenanceAlertLevel.red ||
                oilFilterItem.isOverdue ||
                oilFilterItem.hoursElapsed >= _settings.oilCycleMin);

        final bool isFuelFilterDue =
            fuelFilterItem != null &&
            (fuelFilterItem.alertLevel == MaintenanceAlertLevel.orange ||
                fuelFilterItem.alertLevel == MaintenanceAlertLevel.red ||
                fuelFilterItem.isOverdue ||
                fuelFilterItem.hoursElapsed >= _settings.filterCycleMin);

        final bool isAirFilterDue =
            airFilterItem != null &&
            (airFilterItem.alertLevel == MaintenanceAlertLevel.orange ||
                airFilterItem.alertLevel == MaintenanceAlertLevel.red ||
                airFilterItem.isOverdue ||
                airFilterItem.hoursElapsed >= _settings.filterCycleMin);

        final bool isTimingBeltDue =
            timingBeltItem != null &&
            (timingBeltItem.alertLevel == MaintenanceAlertLevel.orange ||
                timingBeltItem.alertLevel == MaintenanceAlertLevel.red ||
                timingBeltItem.isOverdue ||
                timingBeltItem.hoursElapsed >= _settings.timingBeltCycleMin);

        final bool isSiteOverdue =
            oilCalc.isOverdue ||
            filterCalc.isOverdue ||
            (oilFilterItem?.isOverdue ?? false) ||
            (fuelFilterItem?.isOverdue ?? false) ||
            (airFilterItem?.isOverdue ?? false) ||
            (timingBeltItem?.isOverdue ?? false);

        final bool isSiteApproaching =
            (oilCalc.alertLevel == MaintenanceAlertLevel.yellow ||
                filterCalc.alertLevel == MaintenanceAlertLevel.yellow ||
                (oilFilterItem?.alertLevel == MaintenanceAlertLevel.yellow) ||
                (fuelFilterItem?.alertLevel == MaintenanceAlertLevel.yellow) ||
                (airFilterItem?.alertLevel == MaintenanceAlertLevel.yellow) ||
                (timingBeltItem?.alertLevel == MaintenanceAlertLevel.yellow)) &&
            !isSiteOverdue &&
            !isOilDue &&
            !isOilFilterDue &&
            !isFuelFilterDue &&
            !isAirFilterDue &&
            !isTimingBeltDue;

        final List<String> dueItems = [];
        if (isOilDue) dueItems.add('غيار زيت');
        if (isOilFilterDue) dueItems.add('فلتر زيت');
        if (isFuelFilterDue) dueItems.add('فلتر جاز');
        if (isAirFilterDue) dueItems.add('فلتر هواء');
        if (isTimingBeltDue) dueItems.add('سير كاتينة');

        final info = SiteQuickMaintenanceInfo(
          needsOil: isOilDue,
          needsOilFilter: isOilFilterDue,
          needsFuelFilter: isFuelFilterDue,
          needsAirFilter: isAirFilterDue,
          needsTimingBelt: isTimingBeltDue,
          isOverdue: isSiteOverdue,
          isApproaching: isSiteApproaching,
          dueItemsNames: dueItems,
        );

        _siteStatusMap[site.name] = info;

        if (isSiteOverdue) overdue++;
        if (isOilDue) needsOil++;
        if (isOilFilterDue) needsOilFilter++;
        if (isFuelFilterDue) needsFuelFilter++;
        if (isAirFilterDue) needsAirFilter++;
        if (isTimingBeltDue) needsTimingBelt++;
        if (isSiteApproaching) approaching++;
        if (info.isSafe) safe++;

        final siteNotifs =
            await SmartMaintenanceService.generateNotificationsForSite(
              siteName: site.name,
              equipmentName: site.equipmentName,
              records: siteRecords,
              settings: _settings,
              readIds: _readNotificationIds,
            );
        allNotifs.addAll(siteNotifs);
      } else {
        _siteStatusMap[site.name] = SiteQuickMaintenanceInfo();
        safe++;
      }
    }

    if (mounted) {
      setState(() {
        _notifications = allNotifs;
        _approachingSitesCount = approaching;
        _needsOilSitesCount = needsOil;
        _needsOilFilterSitesCount = needsOilFilter;
        _needsFuelFilterSitesCount = needsFuelFilter;
        _needsAirFilterSitesCount = needsAirFilter;
        _needsTimingBeltSitesCount = needsTimingBelt;
        _overdueSitesCount = overdue;
        _safeSitesCount = safe;
      });
    }
  }

  // الحصول على كائن الموقع الحالي
  EquipmentSite get _currentSite {
    return _allSites.firstWhere(
      (s) => s.name == _selectedSiteName,
      orElse: () => EquipmentSite(
        id: 'DEF',
        name: _selectedSiteName ?? 'الموقع الحالي',
        equipmentName: 'مولد كهربائي',
        area: 'المقر الرئيسي',
      ),
    );
  }

  // الحسابات الذكية الحالية
  ComponentMaintenanceCalculation get _oilCalc =>
      SmartMaintenanceService.calculateOilStatus(
        records: _records,
        settings: _settings,
      );

  ComponentMaintenanceCalculation get _filterCalc =>
      SmartMaintenanceService.calculateFilterStatus(
        records: _records,
        settings: _settings,
      );

  Map<String, dynamic> get _visitComparison =>
      SmartMaintenanceService.compareLastVisits(_records);

  List<IndividualFilterCalculation> get _individualFiltersCalc =>
      SmartMaintenanceService.calculateAllIndividualFilters(
        records: _records,
        settings: _settings,
      );

  Map<String, dynamic> get _historyValidation =>
      SmartMaintenanceService.validateVisitsHistory(_records);

  int get _unreadNotificationsCount =>
      _notifications.where((n) => !n.isRead).length;

  // المواقع المصفاة تلقائياً وفق نوع الصيانة المستحقة
  List<EquipmentSite> get _filteredSites {
    return _allSites.where((s) {
      final matchesSearch =
          _searchQuery.isEmpty ||
          s.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          s.equipmentName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          s.id.toLowerCase().contains(_searchQuery.toLowerCase());
      if (!matchesSearch) return false;

      if (_selectedStatusFilter == 'all') return true;
      final info = _siteStatusMap[s.name];
      if (info == null) return _selectedStatusFilter == 'safe';

      switch (_selectedStatusFilter) {
        case 'oil':
          return info.needsOil;
        case 'oil_filter':
          return info.needsOilFilter;
        case 'fuel_filter':
          return info.needsFuelFilter;
        case 'air_filter':
          return info.needsAirFilter;
        case 'timing_belt':
          return info.needsTimingBelt;
        case 'overdue':
          return info.isOverdue;
        case 'approaching':
          return info.isApproaching;
        case 'safe':
          return info.isSafe;
        default:
          return true;
      }
    }).toList();
  }

  // التبديل التلقائي عند اختيار فلتر معين
  void _onStatusFilterSelected(String key) {
    setState(() {
      _selectedStatusFilter = (_selectedStatusFilter == key) ? 'all' : key;
      final filtered = _filteredSites;
      if (filtered.isNotEmpty &&
          !filtered.any((s) => s.name == _selectedSiteName)) {
        _switchSite(filtered.first.name);
      }
    });
  }

  // --- نافذة إعدادات دورات ونطاقات الصيانة ---
  void _openSettingsDialog() {
    final oilMinCtrl = TextEditingController(
      text: _settings.oilCycleMin.toInt().toString(),
    );
    final oilMaxCtrl = TextEditingController(
      text: _settings.oilCycleMax.toInt().toString(),
    );
    final filterMinCtrl = TextEditingController(
      text: _settings.filterCycleMin.toInt().toString(),
    );
    final filterMaxCtrl = TextEditingController(
      text: _settings.filterCycleMax.toInt().toString(),
    );
    final timingBeltMinCtrl = TextEditingController(
      text: _settings.timingBeltCycleMin.toInt().toString(),
    );
    final timingBeltMaxCtrl = TextEditingController(
      text: _settings.timingBeltCycleMax.toInt().toString(),
    );
    final bufferCtrl = TextEditingController(
      text: _settings.warningBufferHours.toInt().toString(),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(ctx).colorScheme.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          color: context.appPrimaryColor,
                          size: 24,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'إعدادات دورات ونطاقات الصيانة',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: context.textPrimaryColor,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'يمكنك تخصيص ساعات التشغيل المعتمدة لاحتساب تغيير الزيت وفلتر فلاتر، وتحديث التنبيهات آلياً:',
                  style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 16),

                // نطاق الزيت
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.water_drop_rounded,
                            color: Color(0xFF16A34A),
                            size: 18,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'نطاق دورة تغيير الزيت (ساعة)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF16A34A),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: oilMinCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'بداية النطاق (افتراضي: 350)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: oilMaxCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'نهاية النطاق (افتراضي: 400)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // نطاق فلتر فلاتر
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.filter_alt_rounded,
                            color: Color(0xFF2563EB),
                            size: 18,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'نطاق دورة تغيير فلتر فلاتر (ساعة)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: filterMinCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'بداية النطاق (افتراضي: 700)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: filterMaxCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'نهاية النطاق (افتراضي: 750)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // نطاق سير الكاتينة
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.settings_suggest_rounded,
                            color: Color(0xFFEA580C),
                            size: 18,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'نطاق دورة تغيير سير الكاتينة (ساعة)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFEA580C),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: timingBeltMinCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'بداية النطاق (افتراضي: 1700)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: timingBeltMaxCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'نهاية النطاق (افتراضي: 1750)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // هامش التنبيه المبكر
                TextField(
                  controller: bufferCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'هامش التنبيه المبكر بالأصفر (ساعة قبل النطاق)',
                    hintText: '50',
                    prefixIcon: Icon(Icons.alarm_add_rounded),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),

                // شرح ميزة تعديل دورات الصيانة والمقارنة
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.inputFillColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.lightbulb_outline_rounded,
                            color: Color(0xFFD97706),
                            size: 18,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'كيف تعمل ميزة تعديل ساعات الصيانة؟',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: context.textPrimaryColor,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 6),
                      Text(
                        '• تغيير هذه القيم يغير فوراً نطاق الساعات الذي يقارن به النظام لكافة المواقع:\n'
                        '  - الموعد القادم = (قراءة آخر تغيير فعلي) + (النطاق المحدد).\n'
                        '  - مثال: إذا غُيّر الزيت عند 500 س وتم ضبط النطاق على 350-400، فإن الموعد القادم هو (850 إلى 900 س).\n'
                        '  - إذا عدّلت النطاق إلى 450-500 س، سيتغير موعد المقارنة فوراً ليصبح (950 إلى 1000 س).\n'
                        '• يتم تطبيق نفس المبدأ المستقل على كل فلتر (زيت، وقود، هواء، سير كاتينة).',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF475569),
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                Row(
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.restart_alt_rounded),
                      label: const Text('استعادة الافتراضي'),
                      onPressed: () {
                        oilMinCtrl.text = '350';
                        oilMaxCtrl.text = '400';
                        filterMinCtrl.text = '700';
                        filterMaxCtrl.text = '750';
                        timingBeltMinCtrl.text = '1700';
                        timingBeltMaxCtrl.text = '1750';
                        bufferCtrl.text = '50';
                      },
                    ),
                    const Spacer(),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: context.appPrimaryColor,
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('حفظ وتطبيق فوراً'),
                      onPressed: () async {
                        final oMin = double.tryParse(oilMinCtrl.text) ?? 350.0;
                        final oMax = double.tryParse(oilMaxCtrl.text) ?? 400.0;
                        final fMin =
                            double.tryParse(filterMinCtrl.text) ?? 700.0;
                        final fMax =
                            double.tryParse(filterMaxCtrl.text) ?? 750.0;
                        final tbMin =
                            double.tryParse(timingBeltMinCtrl.text) ?? 1700.0;
                        final tbMax =
                            double.tryParse(timingBeltMaxCtrl.text) ?? 1750.0;
                        final buf = double.tryParse(bufferCtrl.text) ?? 50.0;

                        final newSettings = MaintenanceSettings(
                          oilCycleMin: oMin,
                          oilCycleMax: oMax,
                          filterCycleMin: fMin,
                          filterCycleMax: fMax,
                          timingBeltCycleMin: tbMin,
                          timingBeltCycleMax: tbMax,
                          warningBufferHours: buf,
                        );

                        await SmartMaintenanceService.saveSettings(newSettings);
                        setState(() {
                          _settings = newSettings;
                        });
                        await _refreshAllNotifications();
                        Navigator.pop(ctx);

                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              '✅ تم تحديث نطاقات الصيانة وإعادة احتساب المؤشرات بنجاح',
                            ),
                            backgroundColor: Color(0xFF10B981),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- نافذة تسجيل / تعديل زيارة وعملية صيانة ---
  void _openMaintenanceRecordDialog({int? editIndex}) {
    final bool isEditing =
        editIndex != null && editIndex >= 0 && editIndex < _records.length;
    final MaintenanceRecord? existing = isEditing ? _records[editIndex] : null;

    final double previousVisitHours = _records.isNotEmpty
        ? (isEditing
              ? (editIndex > 0 ? _records[editIndex - 1].runningHours : 0.0)
              : _records.last.runningHours)
        : 0.0;

    DateTime selectedDate = isEditing
        ? _parseDate(existing!.date)
        : DateTime.now();
    final dateCtrl = TextEditingController(
      text: isEditing ? existing!.date : _getTodayFormatted(),
    );
    final hoursCtrl = TextEditingController(
      text: isEditing
          ? (existing!.runningHours % 1 == 0
                ? existing.runningHours.toInt().toString()
                : existing.runningHours.toString())
          : '',
    );

    bool isOilChanged = isEditing ? existing!.isOilChanged : false;
    bool isFilterChanged = isEditing ? existing!.isFilterChanged : false;
    bool oilFilter = isEditing ? existing!.oilFilter : false;
    bool fuelFilter = isEditing ? existing!.fuelFilter : false;
    bool airFilter = isEditing ? existing!.airFilter : false;
    bool timingBelt = isEditing ? existing!.timingBelt : false;

    final engineOilCtrl = TextEditingController(
      text: isEditing ? existing!.engineOil : (isOilChanged ? '✓' : '-'),
    );
    final coolantCtrl = TextEditingController(
      text: isEditing ? existing!.radiatorCoolant : '-',
    );
    final batteryCtrl = TextEditingController(
      text: isEditing ? existing!.batteryVoltage : '13.3',
    );
    final fuelCtrl = TextEditingController(
      text: isEditing
          ? (existing!.fuelQuantity == '-' ? '' : existing.fuelQuantity)
          : '',
    );
    final technicianCtrl = TextEditingController(
      text: isEditing
          ? (existing!.technicianName == '-' ? '' : existing.technicianName)
          : 'م. الصيانة',
    );
    final notesCtrl = TextEditingController(
      text: isEditing ? existing!.problemAndSpares : '-',
    );

    // عداد CP
    final String initialCpStatus;
    final String initialCpReading;
    if (isEditing) {
      final cp = existing!.cpMeterReading.trim();
      if (cp.startsWith('قاطع') || cp.startsWith('قاطعة')) {
        initialCpStatus = 'قاطع';
        initialCpReading = '';
      } else if (cp == 'لا يوجد' || cp == 'لايوجد' || cp == '-') {
        initialCpStatus = 'لا يوجد';
        initialCpReading = '';
      } else {
        initialCpStatus = 'شغال';
        initialCpReading = (cp == 'شغال') ? '' : cp;
      }
    } else {
      initialCpStatus = 'قاطع';
      initialCpReading = '';
    }

    String cpStatus = initialCpStatus;
    final cpReadingCtrl = TextEditingController(text: initialCpReading);
    String? liveDiscrepancyWarning;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            void checkLiveDiscrepancy(String val) {
              final parsed = double.tryParse(val.trim());
              setModalState(() {
                if (parsed != null &&
                    previousVisitHours > 0 &&
                    parsed < previousVisitHours) {
                  liveDiscrepancyWarning =
                      '⚠️ قراءة العداد الحالية (${parsed.toInt()} س) أقل من الزيارة السابقة (${previousVisitHours.toInt()} س)! تحقق من الإدخال أو احتمال استبدال العداد.';
                } else {
                  liveDiscrepancyWarning = null;
                }
              });
            }

            Future<void> pickDate() async {
              final picked = await showDatePicker(
                context: modalCtx,
                initialDate: selectedDate,
                firstDate: DateTime(2020),
                lastDate: DateTime(2035),
                helpText: isEditing
                    ? 'تعديل تاريخ زيارة الصيانة'
                    : 'اختر تاريخ زيارة الصيانة',
                cancelText: 'إلغاء',
                confirmText: 'اختيار',
              );
              if (picked != null) {
                setModalState(() {
                  selectedDate = picked;
                  dateCtrl.text =
                      '${picked.day.toString().padLeft(2, '0')}.${picked.month.toString().padLeft(2, '0')}.${picked.year}';
                });
              }
            }

            Widget buildCoolantChip(String value) {
              final isSelected = coolantCtrl.text == value;
              return InkWell(
                onTap: () {
                  setModalState(() {
                    coolantCtrl.text = value;
                  });
                },
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? const Color(0xFF10B981) : Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF059669)
                          : Colors.grey.shade300,
                    ),
                  ),
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: isSelected
                          ? Colors.white
                          : const Color(0xFF334155),
                    ),
                  ),
                ),
              );
            }

            Widget buildCpOptionButton({
              required String label,
              required IconData icon,
              required bool isSelected,
              required Color activeColor,
              required Color activeBorderColor,
              required VoidCallback onTap,
            }) {
              return Expanded(
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: isSelected ? activeColor : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? activeBorderColor
                            : Colors.grey.shade300,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 16,
                          color: isSelected ? Colors.white : activeColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          label,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: isSelected
                                ? Colors.white
                                : context.textPrimaryColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: Container(
                decoration: BoxDecoration(
                  color: context.cardBgColor,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(context).viewInsets.bottom + 24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // الرأس
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isEditing
                                    ? Icons.edit_note_rounded
                                    : Icons.add_circle_outline_rounded,
                                color: context.appPrimaryColor,
                                size: 24,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                isEditing
                                    ? 'تعديل سجل الصيانة للمولد'
                                    : 'تسجيل عملية وزيارة صيانة',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: context.textPrimaryColor,
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(modalCtx),
                          ),
                        ],
                      ),
                      Text(
                        'الموقع: ${_currentSite.name}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const Divider(),
                      const SizedBox(height: 8),

                      // تاريخ الزيارة وقراءة العداد
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: dateCtrl,
                              readOnly: true,
                              onTap: pickDate,
                              decoration: InputDecoration(
                                labelText: 'تاريخ الزيارة',
                                helperText:
                                    SmartMaintenanceService.formatFullDateArabic(
                                      dateCtrl.text,
                                    ),
                                helperStyle: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: context.appPrimaryColor,
                                ),
                                prefixIcon: Icon(
                                  Icons.calendar_month_rounded,
                                  size: 18,
                                  color: context.appPrimaryColor,
                                ),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: hoursCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: checkLiveDiscrepancy,
                              decoration: InputDecoration(
                                labelText: 'ساعات تشغيل المولد',
                                hintText: previousVisitHours > 0
                                    ? 'السابقة: ${previousVisitHours.toInt()} س'
                                    : 'مثال: 8500',
                                prefixIcon: const Icon(
                                  Icons.timer_outlined,
                                  size: 18,
                                ),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),

                      // تحذير تباين العداد المباشر
                      if (liveDiscrepancyWarning != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                color: Color(0xFFDC2626),
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  liveDiscrepancyWarning!,
                                  style: const TextStyle(
                                    color: Color(0xFFDC2626),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),

                      // اسم الفني المسؤول
                      TextField(
                        controller: technicianCtrl,
                        decoration: const InputDecoration(
                          labelText: 'اسم الفني المسؤول عن الزيارة',
                          hintText: 'مثال: م. أحمد عبد الله',
                          prefixIcon: Icon(
                            Icons.engineering_outlined,
                            size: 18,
                          ),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // صندوق تغيير الزيت الذكي
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isOilChanged
                              ? const Color(0xFFECFDF5)
                              : context.inputFillColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isOilChanged
                                ? const Color(0xFF10B981)
                                : Colors.grey.shade300,
                            width: isOilChanged ? 1.5 : 1.0,
                          ),
                        ),
                        child: Column(
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'هل تم تغيير زيت المحرك في هذه الزيارة؟',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                isOilChanged
                                    ? 'نعم، سيتم إعادة حساب دورة الزيت القادمة (${_settings.oilCycleMin.toInt()} - ${_settings.oilCycleMax.toInt()} س) بدءاً من هذا العداد.'
                                    : 'لم يتم تغيير الزيت (تُحسب الساعات تراكمياً من آخر تغيير مسجل).',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isOilChanged
                                      ? const Color(0xFF059669)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                              value: isOilChanged,
                              activeThumbColor: const Color(0xFF10B981),
                              onChanged: (val) {
                                setModalState(() {
                                  isOilChanged = val;
                                  if (val && engineOilCtrl.text == '-') {
                                    engineOilCtrl.text = '✓';
                                  }
                                });
                              },
                            ),
                            if (isOilChanged) ...[
                              const Divider(height: 14),
                              TextField(
                                controller: engineOilCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'كمية أو نوع الزيت',
                                  hintText: '✓ أو 15L أو موبيل دلتا',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // صندوق تغيير فلتر فلاتر الذكي
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isFilterChanged
                              ? const Color(0xFFEFF6FF)
                              : context.inputFillColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isFilterChanged
                                ? const Color(0xFF3B82F6)
                                : Colors.grey.shade300,
                            width: isFilterChanged ? 1.5 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'هل تم تغيير فلتر فلاتر في هذه الزيارة؟',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                isFilterChanged
                                    ? 'نعم، سيتم إعادة حساب دورة فلتر فلاتر القادمة (${_settings.filterCycleMin.toInt()} - ${_settings.filterCycleMax.toInt()} س) بدءاً من هذا العداد.'
                                    : 'لم يتم استبدال فلتر فلاتر في هذه الزيارة.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isFilterChanged
                                      ? const Color(0xFF1D4ED8)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                              value: isFilterChanged,
                              activeThumbColor: const Color(0xFF3B82F6),
                              onChanged: (val) {
                                setModalState(() {
                                  isFilterChanged = val;
                                  if (val) {
                                    oilFilter = true;
                                    fuelFilter = true;
                                  }
                                });
                              },
                            ),
                            const Text(
                              'تفاصيل فلتر فلاتر وقطع الدورة:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF475569),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                FilterChip(
                                  label: const Text('فلتر الزيت'),
                                  selected: oilFilter,
                                  selectedColor: const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.2),
                                  onSelected: (val) =>
                                      setModalState(() => oilFilter = val),
                                ),
                                FilterChip(
                                  label: const Text('فلتر الوقود'),
                                  selected: fuelFilter,
                                  selectedColor: const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.2),
                                  onSelected: (val) =>
                                      setModalState(() => fuelFilter = val),
                                ),
                                FilterChip(
                                  label: const Text('فلتر الهواء'),
                                  selected: airFilter,
                                  selectedColor: const Color(
                                    0xFF3B82F6,
                                  ).withValues(alpha: 0.2),
                                  onSelected: (val) =>
                                      setModalState(() => airFilter = val),
                                ),
                                FilterChip(
                                  label: const Text('سير الكاتينة'),
                                  selected: timingBelt,
                                  selectedColor: const Color(
                                    0xFFF59E0B,
                                  ).withValues(alpha: 0.2),
                                  onSelected: (val) =>
                                      setModalState(() => timingBelt = val),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // ماء اللديتر (الرديتر)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.inputFillColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.ac_unit_outlined,
                                  size: 18,
                                  color: context.appPrimaryColor,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'ماء اللديتر (الرديتر):',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: context.textPrimaryColor,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  coolantCtrl.text.startsWith('✓')
                                      ? 'تمت الإضافة: ${coolantCtrl.text}'
                                      : 'بدون إضافة (-)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: coolantCtrl.text.startsWith('✓')
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () {
                                      setModalState(() {
                                        if (!coolantCtrl.text.startsWith('✓')) {
                                          coolantCtrl.text = '✓';
                                        }
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: coolantCtrl.text.startsWith('✓')
                                            ? const Color(0xFF10B981)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color:
                                              coolantCtrl.text.startsWith('✓')
                                              ? const Color(0xFF059669)
                                              : Colors.grey.shade300,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.check,
                                            size: 16,
                                            color:
                                                coolantCtrl.text.startsWith('✓')
                                                ? Colors.white
                                                : const Color(0xFF10B981),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'صح (✓)',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color:
                                                  coolantCtrl.text.startsWith(
                                                    '✓',
                                                  )
                                                  ? Colors.white
                                                  : context.textPrimaryColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    onTap: () {
                                      setModalState(() {
                                        coolantCtrl.text = '-';
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: coolantCtrl.text == '-'
                                            ? const Color(0xFF64748B)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: coolantCtrl.text == '-'
                                              ? const Color(0xFF475569)
                                              : Colors.grey.shade300,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.remove,
                                            size: 16,
                                            color: coolantCtrl.text == '-'
                                                ? Colors.white
                                                : const Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'بدون (-)',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: coolantCtrl.text == '-'
                                                  ? Colors.white
                                                  : context.textPrimaryColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (coolantCtrl.text.startsWith('✓')) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                children: [
                                  buildCoolantChip('✓'),
                                  buildCoolantChip('✓ 1L'),
                                  buildCoolantChip('✓ 2L'),
                                  buildCoolantChip('✓ 3L'),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // عداد CP (الشبكة العامة)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: cpStatus == 'شغال'
                              ? const Color(0xFFF0FDF4)
                              : (cpStatus == 'قاطع'
                                    ? const Color(0xFFFEF2F2)
                                    : context.inputFillColor),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cpStatus == 'شغال'
                                ? const Color(0xFFBBF7D0)
                                : (cpStatus == 'قاطع'
                                      ? const Color(0xFFFECACA)
                                      : Colors.grey.shade300),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'عداد كهرباء الشبكة (CP):',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                buildCpOptionButton(
                                  label: 'شغال',
                                  icon: Icons.bolt_rounded,
                                  isSelected: cpStatus == 'شغال',
                                  activeColor: const Color(0xFF10B981),
                                  activeBorderColor: const Color(0xFF059669),
                                  onTap: () =>
                                      setModalState(() => cpStatus = 'شغال'),
                                ),
                                const SizedBox(width: 6),
                                buildCpOptionButton(
                                  label: 'قاطع',
                                  icon: Icons.power_off_rounded,
                                  isSelected: cpStatus == 'قاطع',
                                  activeColor: const Color(0xFFEF4444),
                                  activeBorderColor: const Color(0xFFDC2626),
                                  onTap: () =>
                                      setModalState(() => cpStatus = 'قاطع'),
                                ),
                                const SizedBox(width: 6),
                                buildCpOptionButton(
                                  label: 'لا يوجد',
                                  icon: Icons.do_not_disturb_alt_rounded,
                                  isSelected: cpStatus == 'لا يوجد',
                                  activeColor: const Color(0xFF64748B),
                                  activeBorderColor: const Color(0xFF475569),
                                  onTap: () =>
                                      setModalState(() => cpStatus = 'لا يوجد'),
                                ),
                              ],
                            ),
                            if (cpStatus == 'شغال') ...[
                              const SizedBox(height: 8),
                              TextField(
                                controller: cpReadingCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'قراءة عداد الشبكة CP (اختياري)',
                                  hintText: 'مثال: 17138',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // البطارية والوقود
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: batteryCtrl,
                              decoration: const InputDecoration(
                                labelText: 'فولتية البطارية (V)',
                                hintText: '13.3',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: fuelCtrl,
                              decoration: const InputDecoration(
                                labelText: 'كمية الوقود',
                                hintText: '850 L أو 90%',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // الملاحظات
                      TextField(
                        controller: notesCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ملخص المشكلة والقطع المستبدلة',
                          hintText: 'مثال: تغيير سيور وبدء تشغيل سليم أو -',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 20),

                      // زر الحفظ
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isEditing
                              ? context.appPrimaryColor
                              : const Color(0xFF10B981),
                          foregroundColor: isEditing
                              ? Theme.of(context).colorScheme.onPrimary
                              : Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: Icon(
                          isEditing
                              ? Icons.save_rounded
                              : Icons.check_circle_outline,
                        ),
                        label: Text(
                          isEditing
                              ? 'حفظ التعديلات في سجل الصيانة'
                              : 'حفظ وتحديث مؤشرات الصيانة الذكية',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () async {
                          final hours = double.tryParse(hoursCtrl.text.trim());
                          if (hours == null || hours < 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'الرجاء إدخال ساعات تشغيل صحيحة!',
                                ),
                                backgroundColor: Colors.redAccent,
                              ),
                            );
                            return;
                          }

                          final dateText = dateCtrl.text.trim().isEmpty
                              ? _getTodayFormatted()
                              : dateCtrl.text.trim();
                          final engineOilText =
                              engineOilCtrl.text.trim().isEmpty
                              ? (isOilChanged ? '✓' : '-')
                              : engineOilCtrl.text.trim();
                          final coolantText = coolantCtrl.text.trim().isEmpty
                              ? '-'
                              : coolantCtrl.text.trim();
                          final batteryText = batteryCtrl.text.trim().isEmpty
                              ? '-'
                              : batteryCtrl.text.trim();
                          final fuelText = fuelCtrl.text.trim().isEmpty
                              ? '-'
                              : fuelCtrl.text.trim();
                          final techText = technicianCtrl.text.trim().isEmpty
                              ? '-'
                              : technicianCtrl.text.trim();
                          final notesText = notesCtrl.text.trim().isEmpty
                              ? '-'
                              : notesCtrl.text.trim();

                          final String cpText;
                          if (cpStatus == 'شغال') {
                            cpText = cpReadingCtrl.text.trim().isNotEmpty
                                ? cpReadingCtrl.text.trim()
                                : 'شغال';
                          } else if (cpStatus == 'قاطع') {
                            cpText = 'قاطع';
                          } else {
                            cpText = 'لا يوجد';
                          }

                          if (isEditing) {
                            existing!.date = dateText;
                            existing.runningHours = hours;
                            existing.isOilChanged = isOilChanged;
                            existing.isFilterChanged = isFilterChanged;
                            existing.oilFilter = oilFilter;
                            existing.fuelFilter = fuelFilter;
                            existing.airFilter = airFilter;
                            existing.timingBelt = timingBelt;
                            existing.engineOil = engineOilText;
                            existing.radiatorCoolant = coolantText;
                            existing.batteryVoltage = batteryText;
                            existing.fuelQuantity = fuelText;
                            existing.cpMeterReading = cpText;
                            existing.technicianName = techText;
                            existing.problemAndSpares = notesText;

                            SmartMaintenanceService.sortRecordsByDate(
                              _records,
                              ascending: _sortDateAscending,
                            );
                          } else {
                            final newRecord = MaintenanceRecord(
                              id: DateTime.now().millisecondsSinceEpoch
                                  .toString(),
                              date: dateText,
                              runningHours: hours,
                              isOilChanged: isOilChanged,
                              isFilterChanged: isFilterChanged,
                              oilFilter: oilFilter,
                              fuelFilter: fuelFilter,
                              airFilter: airFilter,
                              timingBelt: timingBelt,
                              engineOil: engineOilText,
                              radiatorCoolant: coolantText,
                              batteryVoltage: batteryText,
                              fuelQuantity: fuelText,
                              cpMeterReading: cpText,
                              technicianName: techText,
                              problemAndSpares: notesText,
                            );
                            _records.add(newRecord);
                            SmartMaintenanceService.sortRecordsByDate(
                              _records,
                              ascending: _sortDateAscending,
                            );
                          }

                          await _saveCurrentRecords();
                          Navigator.pop(modalCtx);

                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isEditing
                                    ? '✅ تم تحديث سجل الصيانة وإعادة حساب المؤشرات بنجاح'
                                    : '✅ تم تسجيل عملية الصيانة وإعادة حساب المواعيد القادمة بدقة',
                              ),
                              backgroundColor: const Color(0xFF10B981),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // --- نافذة قائمة الإشعارات الذكية ---
  void _openNotificationsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Container(
              height: MediaQuery.of(context).size.height * 0.8,
              decoration: BoxDecoration(
                color: context.cardBgColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: Column(
                children: [
                  // الشريط العلوي
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.notifications_active_rounded,
                              color: context.appPrimaryColor,
                              size: 24,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'إشعارات وتنبيهات الصيانة الذكية',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: context.textPrimaryColor,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${_notifications.length}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            if (_notifications.any((n) => !n.isRead))
                              TextButton(
                                onPressed: () async {
                                  await SmartMaintenanceService.markAllNotificationsAsRead(
                                    _notifications.map((n) => n.id).toList(),
                                  );
                                  setSheetState(() {
                                    for (final n in _notifications) {
                                      n.isRead = true;
                                    }
                                  });
                                  setState(() {});
                                },
                                child: Text('تمييز الكل كمقروء'),
                              ),
                            IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),

                  // قائمة الإشعارات
                  Expanded(
                    child: _notifications.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 56,
                                  color: Colors.green.shade400,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'جميع المولدات والمواقع في وضع آمن وطبيعي',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF334155),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'لا توجد تنبيهات عاجلة للزيت أو فلتر فلاتر حالياً.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: _notifications.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, i) {
                              final notif = _notifications[i];
                              return _buildNotificationCard(
                                notif: notif,
                                onMarkRead: () async {
                                  await SmartMaintenanceService.markNotificationAsRead(
                                    notif.id,
                                  );
                                  setSheetState(() {
                                    notif.isRead = true;
                                  });
                                  setState(() {});
                                },
                                onSelectSite: () {
                                  Navigator.pop(ctx);
                                  _switchSite(notif.siteName);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // بطاقة الإشعار التفصيلية
  Widget _buildNotificationCard({
    required MaintenanceNotificationItem notif,
    required VoidCallback onMarkRead,
    required VoidCallback onSelectSite,
  }) {
    final alertColor = notif.alertLevel.color;
    final bgLight = notif.alertLevel.lightBackgroundColor;

    return Container(
      decoration: BoxDecoration(
        color: notif.isRead
            ? context.cardBgColor
            : (context.isDarkMode
                  ? alertColor.withValues(alpha: 0.2)
                  : bgLight),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: alertColor.withValues(alpha: notif.isRead ? 0.3 : 0.8),
          width: notif.isRead ? 1.0 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // الرأس: نوع التنبيه والحالة
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: alertColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  notif.alertLevel.icon,
                  size: 16,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      notif.siteName,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    Text(
                      'نوع الصيانة: ${notif.maintenanceType} | الحالة: ${notif.alertLevel.title}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: alertColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (!notif.isRead)
                InkWell(
                  onTap: onMarkRead,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.inputFillColor,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Text(
                      'مقروء',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: context.textSecondaryColor,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Divider(height: 14, color: context.borderColor),

          // تفاصيل الساعات والنطاق
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _buildNotifMiniTag(
                'ساعات التشغيل',
                '${notif.currentHours.toInt()} س',
              ),
              _buildNotifMiniTag(
                'آخر تغيير عند',
                '${notif.lastChangeHours.toInt()} س',
              ),
              _buildNotifMiniTag('نطاق الصيانة', notif.requiredWindow),
              _buildNotifMiniTag(
                'تاريخ آخر زيارة',
                SmartMaintenanceService.formatMediumDateArabic(
                  notif.lastVisitDate,
                ),
              ),
              _buildNotifMiniTag(
                notif.alertLevel == MaintenanceAlertLevel.red
                    ? 'مقدار التجاوز'
                    : 'الساعات المتبقية',
                '${notif.remainingOrOverdueHours.toInt()} س',
                color: notif.alertLevel == MaintenanceAlertLevel.red
                    ? Colors.red
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 10),

          // الإجراء المطلوب من الفني
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: context.isDarkMode
                  ? Colors.black26
                  : Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.assignment_turned_in_outlined,
                  size: 15,
                  color: context.appPrimaryColor,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'الإجراء المطلوب: ${notif.requiredAction}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF334155),
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // زر الانتقال للموقع
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 14),
              label: const Text(
                'عرض الموقع في السجل',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
              onPressed: onSelectSite,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotifMiniTag(String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.borderColor),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color ?? context.textSecondaryColor,
        ),
      ),
    );
  }

  // --- مشاركة وتصدير التقارير ---
  void _exportAndShareReport() {
    final reportText = SmartMaintenanceService.exportSiteReportText(
      site: _currentSite,
      records: _records,
      settings: _settings,
    );

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          decoration: BoxDecoration(
            color: context.cardBgColor,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.output_rounded,
                    color: context.appPrimaryColor,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'خيارات تصدير ومشاركة تقرير الصيانة',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(
                  Icons.share_rounded,
                  color: Color(0xFF10B981),
                ),
                title: const Text('مشاركة تقرير الصيانة الشامل (نص منسق)'),
                subtitle: const Text('إرسال عبر واتساب أو البريد أو التطبيقات'),
                onTap: () {
                  Navigator.pop(ctx);
                  SharePlus.instance.share(
                    ShareParams(
                      text: reportText,
                      subject: 'تقرير صيانة الموقع ${_currentSite.name}',
                    ),
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.table_view_rounded,
                  color: context.appPrimaryColor,
                ),
                title: const Text('تصدير بيانات الزيارات كملف CSV (Excel)'),
                subtitle: const Text('نسخ جدول CSV متوافق مع جداول البيانات'),
                onTap: () {
                  Navigator.pop(ctx);
                  final csv = SmartMaintenanceService.generateCsvReport(
                    site: _currentSite,
                    records: _records,
                    settings: _settings,
                  );
                  Clipboard.setData(ClipboardData(text: csv));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        '📋 تم نسخ بيانات CSV بنجاح! يمكنك لصقها في ملف Excel.',
                      ),
                      backgroundColor: Color(0xFF10B981),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- دوال حذف السجلات ---
  void _deleteRecord(int index) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد حذف السجل'),
          content: Text(
            'هل تريد حذف سجل زيارة بتاريخ ${_records[index].date} (${_records[index].runningHours.toStringAsFixed(0)} ساعة)؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                setState(() {
                  final removed = _records.removeAt(index);
                  _selectedRecordIds.remove(removed.id);
                });
                await _saveCurrentRecords();
              },
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );
  }

  void _deleteSelectedRecords() {
    if (_selectedRecordIds.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.delete_sweep_rounded,
                color: Color(0xFFEF4444),
                size: 26,
              ),
              SizedBox(width: 8),
              Text(
                'حذف الزيارات المحددة',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Text(
            'هل أنت متأكد من حذف (${_selectedRecordIds.length}) زيارة محددة من السجل؟\nلا يمكن التراجع عن هذا الإجراء.',
            style: const TextStyle(fontSize: 14, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                final count = _selectedRecordIds.length;
                setState(() {
                  _records.removeWhere(
                    (r) => _selectedRecordIds.contains(r.id),
                  );
                  _selectedRecordIds.clear();
                });
                await _saveCurrentRecords();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('🗑️ تم حذف $count زيارة محددة بنجاح'),
                      backgroundColor: const Color(0xFFEF4444),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: const Text('تأكيد الحذف'),
            ),
          ],
        ),
      ),
    );
  }

  void _deleteAllRecords() {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.delete_forever_rounded,
                color: Color(0xFFEF4444),
                size: 26,
              ),
              SizedBox(width: 8),
              Text(
                'تفريغ سجل الزيارات',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Text(
            'هل تريد تفريغ وحذف زيارات الموقع الحالي "$_selectedSiteName" (${_records.length} زيارة) بالكامل؟',
            style: const TextStyle(fontSize: 14, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                setState(() {
                  _records.clear();
                  _selectedRecordIds.clear();
                });
                await _saveCurrentRecords();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('🗑️ تم تفريغ سجل زيارات الموقع بنجاح'),
                      backgroundColor: Color(0xFFEF4444),
                    ),
                  );
                }
              },
              child: const Text('نعم، تفريغ السجل'),
            ),
          ],
        ),
      ),
    );
  }

  DateTime _parseDate(String dateStr) {
    try {
      final cleaned = dateStr.replaceAll('/', '.').replaceAll('-', '.').trim();
      final parts = cleaned.split('.');
      if (parts.length == 3) {
        int day = int.parse(parts[0]);
        int month = int.parse(parts[1]);
        int year = int.parse(parts[2]);
        if (year < 100) year += 2000;
        return DateTime(year, month, day);
      }
    } catch (_) {}
    return DateTime.now();
  }

  String _getTodayFormatted() {
    final now = DateTime.now();
    return '${now.day.toString().padLeft(2, '0')}.${now.month.toString().padLeft(2, '0')}.${now.year}';
  }

  // ==============================================================
  // --- بناء الواجهة الرئيسية (BUILD) ---
  // ==============================================================

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        appBar: AppBar(
          title: const Text(
            'نظام الصيانة الذكي للمولدات',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          backgroundColor: context.appPrimaryColor,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          elevation: 0,
          actions: MediaQuery.sizeOf(context).width < 720
              ? [
                  PopupMenuButton<String>(
                    tooltip: 'إجراءات الصيانة',
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (action) {
                      switch (action) {
                        case 'notifications':
                          _openNotificationsSheet();
                          break;
                        case 'settings':
                          _openSettingsDialog();
                          break;
                        case 'share':
                          _exportAndShareReport();
                          break;
                        case 'sync':
                          _syncAllSitesFromServer();
                          break;
                        case 'view':
                          setState(() => _isTableView = !_isTableView);
                          break;
                      }
                    },
                    itemBuilder: (context) => [
                      _maintenanceMenuItem(
                        'notifications',
                        Icons.notifications_outlined,
                        'الإشعارات ($_unreadNotificationsCount)',
                      ),
                      _maintenanceMenuItem(
                        'settings',
                        Icons.tune_rounded,
                        'إعدادات الدورات',
                      ),
                      _maintenanceMenuItem(
                        'share',
                        Icons.share_outlined,
                        'تصدير التقرير',
                      ),
                      _maintenanceMenuItem(
                        'sync',
                        Icons.sync_rounded,
                        'مزامنة المواقع',
                      ),
                      _maintenanceMenuItem(
                        'view',
                        _isTableView
                            ? Icons.grid_view_rounded
                            : Icons.table_chart_rounded,
                        _isTableView ? 'عرض البطاقات' : 'عرض الجدول',
                      ),
                    ],
                  ),
                ]
              : [
                  // زر الإشعارات الذكية مع شارة العدد
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      IconButton(
                        tooltip: 'إشعارات الصيانة الذكية',
                        icon: const Icon(Icons.notifications_outlined),
                        onPressed: _openNotificationsSheet,
                      ),
                      if (_unreadNotificationsCount > 0)
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Color(0xFFEF4444),
                              shape: BoxShape.circle,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 16,
                              minHeight: 16,
                            ),
                            child: Text(
                              '$_unreadNotificationsCount',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  // زر إعدادات الدورات
                  IconButton(
                    tooltip: 'تعديل دورات ونطاقات الصيانة',
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: _openSettingsDialog,
                  ),
                  // زر تصدير التقرير
                  IconButton(
                    tooltip: 'تصدير ومشاركة التقرير',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: _exportAndShareReport,
                  ),
                  // زر مزامنة وتحديث كافة المواقع من السيرفر
                  IconButton(
                    tooltip: 'مزامنة وتحديث كافة المواقع من السيرفر',
                    icon: const Icon(Icons.sync_rounded),
                    onPressed: _syncAllSitesFromServer,
                  ),
                  // زر تبديل العرض بين جدول وبطاقات
                  IconButton(
                    tooltip: _isTableView ? 'عرض البطاقات' : 'عرض الجدول',
                    icon: Icon(
                      _isTableView
                          ? Icons.grid_view_rounded
                          : Icons.table_chart_rounded,
                    ),
                    onPressed: () =>
                        setState(() => _isTableView = !_isTableView),
                  ),
                ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _initSystem,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1250),
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // لوحة متابعة الصيانة العامة لجميع المواقع
                          _buildGeneralOverviewCard(),
                          const SizedBox(height: 12),

                          // 1. شريط البحث واختيار الموقع
                          _buildSiteSelectionAndSearchBar(),
                          const SizedBox(height: 12),

                          // 3. مقارنة الزيارة السابقة بالزيارة الحالية وتنبيه التباين
                          _buildVisitComparisonCard(),
                          const SizedBox(height: 12),

                          // 4. بطاقات المؤشرات الذكية بالألوان الخمسة (زيت وفلتر فلاتر)
                          _buildSmartComponentCards(),
                          const SizedBox(height: 14),

                          // 5. شريط التحكم وزر تسجيل الصيانة
                          _buildActionHeaderBar(),
                          const SizedBox(height: 12),

                          // 6. عرض سجلات الصيانة (جدول أو بطاقات)
                          if (_records.isEmpty)
                            _buildEmptyRecordsView()
                          else if (_isTableView)
                            _buildResponsiveLogTable()
                          else
                            _buildLogCardsView(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  // --- لوحة متابعة الصيانة العامة لجميع المواقع ---
  PopupMenuItem<String> _maintenanceMenuItem(
    String value,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 10),
          Text(label),
        ],
      ),
    );
  }

  Widget _buildGeneralOverviewCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // شريط العنوان مع شارة التنبيهات
          Row(
            children: [
              Icon(
                Icons.grid_view_rounded,
                size: 20,
                color: context.textPrimaryColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'لوحة متابعة الصيانة العامة لجميع المواقع',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: context.textPrimaryColor,
                  ),
                ),
              ),
              InkWell(
                onTap: _openNotificationsSheet,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFC7D2FE)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_rounded,
                        size: 14,
                        color: context.appPrimaryColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$_unreadNotificationsCount تنبيه',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: context.appPrimaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // بطاقات المؤشرات الخمسة الإجمالية
          LayoutBuilder(
            builder: (context, constraints) {
              Widget buildItem({
                required String title,
                required int count,
                required IconData icon,
                required Color bgColor,
                required Color borderColor,
                required Color textColor,
                required Color iconColor,
                required bool isSelected,
                required VoidCallback onTap,
              }) {
                return InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(14),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: borderColor,
                        width: isSelected ? 1.8 : 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 20, color: iconColor),
                        const SizedBox(height: 5),
                        Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final items = [
                buildItem(
                  title: 'إجمالي\nالمواقع',
                  count: _allSites.length,
                  icon: Icons.domain_rounded,
                  bgColor: const Color(0xFFF0F9FF),
                  borderColor: _selectedStatusFilter == 'all'
                      ? context.appPrimaryColor
                      : const Color(0xFFBAE6FD),
                  textColor: context.appPrimaryColor,
                  iconColor: context.appPrimaryColor,
                  isSelected: _selectedStatusFilter == 'all',
                  onTap: () => _onStatusFilterSelected('all'),
                ),
                buildItem(
                  title: 'غيار\nالزيت',
                  count: _needsOilSitesCount,
                  icon: Icons.water_drop_rounded,
                  bgColor: const Color(0xFFFFF7ED),
                  borderColor: _selectedStatusFilter == 'oil'
                      ? const Color(0xFFF97316)
                      : const Color(0xFFFED7AA),
                  textColor: const Color(0xFFEA580C),
                  iconColor: const Color(0xFFF97316),
                  isSelected: _selectedStatusFilter == 'oil',
                  onTap: () => _onStatusFilterSelected('oil'),
                ),
                buildItem(
                  title: 'فلتر\nالزيت',
                  count: _needsOilFilterSitesCount,
                  icon: Icons.filter_vintage_rounded,
                  bgColor: const Color(0xFFFEF3C7),
                  borderColor: _selectedStatusFilter == 'oil_filter'
                      ? const Color(0xFFD97706)
                      : const Color(0xFFFDE68A),
                  textColor: const Color(0xFFB45309),
                  iconColor: const Color(0xFFD97706),
                  isSelected: _selectedStatusFilter == 'oil_filter',
                  onTap: () => _onStatusFilterSelected('oil_filter'),
                ),
                buildItem(
                  title: 'فلتر\nالجاز',
                  count: _needsFuelFilterSitesCount,
                  icon: Icons.local_gas_station_rounded,
                  bgColor: const Color(0xFFF0FDF4),
                  borderColor: _selectedStatusFilter == 'fuel_filter'
                      ? const Color(0xFF16A34A)
                      : const Color(0xFFBBF7D0),
                  textColor: const Color(0xFF15803D),
                  iconColor: const Color(0xFF16A34A),
                  isSelected: _selectedStatusFilter == 'fuel_filter',
                  onTap: () => _onStatusFilterSelected('fuel_filter'),
                ),
                buildItem(
                  title: 'فلتر\nالهواء',
                  count: _needsAirFilterSitesCount,
                  icon: Icons.air_rounded,
                  bgColor: const Color(0xFFEFF6FF),
                  borderColor: _selectedStatusFilter == 'air_filter'
                      ? const Color(0xFF2563EB)
                      : const Color(0xFFBFDBFE),
                  textColor: const Color(0xFF1D4ED8),
                  iconColor: const Color(0xFF2563EB),
                  isSelected: _selectedStatusFilter == 'air_filter',
                  onTap: () => _onStatusFilterSelected('air_filter'),
                ),
                buildItem(
                  title: 'سير\nالكاتينة',
                  count: _needsTimingBeltSitesCount,
                  icon: Icons.sync_alt_rounded,
                  bgColor: const Color(0xFFFAF5FF),
                  borderColor: _selectedStatusFilter == 'timing_belt'
                      ? const Color(0xFF8B5CF6)
                      : const Color(0xFFE9D5FF),
                  textColor: const Color(0xFF7C3AED),
                  iconColor: const Color(0xFF8B5CF6),
                  isSelected: _selectedStatusFilter == 'timing_belt',
                  onTap: () => _onStatusFilterSelected('timing_belt'),
                ),
                buildItem(
                  title: 'متأخرة\nحرجة!',
                  count: _overdueSitesCount,
                  icon: Icons.error_rounded,
                  bgColor: const Color(0xFFFEF2F2),
                  borderColor: _selectedStatusFilter == 'overdue'
                      ? const Color(0xFFEF4444)
                      : const Color(0xFFFECACA),
                  textColor: const Color(0xFFDC2626),
                  iconColor: const Color(0xFFEF4444),
                  isSelected: _selectedStatusFilter == 'overdue',
                  onTap: () => _onStatusFilterSelected('overdue'),
                ),
              ];

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: [
                    for (int i = 0; i < items.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      SizedBox(width: 76, child: items[i]),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // --- 1. شريط البحث واختيار الموقع مع الفلاتر التلقائية الذكية ---
  Widget _buildSiteSelectionAndSearchBar() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.appPrimaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.location_on_rounded,
                  color: context.appPrimaryColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _currentSite.name,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _currentSite.equipmentName,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.textSecondaryColor,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (_selectedStatusFilter != 'all')
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: const Color(0xFFEF4444),
                  ),
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 16),
                  label: const Text(
                    'إلغاء الفلتر',
                    style: TextStyle(fontSize: 11),
                  ),
                  onPressed: () => _onStatusFilterSelected('all'),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // شريط البحث المباشر
          TextField(
            onChanged: (val) => setState(() => _searchQuery = val),
            decoration: InputDecoration(
              hintText: 'بحث باسم الموقع أو المعدة...',
              hintStyle: const TextStyle(fontSize: 12),
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () => setState(() => _searchQuery = ''),
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),

          // شرائح الفلترة التلقائية لعناصر الصيانة (زيت، فلاتر، سير كاتينة)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildStatusFilterChip(
                  label: 'الكل',
                  key: 'all',
                  count: _allSites.length,
                  icon: Icons.all_inclusive_rounded,
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'غيار زيت',
                  key: 'oil',
                  count: _needsOilSitesCount,
                  icon: Icons.water_drop_rounded,
                  color: const Color(0xFFEA580C),
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'فلتر الزيت',
                  key: 'oil_filter',
                  count: _needsOilFilterSitesCount,
                  icon: Icons.filter_vintage_rounded,
                  color: const Color(0xFFD97706),
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'فلتر الجاز (الوقود)',
                  key: 'fuel_filter',
                  count: _needsFuelFilterSitesCount,
                  icon: Icons.local_gas_station_rounded,
                  color: const Color(0xFF16A34A),
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'فلتر الهواء',
                  key: 'air_filter',
                  count: _needsAirFilterSitesCount,
                  icon: Icons.air_rounded,
                  color: const Color(0xFF2563EB),
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'سير الكاتينة',
                  key: 'timing_belt',
                  count: _needsTimingBeltSitesCount,
                  icon: Icons.sync_alt_rounded,
                  color: const Color(0xFF7C3AED),
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'اقترب موعدها',
                  key: 'approaching',
                  count: _approachingSitesCount,
                  icon: Icons.access_time_rounded,
                  color: const Color(0xFFF59E0B),
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'متأخرة حرجة!',
                  key: 'overdue',
                  count: _overdueSitesCount,
                  icon: Icons.error_rounded,
                  color: const Color(0xFFDC2626),
                ),
                const SizedBox(width: 6),
                _buildStatusFilterChip(
                  label: 'آمنة وسليمة',
                  key: 'safe',
                  count: _safeSitesCount,
                  icon: Icons.check_circle_rounded,
                  color: const Color(0xFF059669),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // رسالة توضيحية عند تفعيل فلتر مخصص
          if (_selectedStatusFilter != 'all') ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: context.inputFillColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.borderColor),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.filter_list_rounded,
                    size: 16,
                    color: context.appPrimaryColor,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _filteredSites.isEmpty
                          ? 'لا توجد مواقع مسجلة تحتاج إلى هذا النوع من الصيانة حالياً (جميعها سليمة).'
                          : 'تمت تصفية (${_filteredSites.length}) موقع بحاجة إلى الصيانة المحددة.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _filteredSites.isEmpty
                            ? const Color(0xFF10B981)
                            : context.textPrimaryColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // قائمة اختيار الموقع المصفاة مع أوسمة القطع المستحقة لكل موقع
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: context.inputFillColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _filteredSites.any((s) => s.name == _selectedSiteName)
                    ? _selectedSiteName
                    : (_filteredSites.isNotEmpty
                          ? _filteredSites.first.name
                          : (_allSites.any((s) => s.name == _selectedSiteName)
                                ? _selectedSiteName
                                : (_allSites.isNotEmpty
                                      ? _allSites.first.name
                                      : null))),
                isExpanded: true,
                hint: const Text(
                  'اختر موقعاً للمتابعة',
                  style: TextStyle(fontSize: 12),
                ),
                items: (_filteredSites.isNotEmpty ? _filteredSites : _allSites)
                    .map((site) {
                      final info = _siteStatusMap[site.name];
                      return DropdownMenuItem<String>(
                        value: site.name,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                site.name,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (info != null &&
                                info.dueItemsNames.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: info.isOverdue
                                      ? const Color(0xFFFEF2F2)
                                      : const Color(0xFFFFF7ED),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: info.isOverdue
                                        ? const Color(0xFFFECACA)
                                        : const Color(0xFFFED7AA),
                                  ),
                                ),
                                child: Text(
                                  info.dueItemsNames.join(' • '),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: info.isOverdue
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFFEA580C),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    })
                    .toList(),
                onChanged: (newSite) {
                  if (newSite != null && newSite != _selectedSiteName) {
                    _switchSite(newSite);
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// شريحة الفلترة التلقائية لعنصر صيانة
  Widget _buildStatusFilterChip({
    required String label,
    required String key,
    Color? color,
    int? count,
    IconData? icon,
  }) {
    final isSelected = _selectedStatusFilter == key;
    final chipColor = color ?? context.appPrimaryColor;

    return InkWell(
      onTap: () => _onStatusFilterSelected(key),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? chipColor
              : (context.isDarkMode ? context.cardBgColor : Colors.white),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? chipColor : context.borderColor,
            width: isSelected ? 1.6 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: chipColor.withValues(alpha: 0.3),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: isSelected ? Colors.white : chipColor,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                color: isSelected
                    ? Colors.white
                    : (context.isDarkMode
                          ? Colors.white
                          : const Color(0xFF334155)),
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.white.withValues(alpha: 0.25)
                      : chipColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : chipColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // --- 3. مقارنة الزيارة السابقة بالزيارة الحالية والتحقق من العداد ومتابعة التواريخ اللاحقة ---
  Widget _buildVisitComparisonCard() {
    final comp = _visitComparison;
    final bool hasDiscrepancy = comp['hasDiscrepancy'] == true;
    final double currentHours = _oilCalc.currentHours;
    final double prevHours = comp['previousHours'] as double? ?? 0.0;
    final double diffHours = comp['hoursDiff'] as double? ?? 0.0;

    final double lastOilHours = comp['lastOilHours'] as double? ?? 0.0;
    final String lastOilDate = comp['lastOilDate']?.toString() ?? '-';
    final double hoursSinceOil = comp['hoursSinceOil'] as double? ?? 0.0;
    final int visitsSinceOil = comp['visitsSinceOil'] as int? ?? 0;

    final double lastFilterHours = comp['lastFilterHours'] as double? ?? 0.0;
    final String lastFilterDate = comp['lastFilterDate']?.toString() ?? '-';
    final double hoursSinceFilter = comp['hoursSinceFilter'] as double? ?? 0.0;
    final int visitsSinceFilter = comp['visitsSinceFilter'] as int? ?? 0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: hasDiscrepancy ? const Color(0xFFFEF2F2) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasDiscrepancy
              ? const Color(0xFFEF4444)
              : Colors.grey.shade200,
          width: hasDiscrepancy ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                hasDiscrepancy ? Icons.warning_rounded : Icons.speed_rounded,
                color: hasDiscrepancy
                    ? const Color(0xFFEF4444)
                    : context.appPrimaryColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                hasDiscrepancy
                    ? '⚠️ تنبيه: تباين في قراءة عداد التشغيل!'
                    : 'مقارنة قراءة العداد وتتبع آخر تغيير فعلي مع التواريخ اللاحقة',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: hasDiscrepancy
                      ? const Color(0xFFDC2626)
                      : context.textPrimaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // السطر الأول: مقارنة العداد بين الزيارة الحالية والسابقة
          Row(
            children: [
              Expanded(
                child: _buildComparisonBlock(
                  label: 'القراءة الحالية',
                  value: '${currentHours.toInt()} س',
                  color: context.appPrimaryColor,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildComparisonBlock(
                  label: 'الزيارة السابقة',
                  value: prevHours > 0 ? '${prevHours.toInt()} س' : '-',
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildComparisonBlock(
                  label: 'فارق الزيارتين',
                  value: prevHours > 0
                      ? '${diffHours >= 0 ? '+' : ''}${diffHours.toInt()} س'
                      : 'أول قراءة',
                  color: hasDiscrepancy
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF10B981),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // السطر الثاني: تتبع آخر تغيير فعلي للزيت ولـ فلتر فلاتر مع جميع التواريخ اللاحقة
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.water_drop_rounded,
                            size: 13,
                            color: Color(0xFF16A34A),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'آخر تغيير زيت فعلي:',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF16A34A),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${SmartMaintenanceService.formatMediumDateArabic(lastOilDate)} (${lastOilHours.toInt()} س) ➔ مضى +${hoursSinceOil.toInt()} س',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF15803D),
                        ),
                      ),
                      if (visitsSinceOil > 0)
                        Text(
                          '($visitsSinceOil زيارة مرت بعد آخر تغيير زيت)',
                          style: const TextStyle(
                            fontSize: 9.5,
                            color: Color(0xFF4B5563),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: hoursSinceFilter >= _settings.filterCycleMin
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: hoursSinceFilter >= _settings.filterCycleMin
                          ? const Color(0xFFFECACA)
                          : const Color(0xFFBFDBFE),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.filter_alt_rounded,
                            size: 13,
                            color: hoursSinceFilter >= _settings.filterCycleMin
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF2563EB),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'آخر تغيير فلتر فلاتر فعلي:',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color:
                                  hoursSinceFilter >= _settings.filterCycleMin
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF2563EB),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${SmartMaintenanceService.formatMediumDateArabic(lastFilterDate)} (${lastFilterHours.toInt()} س) ➔ مضى +${hoursSinceFilter.toInt()} س',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: hoursSinceFilter >= _settings.filterCycleMin
                              ? const Color(0xFFB91C1C)
                              : const Color(0xFF1D4ED8),
                        ),
                      ),
                      if (visitsSinceFilter > 0)
                        Text(
                          '($visitsSinceFilter زيارة مرت بعد آخر تغيير فلتر فلاتر)',
                          style: TextStyle(
                            fontSize: 9.5,
                            color: hoursSinceFilter >= _settings.filterCycleMin
                                ? const Color(0xFFB91C1C)
                                : const Color(0xFF4B5563),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // تنبيه تتبع التواريخ اللاحقة إذا مرت زيارات دون استبدال فلتر فلاتر
          if (visitsSinceFilter > 0 && !hasDiscrepancy) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: hoursSinceFilter >= _settings.filterCycleMin
                    ? const Color(0xFFFEF2F2)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: hoursSinceFilter >= _settings.filterCycleMin
                      ? const Color(0xFFFECACA)
                      : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    hoursSinceFilter >= _settings.filterCycleMin
                        ? Icons.error_outline_rounded
                        : Icons.info_outline_rounded,
                    size: 16,
                    color: hoursSinceFilter >= _settings.filterCycleMin
                        ? const Color(0xFFDC2626)
                        : const Color(0xFFD97706),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'تتبع فلتر فلاتر: آخر تغيير معتمد لفلتر فلاتر كان بتاريخ ${SmartMaintenanceService.formatMediumDateArabic(lastFilterDate)} ($lastFilterHours س). مرت بعده $visitsSinceFilter زيارة لاحقة وساعات تشغيل بلغت ${hoursSinceFilter.toInt()} س دون استبدال فلتر فلاتر${hoursSinceFilter >= _settings.filterCycleMin ? ' (تجاوزت نطاق الاستحقاق!)' : ''}.',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: hoursSinceFilter >= _settings.filterCycleMin
                            ? const Color(0xFFB91C1C)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (hasDiscrepancy) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: context.cardBgColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                comp['message']?.toString() ?? '',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFB91C1C),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComparisonBlock({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  // --- 4. بطاقات المؤشرات الذكية بالألوان ومتابعة الزيارات وفلتر فلاتر ---
  Widget _buildSmartComponentCards() {
    final oil = _oilCalc;
    final filter = _filterCalc;

    final oilCard = _buildDynamicComponentCard(
      calc: oil,
      icon: Icons.water_drop_rounded,
      accentColor: const Color(0xFF10B981),
      subtitleText:
          'دورة الزيت (${_settings.oilCycleMin.toInt()} - ${_settings.oilCycleMax.toInt()} س) مستقلة ومحسوبة من آخر تغيير فعلي فقط',
    );

    final filterCard = _buildDynamicComponentCard(
      calc: filter,
      icon: Icons.filter_alt_rounded,
      accentColor: const Color(0xFF3B82F6),
      subtitleText:
          'دورة فلتر فلاتر (${_settings.filterCycleMin.toInt()} - ${_settings.filterCycleMax.toInt()} س) مستقلة ومحسوبة من آخر تغيير فعلي',
    );

    return Column(
      children: [
        // تنبيه فحص سلامة سجل القراءات التاريخية (قراءات مكررة أو غير منطقية)
        _buildHistoryValidationBanner(),

        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 768) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: oilCard),
                  const SizedBox(width: 12),
                  Expanded(child: filterCard),
                ],
              );
            } else {
              return Column(
                children: [oilCard, const SizedBox(height: 10), filterCard],
              );
            }
          },
        ),
        const SizedBox(height: 10),

        // بطاقة متابعة كل فلتر على حدة بصورة مستقلة
        _buildIndividualFiltersCard(),
      ],
    );
  }

  // بطاقة تنبيه القراءات المكررة أو غير المنطقية تاريخياً
  Widget _buildHistoryValidationBanner() {
    final validation = _historyValidation;
    if (validation['isValid'] == true) return const SizedBox.shrink();

    final List<String> issues =
        (validation['issues'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        [];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(
                Icons.report_problem_rounded,
                color: Color(0xFFDC2626),
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تنبيه تدقيق السجلات: تم اكتشاف قراءات تحتاج مراجعة في تاريخ الزيارات:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                    color: Color(0xFFB91C1C),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...issues.map(
            (msg) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '• $msg',
                style: const TextStyle(fontSize: 11, color: Color(0xFF991B1B)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // بطاقة المتابعة المستقلة لكل فلتر على حدة
  Widget _buildIndividualFiltersCard() {
    final filters = _individualFiltersCalc;
    if (filters.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.checklist_rounded,
                  color: context.appPrimaryColor,
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'المتابعة المستقلة لكل نوع من فلتر فلاتر على حدة',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: context.textPrimaryColor,
                      ),
                    ),
                    Text(
                      'تُحسب دورة كل فلتر انطلاقاً من آخر قراءة تم تغييره فيها بشكل منفصل',
                      style: TextStyle(
                        fontSize: 10,
                        color: context.textSecondaryColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...filters.map((f) {
            final fColor = f.alertLevel.color;
            final bg = f.alertLevel.lightBackgroundColor;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: fColor.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(f.alertLevel.icon, size: 16, color: fColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              f.filterName,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: context.textPrimaryColor,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: fColor,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                f.alertLevel.title,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'آخر استبدال: ${f.lastChangedHours.toInt()} س (${f.lastChangedDate}) | المستهلك: ${f.hoursElapsed.toInt()} س | '
                          '${f.isOverdue ? "متجاوز بـ: ${f.overdueHours.toInt()} س" : "المتبقي: ${f.remainingHours.toInt()} س"}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Colors.grey.shade700,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildDynamicComponentCard({
    required ComponentMaintenanceCalculation calc,
    required IconData icon,
    required Color accentColor,
    required String subtitleText,
  }) {
    final alertColor = calc.alertLevel.color;
    final bgLight = calc.alertLevel.lightBackgroundColor;
    final progress = (calc.hoursElapsedSinceChange / calc.cycleMax).clamp(
      0.0,
      1.0,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: alertColor.withValues(alpha: 0.6),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // الرأس مع بادج الحالة اللونية
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: bgLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: alertColor.withValues(alpha: 0.3)),
                ),
                child: Icon(icon, color: alertColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          calc.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: context.textPrimaryColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        // بادج الحالة اللونية الخمسة
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: alertColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                calc.alertLevel.icon,
                                size: 11,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                calc.alertLevel.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Text(
                      subtitleText,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // شريط التقدم اللوني
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: Colors.grey.shade200,
              valueColor: AlwaysStoppedAnimation<Color>(alertColor),
            ),
          ),
          const SizedBox(height: 10),

          // شبكة الإحصائيات الحسابية الدقيقة
          Row(
            children: [
              Expanded(
                child: _buildMetricMiniBox(
                  title: 'آخر تغيير مسجل',
                  value: '${calc.lastChangedHours.toInt()} س',
                  color: const Color(0xFF475569),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildMetricMiniBox(
                  title: 'مستهلك منذ التغيير',
                  value: '${calc.hoursElapsedSinceChange.toInt()} س',
                  color: alertColor,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildMetricMiniBox(
                  title: 'النطاق القادم',
                  value:
                      '${calc.nextWindowStart.toInt()} - ${calc.nextWindowEnd.toInt()} س',
                  color: context.appPrimaryColor,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildMetricMiniBox(
                  title: calc.isOverdue ? 'ساعات التجاوز' : 'متبقي للحد الأقصى',
                  value: calc.isOverdue
                      ? '${calc.overdueHours.toInt()} س'
                      : '${calc.remainingHoursToMax.toInt()} س',
                  color: calc.isOverdue
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF10B981),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // صندوق الإجراء المطلوب من الفني
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: bgLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: alertColor.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 16, color: alertColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    calc.requiredAction,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: alertColor,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricMiniBox({
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: context.inputFillColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 9.5, color: context.textSecondaryColor),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  // --- 5. شريط التحكم وزر تسجيل الصيانة ---
  Widget _buildActionHeaderBar() {
    return Row(
      children: [
        // زر تسجيل الصيانة الرئيسي
        Expanded(
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: context.appPrimaryColor,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 1,
            ),
            icon: const Icon(Icons.add_task_rounded, size: 20),
            label: const Text(
              'تسجيل عملية صيانة / زيارة جديدة',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            onPressed: () => _openMaintenanceRecordDialog(),
          ),
        ),
        const SizedBox(width: 8),

        // أزرار التحكم بالسجلات المحددة
        if (_selectedRecordIds.isNotEmpty) ...[
          IconButton(
            tooltip: 'حذف المحدد (${_selectedRecordIds.length})',
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFFFEE2E2),
              foregroundColor: const Color(0xFFEF4444),
            ),
            icon: const Icon(Icons.delete_rounded),
            onPressed: _deleteSelectedRecords,
          ),
          const SizedBox(width: 4),
        ],

        // زر خيارات السجل
        PopupMenuButton<String>(
          icon: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: context.cardBgColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.borderColor),
            ),
            child: Icon(
              Icons.more_horiz_rounded,
              color: context.textPrimaryColor,
            ),
          ),
          tooltip: 'خيارات السجل',
          onSelected: (val) {
            if (val == 'select_all') {
              setState(() {
                if (_selectedRecordIds.length == _records.length) {
                  _selectedRecordIds.clear();
                } else {
                  _selectedRecordIds.clear();
                  _selectedRecordIds.addAll(_records.map((r) => r.id));
                }
              });
            } else if (val == 'clear_site') {
              _deleteAllRecords();
            } else if (val == 'settings') {
              _openSettingsDialog();
            } else if (val == 'sort_date') {
              setState(() {
                _sortDateAscending = !_sortDateAscending;
                SmartMaintenanceService.sortRecordsByDate(
                  _records,
                  ascending: _sortDateAscending,
                );
              });
            }
          },
          itemBuilder: (ctx) => [
            PopupMenuItem(
              value: 'select_all',
              child: Text(
                _selectedRecordIds.length == _records.length
                    ? 'إلغاء تحديد الكل'
                    : 'تحديد كافة الزيارات',
              ),
            ),
            PopupMenuItem(
              value: 'sort_date',
              child: Row(
                children: [
                  Icon(
                    Icons.swap_vert_rounded,
                    color: context.appPrimaryColor,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _sortDateAscending
                        ? 'ترتيب التاريخ (أقدم ➔ أحدث)'
                        : 'ترتيب التاريخ (أحدث ➔ أقدم)',
                  ),
                ],
              ),
            ),
            if (_records.isNotEmpty)
              const PopupMenuItem(
                value: 'clear_site',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline,
                      color: Color(0xFFEF4444),
                      size: 18,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'تفريغ زيارات الموقع',
                      style: TextStyle(color: Color(0xFFEF4444)),
                    ),
                  ],
                ),
              ),
            PopupMenuItem(
              value: 'settings',
              child: Row(
                children: [
                  Icon(Icons.tune, color: context.appPrimaryColor, size: 18),
                  SizedBox(width: 8),
                  Text('إعدادات دورات الصيانة'),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // --- 6. عرض فارغ عند عدم وجود زيارات ---
  Widget _buildEmptyRecordsView() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: [
          Icon(
            Icons.build_circle_outlined,
            size: 56,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 12),
          Text(
            'لا توجد زيارات صيانة مسجلة بعد لهذا الموقع',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: context.textPrimaryColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'اضغط على زر "تسجيل عملية صيانة" أعلاه لإضافة أول زيارة وتفعيل الحسابات الذكية.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: context.textSecondaryColor),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: context.appPrimaryColor,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('تسجيل أول زيارة الآن'),
            onPressed: () => _openMaintenanceRecordDialog(),
          ),
        ],
      ),
    );
  }

  // --- 7. جدول الصيانة (مطابق للورقة) مع التعديل والتحديد ---
  Widget _buildResponsiveLogTable() {
    return Container(
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            sortColumnIndex: 2,
            sortAscending: _sortDateAscending,
            headingRowColor: WidgetStateProperty.all(context.appPrimaryColor),
            headingTextStyle: TextStyle(
              color: Theme.of(context).colorScheme.onPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
            dataRowMinHeight: 44,
            dataRowMaxHeight: 52,
            horizontalMargin: 12,
            columnSpacing: 14,
            columns: [
              const DataColumn(label: Text('#')),
              const DataColumn(label: Text('تعديل / حذف')),
              DataColumn(
                label: const Row(
                  children: [
                    Text('التاريخ'),
                    SizedBox(width: 4),
                    Icon(
                      Icons.calendar_month_rounded,
                      size: 14,
                      color: Colors.white70,
                    ),
                  ],
                ),
                tooltip: 'ترتيب حسب التاريخ',
                onSort: (columnIndex, ascending) {
                  setState(() {
                    _sortDateAscending = ascending;
                    SmartMaintenanceService.sortRecordsByDate(
                      _records,
                      ascending: ascending,
                    );
                  });
                },
              ),
              DataColumn(label: Text('ساعات التشغيل')),
              DataColumn(label: Text('الفارق')),
              DataColumn(label: Text('تغيير الزيت')),
              DataColumn(label: Text('تغيير فلتر فلاتر')),
              DataColumn(label: Text('فلتر زيت')),
              DataColumn(label: Text('فلتر وقود')),
              DataColumn(label: Text('فلتر هواء')),
              DataColumn(label: Text('سير الكاتينة')),
              DataColumn(label: Text('ماء اللديتر')),
              DataColumn(label: Text('البطارية')),
              DataColumn(label: Text('الوقود')),
              DataColumn(label: Text('عداد CP')),
              DataColumn(label: Text('الفني')),
              DataColumn(label: Text('الملاحظات والقطع')),
            ],
            rows: List.generate(_records.length, (index) {
              final r = _records[index];
              final prevHours = index > 0
                  ? _records[index - 1].runningHours
                  : r.runningHours;
              final diff = r.runningHours - prevHours;
              final isSelected = _selectedRecordIds.contains(r.id);

              // 1. حساب آخر تغيير زيت فعلي حتى هذه الزيارة
              MaintenanceRecord? rowOilRecord;
              for (int j = index; j >= 0; j--) {
                final rec = _records[j];
                final oil = rec.engineOil.trim();
                final bool hasOil =
                    rec.isOilChanged ||
                    oil == '✓' ||
                    oil.contains('نعم') ||
                    (oil.contains('L') && !oil.contains('-')) ||
                    oil.contains('لتر');
                if (hasOil) {
                  rowOilRecord = rec;
                  break;
                }
              }

              // 2. حساب آخر تغيير فلتر فلاتر فعلي حتى هذه الزيارة
              MaintenanceRecord? rowFilterRecord;
              for (int j = index; j >= 0; j--) {
                final rec = _records[j];
                final bool hasFilter =
                    rec.isFilterChanged ||
                    (rec.oilFilter && rec.fuelFilter && rec.airFilter);
                if (hasFilter) {
                  rowFilterRecord = rec;
                  break;
                }
              }

              final double oilLastH =
                  rowOilRecord?.runningHours ?? _records.first.runningHours;
              final double oilElapsedAtRow = (r.runningHours - oilLastH).clamp(
                0.0,
                999999.0,
              );
              final bool isOilOverdueAtRow =
                  !r.isOilChanged &&
                  index > 0 &&
                  oilElapsedAtRow > _settings.oilCycleMax;

              final double filterLastH =
                  rowFilterRecord?.runningHours ?? _records.first.runningHours;
              final double filterElapsedAtRow = (r.runningHours - filterLastH)
                  .clamp(0.0, 999999.0);
              final bool isFilterOverdueAtRow =
                  !r.isFilterChanged &&
                  index > 0 &&
                  (filterElapsedAtRow > _settings.filterCycleMax ||
                      filterElapsedAtRow >= _settings.filterCycleMin);

              return DataRow(
                selected: isSelected,
                onSelectChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedRecordIds.add(r.id);
                    } else {
                      _selectedRecordIds.remove(r.id);
                    }
                  });
                },
                color: WidgetStateProperty.resolveWith<Color?>((states) {
                  if (isSelected) {
                    return context.appPrimaryColor.withValues(alpha: 0.12);
                  }
                  if (isFilterOverdueAtRow || isOilOverdueAtRow) {
                    return const Color(
                      0xFFFEF2F2,
                    ); // خلفية تحذيرية حمراء عند التأخير
                  }
                  if (r.isOilChanged && r.isFilterChanged) {
                    return const Color(0xFFECFDF5);
                  }
                  if (r.isOilChanged) return const Color(0xFFF0FDF4);
                  if (r.isFilterChanged) return const Color(0xFFEFF6FF);
                  return index.isEven
                      ? context.inputFillColor
                      : context.cardBgColor;
                }),
                cells: [
                  DataCell(
                    Text(
                      '${index + 1}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.edit_rounded,
                            size: 17,
                            color: context.appPrimaryColor,
                          ),
                          tooltip: 'تعديل السجل',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () =>
                              _openMaintenanceRecordDialog(editIndex: index),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: Icon(
                            Icons.delete_outline,
                            size: 17,
                            color: Color(0xFFEF4444),
                          ),
                          tooltip: 'حذف السجل',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => _deleteRecord(index),
                        ),
                      ],
                    ),
                  ),
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: context.inputFillColor,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.calendar_month_rounded,
                            size: 14,
                            color: context.appPrimaryColor,
                          ),
                          const SizedBox(width: 6),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                SmartMaintenanceService.formatMediumDateArabic(
                                  r.date,
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                  color: context.textPrimaryColor,
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    SmartMaintenanceService.getArabicDayName(
                                      SmartMaintenanceService.parseDate(r.date),
                                    ),
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (SmartMaintenanceService.getRelativeTimeSpan(
                                    r.date,
                                  ).isNotEmpty) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '• ${SmartMaintenanceService.getRelativeTimeSpan(r.date)}',
                                      style: const TextStyle(
                                        fontSize: 9,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      '${r.runningHours.toInt()} س',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: context.appPrimaryColor,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  DataCell(
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          index == 0 ? '-' : '+${diff.toInt()} س',
                          style: TextStyle(
                            fontSize: 11,
                            color: diff < 0
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF10B981),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (index > 0 && !r.isOilChanged && oilElapsedAtRow > 0)
                          Text(
                            'زيت: +${oilElapsedAtRow.toInt()}س',
                            style: TextStyle(
                              fontSize: 9,
                              color: isOilOverdueAtRow
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF64748B),
                              fontWeight: isOilOverdueAtRow
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        if (index > 0 &&
                            !r.isFilterChanged &&
                            filterElapsedAtRow > 0)
                          Text(
                            'فلتر فلاتر: +${filterElapsedAtRow.toInt()}س',
                            style: TextStyle(
                              fontSize: 9,
                              color: isFilterOverdueAtRow
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF64748B),
                              fontWeight: isFilterOverdueAtRow
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                      ],
                    ),
                  ),
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: r.isOilChanged
                            ? const Color(0xFF10B981)
                            : (isOilOverdueAtRow
                                  ? const Color(0xFFEF4444)
                                  : Colors.grey.shade200),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        r.isOilChanged
                            ? 'نعم (تم)'
                            : (isOilOverdueAtRow ? 'متأخر!' : r.engineOil),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: (r.isOilChanged || isOilOverdueAtRow)
                              ? Colors.white
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ),
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: r.isFilterChanged
                            ? const Color(0xFF3B82F6)
                            : (isFilterOverdueAtRow
                                  ? const Color(0xFFEF4444)
                                  : Colors.grey.shade200),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        r.isFilterChanged
                            ? 'نعم (تم)'
                            : (isFilterOverdueAtRow ? 'تجاوزت!' : '-'),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: (r.isFilterChanged || isFilterOverdueAtRow)
                              ? Colors.white
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ),
                  DataCell(_buildCheckCell(r.oilFilter)),
                  DataCell(_buildCheckCell(r.fuelFilter)),
                  DataCell(_buildCheckCell(r.airFilter)),
                  DataCell(_buildCheckCell(r.timingBelt)),
                  DataCell(
                    Text(
                      r.radiatorCoolant,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.batteryVoltage,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  DataCell(
                    Text(r.fuelQuantity, style: const TextStyle(fontSize: 11)),
                  ),
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: r.cpMeterReading.startsWith('قاطع')
                            ? const Color(0xFFFEE2E2)
                            : (r.cpMeterReading == 'لا يوجد'
                                  ? Colors.grey.shade200
                                  : const Color(0xFFDCFCE7)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        r.cpMeterReading,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: r.cpMeterReading.startsWith('قاطع')
                              ? const Color(0xFFDC2626)
                              : (r.cpMeterReading == 'لا يوجد'
                                    ? const Color(0xFF64748B)
                                    : const Color(0xFF15803D)),
                        ),
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      r.technicianName,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  DataCell(
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(
                        r.problemAndSpares,
                        style: const TextStyle(fontSize: 11),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildCheckCell(bool val) {
    return Center(
      child: Icon(
        val ? Icons.check_circle_rounded : Icons.remove,
        size: 16,
        color: val ? const Color(0xFF10B981) : Colors.grey.shade400,
      ),
    );
  }

  // --- 8. عرض البطاقات للزيارات (Cards View) ---
  Widget _buildLogCardsView() {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _records.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final r = _records[index];
        final prevHours = index > 0
            ? _records[index - 1].runningHours
            : r.runningHours;
        final diff = r.runningHours - prevHours;
        final isSelected = _selectedRecordIds.contains(r.id);

        // 1. حساب آخر تغيير زيت فعلي حتى هذه الزيارة
        MaintenanceRecord? rowOilRecord;
        for (int j = index; j >= 0; j--) {
          final rec = _records[j];
          final oil = rec.engineOil.trim();
          final bool hasOil =
              rec.isOilChanged ||
              oil == '✓' ||
              oil.contains('نعم') ||
              (oil.contains('L') && !oil.contains('-')) ||
              oil.contains('لتر');
          if (hasOil) {
            rowOilRecord = rec;
            break;
          }
        }

        // 2. حساب آخر تغيير فلتر فلاتر فعلي حتى هذه الزيارة
        MaintenanceRecord? rowFilterRecord;
        for (int j = index; j >= 0; j--) {
          final rec = _records[j];
          final bool hasFilter =
              rec.isFilterChanged ||
              (rec.oilFilter && rec.fuelFilter && rec.airFilter);
          if (hasFilter) {
            rowFilterRecord = rec;
            break;
          }
        }

        final double oilLastH =
            rowOilRecord?.runningHours ?? _records.first.runningHours;
        final double oilElapsedAtRow = (r.runningHours - oilLastH).clamp(
          0.0,
          999999.0,
        );
        final bool isOilOverdueAtRow =
            !r.isOilChanged &&
            index > 0 &&
            oilElapsedAtRow > _settings.oilCycleMax;

        final double filterLastH =
            rowFilterRecord?.runningHours ?? _records.first.runningHours;
        final double filterElapsedAtRow = (r.runningHours - filterLastH).clamp(
          0.0,
          999999.0,
        );
        final bool isFilterOverdueAtRow =
            !r.isFilterChanged &&
            index > 0 &&
            (filterElapsedAtRow > _settings.filterCycleMax ||
                filterElapsedAtRow >= _settings.filterCycleMin);

        return Container(
          decoration: BoxDecoration(
            color: isSelected
                ? context.appPrimaryColor.withValues(alpha: 0.08)
                : (isFilterOverdueAtRow || isOilOverdueAtRow
                      ? const Color(0xFFFEF2F2)
                      : Colors.white),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? context.appPrimaryColor
                  : (isFilterOverdueAtRow || isOilOverdueAtRow
                        ? const Color(0xFFFCA5A5)
                        : Colors.grey.shade200),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Checkbox(
                        value: isSelected,
                        onChanged: (val) {
                          setState(() {
                            if (val == true) {
                              _selectedRecordIds.add(r.id);
                            } else {
                              _selectedRecordIds.remove(r.id);
                            }
                          });
                        },
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: context.appPrimaryColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: context.appPrimaryColor.withValues(
                              alpha: 0.25,
                            ),
                          ),
                        ),
                        child: Text(
                          'زيارة #${index + 1}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5,
                            color: context.appPrimaryColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: context.inputFillColor,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 12,
                              color: context.appPrimaryColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              SmartMaintenanceService.formatFullDateArabic(
                                r.date,
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11.5,
                                color: context.textPrimaryColor,
                              ),
                            ),
                            if (SmartMaintenanceService.getRelativeTimeSpan(
                              r.date,
                            ).isNotEmpty) ...[
                              const SizedBox(width: 4),
                              Text(
                                '(${SmartMaintenanceService.getRelativeTimeSpan(r.date)})',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.edit_rounded,
                          size: 18,
                          color: context.appPrimaryColor,
                        ),
                        onPressed: () =>
                            _openMaintenanceRecordDialog(editIndex: index),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: Color(0xFFEF4444),
                        ),
                        onPressed: () => _deleteRecord(index),
                      ),
                    ],
                  ),
                ],
              ),
              const Divider(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _buildNotifMiniTag(
                    'ساعات التشغيل',
                    '${r.runningHours.toInt()} س',
                  ),
                  if (index > 0)
                    _buildNotifMiniTag(
                      'فارق الزيارة',
                      '${diff >= 0 ? '+' : ''}${diff.toInt()} س',
                      color: diff < 0 ? Colors.red : Colors.green,
                    ),
                  if (r.isOilChanged)
                    _buildNotifMiniTag(
                      'تغيير الزيت',
                      'تم التغيير',
                      color: Colors.green,
                    )
                  else if (index > 0 && oilElapsedAtRow > 0)
                    _buildNotifMiniTag(
                      'من آخر زيت (${rowOilRecord?.date ?? ''})',
                      '+${oilElapsedAtRow.toInt()} س',
                      color: isOilOverdueAtRow ? Colors.red : Colors.orange,
                    ),
                  if (r.isFilterChanged)
                    _buildNotifMiniTag(
                      'تغيير فلتر فلاتر',
                      'تم التغيير',
                      color: Colors.blue,
                    )
                  else if (index > 0 && filterElapsedAtRow > 0)
                    _buildNotifMiniTag(
                      'من آخر فلتر فلاتر (${rowFilterRecord?.date ?? ''})',
                      '+${filterElapsedAtRow.toInt()} س',
                      color: isFilterOverdueAtRow ? Colors.red : Colors.purple,
                    ),
                  _buildNotifMiniTag(
                    'فولتية البطارية',
                    '${r.batteryVoltage} V',
                  ),
                  _buildNotifMiniTag('كمية الوقود', r.fuelQuantity),
                  _buildNotifMiniTag('عداد CP', r.cpMeterReading),
                  _buildNotifMiniTag('الفني المسؤول', r.technicianName),
                ],
              ),
              if (r.problemAndSpares != '-') ...[
                const SizedBox(height: 8),
                Text(
                  'الملاحظات: ${r.problemAndSpares}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
