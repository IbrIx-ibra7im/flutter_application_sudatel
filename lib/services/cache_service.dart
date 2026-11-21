import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import '../models/workshop_model.dart';

/// خدمة التخزين المحلي الفائق السرعة باستخدام Hive
/// تدعم إدارة التخزين المؤقت، والتتبع الدقيق للتغييرات والمزامنة الثنائية مع Supabase
class CacheService {
  static const String _boxName = 'workshops_box';
  static const String _workshopsKey = 'cached_workshops';
  static const String _lastUpdatedKey = 'last_updated';
  static const String _lastSyncKey = 'last_supabase_sync';

  static Box? _getBox() {
    if (Hive.isBoxOpen(_boxName)) {
      return Hive.box(_boxName);
    }
    return null;
  }

  /// حفظ قائمة كاملة من الورش في كاش Hive
  static Future<void> cacheWorkshops(List<Workshop> workshops) async {
    try {
      final box = _getBox() ?? await Hive.openBox(_boxName);
      final jsonList = workshops.map((w) => w.toJson()).toList();
      await box.put(_workshopsKey, jsonEncode(jsonList));
      await box.put(_lastUpdatedKey, DateTime.now().toIso8601String());
    } catch (e) {
      debugPrint('Error caching workshops: $e');
    }
  }

  /// جلب الورش المخزنة محلياً من Hive (مع خيار استبعاد المحذوفة)
  static List<Workshop> getCachedWorkshops({bool includeDeleted = false}) {
    try {
      final box = _getBox();
      if (box == null) return [];
      final jsonString = box.get(_workshopsKey) as String?;
      if (jsonString != null && jsonString.isNotEmpty) {
        final decoded = jsonDecode(jsonString) as List;
        final list = decoded
            .map((item) => Workshop.fromJson(item as Map<String, dynamic>))
            .toList();
        if (includeDeleted) {
          return list;
        } else {
          return list.where((w) => !w.isDeleted).toList();
        }
      }
    } catch (e) {
      debugPrint('Error reading cached workshops: $e');
    }
    return [];
  }

  /// حفظ أو تعديل ورشة واحدة محلياً في Hive مع وسمها بانتظار المزامنة للسحابة
  static Future<void> saveWorkshop(Workshop workshop, {bool markSyncPending = true}) async {
    try {
      final all = getCachedWorkshops(includeDeleted: true);
      final index = all.indexWhere((w) => w.id == workshop.id);
      
      final updatedWorkshop = workshop.copyWith(
        updatedAt: DateTime.now(),
        isSyncPending: markSyncPending,
      );

      if (index >= 0) {
        all[index] = updatedWorkshop;
      } else {
        all.add(updatedWorkshop);
      }

      await cacheWorkshops(all);
    } catch (e) {
      debugPrint('Error saving workshop locally: $e');
    }
  }

  /// حذف ورشة محلياً (Soft delete للحفاظ على إمكانية إرسال الحذف إلى Supabase)
  static Future<void> deleteWorkshop(String id, {bool softDelete = true}) async {
    try {
      final all = getCachedWorkshops(includeDeleted: true);
      final index = all.indexWhere((w) => w.id == id);
      if (index >= 0) {
        if (softDelete) {
          all[index] = all[index].copyWith(
            isDeleted: true,
            updatedAt: DateTime.now(),
            isSyncPending: true,
          );
        } else {
          all.removeAt(index);
        }
        await cacheWorkshops(all);
      }
    } catch (e) {
      debugPrint('Error deleting workshop locally: $e');
    }
  }

  /// الحصول على قائمة الورش المعدلة محلياً والتي تنتظر الرفع إلى Supabase
  static List<Workshop> getPendingSyncWorkshops() {
    final all = getCachedWorkshops(includeDeleted: true);
    return all.where((w) => w.isSyncPending).toList();
  }

