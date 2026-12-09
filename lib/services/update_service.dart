import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/update_dialog.dart';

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
  final bool hasUpdate;
  final String? expectedSha256;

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
    required this.hasUpdate,
    this.expectedSha256,
  });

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
          'https://github.com/${UpdateService.githubOwner}/${UpdateService.primaryRepo}/releases/tag/',
        )) {
      return htmlUrl;
    }
    if (tagName.isNotEmpty) {
      return '${UpdateService.releasesUrl}/tag/$tagName';
    }
    return htmlUrl.isNotEmpty ? htmlUrl : UpdateService.releasesUrl;
  }
}

class NoPublishedReleaseException implements Exception {
  const NoPublishedReleaseException();
}

/// خدمة متكاملة لإدارة وفحص وتنزيل تحديثات التطبيق تلقائياً من GitHub
class UpdateService {
  // المستودع الرسمي الرئيسي والمستودعات البديلة
  static const String githubOwner = 'IbrIx-ibra7im';
  static const String primaryRepo = 'flutter_application_sudatel';
  static const String releasesUrl =
      'https://github.com/$githubOwner/$primaryRepo/releases';
  static const String _userAgent = 'DaleelAlMawaqi-Updater';
  static const List<String> githubRepos = [primaryRepo, 'dawami-sd'];

  // مفاتيح التخزين المحلي
  static const String _settingsBoxName = 'app_settings_box';
  static const String _autoCheckPrefKey = 'app_auto_check_updates_v1';
  static const String _tokenPrefKey = 'app_custom_github_token_v1';

