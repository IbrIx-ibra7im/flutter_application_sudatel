import 'package:flutter/material.dart';
import '../services/theme_service.dart';
import 'home_screen.dart';
import 'generator_maintenance_screen.dart';
import 'technician_guide_screen.dart';
import 'archive_bag_screen.dart';
import 'settings_screen.dart';

/// الشاشة الرئيسية التي تتكيف فيها قائمة التنقل مع حجم الشاشة.
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;
  final _screenStackKey = GlobalKey();

  final List<Widget> _screens = const [
    HomeScreen(),
    GeneratorMaintenanceScreen(),
    TechnicianGuideScreen(),
    ArchiveBagScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final isWideLayout = MediaQuery.sizeOf(context).width >= 900;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final navigationColor = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: isWideLayout
            ? Row(
                children: [
                  _buildDesktopNavigation(navigationColor),
                  Expanded(child: _buildScreenStack()),
                ],
              )
            : _buildScreenStack(),
        bottomNavigationBar: isWideLayout
            ? null
            : NavigationBar(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (index) {
                  setState(() => _selectedIndex = index);
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.storefront_outlined),
                    selectedIcon: Icon(Icons.storefront_rounded),
                    label: 'الورش',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.electric_bolt_outlined),
                    selectedIcon: Icon(Icons.electric_bolt_rounded),
                    label: 'الصيانة',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.menu_book_outlined),
                    selectedIcon: Icon(Icons.menu_book_rounded),
                    label: 'الدليل',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.work_outline_rounded),
                    selectedIcon: Icon(Icons.work_rounded),
                    label: 'الحقيبة',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings_rounded),
                    label: 'الإعدادات',
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildScreenStack() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1600),
        child: IndexedStack(
          key: _screenStackKey,
          index: _selectedIndex,
          children: _screens,
        ),
      ),
    );
  }

  Widget _buildDesktopNavigation(Color navigationColor) {
    return SizedBox(
      width: 248,
      height: double.infinity,
      child: Container(
        decoration: BoxDecoration(
          color: navigationColor,
          border: Border(
            left: BorderSide(color: Theme.of(context).dividerColor),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(-2, 0),
            ),
          ],
        ),
        child: NavigationRail(
          extended: true,
          minExtendedWidth: 224,
          groupAlignment: -0.75,
          backgroundColor: navigationColor,
          indicatorColor: ThemeService.primaryColor.withValues(alpha: 0.12),
          selectedIndex: _selectedIndex,
          onDestinationSelected: (index) {
            setState(() => _selectedIndex = index);
          },
          leading: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'lib/assets/images/app_icon.png',
                    width: 42,
                    height: 42,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'دليل المواقع',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          destinations: const [
            NavigationRailDestination(
              icon: Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront_rounded),
              label: Text('الورش'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.electric_bolt_outlined),
              selectedIcon: Icon(Icons.electric_bolt_rounded),
              label: Text('صيانة المولدات'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: Text('دليل الفني'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.work_outline_rounded),
              selectedIcon: Icon(Icons.work_rounded),
              label: Text('الحقيبة'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: Text('الإعدادات'),
            ),
          ],
        ),
      ),
    );
  }
}
