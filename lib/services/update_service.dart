import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/update_dialog.dart';
import 'update_config.dart';

/// حالات عملية التحديث والتنزيل
enum UpdateStatus {
  idle,
  checking,
  updateAvailable,
  upToDate,
  downloading,
  paused,
  verifying,
  readyToInstall,
  installing,
  completed,
  error,
  cancelled,
}

/// بيانات التقدم في عملية التنزيل
class DownloadProgress {
  final int downloadedBytes;
  final int totalBytes;
  final double percentage; // 0.0 to 100.0
  final double speedBytesPerSec; // سرعة التنزيل بالبايت/ثانية
  final Duration? remainingTime; // الوقت المتبقي المقدر
  final UpdateStatus status;
  final String? errorMessage;
  final String? savedFilePath;

  DownloadProgress({
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.percentage = 0.0,
    this.speedBytesPerSec = 0.0,
    this.remainingTime,
    this.status = UpdateStatus.idle,
    this.errorMessage,
    this.savedFilePath,
  });

  /// تنسيق حجم البيانات المكتملة
  String get formattedDownloadedSize => _formatBytes(downloadedBytes);

  /// تنسيق الحجم الإجمالي للملف
  String get formattedTotalSize => _formatBytes(totalBytes);

  /// تنسيق سرعة التحميل (ميجابايت/ث أو كيلوبايت/ث)
  String get formattedSpeed {
    if (speedBytesPerSec <= 0) return '0 ك.ب/ث';
    if (speedBytesPerSec >= 1024 * 1024) {
      return '${(speedBytesPerSec / (1024 * 1024)).toStringAsFixed(1)} م.ب/ث';
    }
    return '${(speedBytesPerSec / 1024).toStringAsFixed(0)} ك.ب/ث';
  }

  /// تنسيق الوقت المتبقي (دقيقة : ثانية)
  String get formattedRemainingTime {
    if (remainingTime == null || remainingTime!.inSeconds <= 0) {
      return 'لحظات...';
    }
    final minutes = remainingTime!.inMinutes;
    final seconds = remainingTime!.inSeconds % 60;
    if (minutes > 0) {
      return '$minutes د و $seconds ث';
    }
    return '$seconds ثانية';
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 ب';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1.0) {
      return '${mb.toStringAsFixed(1)} ميجابايت';
    }
    final kb = bytes / 1024;
    return '${kb.toStringAsFixed(0)} كيلوبايت';
  }
}

/// نموذج بيانات معلومات التحديث من GitHub Releases
class AppUpdateInfo {
  final String tagName;
  final String version;
  final String title;
  final String releaseNotes;
  final String htmlUrl;
  final String downloadUrl;
  final String? assetApiUrl;
  final String? assetName;
  final int? fileSizeBytes;
  final DateTime? publishedAt;
  final String currentVersion;
  final int? versionCode;
  final int currentVersionCode;
  final String? minimumSupportedVersion;
  final bool forceUpdate;
  final String description;
  final List<String> releaseNotesList;
  final bool hasUpdate;
  final String? expectedSha256;
  final bool hasManifest;

  AppUpdateInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.releaseNotes,
    required this.htmlUrl,
    required this.downloadUrl,
    this.assetApiUrl,
    this.assetName,
    this.fileSizeBytes,
    this.publishedAt,
    required this.currentVersion,
    this.versionCode,
    this.currentVersionCode = 0,
    this.minimumSupportedVersion,
    this.forceUpdate = false,
    this.description = '',
    this.releaseNotesList = const [],
    required this.hasUpdate,
    this.expectedSha256,
    this.hasManifest = false,
  });

  bool get isMandatory =>
      forceUpdate ||
      (minimumSupportedVersion != null &&
          UpdateService.isNewerVersion(currentVersion, minimumSupportedVersion!));

  /// تنسيق حجم الملف للعرض باللغة العربية
  String get formattedFileSize {
    if (fileSizeBytes == null || fileSizeBytes! <= 0) return '';
    final mb = fileSizeBytes! / (1024 * 1024);
    if (mb >= 1.0) {
      return '${mb.toStringAsFixed(1)} ميجابايت';
    }
    final kb = fileSizeBytes! / 1024;
    return '${kb.toStringAsFixed(0)} كيلوبايت';
  }

  /// هل الملف مخصص لويندوز
  bool get isWindowsAsset {
    final name = (assetName ?? '').toLowerCase();
    return name.endsWith('.exe') ||
        name.endsWith('.msi') ||
        name.endsWith('.zip');
  }

  /// هل الملف مخصص لأندرويد
  bool get isAndroidAsset {
    final name = (assetName ?? '').toLowerCase();
    return name.endsWith('.apk');
  }

  /// رابط صفحة الإصدار المحدد عند توفر تحديث (مثل .../releases/tag/v1.2.0)
  String get releaseTagUrl {
    if (htmlUrl.isNotEmpty &&
        htmlUrl.startsWith(
          'https://github.com/${UpdateConfig.githubOwner}/${UpdateConfig.repository}/releases/tag/',
        )) {
      return htmlUrl;
    }
    if (tagName.isNotEmpty) {
      return '${UpdateConfig.releasesUrl}/tag/$tagName';
    }
    return htmlUrl.isNotEmpty ? htmlUrl : UpdateConfig.releasesUrl;
  }
}

class NoPublishedReleaseException implements Exception {
  const NoPublishedReleaseException();
}

