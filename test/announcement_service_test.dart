import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application/services/announcement_service.dart';

void main() {
  group('AnnouncementService notification parsing', () {
    test(
      'parses notification list entries and normalizes escaped newlines',
      () {
        final notifications = AnnouncementService.parseNotifications({
          'notifications': [
            {
              'id': 'release-1',
              'title': 'تحديث التطبيق',
              'body': r'إضافة ميزة جديدة\nوتحسين الأداء',
            },
          ],
        }, messageId: 7);

        expect(notifications, hasLength(1));
        expect(notifications.single.id, 'release-1');
        expect(notifications.single.title, 'تحديث التطبيق');
        expect(notifications.single.body, 'إضافة ميزة جديدة\nوتحسين الأداء');
      },
    );

    test('supports the legacy top-level title and body format', () {
      final notifications = AnnouncementService.parseNotifications({
        'title': 'تنبيه',
        'body': 'رسالة عامة',
      }, messageId: 12);

      expect(notifications, hasLength(1));
      expect(notifications.single.id, '12');
      expect(notifications.single.title, 'تنبيه');
      expect(notifications.single.body, 'رسالة عامة');
    });

    test('falls back to legacy fields when the notification list is empty', () {
      final notifications = AnnouncementService.parseNotifications({
        'notifications': <dynamic>[],
        'title': 'تنبيه قديم',
        'body': 'محتوى الإعلان',
      }, messageId: 13);

      expect(notifications, hasLength(1));
      expect(notifications.single.title, 'تنبيه قديم');
      expect(notifications.single.body, 'محتوى الإعلان');
    });

    test('ignores entries without both a title and body', () {
      final notifications = AnnouncementService.parseNotifications({
        'notifications': [
          {'title': 'بدون نص'},
          {'body': 'بدون عنوان'},
          {'title': 'صالح', 'body': 'محتوى'},
        ],
      }, messageId: 2);

      expect(notifications, hasLength(1));
      expect(notifications.single.id, '2-2');
      expect(notifications.single.title, 'صالح');
    });
  });
}
