import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/update_dialog.dart';

/// نموذج بيانات معلومات التحديث من GitHub Releases
class AppUpdateInfo {
  final String tagName;
  final String version;
  final String title;
  final String releaseNotes;
  final String htmlUrl;
  final String apkUrl;
  final String? assetName;
  final int? fileSizeBytes;
  final DateTime? publishedAt;
  final String currentVersion;
  final bool hasUpdate;

  AppUpdateInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.releaseNotes,
    required this.htmlUrl,
    required this.apkUrl,
    this.assetName,
    this.fileSizeBytes,
    this.publishedAt,
    required this.currentVersion,
    required this.hasUpdate,
  });

  /// تنسيق حجم الملف للعرض باللغة العربية (ميجابايت / كيلوبايت)
  String get formattedFileSize {
    if (fileSizeBytes == null || fileSizeBytes! <= 0) return '';
    final mb = fileSizeBytes! / (1024 * 1024);
    if (mb >= 1.0) {
      return '${mb.toStringAsFixed(1)} ميجابايت';
    }
    final kb = fileSizeBytes! / 1024;
    return '${kb.toStringAsFixed(0)} كيلوبايت';
  }
}

/// خدمة متكاملة لإدارة وفحص تحديثات تطبيق دوامي من مستودع GitHub
class UpdateService {
  // معلومات مستودعات GitHub الرسمية التي يتم فحص التحديثات منها بالترتيب
  static const String githubOwner = 'IbrIx-ibra7im';
  static const List<String> githubRepos = [
    'dawami-sd',
    'flutter_application_sudatel',
  ];

  // مفاتيح التخزين المحلي
  static const String _settingsBoxName = 'app_settings_box';
  static const String _autoCheckPrefKey = 'app_auto_check_updates_v1';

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
  /// ترجع true فقط إذا كان newVersion أحدث وأعلى من currentVersion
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
  static Future<AppUpdateInfo> fetchLatestRelease() async {
    // 1. الحصول على إصدار التطبيق الحالي
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version.trim();

    Map<String, dynamic>? latestReleaseData;
    String matchedRepo = githubRepos.first;

    // محاولة جلب أحدث إصدار من المستودعات المتاحة
    for (final repo in githubRepos) {
      final url = 'https://api.github.com/repos/$githubOwner/$repo/releases/latest';
      try {
        final uri = Uri.parse(url);
        final response = await http
            .get(
              uri,
              headers: {
                'Accept': 'application/vnd.github.v3+json',
                'User-Agent': 'Dawami-App-Updater',
              },
            )
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map<String, dynamic> && decoded['tag_name'] != null) {
            latestReleaseData = decoded;
            matchedRepo = repo;
            break;
          }
        }
      } catch (e) {
        debugPrint('تعذر جلب التحديث من $repo: $e');
      }
    }

    if (latestReleaseData == null) {
      throw Exception('لم يتم العثور على أي إصدار منشور (Release) في مستودع GitHub.');
    }

    final data = latestReleaseData;
    final String tagName = (data['tag_name'] ?? '').toString().trim();
    final String releaseName = (data['name'] ?? tagName).toString().trim();
    final String body = (data['body'] ?? '').toString().trim();
    final String htmlUrl = (data['html_url'] ?? '').toString().trim();

    DateTime? publishedAt;
    if (data['published_at'] != null) {
      publishedAt = DateTime.tryParse(data['published_at'].toString());
    }

    // البحث عن ملف الـ APK في قائمة المرفقات (Assets)
    String apkUrl = '';
    String? assetName;
    int? fileSizeBytes;

    final List assets = data['assets'] as List? ?? [];
    for (final asset in assets) {
      if (asset is Map<String, dynamic>) {
        final String name = (asset['name'] ?? '').toString().toLowerCase();
        final String downloadUrl =
            (asset['browser_download_url'] ?? '').toString();
        final String contentType =
            (asset['content_type'] ?? '').toString().toLowerCase();

        if (name.endsWith('.apk') ||
            contentType == 'application/vnd.android.package-archive') {
          apkUrl = downloadUrl;
          assetName = asset['name']?.toString();
          fileSizeBytes = int.tryParse(asset['size']?.toString() ?? '');
          break;
        }
      }
    }

    // إذا لم يتم العثور على APK مباشر، نحاول أخذ أول مرفق أو رابط صفحة الإصدار
    if (apkUrl.isEmpty && assets.isNotEmpty) {
      final firstAsset = assets.first;
      if (firstAsset is Map<String, dynamic>) {
        apkUrl = (firstAsset['browser_download_url'] ?? '').toString();
        assetName = firstAsset['name']?.toString();
        fileSizeBytes = int.tryParse(firstAsset['size']?.toString() ?? '');
      }
    }

    final version = cleanVersion(tagName);
    final hasUpdate = isNewerVersion(currentVersion, tagName);

    return AppUpdateInfo(
      tagName: tagName,
      version: version,
      title: releaseName.isNotEmpty ? releaseName : 'إصدار $version',
      releaseNotes: body,
      htmlUrl: htmlUrl.isNotEmpty
          ? htmlUrl
          : 'https://github.com/$githubOwner/$matchedRepo/releases',
      apkUrl: apkUrl,
      assetName: assetName,
      fileSizeBytes: fileSizeBytes,
      publishedAt: publishedAt,
      currentVersion: currentVersion,
      hasUpdate: hasUpdate,
    );
  }

  /// الدالة الرئيسية للتحقق وتنبيه المستخدم
  /// [isManual]: إذا كان true (تم الضغط من الإعدادات)، يُظهر رسائل تأكيد أو خطأ
  /// إذا كان false (فحص تلقائي عند التشغيل)، يكون صامتاً إلا في حال وجود تحديث جديد
  static Future<void> checkAndPromptUpdate(
    BuildContext context, {
    bool isManual = false,
  }) async {
    // إذا كان فحصاً تلقائياً، نتأكد أولاً من تفعيل الميزة في الإعدادات
    if (!isManual && !autoCheckEnabledNotifier.value) {
      return;
    }

    try {
      final info = await fetchLatestRelease();

      if (!context.mounted) return;

      if (info.hasUpdate) {
        // إظهار نافذة التحديث المنبثقة
        await showDialog(
          context: context,
          barrierDismissible: true,
          builder: (dialogContext) => UpdateDialog(updateInfo: info),
        );
      } else {
        // المستخدم على أحدث إصدار
        if (isManual) {
          _showSnackBar(
            context,
            'أنت تستخدم أحدث إصدار من التطبيق (v${info.currentVersion}).',
            isSuccess: true,
          );
        }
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

/// دالة مساعدة لتوفير التوافق مع الكود السابق في HomeScreen
Future<bool> checkUpdate(BuildContext context, {bool manual = false}) async {
  await UpdateService.checkAndPromptUpdate(context, isManual: manual);
  return true;
}
