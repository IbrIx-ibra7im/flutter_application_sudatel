import 'package:flutter/material.dart';
import '../services/theme_service.dart';
import 'home_screen.dart';
import 'generator_maintenance_screen.dart';
import 'technician_guide_screen.dart';
import 'archive_bag_screen.dart';
import 'settings_screen.dart';

/// الشاشة الرئيسية التي تحتوي على BottomNavigationBar ثابت
/// يظهر في جميع الشاشات الخمسة مع الحفاظ على حالة كل شاشة
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;

  // قائمة الشاشات - يتم الاحتفاظ بحالتها عبر IndexedStack
  final List<Widget> _screens = const [
    HomeScreen(),
    GeneratorMaintenanceScreen(),
    TechnicianGuideScreen(),
    ArchiveBagScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: IndexedStack(
          index: _selectedIndex,
          children: _screens,
        ),
        bottomNavigationBar: ValueListenableBuilder<Color>(
          valueListenable: ThemeService.primaryColorNotifier,
          builder: (context, primaryColor, _) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return Container(
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF1E1E2E)
                    : Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, -3),
                  ),
                ],
                border: Border(
                  top: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.grey.shade200,
                    width: 1,
                  ),
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildBottomNavItem(
                        icon: Icons.storefront_rounded,
                        label: 'الورش',
                        index: 0,
                        activeColor: primaryColor,
                        isDark: isDark,
                      ),
                      _buildBottomNavItem(
                        icon: Icons.electric_bolt_rounded,
                        label: 'صيانة المولدات',
                        index: 1,
                        activeColor: primaryColor,
                        isDark: isDark,
                      ),
                      _buildBottomNavItem(
                        icon: Icons.menu_book_rounded,
                        label: 'دليل الفني',
                        index: 2,
                        activeColor: primaryColor,
                        isDark: isDark,
                      ),
                      _buildBottomNavItem(
                        icon: Icons.work_rounded,
                        label: 'الحقيبة',
                        index: 3,
                        activeColor: primaryColor,
                        isDark: isDark,
                      ),
                      _buildBottomNavItem(
                        icon: Icons.settings_rounded,
                        label: 'الإعدادات',
                        index: 4,
                        activeColor: primaryColor,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomNavItem({
    required IconData icon,
    required String label,
    required int index,
    required Color activeColor,
    required bool isDark,
  }) {
    final isSelected = _selectedIndex == index;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() => _selectedIndex = index);
        },
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? activeColor.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 22,
                color: isSelected
                    ? activeColor
                    : (isDark ? Colors.grey.shade400 : Colors.grey.shade500),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? activeColor
                      : (isDark ? Colors.grey.shade500 : Colors.grey.shade600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
