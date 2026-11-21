import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'supabase_sync_service.dart';

/// الرابط المباشر لملف بيانات التحديث
const String kUpdateJsonUrl =
    'https://raw.githubusercontent.com/i0127848683-hue/id_sudani/refs/heads/main/update.json';

/// جلب بيانات التحديث من الرابط المباشر (GitHub Raw) مع الرجوع الاحتياطي لـ Supabase
Future<Map<String, dynamic>?> fetchUpdateData() async {
  try {
    final uri = Uri.parse(kUpdateJsonUrl);
    final response = await http
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'Cache-Control': 'no-cache, no-store, must-revalidate',
          },
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode == 200) {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } else {
      debugPrint("Update URL returned status: ${response.statusCode}");
    }
  } catch (e) {
    debugPrint("خطأ في جلب ملف التحديث من الرابط المباشر: $e");
  }

  // محاولة احتياطية من Supabase
  try {
    return await SupabaseSyncService.fetchLatestUpdate();
  } catch (_) {
    return null;
  }
}

/// دالة للتحقق من وجود تحديث جديد للتطبيق عبر الرابط المباشر
Future<bool> checkUpdate(BuildContext context, {bool manual = false}) async {
  try {
    final data = await fetchUpdateData();
    if (data == null) {
      if (manual && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                'تعذر الوصول إلى سيرفر التحديثات حالياً. يرجى التأكد من الاتصال بالإنترنت.',
              ),
            ),
            backgroundColor: Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return true;
    }

    final PackageInfo info = await PackageInfo.fromPlatform();
    final String currentVersion = info.version.trim();

    final String newVersion = (data["version"] ?? "").toString().trim();
    final String apkUrl = (data["download_url"] ?? data["url"] ?? "")
        .toString()
        .trim();
    final String updateNotes =
        (data["message"] ??
                data["notes"] ??
                "تتوفر ميزات جديدة وتحسينات في الأداء. يرجى التحديث الآن.")
            .toString()
            .trim();
    final bool forceUpdate = data["force"] == true;

    debugPrint("النسخة الحالية: $currentVersion");
    debugPrint("نسخة الرابط المباشر: $newVersion");

    if (newVersion.isEmpty || !_isNewerVersion(currentVersion, newVersion)) {
      if (manual && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'أنت تستخدم أحدث إصدار من التطبيق حالياً (v$currentVersion).',
                    ),
                  ),
                ],
              ),
            ),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return true;
    }

    if (!context.mounted) {
      return true;
    }

    await showDialog(
      context: context,
      barrierDismissible: !forceUpdate,
      builder: (dialogCtx) => PopScope(
        canPop: !forceUpdate,
        child: _UpdateDialog(
          newVersion: newVersion,
          apkUrl: apkUrl,
          updateNotes: updateNotes,
          isForceUpdate: forceUpdate,
        ),
      ),
    );

    return false;
  } catch (e) {
    debugPrint("خطأ في التحقق من التحديث: $e");
    if (manual && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Directionality(
            textDirection: TextDirection.rtl,
            child: Text('خطأ أثناء فحص التحديثات: $e'),
          ),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return true;
  }
}

/// دالة مساعدة لمقارنة رقم الإصدار
bool _isNewerVersion(String current, String news) {
  final currentParts = _versionParts(current);
  final newParts = _versionParts(news);
  final maxLength = currentParts.length > newParts.length
      ? currentParts.length
      : newParts.length;

  for (int i = 0; i < maxLength; i++) {
    final currentPart = i < currentParts.length ? currentParts[i] : 0;
    final newPart = i < newParts.length ? newParts[i] : 0;

    if (newPart > currentPart) return true;
    if (newPart < currentPart) return false;
  }

  return false;
}

List<int> _versionParts(String version) {
  final values = version
      .toLowerCase()
      .split(RegExp(r'[^0-9]+'))
      .where((part) => part.isNotEmpty)
      .map(int.tryParse)
      .whereType<int>()
      .toList();

  return values.isEmpty ? const [0] : values;
}

/// تصميم واجهة نافذة التحديث المنبثقة
class _UpdateDialog extends StatelessWidget {
  final String newVersion;
  final String apkUrl;
  final String updateNotes;
  final bool isForceUpdate;

  const _UpdateDialog({
    required this.newVersion,
    required this.apkUrl,
    required this.updateNotes,
    this.isForceUpdate = false,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        elevation: 10,
        backgroundColor: Colors.transparent,
        child: Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "تحديث جديد متاح للتطبيق",
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      "الإصدار الجديد: v$newVersion",
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF4F46E5),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.notes_rounded,
                              size: 16,
                              color: Color(0xFF64748B),
                            ),
                            SizedBox(width: 6),
                            Text(
                              'ملاحظات وميزات التحديث:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          updateNotes,
                          textAlign: TextAlign.start,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // زر "تحديث الآن وتحميل مباشر"
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final Uri? uri = Uri.tryParse(apkUrl);

                        if (uri == null ||
                            !["http", "https"].contains(uri.scheme)) {
                          debugPrint("عنوان التحديث غير صالح: $apkUrl");
                          return;
                        }

                        try {
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          }
                        } catch (e) {
                          debugPrint("خطأ أثناء محاولة تحميل التحديث: $e");
                        }
                      },
                      icon: const Icon(
                        Icons.download_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      label: const Text(
                        "تحميل التحديث الآن",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 2,
                      ),
                    ),
                  ),

                  if (!isForceUpdate) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'التذكير لاحقاً',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // أيقونة التحديث الدائرية أعلى النافذة
            Positioned(
              top: -36,
              child: Container(
                height: 72,
                width: 72,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Theme.of(context).colorScheme.primary,
                      Theme.of(context).colorScheme.secondary,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: 0.35),
                      blurRadius: 15,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.system_update_rounded,
                  color: Colors.white,
                  size: 36,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