/// خدمة متكاملة لإدارة وفحص وتنزيل تحديثات التطبيق تلقائياً من GitHub
class UpdateService {
  static const String githubOwner = UpdateConfig.githubOwner;
  static const String primaryRepo = UpdateConfig.repository;
  static const String releasesUrl = 'https://github.com/$githubOwner/$primaryRepo/releases';
  static const String _userAgent = UpdateConfig.userAgent;

  // مفاتيح التخزين المحلي
  static const String _settingsBoxName = 'app_settings_box';
  static const String _autoCheckPrefKey = 'app_auto_check_updates_v1';
  static const String _dismissedVersionPrefKey = 'app_dismissed_update_version_v1';
  static const String _releaseHistoryPrefKey = 'app_update_release_history_v1';
  static const String _lastCheckedPrefKey = 'app_update_last_checked_v1';
  static const String _cachedReleasePrefKey = 'app_update_cached_release_v1';

  // منبه حالة التحقق التلقائي عند فتح التطبيق
  static final ValueNotifier<bool> autoCheckEnabledNotifier =
      ValueNotifier<bool>(true);
  static final ValueNotifier<DateTime?> lastCheckedAtNotifier =
      ValueNotifier<DateTime?>(null);
  static AppUpdateInfo? lastUpdateInfo;
  static bool _checkInProgress = false;

  /// تهيئة إعدادات التحديثات من SharedPreferences و Hive
  static Future<void> initialize() async {
    try {
      Box? box;
      if (Hive.isBoxOpen(_settingsBoxName)) {
        box = Hive.box(_settingsBoxName);
      } else {
        box = await Hive.openBox(_settingsBoxName);
      }

      final prefs = await SharedPreferences.getInstance();

      bool autoCheck = true;
      if (box.containsKey(_autoCheckPrefKey)) {
        autoCheck = box.get(_autoCheckPrefKey, defaultValue: true) as bool;
      } else if (prefs.containsKey(_autoCheckPrefKey)) {
        autoCheck = prefs.getBool(_autoCheckPrefKey) ?? true;
      }

      autoCheckEnabledNotifier.value = autoCheck;
      final checkedAt = prefs.getString(_lastCheckedPrefKey);
      lastCheckedAtNotifier.value =
          checkedAt == null ? null : DateTime.tryParse(checkedAt);
      final cachedRelease = prefs.getString(_cachedReleasePrefKey);
      if (cachedRelease != null) {
        try {
          final cached = jsonDecode(cachedRelease) as Map<String, dynamic>;
          final packageInfo = await PackageInfo.fromPlatform();
          lastUpdateInfo = parseReleaseData(
            Map<String, dynamic>.from(cached['release'] as Map),
            manifestData: cached['manifest'] == null
                ? null
                : Map<String, dynamic>.from(cached['manifest'] as Map),
            currentVersion: packageInfo.version,
            currentVersionCode: int.tryParse(packageInfo.buildNumber) ?? 0,
          );
        } on FormatException catch (error) {
          debugPrint('بيانات التحديث المخزنة مؤقتاً غير صالحة: $error');
        } on TypeError catch (error) {
          debugPrint('تعذر قراءة بيانات التحديث المخزنة: $error');
        }
      }
    } catch (e) {
      debugPrint('خطأ في تهيئة إعدادات التحديثات: $e');
    }
  }

  /// تبديل أو حفظ تفعيل ميزة التحقق التلقائي عند الإقلاع
  static Future<void> setAutoCheckEnabled(bool enabled) async {
    autoCheckEnabledNotifier.value = enabled;
    try {
      if (Hive.isBoxOpen(_settingsBoxName)) {
        await Hive.box(_settingsBoxName).put(_autoCheckPrefKey, enabled);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoCheckPrefKey, enabled);
    } catch (e) {
      debugPrint('خطأ في حفظ تفضيل التحقق التلقائي: $e');
    }
  }

