import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/workshop_model.dart';
import '../models/smart_maintenance_models.dart';
import '../services/update_service.dart';
import '../services/announcement_service.dart';
import '../services/cache_service.dart';
import '../services/supabase_sync_service.dart';
import '../services/smart_maintenance_service.dart';
import 'detail_screen.dart';
import 'settings_screen.dart';
import 'generator_maintenance_screen.dart';
import 'control_panel_screen.dart';
import '../services/theme_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  List<Workshop> _allWorkshops = [];
  List<Workshop> _filteredWorkshops = [];
  bool _isLoading = true;
  bool _isSyncing = false;
  Timer? _syncTimer;
  String _errorMsg = '';
  bool _isUsingMockData = false;
  bool _isUsingOfflineCache = false;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _selectedArea = 'الكل';
  List<String> _areas = ['الكل'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runStartupChecks();
    });
    _startSyncTimer();

    // الاستماع الفوري لأي تغييرات تحدث في سيرفر Supabase لتحديث الواجهة فوراً
    SupabaseSyncService.startRealtimeSubscription(
      onRemoteChange: (workshop) {
        if (mounted) {
          setState(() {
            _allWorkshops = CacheService.getCachedWorkshops();
            _updateFiltersAndStats();
          });
        }
      },
    );
  }

  Future<void> _runStartupChecks() async {
    if (ThemeService.notificationsEnabledNotifier.value) {
      await AnnouncementService.checkAnnouncement(context);
    }
    if (mounted) {
      await checkUpdate(context);
      _checkBackgroundMaintenanceNotifications();
    }
  }

  Future<void> _openAnnouncements() async {
    if (!ThemeService.notificationsEnabledNotifier.value) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الإشعارات متوقفة من الإعدادات.')),
      );
      return;
    }
    await AnnouncementService.checkAnnouncement(context, forceShow: true);
  }

  Future<void> _checkBackgroundMaintenanceNotifications() async {
    if (!ThemeService.notificationsEnabledNotifier.value || !mounted) return;
    try {
      final settings = await SmartMaintenanceService.loadSettings();
      final sites = await SmartMaintenanceService.loadSites();
      final readIds = await SmartMaintenanceService.getReadNotificationIds();

      for (final site in sites) {
        final records = await SmartMaintenanceService.loadRecordsForSite(
          site.name,
        );
        final notifs =
            await SmartMaintenanceService.generateNotificationsForSite(
              siteName: site.name,
              equipmentName: site.equipmentName,
              records: records,
              settings: settings,
              readIds: readIds,
            );
        final unreadUrgent = notifs
            .where(
              (n) =>
                  !n.isRead &&
                  (n.alertLevel == MaintenanceAlertLevel.red ||
                      n.alertLevel == MaintenanceAlertLevel.orange),
            )
            .toList();

        if (unreadUrgent.isNotEmpty && mounted) {
          final urgent = unreadUrgent.first;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.all(16),
              duration: const Duration(seconds: 5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              backgroundColor: urgent.alertLevel == MaintenanceAlertLevel.red
                  ? const Color(0xFFEF4444)
                  : const Color(0xFFF97316),
              content: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  children: [
                    const Icon(
                      Icons.notifications_active_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'تنبيه صيانة دورية عاجل: ${urgent.siteName}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            '${urgent.maintenanceType} - ${urgent.requiredAction}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              action: SnackBarAction(
                label: 'عرض التفاصيل',
                textColor: Colors.white,
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const GeneratorMaintenanceScreen(),
                    ),
                  );
                },
              ),
            ),
          );
          break;
        }
      }
    } catch (e) {
      debugPrint('Background notification error: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(seconds: 45), (timer) {
      _performBackgroundSync();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _performBackgroundSync();
      _startSyncTimer();
    } else if (state == AppLifecycleState.paused) {
      _syncTimer?.cancel();
    }
  }

  Future<void> _performBackgroundSync() async {
    if (_isSyncing || _isLoading) return;
    _isSyncing = true;
    try {
      final newData = await SupabaseSyncService.fetchWorkshops();
      final localJson = jsonEncode(
        _allWorkshops.map((w) => w.toJson()).toList(),
      );
      final remoteJson = jsonEncode(newData.map((w) => w.toJson()).toList());
      if (localJson != remoteJson) {
        await CacheService.cacheWorkshops(newData);
        if (mounted) {
          setState(() {
            _allWorkshops = newData;
            _isUsingMockData = false;
            _isUsingOfflineCache = false;
            _errorMsg = '';
            _updateFiltersAndStats();
          });
          _showSuccessSnack('تم تحديث البيانات من Supabase');
        }
      }
    } catch (e) {
      debugPrint('Supabase read-only refresh error: $e');
    } finally {
      _isSyncing = false;
      _checkBackgroundMaintenanceNotifications();
    }
  }

  void _showSuccessSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Row(
            children: [
              const Icon(Icons.sync_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(msg)),
            ],
          ),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF10B981),
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(12),
      ),
    );
  }

  Future<void> _loadData({bool forceReload = false}) async {
    setState(() {
      _isLoading = true;
      _errorMsg = '';
      _isUsingMockData = false;
      _isUsingOfflineCache = false;
    });

    // 1. أولاً: التحميل الفوري من قاعدة بيانات Hive المحلية (Offline-First)
    if (!forceReload && CacheService.hasCache()) {
      final cachedData = CacheService.getCachedWorkshops();
      if (cachedData.isNotEmpty) {
        setState(() {
          _allWorkshops = cachedData;
          _isLoading = false;
          _isUsingOfflineCache = true;
          _updateFiltersAndStats();
        });
        _performBackgroundSync();
        return;
      }
    }

    // تحميل البيانات من Supabase للقراءة فقط.
    try {
      final data = await SupabaseSyncService.fetchWorkshops();
      await CacheService.cacheWorkshops(data);
      if (mounted) {
        setState(() {
          _allWorkshops = data;
          _isLoading = false;
          _updateFiltersAndStats();
        });
      }
    } catch (e) {
      if (CacheService.hasCache()) {
        final cachedData = CacheService.getCachedWorkshops();
        if (cachedData.isNotEmpty) {
          if (mounted) {
            setState(() {
              _allWorkshops = cachedData;
              _isLoading = false;
              _isUsingOfflineCache = true;
              _updateFiltersAndStats();
            });
            _showInfoSnack('تم استرجاع البيانات من قاعدة Hive المحلية');
          }
          return;
        }
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMsg = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  void _useMockDataFallback() {
    final mockData = Workshop.mockWorkshops;
    setState(() {
      _allWorkshops = mockData;
      _isLoading = false;
      _errorMsg = '';
      _isUsingMockData = true;
      _isUsingOfflineCache = false;
      _updateFiltersAndStats();
    });
  }

  void _updateFiltersAndStats() {
    final uniqueAreas = _allWorkshops
        .map((w) => w.area.trim())
        .where((a) => a.isNotEmpty)
        .toSet()
        .toList();
    uniqueAreas.sort();
    setState(() {
      _areas = ['الكل', ...uniqueAreas];
      _applySearchAndFilter();
    });
  }

  void _applySearchAndFilter() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      _filteredWorkshops = _allWorkshops.where((w) {
        final matchesQuery =
            query.isEmpty ||
            w.id.toLowerCase().contains(query) ||
            w.name.toLowerCase().contains(query) ||
            w.area.toLowerCase().contains(query) ||
            w.workshop.toLowerCase().contains(query);
        final matchesArea =
            _selectedArea == 'الكل' || w.area.trim() == _selectedArea;
        return matchesQuery && matchesArea;
      }).toList();
    });
  }

  // ─── UI ─────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: context.scaffoldBgColor,
        appBar: AppBar(
          title: const Text(
            'دليل المواقع',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          centerTitle: true,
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
          actions: [
            IconButton(
              icon: const Icon(Icons.notifications_none_rounded),
              tooltip: 'الإشعارات',
              onPressed: _openAnnouncements,
            ),
            IconButton(
              icon: const Icon(Icons.admin_panel_settings_rounded),
              tooltip: 'لوحة التحكم',
              onPressed: () => _openControlPanelWithPassword(context),
            ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: RefreshIndicator(
              onRefresh: () => _loadData(forceReload: true),
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      children: [
                        _buildHeaderDashboard(),
                        _buildSearchAndFilters(),
                      ],
                    ),
                  ),
                  if (_isLoading)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildLoadingWidget(),
                    )
                  else if (_errorMsg.isNotEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildErrorWidget(),
                    )
                  else if (_filteredWorkshops.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildEmptyWidget(),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: MediaQuery.of(context).size.width >= 720
                          ? SliverGrid(
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 460,
                                    mainAxisExtent: 140,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                  ),
                              delegate: SliverChildBuilderDelegate((
                                context,
                                index,
                              ) {
                                final w = _filteredWorkshops[index];
                                return _buildWorkshopItem(w, isGrid: true);
                              }, childCount: _filteredWorkshops.length),
                            )
                          : SliverList(
                              delegate: SliverChildBuilderDelegate((
                                context,
                                index,
                              ) {
                                final w = _filteredWorkshops[index];
                                return _buildWorkshopItem(w, isGrid: false);
                              }, childCount: _filteredWorkshops.length),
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

  Future<void> _openControlPanelWithPassword(BuildContext context) async {
    final passwordController = TextEditingController();
    bool isObscured = true;
    String? localError;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          void attemptSubmit() {
            final entered = passwordController.text.trim();
            if (entered == '2020') {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const ControlPanelScreen(),
                ),
              ).then((_) {
                _loadData(forceReload: true);
              });
            } else {
              setDialogState(() {
                localError = 'كلمة المرور غير صحيحة!';
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('⚠️ كلمة المرور غير صحيحة!'),
                  backgroundColor: Color(0xFFEF4444),
                  duration: Duration(seconds: 2),
                ),
              );
            }
          }

          final primary = ThemeService.primaryColor;

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: context.cardBgColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: Row(
                children: [
                  Icon(Icons.lock_rounded, color: primary, size: 24),
                  const SizedBox(width: 8),
                  Text(
                    'لوحة التحكم محمية',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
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
                    'يرجى إدخال كلمة المرور للوصول إلى لوحة التحكم المركزية وقواعد البيانات:',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.textSecondaryColor,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: passwordController,
                    obscureText: isObscured,
                    autofocus: true,
                    style: TextStyle(color: context.textPrimaryColor),
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'كلمة المرور',
                      labelStyle: TextStyle(color: context.textSecondaryColor),
                      hintText: '••••',
                      hintStyle: TextStyle(
                        color: context.textSecondaryColor.withValues(
                          alpha: 0.6,
                        ),
                      ),
                      errorText: localError,
                      prefixIcon: Icon(Icons.key_rounded, color: primary),
                      suffixIcon: IconButton(
                        icon: Icon(
                          isObscured ? Icons.visibility_off : Icons.visibility,
                          color: context.textSecondaryColor,
                        ),
                        onPressed: () {
                          setDialogState(() {
                            isObscured = !isObscured;
                          });
                        },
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
                    onSubmitted: (_) => attemptSubmit(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    'إلغاء',
                    style: TextStyle(color: context.textSecondaryColor),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: attemptSubmit,
                  child: const Text('دخول'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeaderDashboard() {
    final activeCount = _allWorkshops.length;
    final totalAreas = _areas.length - 1;

    final primary = ThemeService.primaryColor;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primary, primary.withValues(alpha: 0.85)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        children: [
          if (_isUsingMockData || _isUsingOfflineCache)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: _isUsingMockData
                    ? const Color(0xE6D97706)
                    : const Color(0xE6F59E0B),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.offline_bolt, color: Colors.white, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    _isUsingMockData
                        ? 'تعمل في وضع البيانات التجريبية (أوفلاين)'
                        : 'تعرض البيانات المخزنة مؤقتاً محلياً (أوفلاين)',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: _buildStatCard(
                  title: 'إجمالي المواقع',
                  value: '$activeCount',
                  icon: Icons.storefront,
                  color: Colors.white.withValues(alpha: 0.15),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildStatCard(
                  title: 'المناطق الجغرافية',
                  value: '$totalAreas',
                  icon: Icons.map,
                  color: Colors.white.withValues(alpha: 0.15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.1),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters() {
    final primary = ThemeService.primaryColor;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: context.cardBgColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.borderColor, width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  spreadRadius: 1,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => _applySearchAndFilter(),
              style: TextStyle(color: context.textPrimaryColor),
              decoration: InputDecoration(
                hintText: 'ابحث عن موقع، اسم المهندس، أو المنطقة...',
                hintStyle: TextStyle(
                  color: context.textSecondaryColor,
                  fontSize: 14,
                ),
                prefixIcon: Icon(Icons.search, color: primary),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.clear,
                          color: context.textSecondaryColor,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          _applySearchAndFilter();
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 15,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_areas.length > 1) ...[
            Text(
              'تصفية حسب المنطقة:',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: context.textSecondaryColor,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _areas.length,
                itemBuilder: (context, index) {
                  final area = _areas[index];
                  final isSelected = _selectedArea == area;
                  return Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text(area),
                      selected: isSelected,
                      selectedColor: primary,
                      backgroundColor: context.chipBgColor,
                      labelStyle: TextStyle(
                        color: isSelected
                            ? Colors.white
                            : context.textPrimaryColor,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isSelected
                              ? Colors.transparent
                              : context.borderColor,
                        ),
                      ),
                      onSelected: (selected) {
                        if (selected) {
                          setState(() {
                            _selectedArea = area;
                            _applySearchAndFilter();
                          });
                        }
                      },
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

  Widget _buildLoadingWidget() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(context.appPrimaryColor),
          ),
          SizedBox(height: 16),
          Text(
            'جاري جلب البيانات من Supabase...',
            style: TextStyle(color: Colors.grey, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorWidget() {
    final isCompact = MediaQuery.sizeOf(context).width < 520;
    final retryButton = ElevatedButton.icon(
      onPressed: () => _loadData(forceReload: true),
      icon: const Icon(Icons.refresh, size: 18),
      label: const Text('إعادة المحاولة'),
      style: ElevatedButton.styleFrom(
        backgroundColor: context.appPrimaryColor,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    final fallbackButton = OutlinedButton.icon(
      onPressed: _useMockDataFallback,
      icon: const Icon(Icons.offline_bolt, size: 18),
      label: const Text('البيانات التجريبية'),
      style: OutlinedButton.styleFrom(
        foregroundColor: context.appPrimaryColor,
        side: BorderSide(color: context.appPrimaryColor),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.cloud_off, size: 80, color: Colors.redAccent),
          const SizedBox(height: 16),
          const Text(
            'فشل الاتصال بالمصدر',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _errorMsg,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: Colors.grey),
          ),
          const SizedBox(height: 24),
          if (isCompact)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                retryButton,
                const SizedBox(height: 10),
                fallbackButton,
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                retryButton,
                const SizedBox(width: 12),
                fallbackButton,
              ],
            ),
          const SizedBox(height: 24),
          TextButton(
            onPressed: () async {
              final changed = await Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const SettingsScreen()),
              );
              if (changed == true) _loadData(forceReload: true);
            },
            child: const Text(
              'تغيير رابط البيانات في الإعدادات',
              style: TextStyle(decoration: TextDecoration.underline),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyWidget() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.search_off, size: 64, color: Colors.grey),
          const SizedBox(height: 16),
          const Text(
            'لم يتم العثور على أي نتائج مطابقة!',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: MediaQuery.of(context).size.height * 0.1),
        ],
      ),
    );
  }

  // ─── Workshop item card ─────────────────────────────────────────────────────
  Widget _buildWorkshopItem(Workshop w, {bool isGrid = false}) {
    final primary = ThemeService.primaryColor;

    return Container(
      margin: isGrid ? EdgeInsets.zero : const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: context.cardBgColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            spreadRadius: 1,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
        border: Border.all(color: context.borderColor, width: 1),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            final changed = await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => DetailScreen(workshop: w),
              ),
            );
            if (changed == true) {
              setState(() {
                _allWorkshops = CacheService.getCachedWorkshops();
                _updateFiltersAndStats();
              });
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            key: ValueKey('workshop_item_${w.id}'),
            child: Row(
              children: [
                // Avatar
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.storefront, color: primary, size: 28),
                ),
                const SizedBox(width: 16),

                // Main info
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
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: context.textPrimaryColor,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: context.chipBgColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '#${w.id}',
                              style: TextStyle(
                                fontSize: 11,
                                color: context.textSecondaryColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.person,
                            size: 14,
                            color: context.textSecondaryColor,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              w.name,
                              style: TextStyle(
                                fontSize: 13,
                                color: context.textSecondaryColor,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on,
                            size: 14,
                            color: context.textSecondaryColor,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              w.area,
                              style: TextStyle(
                                fontSize: 13,
                                color: context.textSecondaryColor,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      // Guard indicator
                      if (w.guard1.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Icon(Icons.shield, size: 14, color: primary),
                            const SizedBox(width: 4),
                            Text(
                              w.guard1.trim(),
                              style: TextStyle(
                                fontSize: 12,
                                color: primary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(width: 8),
                Icon(
                  Icons.arrow_back_ios_new,
                  size: 15,
                  color: context.textSecondaryColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── Snack ───────────────────────────────────────────────────────────────────
  void _showInfoSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(message),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: context.appPrimaryColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(12),
      ),
    );
  }
}
