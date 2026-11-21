import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'supabase_sync_service.dart';

class AnnouncementService {
  /// الرابط المباشر لملف الرسائل والتنبيهات على GitHub
  static const String kMessageJsonUrl =
      'https://raw.githubusercontent.com/i0127848683-hue/id_sudani/refs/heads/main/message.json';

  /// جلب بيانات الرسالة أو الإعلان من الرابط المباشر مع دعم احتياطي
  static Future<Map<String, dynamic>?> fetchAnnouncementData() async {
    try {
      final uri = Uri.parse(kMessageJsonUrl);
      final response = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Cache-Control': 'no-cache, no-store, must-revalidate',
        },
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      } else {
        debugPrint("Message URL returned status code: ${response.statusCode}");
      }
    } catch (e) {
      debugPrint("خطأ في جلب ملف الرسائل من الرابط المباشر: $e");
    }

    // محاولة احتياطية من Supabase
    try {
      return await SupabaseSyncService.fetchLatestAnnouncement();
    } catch (_) {
      return null;
    }
  }

  /// دالة للتحقق من وجود إعلان جديد وعرضه للمستخدم
  static Future<void> checkAnnouncement(
    BuildContext context, {
    bool forceShow = false,
  }) async {
    try {
      final data = await fetchAnnouncementData();
      if (data != null) {
        final bool showAnnouncement = data['show_announcement'] ?? true;
        final int messageId =
            int.tryParse(data['message_id']?.toString() ?? '') ?? 1;
        final String title = (data['title'] ?? 'تنبيه').toString().trim();
        final String body = (data['body'] ?? '')
            .toString()
            .replaceAll('\\n', '\n')
            .trim();
        final String closeText =
            (data['close_text'] ?? 'إغلاق').toString().trim();

        if (showAnnouncement && messageId != -1) {
          final prefs = await SharedPreferences.getInstance();
          final int lastClosedId = prefs.getInt('last_closed_message_id') ?? -1;

          // إذا لم يسبق للمستخدم رؤية وإغلاق هذا الإعلان أو تم طلب العرض بالقوة
          if (forceShow || messageId != lastClosedId) {
            if (context.mounted) {
              await showDialog(
                context: context,
                barrierDismissible: false,
                builder: (context) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: _AnnouncementDialog(
                    messageId: messageId,
                    title: title,
                    body: body,
                    closeText: closeText,
                    prefs: prefs,
                  ),
                ),
              );
            }
          }
        } else if (forceShow && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Directionality(
                textDirection: TextDirection.rtl,
                child: Text('لا توجد رسائل أو تنبيهات نشطة حالياً.'),
              ),
              backgroundColor: Theme.of(context).colorScheme.primary,
            ),
          );
        }
      } else if (forceShow && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Directionality(
              textDirection: TextDirection.rtl,
              child: Text('تعذر جلب الرسائل. تأكد من اتصال الإنترنت.'),
            ),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
      }
    } catch (e) {
      debugPrint("خطأ في التحقق من الإعلان: $e");
    }
  }
}

class _AnnouncementDialog extends StatelessWidget {
  final int messageId;
  final String title;
  final String body;
  final String closeText;
  final SharedPreferences prefs;

  const _AnnouncementDialog({
    required this.messageId,
    required this.title,
    required this.body,
    required this.closeText,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        elevation: 10,
        backgroundColor: Colors.transparent,
        child: Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            // بطاقة محتوى الرسالة
            Container(
              padding: const EdgeInsets.fromLTRB(20, 64, 20, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E293B),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 260),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFFE2E8F0),
                        width: 1,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        body,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.6,
                          color: Color(0xFF334155),
                          fontWeight: FontWeight.w500,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),

                  // زر إغلاق الرسالة
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () async {
                        // حفظ المعرف محلياً لعدم إظهار الرسالة مرة أخرى تلقائياً
                        await prefs.setInt('last_closed_message_id', messageId);
                        if (context.mounted) {
                          Navigator.pop(context);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        closeText,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // أيقونة الرسالة العلوية
            Positioned(
              top: -38,
              child: Container(
                height: 76,
                width: 76,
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
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.campaign_rounded,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
