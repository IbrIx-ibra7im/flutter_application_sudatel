import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// خدمة إدارة الثيمات وألوان المظهر والتفضيلات المحلية في قاعدة البيانات
class ThemeService {
  static const String _settingsBoxName = 'app_settings_box';
  static const String _themeModeKey = 'app_theme_mode_v2';
  static const String _primaryColorKey = 'app_primary_color_v2';
  static const String _notificationsEnabledKey = 'app_notifications_enabled_v1';
  static const Color _defaultPrimaryColor = Color(0xFF0284C7);
  static const Color _previousDefaultPrimaryColor = Color(0xFF6366F1);

  // المنبهات التفاعلية اللحظية لتحديث واجهات التطبيق في التو واللحظة
  static final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.light);
  static final ValueNotifier<Color> primaryColorNotifier = ValueNotifier<Color>(
    _defaultPrimaryColor,
  );
  static Color get primaryColor => primaryColorNotifier.value;
  static final ValueNotifier<bool> notificationsEnabledNotifier =
      ValueNotifier<bool>(true);

  // لوحة ألوان راقية منتقاة باحترافية
  static const List<Map<String, dynamic>> presetColors = [
    {'name': 'الأزرق اللبني', 'color': _defaultPrimaryColor},
    {'name': 'أزرق سوداتل الملكي', 'color': Color(0xFF0369A1)},
    {'name': 'الزمردي الميداني', 'color': Color(0xFF059669)},
    {'name': 'الأرجواني الفاخر', 'color': Color(0xFF7C3AED)},
    {'name': 'التركواز العصري', 'color': Color(0xFF0D9488)},
    {'name': 'العنبري الدافئ', 'color': Color(0xFFD97706)},
    {'name': 'الكحلي الإداري', 'color': Color(0xFF334155)},
    {'name': 'القرمزي الحركي', 'color': Color(0xFFE11D48)},
  ];

  /// تهيئة وقراءة الإعدادات من قاعدة بيانات Hive المحلية ومن SharedPreferences
  static Future<void> initialize() async {
    Box? box;
    try {
      if (Hive.isBoxOpen(_settingsBoxName)) {
        box = Hive.box(_settingsBoxName);
      } else {
        box = await Hive.openBox(_settingsBoxName);
      }
    } catch (_) {
      // Fallback if Hive box fails
    }

    final prefs = await SharedPreferences.getInstance();

    // 1. استرجاع وضع المظهر (فاتح / داكن / نظام) من قاعدة البيانات المحلية
    String savedMode = 'light';
    if (box != null && box.containsKey(_themeModeKey)) {
      savedMode = box.get(_themeModeKey, defaultValue: 'light');
    } else {
      savedMode = prefs.getString(_themeModeKey) ?? 'light';
    }

    switch (savedMode) {
      case 'dark':
        themeModeNotifier.value = ThemeMode.dark;
        break;
      case 'system':
        themeModeNotifier.value = ThemeMode.system;
        break;
      case 'light':
      default:
        themeModeNotifier.value = ThemeMode.light;
        break;
    }

    // 2. استرجاع اللون الأساسي
    int? savedColorValue;
    if (box != null && box.containsKey(_primaryColorKey)) {
      savedColorValue = box.get(_primaryColorKey) as int?;
    } else {
      savedColorValue = prefs.getInt(_primaryColorKey);
    }

    if (savedColorValue != null) {
      final savedColor = Color(savedColorValue);
      if (savedColor == _previousDefaultPrimaryColor) {
        await setPrimaryColor(_defaultPrimaryColor);
      } else {
        primaryColorNotifier.value = savedColor;
      }
    }

    // 3. استرجاع حالة تفعيل الإشعارات
    bool notifsEnabled = true;
    if (box != null && box.containsKey(_notificationsEnabledKey)) {
      notifsEnabled =
          box.get(_notificationsEnabledKey, defaultValue: true) as bool;
    } else {
      notifsEnabled = prefs.getBool(_notificationsEnabledKey) ?? true;
    }
    notificationsEnabledNotifier.value = notifsEnabled;
  }

  /// تغيير وضع المظهر وحفظه في قاعدة البيانات المحلية (Hive)
  static Future<void> setThemeMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;

    String modeString = 'light';
    if (mode == ThemeMode.dark) modeString = 'dark';
    if (mode == ThemeMode.system) modeString = 'system';

    // 1. الحفظ في Hive
    try {
      if (Hive.isBoxOpen(_settingsBoxName)) {
        await Hive.box(_settingsBoxName).put(_themeModeKey, modeString);
      }
    } catch (_) {}

    // 2. الحفظ في SharedPreferences كنسخة موازية
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeModeKey, modeString);
    } catch (_) {}
  }

  /// تغيير اللون الأساسي وحفظه في قاعدة البيانات المحلية (Hive)
  static Future<void> setPrimaryColor(Color color) async {
    primaryColorNotifier.value = color;

    // 1. الحفظ في Hive
    try {
      if (Hive.isBoxOpen(_settingsBoxName)) {
        await Hive.box(
          _settingsBoxName,
        ).put(_primaryColorKey, color.toARGB32());
      }
    } catch (_) {}

    // 2. الحفظ في SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_primaryColorKey, color.toARGB32());
    } catch (_) {}
  }

  /// تفعيل أو تعطيل الإشعارات وحفظها في قاعدة البيانات المحلية (Hive)
  static Future<void> setNotificationsEnabled(bool enabled) async {
    notificationsEnabledNotifier.value = enabled;

    try {
      if (Hive.isBoxOpen(_settingsBoxName)) {
        await Hive.box(_settingsBoxName).put(_notificationsEnabledKey, enabled);
      }
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notificationsEnabledKey, enabled);
    } catch (_) {}
  }

  /// بناء ثيم الوضع الفاتح الشامل
  static ThemeData getLightTheme(Color primary) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.light,
      surface: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      primaryColor: primary,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFF0F9FF),
      cardColor: colorScheme.surface,
      dividerColor: const Color(0xFFDCEFF9),
      iconTheme: IconThemeData(color: primary),
      primaryIconTheme: IconThemeData(color: primary),
      textTheme: GoogleFonts.cairoTextTheme(ThemeData.light().textTheme).apply(
        bodyColor: const Color(0xFF1E293B),
        displayColor: const Color(0xFF0F172A),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        foregroundColor: colorScheme.onSurface,
        centerTitle: true,
        iconTheme: IconThemeData(color: colorScheme.onSurface),
        titleTextStyle: GoogleFonts.cairo(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: colorScheme.onSurface,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: colorScheme.surface,
        indicatorColor: primary.withValues(alpha: 0.12),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: states.contains(WidgetState.selected) ? 23 : 21,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => GoogleFonts.cairo(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.bold
                : FontWeight.w500,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: primary.withValues(alpha: 0.12),
        selectedIconTheme: IconThemeData(color: primary, size: 23),
        unselectedIconTheme: IconThemeData(
          color: colorScheme.onSurfaceVariant,
          size: 22,
        ),
        selectedLabelTextStyle: GoogleFonts.cairo(
          color: primary,
          fontWeight: FontWeight.bold,
        ),
        unselectedLabelTextStyle: GoogleFonts.cairo(
          color: colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFDCEFF9), width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        titleTextStyle: GoogleFonts.cairo(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: const Color(0xFF0F172A),
        ),
        contentTextStyle: GoogleFonts.cairo(
          fontSize: 14,
          color: const Color(0xFF334155),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        constraints: const BoxConstraints(maxWidth: 760),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCEFF9)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.8),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: colorScheme.onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: GoogleFonts.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: GoogleFonts.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: primary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(48, 44),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.all(12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: colorScheme.onPrimary,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? primary : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary.withValues(alpha: 0.35)
              : null,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? primary : null,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? primary : null,
        ),
      ),
    );
  }

  /// بناء ثيم الوضع الداكن الشامل الفاخر
  static ThemeData getDarkTheme(Color primary) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.dark,
      surface: const Color(0xFF1E293B),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      primaryColor: primary,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF0F172A),
      cardColor: const Color(0xFF1E293B),
      dividerColor: const Color(0xFF334155),
      iconTheme: IconThemeData(color: primary),
      primaryIconTheme: IconThemeData(color: primary),
      textTheme: GoogleFonts.cairoTextTheme(
        ThemeData.dark().textTheme,
      ).apply(bodyColor: const Color(0xFFF1F5F9), displayColor: Colors.white),
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        foregroundColor: colorScheme.onSurface,
        centerTitle: true,
        iconTheme: IconThemeData(color: colorScheme.onSurface),
        titleTextStyle: GoogleFonts.cairo(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: colorScheme.onSurface,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: colorScheme.surface,
        indicatorColor: primary.withValues(alpha: 0.18),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: states.contains(WidgetState.selected) ? 23 : 21,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => GoogleFonts.cairo(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.bold
                : FontWeight.w500,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: primary.withValues(alpha: 0.18),
        selectedIconTheme: IconThemeData(color: primary, size: 23),
        unselectedIconTheme: IconThemeData(
          color: colorScheme.onSurfaceVariant,
          size: 22,
        ),
        selectedLabelTextStyle: GoogleFonts.cairo(
          color: primary,
          fontWeight: FontWeight.bold,
        ),
        unselectedLabelTextStyle: GoogleFonts.cairo(
          color: colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF1E293B),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF334155), width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFF1E293B),
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        titleTextStyle: GoogleFonts.cairo(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
        contentTextStyle: GoogleFonts.cairo(
          fontSize: 14,
          color: const Color(0xFFCBD5E1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF1E293B),
        constraints: BoxConstraints(maxWidth: 760),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF0F172A),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF334155)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF334155)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.8),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: colorScheme.onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: GoogleFonts.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: GoogleFonts.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.primary,
          side: BorderSide(color: colorScheme.primary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(48, 44),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colorScheme.primary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.all(12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primary
              : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primary.withValues(alpha: 0.35)
              : null,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primary
              : null,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primary
              : null,
        ),
      ),
    );
  }
}

/// تسهيلات ديناميكية لاستدعاء الألوان المتجاوبة في أي شاشة (الوضع الفاتح والداكن)
extension ThemeHelper on BuildContext {
  Color get appPrimaryColor => Theme.of(this).colorScheme.primary;
  Color get appPrimaryDarkColor =>
      Theme.of(this).colorScheme.primary.withValues(alpha: 0.82);
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
  Color get cardBgColor => isDarkMode ? const Color(0xFF1E293B) : Colors.white;
  Color get scaffoldBgColor =>
      isDarkMode ? const Color(0xFF0F172A) : const Color(0xFFF0F9FF);
  Color get textPrimaryColor =>
      isDarkMode ? const Color(0xFFF8FAFC) : const Color(0xFF1E293B);
  Color get textSecondaryColor =>
      isDarkMode ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get borderColor =>
      isDarkMode ? const Color(0xFF334155) : const Color(0xFFDCEFF9);
  Color get inputFillColor =>
      isDarkMode ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
  Color get chipBgColor =>
      isDarkMode ? const Color(0xFF334155) : const Color(0xFFF1F5F9);
}