  /// استخراج رقم الإصدار النظيف وتجريده من البوادئ واللواحق
  static String cleanVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1).trim();
    }
    // إزالة رمز + ورقم البناء إن وجد
    if (v.contains('+')) {
      v = v.split('+').first.trim();
    }
    return v;
  }

  /// مقارنة رقمي الإصدار دلالياً (Semantic Versioning)
  static bool isNewerVersion(String currentVersion, String newVersion) {
    try {
      final currentClean = cleanVersion(currentVersion);
      final newClean = cleanVersion(newVersion);

      final currentParts = _extractVersionNumbers(currentClean);
      final newParts = _extractVersionNumbers(newClean);

      final maxLen = currentParts.length > newParts.length
          ? currentParts.length
          : newParts.length;

      for (int i = 0; i < maxLen; i++) {
        final cur = i < currentParts.length ? currentParts[i] : 0;
        final nw = i < newParts.length ? newParts[i] : 0;

        if (nw > cur) return true;
        if (nw < cur) return false;
      }

      // إذا تساوت الأرقام الأساسية، نقارن رقم البناء إن وُجد
      final currentBuild = _extractBuildNumber(currentVersion);
      final newBuild = _extractBuildNumber(newVersion);
      if (newBuild > currentBuild) {
        return true;
      }

      return false;
    } catch (e) {
      debugPrint('خطأ في مقارنة الإصدارات: $e');
      return false;
    }
  }

  static List<int> _extractVersionNumbers(String version) {
    return version
        .split(RegExp(r'[^0-9]+'))
        .where((part) => part.isNotEmpty)
        .map(int.tryParse)
        .whereType<int>()
        .toList();
  }

  static int _extractBuildNumber(String version) {
    if (!version.contains('+')) return 0;
    final parts = version.split('+');
    if (parts.length > 1) {
      return int.tryParse(parts[1].trim()) ?? 0;
    }
    return 0;
  }

  /// الاتصال بـ GitHub API وجلب بيانات آخر إصدار متوفر
  static Future<AppUpdateInfo> fetchLatestRelease({
    http.Client? client,
    bool bypassCache = false,
  }) async {
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version.trim();
    final currentVersionCode = int.tryParse(packageInfo.buildNumber) ?? 0;
    final prefs = await SharedPreferences.getInstance();
    final cachedJson = prefs.getString(_cachedReleasePrefKey);

    if (!bypassCache && cachedJson != null) {
      try {
        final cached = jsonDecode(cachedJson) as Map<String, dynamic>;
        final cachedAt = DateTime.tryParse(cached['cachedAt']?.toString() ?? '');
        if (cachedAt != null &&
            DateTime.now().difference(cachedAt) < const Duration(minutes: 30)) {
          final release = Map<String, dynamic>.from(cached['release'] as Map);
          final manifest = cached['manifest'] == null
              ? null
              : Map<String, dynamic>.from(cached['manifest'] as Map);
          final info = parseReleaseData(
            release,
            manifestData: manifest,
            currentVersion: currentVersion,
            currentVersionCode: currentVersionCode,
          );
          lastUpdateInfo = info;
          return info;
        }
      } on FormatException catch (error) {
        debugPrint('بيانات التحديث المخزنة مؤقتاً غير صالحة: $error');
      } on TypeError catch (error) {
        debugPrint('تعذر قراءة بيانات التحديث المخزنة: $error');
      }
    }

    Map<String, dynamic>? latestReleaseData;
    Map<String, dynamic>? manifestData;
    final apiClient = client ?? http.Client();
    final ownsClient = client == null;
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': _userAgent,
    };

    try {
      final latestUri = UpdateConfig.latestReleaseApiUrl;
      final response = await apiClient
          .get(latestUri, headers: headers)
          .timeout(UpdateConfig.requestTimeout);

      if (response.statusCode == HttpStatus.ok) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> &&
            decoded['tag_name'] != null &&
            decoded['draft'] != true &&
            decoded['prerelease'] != true) {
          latestReleaseData = decoded;
        }
      } else if (response.statusCode == HttpStatus.notFound) {
        final releasesUri = Uri.https(
          'api.github.com',
          '/repos/$githubOwner/$primaryRepo/releases',
        );
        final releasesResponse = await apiClient
            .get(releasesUri, headers: headers)
            .timeout(UpdateConfig.requestTimeout);
        if (releasesResponse.statusCode == HttpStatus.notFound) {
          throw const NoPublishedReleaseException();
        }
        if (releasesResponse.statusCode != HttpStatus.ok) {
          throw HttpException(
            'GitHub API returned status ${releasesResponse.statusCode}.',
            uri: releasesUri,
          );
        }
        final releases = jsonDecode(releasesResponse.body);
        if (releases is List) {
          for (final item in releases) {
            if (item is Map &&
                item['draft'] != true &&
                item['prerelease'] != true &&
                item['tag_name'] != null) {
              latestReleaseData = Map<String, dynamic>.from(item);
              break;
            }
          }
        }
      } else {
        throw HttpException(
          'GitHub API returned status ${response.statusCode}.',
          uri: latestUri,
        );
      }

      if (latestReleaseData != null) {
        final assets = latestReleaseData['assets'];
        if (assets is List) {
          for (final asset in assets) {
            if (asset is Map &&
                asset['name'].toString().toLowerCase() ==
                    UpdateConfig.manifestAssetName) {
              final manifestUrl = Uri.tryParse(
                (asset['browser_download_url'] ?? '').toString(),
              );
              if (manifestUrl == null ||
                  manifestUrl.scheme != 'https' ||
                  manifestUrl.host != 'github.com') {
                throw const FormatException('رابط ملف بيانات التحديث غير صالح.');
              }
              final manifestResponse = await apiClient
                  .get(manifestUrl, headers: {
                    'User-Agent': _userAgent,
                    'Accept': 'application/octet-stream',
                  })
                  .timeout(UpdateConfig.requestTimeout);
              if (manifestResponse.statusCode != HttpStatus.ok) {
                throw HttpException(
                  'تعذر تنزيل ملف بيانات التحديث (HTTP ${manifestResponse.statusCode}).',
                  uri: manifestUrl,
                );
              }
              final decodedManifest = jsonDecode(manifestResponse.body);
              if (decodedManifest is! Map<String, dynamic>) {
                throw const FormatException('صيغة ملف بيانات التحديث غير صالحة.');
              }
              manifestData = decodedManifest;
              break;
            }
          }
        }
      }
    } finally {
      if (ownsClient) apiClient.close();
    }

    if (latestReleaseData == null) {
      throw const NoPublishedReleaseException();
    }

    final info = parseReleaseData(
      latestReleaseData,
      manifestData: manifestData,
      currentVersion: currentVersion,
      currentVersionCode: currentVersionCode,
    );
    lastUpdateInfo = info;
    lastCheckedAtNotifier.value = DateTime.now();
    try {
      await prefs.setString(
        _lastCheckedPrefKey,
        lastCheckedAtNotifier.value!.toIso8601String(),
      );
      await prefs.setString(
        _cachedReleasePrefKey,
        jsonEncode({
          'cachedAt': lastCheckedAtNotifier.value!.toIso8601String(),
          'release': latestReleaseData,
          'manifest': manifestData,
        }),
      );
    } catch (error) {
      debugPrint('تعذر حفظ بيانات التحديث في الذاكرة المؤقتة: $error');
    }
    return info;
  }

  /// تحليل ومعالجة بيانات الإصدار واختيار المرفق المناسب لنظام التشغيل
  static AppUpdateInfo parseReleaseData(
    Map<String, dynamic> data, {
    Map<String, dynamic>? manifestData,
    String? currentVersion,
    int currentVersionCode = 0,
    bool? isWindowsOverride,
    bool? isAndroidOverride,
  }) {
    final curVer = (currentVersion ?? '1.0.0').trim();
    final String tagName = (data['tag_name'] ?? '').toString().trim();
    final String releaseName = (data['name'] ?? tagName).toString().trim();
    final String body = (data['body'] ?? '').toString().trim();
    final String htmlUrl = (data['html_url'] ?? '').toString().trim();

    DateTime? publishedAt;
    if (data['published_at'] != null) {
      publishedAt = DateTime.tryParse(data['published_at'].toString());
    }

    final List assets = data['assets'] as List? ?? [];
    Map<String, dynamic>? selectedAsset;
    String? expectedSha256;
    final shaMatch = RegExp(
      r'sha256[:\s=]+([a-fA-F0-9]{64})',
      caseSensitive: false,
    ).firstMatch(body);
    if (shaMatch != null) expectedSha256 = shaMatch.group(1);

    final isWindows = isWindowsOverride ?? (!kIsWeb && Platform.isWindows);
    final isAndroid = isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

    Map<String, dynamic>? findAsset(bool Function(String name) predicate) {
      for (final asset in assets) {
        if (asset is Map) {
          final casted = Map<String, dynamic>.from(asset);
          final name = (casted['name'] ?? '').toString().toLowerCase();
          if (predicate(name)) return casted;
        }
      }
      return null;
    }

    if (isWindows) {
      selectedAsset =
          findAsset((name) => name.endsWith('.exe')) ??
          findAsset((name) => name.endsWith('.zip')) ??
          findAsset((name) => name.endsWith('.msi'));
    } else if (isAndroid) {
      selectedAsset = findAsset((name) => name.endsWith('.apk'));
    } else if (assets.isNotEmpty && assets.first is Map) {
      selectedAsset = Map<String, dynamic>.from(assets.first as Map);
    }

    String downloadUrl = '';
    String? assetApiUrl;
    String? assetName;
    int? fileSizeBytes;
    if (selectedAsset != null) {
      downloadUrl = (selectedAsset['browser_download_url'] ?? '').toString();
      assetApiUrl = (selectedAsset['url'] ?? '').toString();
      assetName = selectedAsset['name']?.toString();
      fileSizeBytes = int.tryParse(selectedAsset['size']?.toString() ?? '');
      final digest = selectedAsset['digest']?.toString();
      if (digest != null && digest.startsWith('sha256:')) {
        expectedSha256 = digest.substring(7).trim();
      }
    }

    var title = releaseName.isNotEmpty
        ? releaseName
        : 'إصدار ${cleanVersion(tagName)}';
    var description = body;
    var releaseNotesList = <String>[];
    var minimumSupportedVersion = '0.0.0';
    var forceUpdate = false;
    int? versionCode;
    var hasManifest = false;

    if (manifestData != null) {
      final manifestVersion = manifestData['version']?.toString().trim() ?? '';
      final manifestCode = int.tryParse(
        manifestData['versionCode']?.toString() ?? '',
      );
      final manifestMinimum =
          manifestData['minimumSupportedVersion']?.toString().trim() ?? '';
      final sha = manifestData['sha256']?.toString().trim();
      if (!_isVersionLabel(manifestVersion) ||
          cleanVersion(manifestVersion) != cleanVersion(tagName) ||
          manifestCode == null ||
          manifestCode <= 0 ||
          !_isVersionLabel(manifestMinimum)) {
        throw const FormatException(
          'بيانات الإصدار في update.json غير متطابقة أو غير مكتملة.',
        );
      }
      if (sha != null &&
          sha.isNotEmpty &&
          !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha)) {
        throw const FormatException('بصمة SHA-256 في update.json غير صالحة.');
      }
      final manifestForceUpdate = manifestData['forceUpdate'];
      if (manifestForceUpdate != null && manifestForceUpdate is! bool) {
        throw const FormatException(
          'قيمة forceUpdate في update.json يجب أن تكون true أو false.',
        );
      }
      final notes = manifestData['releaseNotes'];
      if (notes != null &&
          (notes is! List || notes.any((note) => note is! String))) {
        throw const FormatException('قائمة releaseNotes في update.json غير صالحة.');
      }

      final platformUrl = isWindows
          ? manifestData['windowsUrl']?.toString()
          : (isAndroid ? manifestData['apkUrl']?.toString() : null);
      if (platformUrl != null && platformUrl.trim().isNotEmpty) {
        final uri = Uri.tryParse(platformUrl.trim());
        if (uri == null ||
            uri.scheme != 'https' ||
            uri.host != 'github.com' ||
            !uri.path.contains('/releases/download/')) {
          throw const FormatException(
            'رابط ملف التحديث يجب أن يكون من GitHub Releases عبر HTTPS.',
          );
        }
        downloadUrl = platformUrl.trim();
      }
      final manifestSha = isWindows
          ? manifestData['windowsSha256']?.toString().trim()
          : sha;
      if (manifestSha != null && manifestSha.isNotEmpty) {
        if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(manifestSha)) {
          throw const FormatException('بصمة الملف غير صالحة في update.json.');
        }
        expectedSha256 = manifestSha;
      }
      versionCode = manifestCode;
      minimumSupportedVersion = cleanVersion(manifestMinimum);
      forceUpdate = manifestForceUpdate as bool? ?? false;
      final manifestTitle = manifestData['title']?.toString().trim() ?? '';
      if (manifestTitle.isNotEmpty) title = manifestTitle;
      final manifestDescription =
          manifestData['description']?.toString().trim() ?? '';
      if (manifestDescription.isNotEmpty) description = manifestDescription;
      if (notes is List) releaseNotesList = notes.cast<String>();
      hasManifest = true;
      if (selectedAsset == null && downloadUrl.isNotEmpty) {
        final pathSegments = Uri.parse(downloadUrl).pathSegments;
        assetName = pathSegments.isEmpty ? null : pathSegments.last;
      }
    }

    if (downloadUrl.isEmpty) {
      downloadUrl = htmlUrl.isNotEmpty ? htmlUrl : releasesUrl;
    }

    final version = cleanVersion(tagName);
    final versionIsNewer = isNewerVersion(curVer, version);
    final sameVersion =
        !versionIsNewer && !isNewerVersion(version, curVer);
    final hasUpdate = hasManifest
        ? versionCode! > currentVersionCode && (versionIsNewer || sameVersion)
        : versionIsNewer;

    return AppUpdateInfo(
      tagName: tagName,
      version: version,
      title: title,
      releaseNotes: releaseNotesList.isNotEmpty
          ? releaseNotesList.map((note) => '• $note').join('\n')
          : body,
      htmlUrl: htmlUrl.isNotEmpty ? htmlUrl : releasesUrl,
      downloadUrl: downloadUrl,
      assetApiUrl: assetApiUrl,
      assetName: assetName,
      fileSizeBytes: fileSizeBytes,
      publishedAt: publishedAt,
      currentVersion: curVer,
      versionCode: versionCode,
      currentVersionCode: currentVersionCode,
      minimumSupportedVersion: hasManifest ? minimumSupportedVersion : null,
      forceUpdate: forceUpdate,
      description: description,
      releaseNotesList: releaseNotesList,
      hasUpdate: hasUpdate,
      expectedSha256: expectedSha256,
      hasManifest: hasManifest,
    );
  }

  static bool _isVersionLabel(String version) =>
      RegExp(r'^v?\d+\.\d+\.\d+$').hasMatch(version);

  /// فتح صفحة الإصدارات الرسمية للتطبيق على GitHub في المتصفح
  static Future<bool> openReleasesPage(
    BuildContext context, {
    String? url,
  }) => _openExternalUrl(
    context,
    url?.trim().isNotEmpty == true ? url!.trim() : releasesUrl,
    description: 'صفحة التحديثات',
  );

  static Future<bool> openDownloadUrl(
    BuildContext context, {
    required String url,
  }) => _openExternalUrl(
    context,
    url.trim(),
    description: 'رابط تنزيل التحديث',
  );

  static Future<bool> _openExternalUrl(
    BuildContext context,
    String target, {
    required String description,
  }) async {
    final uri = Uri.tryParse(target);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) {
      if (context.mounted) {
        _showSnackBar(context, '$description غير صالح.', isError: true);
      }
      return false;
    }

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        _showSnackBar(
          context,
          'تعذر فتح $description في المتصفح.',
          isError: true,
        );
      }
      return launched;
    } catch (e) {
      if (context.mounted) {
        _showSnackBar(
          context,
          'حدث خطأ أثناء فتح $description: $e',
          isError: true,
        );
      }
      return false;
    }
  }

  /// الدالة الرئيسية للتحقق وتنبيه المستخدم
  static Future<void> checkAndPromptUpdate(
    BuildContext context, {
    bool isManual = false,
    http.Client? client,
  }) async {
    if ((!isManual && !autoCheckEnabledNotifier.value) || _checkInProgress) {
      return;
    }
    _checkInProgress = true;
    try {
      final info = await fetchLatestRelease(
        client: client,
        bypassCache: isManual,
      );

      if (!context.mounted) return;

      if (info.hasUpdate) {
        if (info.expectedSha256 == null ||
            info.expectedSha256!.isEmpty ||
            (!kIsWeb && Platform.isAndroid && info.versionCode == null)) {
          _showSnackBar(
            context,
            'بيانات الإصدار غير مكتملة؛ يلزم نشر بصمة SHA-256 ورقم versionCode قبل التثبيت.',
            isError: true,
          );
          return;
        }
        final prefs = await SharedPreferences.getInstance();
        final dismissedVersion = prefs.getString(_dismissedVersionPrefKey);
        if (!isManual &&
            !info.isMandatory &&
            dismissedVersion == info.version) {
          return;
        }
        if (info.assetName == null || info.downloadUrl == info.htmlUrl) {
          _showSnackBar(
            context,
            'يتوفر إصدار أحدث، لكن ملف التحديث غير مرفق في المستودع.',
            isError: true,
          );
          return;
        }

        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => UpdateDialog(
            updateInfo: info,
            onRemindLater: info.isMandatory
                ? null
                : () async {
                    await prefs.setString(
                      _dismissedVersionPrefKey,
                      info.version,
                    );
                    await _recordReleaseVersion(info.version);
                  },
          ),
        );
      } else {
        if (isManual) {
          _showSnackBar(
            context,
            'التطبيق محدث إلى آخر إصدار (v${info.currentVersion}).',
            isSuccess: true,
          );
        }
      }
    } on NoPublishedReleaseException {
      if (isManual && context.mounted) {
        _showSnackBar(
          context,
          'التحديث غير متوفر حالياً.',
        );
      }
    } on SocketException {
      if (isManual && context.mounted) {
        _showSnackBar(
          context,
          'تعذر الاتصال بالإنترنت للتحقق من التحديثات.',
          isError: true,
        );
      }
    } on TimeoutException {
      if (isManual && context.mounted) {
        _showSnackBar(
          context,
          'انتهت مهلة الاتصال بالخادم. يرجى التحقق من جودة الإنترنت.',
          isError: true,
        );
      }
    } catch (e) {
      debugPrint('خطأ أثناء فحص التحديثات: $e');
      if (isManual && context.mounted) {
        _showSnackBar(
          context,
          'تعذر التحقق من التحديثات حالياً. يرجى المحاولة لاحقاً.',
          isError: true,
        );
      }
    } finally {
      _checkInProgress = false;
    }
  }

  static Future<List<String>> loadReleaseHistory() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_releaseHistoryPrefKey) ?? const [];
  }

  static Future<void> _recordReleaseVersion(String version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final versions = prefs.getStringList(_releaseHistoryPrefKey) ?? <String>[];
      versions.remove(version);
      versions.insert(0, version);
      await prefs.setStringList(
        _releaseHistoryPrefKey,
        versions.take(10).toList(),
      );
    } catch (error) {
      debugPrint('تعذر حفظ سجل تحديث التطبيق: $error');
    }
  }

  static void _showSnackBar(
    BuildContext context,
    String message, {
    bool isSuccess = false,
    bool isError = false,
  }) {
    final bgColor = isError
        ? const Color(0xFFEF4444)
        : (isSuccess ? const Color(0xFF10B981) : const Color(0xFF3B82F6));

    final icon = isError
        ? Icons.error_outline_rounded
        : (isSuccess ? Icons.check_circle_rounded : Icons.info_outline_rounded);

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        backgroundColor: bgColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        duration: const Duration(seconds: 4),
      ),
    );
  }
}

