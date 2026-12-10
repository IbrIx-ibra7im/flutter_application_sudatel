import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application/services/update_service.dart';
import 'package:flutter_application/widgets/update_dialog.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'دليل المواقع',
      packageName: 'com.sudatel.app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  group('UpdateService Version Comparison Tests', () {
    test('cleanVersion strips leading v/V and build numbers', () {
      expect(UpdateService.cleanVersion('v1.0.0'), '1.0.0');
      expect(UpdateService.cleanVersion('V2.3.4'), '2.3.4');
      expect(UpdateService.cleanVersion('v1.0.0+1'), '1.0.0');
      expect(UpdateService.cleanVersion('  v3.1.4  '), '3.1.4');
    });

    test('isNewerVersion correctly detects higher versions', () {
      expect(UpdateService.isNewerVersion('1.0.0', '1.1.0'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0', 'v1.1.0'), isTrue);
      expect(UpdateService.isNewerVersion('v1.0.0', '1.0.1'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0', '2.0.0'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0+1', '1.0.0+2'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0+1', 'v1.1.0'), isTrue);
    });

    test('isNewerVersion returns false for equal or older versions', () {
      expect(UpdateService.isNewerVersion('1.0.0', '1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.0', 'v1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.0+1', 'v1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.0+1', '1.0.0+1'), isFalse);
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
        htmlUrl:
            'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.1.0',
        downloadUrl:
            'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/download/v1.1.0/app-release.apk',
        assetName: 'app-release.apk',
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
        downloadUrl: '',
        fileSizeBytes: 512000, // 500 KB
        currentVersion: '1.0.0',
        hasUpdate: true,
      );

      expect(info2.formattedFileSize, contains('500 كيلوبايت'));
    });
  });

  group('DownloadProgress Calculations', () {
    test('Formats speeds and sizes correctly in Arabic', () {
      final progress = DownloadProgress(
        downloadedBytes: 15 * 1024 * 1024,
        totalBytes: 30 * 1024 * 1024,
        percentage: 50.0,
        speedBytesPerSec: 2.5 * 1024 * 1024,
        remainingTime: const Duration(seconds: 6),
        status: UpdateStatus.downloading,
      );

      expect(progress.formattedDownloadedSize, contains('15.0 ميجابايت'));
      expect(progress.formattedTotalSize, contains('30.0 ميجابايت'));
      expect(progress.formattedSpeed, contains('2.5 م.ب/ث'));
      expect(progress.formattedRemainingTime, contains('6 ثانية'));
    });
  });

  group('parseReleaseData Platform Asset Selection & SHA-256 Tests', () {
    final mockReleaseData = {
      'tag_name': 'v1.2.0',
      'name': 'Sudatel Workshop Manager v1.2.0',
      'body':
          'سجل التغييرات:\n- إصلاحات عامة\nsha256: 54ea9d1b85e36c62e31fe52af7d52f3e1f4202f02790fd722840c96d31baa623',
      'html_url':
          'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.2.0',
      'published_at': '2026-11-28T10:00:00Z',
      'assets': [
        {
          'name': 'Sudatel_Setup_v1.2.0.exe',
          'size': 25000000,
          'browser_download_url': 'https://github.com/downloads/setup.exe',
          'url': 'https://api.github.com/assets/101',
          'digest':
              'sha256:54ea9d1b85e36c62e31fe52af7d52f3e1f4202f02790fd722840c96d31baa623',
        },
        {
          'name': 'app-release.apk',
          'size': 79000000,
          'browser_download_url': 'https://github.com/downloads/app.apk',
          'url': 'https://api.github.com/assets/102',
          'digest':
              'sha256:abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890',
        },
      ],
    };

    test('Selects Windows installer when running on Windows', () {
      final updateInfo = UpdateService.parseReleaseData(
        mockReleaseData,
        currentVersion: '1.1.0',
        isWindowsOverride: true,
        isAndroidOverride: false,
      );

      expect(updateInfo.hasUpdate, isTrue);
      expect(updateInfo.version, '1.2.0');
      expect(updateInfo.assetName, 'Sudatel_Setup_v1.2.0.exe');
      expect(updateInfo.isWindowsAsset, isTrue);
      expect(updateInfo.isAndroidAsset, isFalse);
      expect(
        updateInfo.expectedSha256,
        '54ea9d1b85e36c62e31fe52af7d52f3e1f4202f02790fd722840c96d31baa623',
      );
    });

    test('Selects APK when running on Android', () {
      final updateInfo = UpdateService.parseReleaseData(
        mockReleaseData,
        currentVersion: '1.1.0',
        isWindowsOverride: false,
        isAndroidOverride: true,
      );

      expect(updateInfo.hasUpdate, isTrue);
      expect(updateInfo.version, '1.2.0');
      expect(updateInfo.assetName, 'app-release.apk');
      expect(updateInfo.isAndroidAsset, isTrue);
      expect(updateInfo.isWindowsAsset, isFalse);
    });

    test('releasesUrl and fallback htmlUrl point to official /releases page', () {
      expect(
        UpdateService.releasesUrl,
        'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases',
      );

      final infoWithoutHtmlUrl = UpdateService.parseReleaseData({
        'tag_name': 'v1.3.0',
        'name': 'دليل المواقع v1.3.0',
        'body': '',
        'html_url': '',
        'assets': [],
      }, currentVersion: '1.2.0');

      expect(
        infoWithoutHtmlUrl.htmlUrl,
        'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases',
      );
      expect(
        infoWithoutHtmlUrl.releaseTagUrl,
        'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.3.0',
      );
      expect(
        infoWithoutHtmlUrl.downloadUrl,
        'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases',
      );

      final v120Info = UpdateService.parseReleaseData({
        'tag_name': 'v1.2.0',
        'name': 'دليل المواقع v1.2.0',
        'body': '',
        'html_url':
            'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.2.0',
        'assets': [],
      }, currentVersion: '1.1.0');
      expect(
        v120Info.releaseTagUrl,
        'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.2.0',
      );
    });
  });

  group('release update manifest validation', () {
    final sha = List.filled(64, 'a').join();

    Map<String, dynamic> releaseFor(String version) => {
      'tag_name': 'v$version',
      'name': 'Release $version',
      'published_at': '2026-12-01T10:00:00Z',
      'assets': [
        {
          'name': 'app-release.apk',
          'size': 1000,
          'browser_download_url':
              'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/download/v$version/app-release.apk',
          'digest': 'sha256:$sha',
        },
      ],
    };

    test('valid manifest compares version and versionCode and exposes notes', () {
      final info = UpdateService.parseReleaseData(
        releaseFor('1.3.0'),
        manifestData: {
          'version': '1.3.0',
          'versionCode': 13,
          'minimumSupportedVersion': '1.2.0',
          'forceUpdate': false,
          'title': 'تحديث جديد',
          'description': 'تحسينات عامة',
          'releaseNotes': ['تحسين السرعة', 'إصلاح الأخطاء'],
          'apkUrl':
              'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/download/v1.3.0/app-release.apk',
          'sha256': sha,
        },
        currentVersion: '1.2.0',
        currentVersionCode: 12,
        isAndroidOverride: true,
        isWindowsOverride: false,
      );

      expect(info.hasUpdate, isTrue);
      expect(info.isMandatory, isFalse);
      expect(info.versionCode, 13);
      expect(info.releaseNotesList, ['تحسين السرعة', 'إصلاح الأخطاء']);
      expect(info.expectedSha256, sha);
      expect(info.hasManifest, isTrue);
    });

    test(
      'forceUpdate and minimumSupportedVersion make the update mandatory',
      () {
        final info = UpdateService.parseReleaseData(
          releaseFor('1.3.0'),
          manifestData: {
            'version': '1.3.0',
            'versionCode': 13,
            'minimumSupportedVersion': '1.2.1',
            'forceUpdate': true,
            'releaseNotes': <String>[],
            'sha256': sha,
          },
          currentVersion: '1.2.0',
          currentVersionCode: 12,
          isAndroidOverride: true,
          isWindowsOverride: false,
        );

        expect(info.hasUpdate, isTrue);
        expect(info.isMandatory, isTrue);
      },
    );

    test('rejects a manifest whose release version or digest is invalid', () {
      expect(
        () => UpdateService.parseReleaseData(
          releaseFor('1.3.0'),
          manifestData: {
            'version': '1.4.0',
            'versionCode': 13,
            'minimumSupportedVersion': '1.2.0',
            'sha256': sha,
          },
          currentVersion: '1.2.0',
          currentVersionCode: 12,
          isAndroidOverride: true,
          isWindowsOverride: false,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => UpdateService.parseReleaseData(
          releaseFor('1.3.0'),
          manifestData: {
            'version': '1.3.0',
            'versionCode': 13,
            'minimumSupportedVersion': '1.2.0',
            'sha256': 'not-a-digest',
          },
          currentVersion: '1.2.0',
          currentVersionCode: 12,
          isAndroidOverride: true,
          isWindowsOverride: false,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'requires a higher versionCode even when the version name is newer',
      () {
        final info = UpdateService.parseReleaseData(
          releaseFor('1.3.0'),
          manifestData: {
            'version': '1.3.0',
            'versionCode': 12,
            'minimumSupportedVersion': '1.2.0',
            'sha256': sha,
          },
          currentVersion: '1.2.0',
          currentVersionCode: 12,
          isAndroidOverride: true,
          isWindowsOverride: false,
        );

        expect(info.hasUpdate, isFalse);
      },
    );
  });

  group('fetchLatestRelease', () {
    test(
      'falls back to the newest stable release and skips pre-releases',
      () async {
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/releases/latest')) {
            return http.Response('', 404);
          }
          return http.Response(
            jsonEncode([
              {'tag_name': 'v2.0.0-rc.1', 'prerelease': true},
              {'tag_name': 'v1.5.0', 'draft': false, 'prerelease': false},
            ]),
            200,
          );
        });

        final info = await UpdateService.fetchLatestRelease(client: client);
        client.close();

        expect(info.version, '1.5.0');
      },
    );

    test(
      'reports unavailable when repositories have no published releases',
      () async {
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/releases/latest')) {
            return http.Response('', 404);
          }
          return http.Response('[]', 200);
        });

        await expectLater(
          UpdateService.fetchLatestRelease(client: client),
          throwsA(isA<NoPublishedReleaseException>()),
        );
        client.close();
      },
    );

    test(
      'returns an up-to-date release when its version matches the app',
      () async {
        final client = MockClient(
          (request) async => http.Response(
            jsonEncode({
              'tag_name': 'v1.0.0',
              'name': 'Release 1.0.0',
              'assets': [
                {
                  'name': 'setup.exe',
                  'size': 100,
                  'browser_download_url': 'https://example.com/setup.exe',
                },
              ],
            }),
            200,
          ),
        );

        final info = await UpdateService.fetchLatestRelease(client: client);
        client.close();

        expect(info.hasUpdate, isFalse);
        expect(info.currentVersion, '1.0.0');
      },
    );

    test('marks a newer release available for download', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'tag_name': 'v1.1.0',
            'name': 'Release 1.1.0',
            'assets': [
              {
                'name': 'setup.exe',
                'size': 100,
                'browser_download_url': 'https://example.com/setup.exe',
              },
            ],
          }),
          200,
        ),
      );

      final info = await UpdateService.fetchLatestRelease(client: client);
      client.close();

      expect(info.hasUpdate, isTrue);
      expect(info.downloadUrl, 'https://example.com/setup.exe');
    });
  });

  group('manual update check messages', () {
    testWidgets('shows update unavailable when GitHub has no releases', (
      tester,
    ) async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/releases/latest')) {
          return http.Response('', 404);
        }
        return http.Response('[]', 200);
      });
      late BuildContext context;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (buildContext) {
                context = buildContext;
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      await UpdateService.checkAndPromptUpdate(
        context,
        isManual: true,
        client: client,
      );
      await tester.pump();

      expect(
        find.text('التحديث غير متوفر حالياً.'),
        findsOneWidget,
      );
      client.close();
    });

    testWidgets('shows up-to-date status when the release matches the app', (
      tester,
    ) async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'tag_name': 'v1.0.0',
            'name': 'Release 1.0.0',
            'assets': [],
          }),
          200,
        ),
      );
      late BuildContext context;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (buildContext) {
                context = buildContext;
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      await UpdateService.checkAndPromptUpdate(
        context,
        isManual: true,
        client: client,
      );
      await tester.pump();

      expect(find.text('التطبيق محدث إلى آخر إصدار (v1.0.0).'), findsOneWidget);
      client.close();
    });
  });

  group('UpdateDialog Widget Tests', () {
    testWidgets('UpdateDialog displays all required elements in Arabic RTL', (
      WidgetTester tester,
    ) async {
      final updateInfo = AppUpdateInfo(
        tagName: 'v1.2.0',
        version: '1.2.0',
        title: 'تحديث دليل المواقع v1.2.0',
        releaseNotes: '• إضافة ميزات متطورة\n• إصلاح مشكلات المزامنة',
        htmlUrl:
            'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.2.0',
        downloadUrl:
            'https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/download/v1.2.0/app-release.apk',
        assetName: 'app-release.apk',
        fileSizeBytes: 88200981,
        currentVersion: '1.0.0',
        hasUpdate: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: UpdateDialog(updateInfo: updateInfo)),
        ),
      );

      // التحقق من ظهور نصوص الواجهة
      expect(find.text('يتوفر تحديث جديد لتطبيق دليل المواقع'), findsOneWidget);
      expect(find.text('v1.0.0'), findsOneWidget);
      expect(find.text('v1.2.0'), findsOneWidget);
      expect(find.text('فتح صفحة التحديث (v1.2.0)'), findsOneWidget);
      expect(find.text('تذكيري لاحقاً'), findsOneWidget);
      expect(find.textContaining('إضافة ميزات متطورة'), findsOneWidget);
    });
  });
}
