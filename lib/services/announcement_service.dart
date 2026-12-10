import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'app_notification_service.dart';
import 'supabase_sync_service.dart';
import 'update_config.dart';

class AnnouncementEntry {
  final String id;
  final String title;
  final String body;

  const AnnouncementEntry({
    required this.id,
    required this.title,
    required this.body,
  });
}

class AnnouncementService {
  static const String _notificationHistoryKey =
      'github_notification_history_v1';

  /// الرابط المباشر لملف الرسائل والتنبيهات على GitHub
  static final String kMessageJsonUrl = UpdateConfig.announcementsUrl;

  static List<AnnouncementEntry> parseNotifications(
    Map<String, dynamic> data, {
    required int messageId,
  }) {
    final entries = data['notifications'];
    if (entries is List) {
      final notifications = <AnnouncementEntry>[];
      for (var index = 0; index < entries.length; index++) {
        final entry = entries[index];
        if (entry is! Map) continue;
        final title = (entry['title'] ?? '').toString().trim();
        final body = (entry['body'] ?? '')
            .toString()
            .replaceAll(r'\n', '\n')
            .trim();
        if (title.isEmpty || body.isEmpty) continue;
        notifications.add(
          AnnouncementEntry(
            id: (entry['id'] ?? '$messageId-$index').toString(),
            title: title,
            body: body,
          ),
        );
      }
      if (notifications.isNotEmpty) return notifications;
    }

    final title = (data['title'] ?? 'تنبيه').toString().trim();
    final body = (data['body'] ?? '').toString().replaceAll(r'\n', '\n').trim();
    if (title.isEmpty || body.isEmpty) return const [];
    return [
      AnnouncementEntry(id: messageId.toString(), title: title, body: body),
    ];
  }

  /// جلب أحدث إعلان من Supabase، مع GitHub كخيار احتياطي.
  static Future<Map<String, dynamic>?> fetchAnnouncementData() async {
    try {
      final announcement = await SupabaseSyncService.fetchLatestAnnouncement();
      if (announcement != null) return announcement;
    } catch (error) {
      debugPrint('تعذر جلب الإشعارات من Supabase: $error');
    }

    try {
      final uri = Uri.parse(kMessageJsonUrl);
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
        debugPrint("Message URL returned status code: ${response.statusCode}");
      }
    } catch (e) {
      debugPrint('تعذر جلب ملف الرسائل الاحتياطي من GitHub: $e');
    }
    return null;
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
        final bool showInAppDialog = data['show_dialog'] ?? true;
        final int messageId =
            int.tryParse(data['message_id']?.toString() ?? '') ?? 1;
        final notifications = parseNotifications(data, messageId: messageId);
        final String closeText = (data['close_text'] ?? 'إغلاق')
            .toString()
            .trim();

        if (showAnnouncement && messageId != -1 && notifications.isNotEmpty) {
          final prefs = await SharedPreferences.getInstance();
          await _postLocalNotifications(notifications, messageId, prefs);
          final int lastClosedId = prefs.getInt('last_closed_message_id') ?? -1;

          // إذا لم يسبق للمستخدم رؤية وإغلاق هذا الإعلان أو تم طلب العرض بالقوة
          if ((showInAppDialog || forceShow) &&
              (forceShow || messageId != lastClosedId)) {
            if (context.mounted) {
              await showDialog(
                context: context,
                barrierDismissible: false,
                builder: (context) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: _AnnouncementDialog(
                    messageId: messageId,
                    notifications: notifications,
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
        await _showNotificationsUnavailableDialog(context);
      }
    } catch (e) {
      debugPrint("خطأ في التحقق من الإعلان: $e");
    }
  }

  static Future<void> _showNotificationsUnavailableDialog(
    BuildContext context,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(
            Icons.cloud_off_rounded,
            color: Color(0xFFEF4444),
            size: 36,
          ),
          title: const Text(
            'الإشعارات',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: const Text(
            'تعذر جلب الرسائل. تأكد من اتصال الإنترنت.',
            textAlign: TextAlign.center,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.of(dialogContext).pop();
                if (context.mounted) {
                  await checkAnnouncement(context, forceShow: true);
                }
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _postLocalNotifications(
    List<AnnouncementEntry> notifications,
    int messageId,
    SharedPreferences prefs,
  ) async {
    final history = prefs.getStringList(_notificationHistoryKey) ?? <String>[];
    for (final notification in notifications) {
      final id = '$messageId:${notification.id}';
      if (history.contains(id)) continue;
      try {
        final shown = await AppNotificationService.showGithubAnnouncement(
          notificationId: id,
          title: notification.title,
          body: notification.body,
        );
        if (shown) history.add(id);
      } catch (error) {
        debugPrint('تعذر عرض إشعار GitHub: $error');
      }
    }
    if (history.length > 100) {
      history.removeRange(0, history.length - 100);
    }
    await prefs.setStringList(_notificationHistoryKey, history);
  }
}

class _AnnouncementDialog extends StatelessWidget {
  final int messageId;
  final List<AnnouncementEntry> notifications;
  final String closeText;
  final SharedPreferences prefs;

  const _AnnouncementDialog({
    required this.messageId,
    required this.notifications,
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
                  const Text(
                    'الإشعارات',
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (
                            var index = 0;
                            index < notifications.length;
                            index++
                          )
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: index == notifications.length - 1
                                    ? 0
                                    : 10,
                              ),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      notifications[index].title,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF1E293B),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      notifications[index].body,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        height: 1.5,
                                        color: Color(0xFF334155),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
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