/// محرك تنزيل وتثبيت التحديثات داخل التطبيق
class UpdateDownloader {
  final AppUpdateInfo updateInfo;
  final ValueNotifier<DownloadProgress> progressNotifier =
      ValueNotifier<DownloadProgress>(DownloadProgress());

  static const MethodChannel _androidUpdateChannel = MethodChannel(
    'com.sudatel.app/update',
  );
  static bool _downloadInProgress = false;
  CancelToken? _cancelToken;
  Dio? _dio;
  File? _targetFile;
  bool _isCancelled = false;

  UpdateDownloader({required this.updateInfo});

  /// بدء تنزيل ملف التحديث
  Future<void> startDownload() async {
    if (kIsWeb) {
      progressNotifier.value = DownloadProgress(
        status: UpdateStatus.error,
        errorMessage: 'التنزيل التلقائي للتحديثات غير متاح في نسخة الويب.',
      );
      return;
    }
    if (_downloadInProgress) return;
    if (updateInfo.expectedSha256 == null ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(updateInfo.expectedSha256!)) {
      progressNotifier.value = DownloadProgress(
        status: UpdateStatus.error,
        errorMessage: 'تعذر التحقق من التحديث؛ لا توجد بصمة SHA-256 صالحة.',
      );
      return;
    }

    _downloadInProgress = true;
    _isCancelled = false;
    progressNotifier.value = DownloadProgress(
      status: UpdateStatus.downloading,
      totalBytes: updateInfo.fileSizeBytes ?? 0,
    );

    try {
      final tempDir = await getTemporaryDirectory();
      final updateDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}updates',
      );
      if (!await updateDir.exists()) {
        await updateDir.create(recursive: true);
      }