  /// وسم مجموعة من الورش بأنها تمت مزامنتها بنجاح مع Supabase
  static Future<void> markWorkshopsAsSynced(List<String> ids, DateTime syncTime) async {
    try {
      final all = getCachedWorkshops(includeDeleted: true);
      bool modified = false;

      // إزالة السجلات المحذوفة نهائياً بعد تأكيد مزامنة حذفها للسيرفر
      all.removeWhere((w) => ids.contains(w.id) && w.isDeleted);

      for (int i = 0; i < all.length; i++) {
        if (ids.contains(all[i].id)) {
          all[i] = all[i].copyWith(isSyncPending: false);
          modified = true;
        }
      }

      if (modified) {
        await cacheWorkshops(all);
      }
      await setLastSyncTime(syncTime);
    } catch (e) {
      debugPrint('Error marking workshops as synced: $e');
    }
  }

  /// دمج الورش القادمة من السيرفر Supabase مع الورش المحلية (حل التعارضات بناءً على أحدث تاريخ تعديل)
  static Future<int> upsertRemoteWorkshops(List<Workshop> remoteList) async {
    if (remoteList.isEmpty) return 0;
    try {
      final localList = getCachedWorkshops(includeDeleted: true);
      final Map<String, Workshop> map = {for (var w in localList) w.id: w};
      int changeCount = 0;

      for (final remote in remoteList) {
        final local = map[remote.id];

        if (local == null) {
          // عنصر جديد تماماً قادم من Supabase
          if (!remote.isDeleted) {
            map[remote.id] = remote.copyWith(isSyncPending: false);
            changeCount++;
          }
        } else {
          // عنصر موجود محلياً وموجود على السيرفر
          if (local.isSyncPending) {
            // هناك تعديل محلي معلق - نقارن التواريخ: الأحدث يفوز (Last-Write-Wins)
            if (remote.updatedAt.isAfter(local.updatedAt)) {
              if (remote.isDeleted) {
                map.remove(remote.id);
              } else {
                map[remote.id] = remote.copyWith(isSyncPending: false);
              }
              changeCount++;
            }
            // إذا كان المحلي أحدث، نتركه كما هو ليرفعه لاحقاً في دورة الدفع Push
          } else {
            // لا توجد تعديلات محلية معلقة، نأخذ بيانات السيرفر
            if (remote.isDeleted) {
              map.remove(remote.id);
            } else {
              map[remote.id] = remote.copyWith(isSyncPending: false);
            }
            changeCount++;
          }
        }
      }

      if (changeCount > 0) {
        await cacheWorkshops(map.values.toList());
      }
      return changeCount;
    } catch (e) {
      debugPrint('Error upserting remote workshops: $e');
      return 0;
    }
  }

  /// وقت آخر تحديث للكاش المحلي
  static DateTime? getLastUpdatedTime() {
    try {
      final box = _getBox();
      if (box == null) return null;
      final timeString = box.get(_lastUpdatedKey) as String?;
      if (timeString != null) {
        return DateTime.parse(timeString);
      }
    } catch (_) {}
    return null;
  }

  /// وقت آخر مزامنة ناجحة مع Supabase
  static DateTime? getLastSyncTime() {
    try {
      final box = _getBox();
      if (box == null) return null;
      final timeString = box.get(_lastSyncKey) as String?;
      if (timeString != null) {
        return DateTime.parse(timeString);
      }
    } catch (_) {}
    return null;
  }

  /// حفظ وقت آخر مزامنة ناجحة
  static Future<void> setLastSyncTime(DateTime time) async {
    try {
      final box = _getBox() ?? await Hive.openBox(_boxName);
      await box.put(_lastSyncKey, time.toIso8601String());
    } catch (_) {}
  }

  /// التحقق من وجود بيانات مخزنة محلياً
  static bool hasCache() {
    try {
      final box = _getBox();
      if (box == null) return false;
      return box.containsKey(_workshopsKey);
    } catch (_) {
      return false;
    }
  }
}