  // منبه حالة التحقق التلقائي عند فتح التطبيق
  static final ValueNotifier<bool> autoCheckEnabledNotifier =
      ValueNotifier<bool>(true);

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
    } catch (e) {
      debugPrint('خطأ في تهيئة إعدادات التحديثات: $e');
    }
  }

  /// الحصول على رمز GitHub المعتمد
  static Future<String> getGithubToken() async {
    try {
      if (Hive.isBoxOpen(_settingsBoxName)) {
        final custom = Hive.box(_settingsBoxName).get(_tokenPrefKey) as String?;
        if (custom != null && custom.trim().isNotEmpty) return custom.trim();
      }
      final prefs = await SharedPreferences.getInstance();
      final custom = prefs.getString(_tokenPrefKey);
      if (custom != null && custom.trim().isNotEmpty) return custom.trim();
    } catch (_) {}
    return '';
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
    String? customToken,
    http.Client? client,
  }) async {
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version.trim();
    final token = customToken ?? await getGithubToken();

    Map<String, dynamic>? latestReleaseData;
    String matchedRepo = primaryRepo;
    final apiClient = client ?? http.Client();
    final ownsClient = client == null;
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': _userAgent,
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };

    try {
      for (final repo in githubRepos) {
        final latestUri = Uri.https(
          'api.github.com',
          '/repos/$githubOwner/$repo/releases/latest',
        );
        final response = await apiClient
            .get(latestUri, headers: headers)
            .timeout(const Duration(seconds: 12));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic> &&
              decoded['tag_name'] != null) {
            latestReleaseData = decoded;
            matchedRepo = repo;
            break;
          }
          continue;
        }

        if (response.statusCode != 404) {
          throw HttpException(
            'GitHub API returned status ${response.statusCode}.',
            uri: latestUri,
          );
        }

        final releasesUri = Uri.https(
          'api.github.com',
          '/repos/$githubOwner/$repo/releases',
        );
        final releasesResponse = await apiClient
            .get(releasesUri, headers: headers)
            .timeout(const Duration(seconds: 12));

        if (releasesResponse.statusCode == 404) {
          continue;
        }
        if (releasesResponse.statusCode != 200) {
          throw HttpException(
            'GitHub API returned status ${releasesResponse.statusCode}.',
            uri: releasesUri,
          );
        }

        final releases = jsonDecode(releasesResponse.body);
        if (releases is List && releases.isNotEmpty && releases.first is Map) {
          latestReleaseData = Map<String, dynamic>.from(releases.first as Map);
          matchedRepo = repo;
          break;
        }
      }
    } finally {
      if (ownsClient) apiClient.close();
    }

    if (latestReleaseData == null) {
      throw const NoPublishedReleaseException();
    }

    return parseReleaseData(
      latestReleaseData,
      currentVersion: currentVersion,
      matchedRepo: matchedRepo,
    );
  }

  /// تحليل ومعالجة بيانات الإصدار واختيار المرفق المناسب لنظام التشغيل
  static AppUpdateInfo parseReleaseData(
    Map<String, dynamic> data, {
    String? currentVersion,
    String? matchedRepo,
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

    // فحص المرفقات واختيار الأنسب لنظام التشغيل الحالي
    final List assets = data['assets'] as List? ?? [];
    Map<String, dynamic>? selectedAsset;

    // استخراج التوقيع SHA-256 إن وجد في تفاصيل الإصدار
    String? expectedSha256;
    final shaMatch = RegExp(
      r'sha256[:\s=]+([a-fA-F0-9]{64})',
      caseSensitive: false,
    ).firstMatch(body);
    if (shaMatch != null) {
      expectedSha256 = shaMatch.group(1);
    }

    final isWindows = isWindowsOverride ?? (!kIsWeb && Platform.isWindows);
    final isAndroid = isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

    Map<String, dynamic>? findAsset(bool Function(String name) predicate) {
      for (final a in assets) {
        if (a is Map) {
          final casted = Map<String, dynamic>.from(a);
          final name = (casted['name'] ?? '').toString().toLowerCase();
          if (predicate(name)) return casted;
        }
      }
      return null;
    }

    if (isWindows) {
      // الأولوية على ويندوز: 1) exe installer 2) exe 3) zip 4) msi
      selectedAsset =
          findAsset((name) => name.endsWith('.exe')) ??
          findAsset((name) => name.endsWith('.zip')) ??
          findAsset((name) => name.endsWith('.msi')) ??
          (assets.isNotEmpty && assets.first is Map
              ? Map<String, dynamic>.from(assets.first as Map)
              : null);
    } else if (isAndroid) {
      // الأولوية على أندرويد: apk
      selectedAsset =
          findAsset((name) => name.endsWith('.apk')) ??
          (assets.isNotEmpty && assets.first is Map
              ? Map<String, dynamic>.from(assets.first as Map)
              : null);
    } else {
      // المنصات الأخرى: نختار أول ملف متاح
      if (assets.isNotEmpty && assets.first is Map) {
        selectedAsset = Map<String, dynamic>.from(assets.first as Map);
      }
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

      // التحقق من وجود digest في الـ Asset
      final digest = selectedAsset['digest']?.toString();
      if (digest != null && digest.startsWith('sha256:')) {
        expectedSha256 = digest.substring(7).trim();
      }
    }

    // إذا لم يتوفر أي مرفق نضع رابط صفحة الإصدارات الرسمية
    if (downloadUrl.isEmpty) {
      downloadUrl = htmlUrl.isNotEmpty ? htmlUrl : releasesUrl;
    }

    final version = cleanVersion(tagName);
    final hasUpdate = isNewerVersion(curVer, tagName);

    return AppUpdateInfo(
      tagName: tagName,
      version: version,
      title: releaseName.isNotEmpty ? releaseName : 'إصدار $version',
      releaseNotes: body,
      htmlUrl: htmlUrl.isNotEmpty ? htmlUrl : releasesUrl,
      downloadUrl: downloadUrl,
      assetApiUrl: assetApiUrl,
      assetName: assetName,
      fileSizeBytes: fileSizeBytes,
      publishedAt: publishedAt,
      currentVersion: curVer,
      hasUpdate: hasUpdate,
      expectedSha256: expectedSha256,
    );
  }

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
    if (!isManual && !autoCheckEnabledNotifier.value) {
      return;
    }

    try {
      final info = await fetchLatestRelease(client: client);

      if (!context.mounted) return;

      if (info.hasUpdate) {
        if (info.assetName == null || info.downloadUrl == info.htmlUrl) {
          _showSnackBar(
            context,
            'يتوفر إصدار أحدث، لكن ملف التحديث غير مرفق في المستودع.',
            isError: true,
          );
          return;
        }

        // إظهار نافذة التحديث المنبثقة التفاعلية
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => UpdateDialog(updateInfo: info),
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
          'التحديث غير متوفر حالياً؛ لم يُنشر إصدار في مستودع GitHub.',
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
          'حدث خطأ أثناء فحص التحديثات: ${e.toString().replaceAll('Exception:', '').trim()}',
          isError: true,
        );
      }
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

  HttpClient? _httpClient;
  StreamSubscription<List<int>>? _streamSubscription;
  IOSink? _fileSink;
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

    _isCancelled = false;
    progressNotifier.value = DownloadProgress(
      status: UpdateStatus.downloading,
      totalBytes: updateInfo.fileSizeBytes ?? 0,
    );

    try {
      final token = await UpdateService.getGithubToken();
      final tempDir = await getTemporaryDirectory();
      final updateDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}updates',
      );
      if (!await updateDir.exists()) {
        await updateDir.create(recursive: true);
      }

      final fileName =
          updateInfo.assetName ??
          (Platform.isWindows
              ? 'Daleel_AlMawaqi_Update_${updateInfo.version}.exe'
              : 'Daleel_AlMawaqi_Update_${updateInfo.version}.apk');
      _targetFile = File('${updateDir.path}${Platform.pathSeparator}$fileName');

      // إذا كان الملف موجوداً ومطابقاً للحجم ومطابقاً للـ SHA-256، نتأكد منه مباشرة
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
        // حذف الملف غير المكتمل للبدء من جديد بنظافة
        await _targetFile!.delete();
      }

      _httpClient = HttpClient();
      _httpClient!.userAgent = UpdateService._userAgent;
      _httpClient!.connectionTimeout = const Duration(seconds: 15);

      // تحديد رابط التنزيل: إذا وجد assetApiUrl مع token نستخدمه، أو browser_download_url
      String currentUrl =
          (updateInfo.assetApiUrl != null &&
              updateInfo.assetApiUrl!.isNotEmpty &&
              token.isNotEmpty)
          ? updateInfo.assetApiUrl!
          : updateInfo.downloadUrl;

      HttpClientResponse? response;
      int redirectCount = 0;

      while (redirectCount < 5) {
        final uri = Uri.parse(currentUrl);
        final request = await _httpClient!.getUrl(uri);
        request.headers.set('User-Agent', UpdateService._userAgent);

        // إذا كان الطلب موجهاً إلى api.github.com نرسل Accept و Authorization
        if (uri.host.contains('github.com') &&
            !uri.host.contains('objects.githubusercontent.com')) {
          request.headers.set('Accept', 'application/octet-stream');
          if (token.isNotEmpty) {
            request.headers.set('Authorization', 'Bearer $token');
          }
        }

        response = await request.close();

        // معالجة التحويلات (Redirects)
        if (response.statusCode == HttpStatus.movedPermanently ||
            response.statusCode == HttpStatus.found ||
            response.statusCode == HttpStatus.seeOther ||
            response.statusCode == HttpStatus.temporaryRedirect) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          if (location != null && location.isNotEmpty) {
            currentUrl = location;
            redirectCount++;
            continue;
          }
        }
        break;
      }

      if (response == null || response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'فشل الاتصال بخادم التحديثات (كود الاستجابة: ${response?.statusCode})',
        );
      }

      final contentLength = response.contentLength > 0
          ? response.contentLength
          : (updateInfo.fileSizeBytes ?? 0);

      _fileSink = _targetFile!.openWrite();

      int receivedBytes = 0;
      int speedWindowBytes = 0;
      DateTime lastSpeedUpdate = DateTime.now();
      double currentSpeed = 0.0;

      final completer = Completer<void>();

      _streamSubscription = response.listen(
        (chunk) {
          if (_isCancelled) return;

          _fileSink!.add(chunk);
          receivedBytes += chunk.length;
          speedWindowBytes += chunk.length;

          final now = DateTime.now();
          final elapsedMs = now.difference(lastSpeedUpdate).inMilliseconds;

          if (elapsedMs >= 500) {
            currentSpeed = (speedWindowBytes / (elapsedMs / 1000.0));
            speedWindowBytes = 0;
            lastSpeedUpdate = now;

            Duration? remainingTime;
            if (currentSpeed > 0 && contentLength > receivedBytes) {
              final remainingBytes = contentLength - receivedBytes;
              final secondsLeft = (remainingBytes / currentSpeed).round();
              remainingTime = Duration(seconds: secondsLeft);
            }

            final pct = contentLength > 0
                ? (receivedBytes / contentLength) * 100.0
                : 0.0;

            progressNotifier.value = DownloadProgress(
              downloadedBytes: receivedBytes,
              totalBytes: contentLength,
              percentage: pct.clamp(0.0, 100.0),
              speedBytesPerSec: currentSpeed,
              remainingTime: remainingTime,
              status: UpdateStatus.downloading,
            );
          }
        },
        onDone: () async {
          await _fileSink?.flush();
          await _fileSink?.close();
          completer.complete();
        },
        onError: (err) {
          completer.completeError(err);
        },
        cancelOnError: true,
      );

      await completer.future;

      if (_isCancelled) {
        if (await _targetFile!.exists()) await _targetFile!.delete();
        progressNotifier.value = DownloadProgress(
          status: UpdateStatus.cancelled,
        );
        return;
      }

      // مرحلة التحقق من سلامة الملف
      progressNotifier.value = DownloadProgress(
        downloadedBytes: receivedBytes,
        totalBytes: contentLength,
        percentage: 100.0,
        status: UpdateStatus.verifying,
      );

      final isIntegrityValid = await _verifyFileIntegrity(_targetFile!);
      if (!isIntegrityValid) {
        if (await _targetFile!.exists()) await _targetFile!.delete();
        throw Exception(
          'فشل التحقق من سلامة الملف (SHA-256 Mismatch). الملف تالف أو غير موثوق.',
        );
      }

      // اكتمل التنزيل بنجاح وجاهز للتثبيت
      progressNotifier.value = DownloadProgress(
        downloadedBytes: receivedBytes,
        totalBytes: contentLength,
        percentage: 100.0,
        status: UpdateStatus.readyToInstall,
        savedFilePath: _targetFile!.path,
      );
    } catch (e) {
      if (_isCancelled) return;
      debugPrint('خطأ أثناء تنزيل التحديث: $e');
      progressNotifier.value = DownloadProgress(
        status: UpdateStatus.error,
        errorMessage: e
            .toString()
            .replaceAll('Exception:', '')
            .replaceAll('HttpException:', '')
            .trim(),
      );
    } finally {
      _httpClient?.close();
    }
  }

  /// إلغاء عملية التنزيل الجارية وحذف الملف المؤقت
  Future<void> cancelDownload() async {
    _isCancelled = true;
    await _streamSubscription?.cancel();
    await _fileSink?.close();
    _httpClient?.close();
    if (_targetFile != null && await _targetFile!.exists()) {
      try {
        await _targetFile!.delete();
      } catch (_) {}
    }
    progressNotifier.value = DownloadProgress(status: UpdateStatus.cancelled);
  }

  /// التحقق من سلامة الملف باستخدام SHA-256
  Future<bool> _verifyFileIntegrity(File file) async {
    if (!await file.exists()) return false;

    // إذا لم يتوفر كود SHA-256 متوقع، نتأكد على الأقل من سلامة الحجم
    if (updateInfo.expectedSha256 == null ||
        updateInfo.expectedSha256!.isEmpty) {
      if (updateInfo.fileSizeBytes != null && updateInfo.fileSizeBytes! > 0) {
        final actualSize = await file.length();
        return actualSize == updateInfo.fileSizeBytes;
      }
      return true;
    }

    try {
      final stream = file.openRead();
      final digest = await sha256.bind(stream).first;
      final calculatedSha256 = digest.toString().toLowerCase().trim();
      final expected = updateInfo.expectedSha256!.toLowerCase().trim();
      debugPrint('SHA256 المتوقع: $expected');
      debugPrint('SHA256 الفعلي: $calculatedSha256');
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
        // تثبيت حزمة أندرويد APK عبر OpenFilex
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
            status: UpdateStatus.completed,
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