      final remoteFileName = updateInfo.assetName
          ?.replaceAll('\\', '/')
          .split('/')
          .last;
      final fileName =
          (remoteFileName == null || remoteFileName.isEmpty
              ? null
              : remoteFileName) ??
          (Platform.isWindows
              ? 'Daleel_AlMawaqi_Update_${updateInfo.version}.exe'
              : 'Daleel_AlMawaqi_Update_${updateInfo.version}.apk');
      _targetFile = File('${updateDir.path}${Platform.pathSeparator}$fileName');
      final partialFile = File('${_targetFile!.path}.part');

      if (await _targetFile!.exists()) {
        final existingSize = await _targetFile!.length();
        if (updateInfo.fileSizeBytes != null &&
            existingSize == updateInfo.fileSizeBytes) {
          final isVerified = await _verifyFileIntegrity(_targetFile!);
          if (isVerified) {
            progressNotifier.value = DownloadProgress(
              downloadedBytes: existingSize,
              totalBytes: existingSize,
              percentage: 100.0,
              status: UpdateStatus.readyToInstall,
              savedFilePath: _targetFile!.path,
            );
            return;
          }
        }
        await _targetFile!.delete();
      }

      if (await partialFile.exists() && updateInfo.fileSizeBytes != null) {
        final partialSize = await partialFile.length();
        if (partialSize == updateInfo.fileSizeBytes &&
            await _verifyFileIntegrity(partialFile)) {
          await partialFile.rename(_targetFile!.path);
          await UpdateService._recordReleaseVersion(updateInfo.version);
          progressNotifier.value = DownloadProgress(
            downloadedBytes: partialSize,
            totalBytes: partialSize,
            percentage: 100,
            status: UpdateStatus.readyToInstall,
            savedFilePath: _targetFile!.path,
          );
          return;
        }
        if (partialSize >= updateInfo.fileSizeBytes!) {
          await partialFile.delete();
        }
      }

