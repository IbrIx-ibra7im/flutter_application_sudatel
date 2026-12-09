import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application/main.dart';
import 'package:flutter_application/screens/main_screen.dart';

void main() {
  late Directory tempHiveDir;

  setUp(() async {
    tempHiveDir = await Directory.systemTemp.createTemp('hive_widget_test_');
    Hive.init(tempHiveDir.path);
    await Hive.openBox('workshops_box');
    await Hive.openBox('app_settings_box');
    await Hive.openBox('technician_guides_box');
    await Hive.openBox('archive_bag_box');

    // Mock platform channel values for testing
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'دليل المواقع',
      packageName: 'com.example.flutter_application',
      version: '1.3.0',
      buildNumber: '4',
      buildSignature: 'signature',
    );
  });

  tearDown(() async {
    await Hive.close();
    if (await tempHiveDir.exists()) {
      await tempHiveDir.delete(recursive: true);
    }
  });

  testWidgets('App starts on SplashScreen and navigates directly to MainScreen', (
    WidgetTester tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;

    // Build our app and trigger a frame.
    await tester.pumpWidget(const MyApp());

    // Verify that the title of the app is present on the Splash Screen.
    expect(find.text('دليل المواقع'), findsOneWidget);

    // Verify that the loading indicator is present initially
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Pump past the 3-second splash delay and route transition to MainScreen
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(MainScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1280, 900);
    await tester.pump();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(360, 780);
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(NavigationDestination).last);
    await tester.pump();
    expect(find.byKey(const Key('settings_owner_photo')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Unmount widget tree so periodic timers in HomeScreen are disposed cleanly
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
