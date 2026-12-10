import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'screens/splash_screen.dart';
import 'services/app_notification_service.dart';
import 'services/supabase_sync_service.dart';
import 'services/theme_service.dart';
import 'services/technician_guide_service.dart';
import 'services/update_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  await Hive.openBox('workshops_box');
  await Hive.openBox('app_settings_box');
  await Hive.openBox('technician_guides_box');
  await Hive.openBox('archive_bag_box');
  // تهيئة الثيمات وألوان المظهر وقاعدة البيانات المحلية
  await ThemeService.initialize();
  await AppNotificationService.initialize();
  // تهيئة خدمة تحديثات التطبيق التلقائية من GitHub
  await UpdateService.initialize();
  // تهيئة أدلة الفني والملفات المحلية
  await TechnicianGuideService.initialize();
  // تهيئة مزامنة Supabase وقاعدة البيانات
  await SupabaseSyncService.initialize();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeModeNotifier,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<Color>(
          valueListenable: ThemeService.primaryColorNotifier,
          builder: (context, primaryColor, _) {
            return MaterialApp(
              title: 'دليل المواقع',
              debugShowCheckedModeBanner: false,

              // إعدادات اللغة العربية للنظام بالكامل
              locale: const Locale('ar', 'AE'),
              supportedLocales: const [
                Locale('ar', 'AE'),
                Locale('ar'),
                Locale('en'),
              ],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],

              // الثيمات التفاعلية الفاتحة والداكنة مع اللون المختار
              theme: ThemeService.getLightTheme(primaryColor),
              darkTheme: ThemeService.getDarkTheme(primaryColor),
              themeMode: themeMode,

              home: const SplashScreen(),
            );
          },
        );
      },
    );
  }
}