      final resumedBytes = await partialFile.exists()
          ? await partialFile.length()
          : 0;
      _dio = Dio(
        BaseOptions(
          connectTimeout: UpdateConfig.requestTimeout,
          receiveTimeout: const Duration(minutes: 5),
          headers: {'User-Agent': UpdateService._userAgent},
        ),
      );
      _cancelToken = CancelToken();
      final stopwatch = Stopwatch()..start();
      Response<dynamic> response;
      try {
        response = await _dio!.download(
          updateInfo.downloadUrl,
          partialFile.path,
          cancelToken: _cancelToken,
          deleteOnError: false,
          fileAccessMode: resumedBytes > 0
              ? FileAccessMode.append
              : FileAccessMode.write,
          options: Options(
            headers: resumedBytes > 0
                ? {'Range': 'bytes=$resumedBytes-'}
                : const {},
          ),
          onReceiveProgress: (received, total) {
            final downloaded = resumedBytes + received;
            final expectedTotal = updateInfo.fileSizeBytes ??
                (total > 0 ? resumedBytes + total : 0);
            final speed = stopwatch.elapsedMilliseconds > 0
                ? downloaded / (stopwatch.elapsedMilliseconds / 1000)
                : 0.0;
            progressNotifier.value = DownloadProgress(
              downloadedBytes: downloaded,
              totalBytes: expectedTotal,
              percentage: expectedTotal > 0
                  ? (downloaded / expectedTotal * 100).clamp(0.0, 100.0)
                  : 0,
              speedBytesPerSec: speed,
              remainingTime: speed > 0 && expectedTotal > downloaded
                  ? Duration(seconds: ((expectedTotal - downloaded) / speed).round())
                  : null,
              status: UpdateStatus.downloading,
            );
          },
        );
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) rethrow;
        if (error.response?.statusCode != HttpStatus.requestedRangeNotSatisfiable ||
            resumedBytes == 0) {
          rethrow;
        }
        await partialFile.delete();
        response = await _dio!.download(
          updateInfo.downloadUrl,
          partialFile.path,
          cancelToken: _cancelToken,
          deleteOnError: false,
          onReceiveProgress: (received, total) {
            final expectedTotal = updateInfo.fileSizeBytes ?? total;
            progressNotifier.value = DownloadProgress(
              downloadedBytes: received,
              totalBytes: expectedTotal,
              percentage: expectedTotal > 0
                  ? (received / expectedTotal * 100).clamp(0.0, 100.0)
                  : 0,
              status: UpdateStatus.downloading,
            );
          },
        );
      }

      if (resumedBytes > 0 && response.statusCode == HttpStatus.ok) {
        await partialFile.delete();
        await _dio!.download(
          updateInfo.downloadUrl,
          partialFile.path,
          cancelToken: _cancelToken,
          deleteOnError: false,
          onReceiveProgress: (received, total) {
            final expectedTotal = updateInfo.fileSizeBytes ?? total;
            progressNotifier.value = DownloadProgress(
              downloadedBytes: received,
              totalBytes: expectedTotal,
              percentage: expectedTotal > 0
                  ? (received / expectedTotal * 100).clamp(0.0, 100.0)
                  : 0,
              status: UpdateStatus.downloading,
            );
          },
        );
      }

      if (_isCancelled) {
        progressNotifier.value = DownloadProgress(status: UpdateStatus.cancelled);
        return;
      }

      final receivedBytes = await partialFile.length();
      final expectedBytes = updateInfo.fileSizeBytes;
      if (expectedBytes != null && receivedBytes != expectedBytes) {
        throw const FormatException('حجم الملف المحمّل لا يطابق الحجم المنشور.');
      }
      progressNotifier.value = DownloadProgress(
        downloadedBytes: receivedBytes,
        totalBytes: expectedBytes ?? receivedBytes,
        percentage: 100.0,
        status: UpdateStatus.verifying,
      );

      if (!await _verifyFileIntegrity(partialFile)) {
        await partialFile.delete();
        throw const FormatException(
          'فشل التحقق من بصمة SHA-256؛ تم رفض الملف المحمّل.',
        );
      }
      if (Platform.isAndroid) {
        final header = await partialFile.openRead(0, 4).first;
        if (header.length < 4 ||
            header[0] != 0x50 ||
            header[1] != 0x4b ||
            header[2] != 0x03 ||
            header[3] != 0x04) {
          await partialFile.delete();
          throw const FormatException('الملف الذي تم تنزيله ليس حزمة APK صالحة.');
        }
      }
      if (await _targetFile!.exists()) await _targetFile!.delete();
      await partialFile.rename(_targetFile!.path);
      await UpdateService._recordReleaseVersion(updateInfo.version);
      progressNotifier.value = DownloadProgress(
        downloadedBytes: receivedBytes,
        totalBytes: expectedBytes ?? receivedBytes,
        percentage: 100.0,
        status: UpdateStatus.readyToInstall,
        savedFilePath: _targetFile!.path,
      );
    } catch (e) {
      if (_isCancelled || (e is DioException && CancelToken.isCancel(e))) {
        progressNotifier.value = DownloadProgress(status: UpdateStatus.cancelled);
        return;
      }
      debugPrint('خطأ أثناء تنزيل التحديث: $e');
      progressNotifier.value = DownloadProgress(
        status: UpdateStatus.error,
        errorMessage: 'تعذر تنزيل التحديث أو التحقق منه. تحقق من الاتصال ثم أعد المحاولة.',
      );
    } finally {
      _dio?.close();
      _downloadInProgress = false;
    }
  }

  /// إلغاء التنزيل مع إبقاء الجزء المكتمل لاستكماله عند إعادة المحاولة.
  Future<void> cancelDownload() async {
    _isCancelled = true;
    _cancelToken?.cancel('Cancelled by the user');
    progressNotifier.value = DownloadProgress(status: UpdateStatus.cancelled);
  }

  /// التحقق من سلامة الملف باستخدام SHA-256
  Future<bool> _verifyFileIntegrity(File file) async {
    if (!await file.exists()) return false;
    if (updateInfo.expectedSha256 == null ||
        updateInfo.expectedSha256!.isEmpty) {
      return false;
    }

    try {
      final stream = file.openRead();
      final digest = await sha256.bind(stream).first;
      final calculatedSha256 = digest.toString().toLowerCase().trim();
      final expected = updateInfo.expectedSha256!.toLowerCase().trim();
      return calculatedSha256 == expected;
    } catch (e) {
      debugPrint('خطأ أثناء حساب SHA-256: $e');
      return false;
    }
  }

  /// تثبيت التحديث حسب نظام التشغيل الحالي
  Future<void> installUpdate(BuildContext context) async {
    if (kIsWeb) {
      progressNotifier.value = DownloadProgress(
        status: UpdateStatus.error,
        errorMessage: 'تثبيت التحديث غير متاح في نسخة الويب.',
      );
      return;
    }

    final filePath = progressNotifier.value.savedFilePath ?? _targetFile?.path;
    if (filePath == null || !await File(filePath).exists()) {
      progressNotifier.value = DownloadProgress(
        status: UpdateStatus.error,
        errorMessage: 'لم يتم العثور على ملف التحديث للتثبيت.',
      );
      return;
    }

    progressNotifier.value = DownloadProgress(
      percentage: 100.0,
      status: UpdateStatus.installing,
      savedFilePath: filePath,
    );

    try {
      if (Platform.isWindows) {
        // تشغيل مثبت ويندوز
        final file = File(filePath);
        if (filePath.toLowerCase().endsWith('.exe')) {
          await Process.start(file.path, [], mode: ProcessStartMode.detached);
          // إعطاء مهلة قصيرة لإطلاق العملية ثم إغلاق التطبيق
          await Future.delayed(const Duration(milliseconds: 600));
          exit(0);
        } else {
          // ملف مضغوط أو امتداد آخر
          await OpenFilex.open(file.path);
        }
      } else if (Platform.isAndroid) {
        final validation = await _androidUpdateChannel.invokeMapMethod<String, dynamic>(
          'validateApk',
          {
            'path': filePath,
            'versionCode': updateInfo.versionCode,
          },
        );
        if (validation?['valid'] != true) {
          final reason = switch (validation?['reason']) {
            'application_id_mismatch' => 'معرف التطبيق لا يطابق النسخة المثبتة.',
            'version_code_mismatch' => 'رقم إصدار APK غير صحيح أو ليس أحدث من النسخة الحالية.',
            'signature_mismatch' => 'توقيع APK لا يطابق توقيع التطبيق المثبت.',
            _ => 'تعذر التحقق من صلاحية ملف APK.',
          };
          progressNotifier.value = DownloadProgress(
            status: UpdateStatus.error,
            errorMessage: reason,
            savedFilePath: filePath,
          );
          return;
        }
        final canInstall = await _androidUpdateChannel.invokeMethod<bool>(
              'canRequestInstallPackages',
            ) ??
            false;
        if (!canInstall) {
          final openSettings = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('السماح بالتثبيت'),
              content: const Text(
                'يتطلب Android السماح لهذا المصدر بتثبيت التحديث. ستفتح إعدادات النظام الرسمية، ويمكنك الرجوع دون تثبيت.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('لاحقاً'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('فتح الإعدادات'),
                ),
              ],
            ),
          );
          if (openSettings == true) {
            await _androidUpdateChannel.invokeMethod<void>(
              'openInstallPermissionSettings',
            );
          }
          progressNotifier.value = DownloadProgress(
            status: UpdateStatus.readyToInstall,
            percentage: 100,
            savedFilePath: filePath,
          );
          return;
        }

        final result = await OpenFilex.open(
          filePath,
          type: 'application/vnd.android.package-archive',
        );

        if (result.type != ResultType.done) {
          progressNotifier.value = DownloadProgress(
            status: UpdateStatus.error,
            errorMessage: 'تعذر فتح مثبت التطبيقات: ${result.message}',
            savedFilePath: filePath,
          );
        } else {
          progressNotifier.value = DownloadProgress(
            percentage: 100.0,
            status: UpdateStatus.readyToInstall,
            savedFilePath: filePath,
          );
        }
      } else {
        // أنظمة أخرى
        await OpenFilex.open(filePath);
      }
    } catch (e) {
      debugPrint('خطأ أثناء تثبيت التحديث: $e');
      progressNotifier.value = DownloadProgress(
        status: UpdateStatus.error,
        errorMessage: 'حدث خطأ أثناء محاولة التثبيت: $e',
        savedFilePath: filePath,
      );
    }
  }
}

/// دالة مساعدة لتوفير التوافق الكامل مع الكود السابق في HomeScreen
Future<bool> checkUpdate(BuildContext context, {bool manual = false}) async {
  await UpdateService.checkAndPromptUpdate(context, isManual: manual);
  return true;
}
