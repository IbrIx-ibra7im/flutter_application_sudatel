import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application/services/update_service.dart';
import 'package:flutter_application/widgets/update_dialog.dart';

void main() {
  group('UpdateService Version Comparison Tests', () {
    test('cleanVersion strips leading v/V and build numbers', () {
      expect(UpdateService.cleanVersion('v1.0.0'), '1.0.0');
      expect(UpdateService.cleanVersion('V2.3.4'), '2.3.4');
      expect(UpdateService.cleanVersion('v1.0.0+1'), '1.0.0');
      expect(UpdateService.cleanVersion('  v3.1.4  '), '3.1.4');
    });

    test('isNewerVersion correctly detects higher versions', () {
      // إصدار أحدث برقم فرعي
      expect(UpdateService.isNewerVersion('1.0.0', '1.1.0'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0', 'v1.1.0'), isTrue);
      expect(UpdateService.isNewerVersion('v1.0.0', '1.0.1'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0', '2.0.0'), isTrue);

      // إصدار أحدث مع رقم بناء
      expect(UpdateService.isNewerVersion('1.0.0+1', '1.0.0+2'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0+1', 'v1.1.0'), isTrue);
    });

    test('isNewerVersion returns false for equal or older versions', () {
      // إصدار متطابق
      expect(UpdateService.isNewerVersion('1.0.0', '1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.0', 'v1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.0+1', 'v1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.0+1', '1.0.0+1'), isFalse);

      // إصدار أقدم
      expect(UpdateService.isNewerVersion('1.1.0', '1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('2.0.0', '1.9.9'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.1', '1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.0+2', '1.0.0+1'), isFalse);
    });

    test('formattedFileSize formats bytes correctly', () {
      final info1 = AppUpdateInfo(
        tagName: 'v1.1.0',
        version: '1.1.0',
        title: 'v1.1.0',
        releaseNotes: 'تحسينات عامة',
        htmlUrl: 'https://github.com/IbrIx-ibra7im/dawami-sd/releases/tag/v1.1.0',
        apkUrl: 'https://github.com/IbrIx-ibra7im/dawami-sd/releases/download/v1.1.0/app-release.apk',
        fileSizeBytes: 88200981, // ~84.1 MB
        currentVersion: '1.0.0',
        hasUpdate: true,
      );

      expect(info1.formattedFileSize, contains('84.1 ميجابايت'));

      final info2 = AppUpdateInfo(
        tagName: 'v1.1.0',
        version: '1.1.0',
        title: 'v1.1.0',
        releaseNotes: '',
        htmlUrl: '',
        apkUrl: '',
        fileSizeBytes: 512000, // 500 KB
        currentVersion: '1.0.0',
        hasUpdate: true,
      );

      expect(info2.formattedFileSize, contains('500 كيلوبايت'));
    });
  });

  group('UpdateDialog Widget Tests', () {
    testWidgets('UpdateDialog displays all required elements in Arabic RTL', (WidgetTester tester) async {
      final updateInfo = AppUpdateInfo(
        tagName: 'v1.1.0',
        version: '1.1.0',
        title: 'تحديث دوامي v1.1.0',
        releaseNotes: '• إضافة ميزات متطورة\n• إصلاح مشكلات المزامنة',
        htmlUrl: 'https://github.com/IbrIx-ibra7im/dawami-sd/releases/tag/v1.1.0',
        apkUrl: 'https://github.com/IbrIx-ibra7im/dawami-sd/releases/download/v1.1.0/app-release.apk',
        fileSizeBytes: 88200981,
        currentVersion: '1.0.0',
        hasUpdate: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UpdateDialog(updateInfo: updateInfo),
          ),
        ),
      );

      // التحقق من ظهور نصوص الواجهة
      expect(find.text('🚀 إصدار جديد متوفر!'), findsOneWidget);
      expect(find.text('v1.0.0'), findsOneWidget);
      expect(find.text('v1.1.0'), findsOneWidget);
      expect(find.text('تحديث الآن (تحميل APK)'), findsOneWidget);
      expect(find.text('لاحقاً'), findsOneWidget);
      expect(find.textContaining('إضافة ميزات متطورة'), findsOneWidget);
      expect(find.textContaining('84.1 ميجابايت'), findsOneWidget);
    });
  });
}
