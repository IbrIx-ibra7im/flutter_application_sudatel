import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application/main.dart';

void main() {
  setUp(() {
    // Mock platform channel values for testing
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'نظام إدارة الورش والحراسة',
      packageName: 'com.example.flutter_application',
      version: '1.2.0',
      buildNumber: '3',
      buildSignature: 'signature',
    );
  });

  testWidgets('App starts and shows dashboard title smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const MyApp());

    // Verify that the title of the app is present on the Splash Screen.
    expect(find.text('نظام إدارة الورش والحراسة'), findsOneWidget);

    // Verify that the loading indicator is present initially
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Pump the 3-second delay timer to let it navigate and settle
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
