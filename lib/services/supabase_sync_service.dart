import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/workshop_model.dart';
import 'cache_service.dart';

/// نتيجة عملية المزامنة
class SyncResult {
  final bool isSuccess;
  final int pushedCount;
  final int pulledCount;
  final String? errorMessage;
  final DateTime timestamp;

  SyncResult({
    required this.isSuccess,
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.errorMessage,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  @override
  String toString() {
    if (isSuccess) {
      return 'اكتملت المزامنة بنجاح: تم رفع $pushedCount سجل، وتنزيل $pulledCount سجل.';
    }
    return 'فشلت المزامنة: $errorMessage';
  }
}

/// خدمة المزامنة الثنائية الفائقة بين قاعدة البيانات المحلية Hive وسيرفر Supabase
class SupabaseSyncService {
  static const String _prefUrlKey = 'supabase_project_url';
  static const String _prefKeyKey = 'supabase_anon_key';
  static const String _prefRealtimeKey = 'supabase_realtime_enabled';

  // إعدادات مشروع Supabase الأساسية والمباشرة في الكود
  static const String projectUrl = 'https://opwofrpeylzvzvcawuvb.supabase.co';
  static const String publishableKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9wd29mcnBleWx6dnp2Y2F3dXZiIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTE5MTMxMDUsImV4cCI6MjEwNzQ4OTEwNX0.kn_aAUsxWRS70MJNbuxqBBCqru4T5TFvENSqbO0CloI';

  static const String defaultUrl = projectUrl;
  static const String defaultAnonKey = publishableKey;

  static final ValueNotifier<bool> isSyncingNotifier = ValueNotifier<bool>(
    false,
  );
  static final ValueNotifier<DateTime?> lastSyncNotifier =
      ValueNotifier<DateTime?>(null);
  static final ValueNotifier<String?> lastErrorNotifier =
      ValueNotifier<String?>(null);

  static RealtimeChannel? _workshopsChannel;
  static Timer? _autoSyncTimer;
  static bool _isInitialized = false;
  static String? _currentUrl;

  /// هل تم إعداد وتهيئة سيرفر Supabase بمعلومات صحيحة؟
  static bool get isConfigured {
    if (!_isInitialized) return false;
    final uri = _currentUrl ?? '';
    return uri.isNotEmpty &&
        !uri.contains('your-project-id') &&
        !uri.contains('example.com');
  }

  /// تنظيف وتصحيح رابط Supabase وإزالة /rest/v1 أو الشرطات الزائدة لضمان صحة مسار PostgREST
  static String sanitizeUrl(String rawUrl) {
    String clean = rawUrl.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (clean.endsWith('/rest/v1')) {
      clean = clean.substring(0, clean.length - '/rest/v1'.length);
    } else if (clean.endsWith('/rest')) {
      clean = clean.substring(0, clean.length - '/rest'.length);
    } else if (clean.endsWith('/v1')) {
      clean = clean.substring(0, clean.length - '/v1'.length);
    }
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  /// قراءة إعدادات Supabase المضمنة مباشرة في الكود
  static Future<Map<String, String>> loadSavedCredentials() async {
    return {'url': projectUrl, 'key': publishableKey};
  }

  /// حفظ إعدادات Supabase والتهيئة الفورية
  static Future<bool> saveCredentials({
    required String url,
    required String anonKey,
  }) async {
    final cleanUrl = sanitizeUrl(url);
    final cleanKey = anonKey.trim();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefUrlKey, cleanUrl);
    await prefs.setString(_prefKeyKey, cleanKey);

    return await initialize(forceReinit: true);
  }

  /// تهيئة اتصال Supabase عند بدء التطبيق
  static Future<bool> initialize({bool forceReinit = false}) async {
    try {
      final creds = await loadSavedCredentials();
      final url = creds['url']?.isNotEmpty == true ? creds['url']! : '';
      final key = creds['key']?.isNotEmpty == true ? creds['key']! : '';

      lastSyncNotifier.value = CacheService.getLastSyncTime();

      if (url.isEmpty || key.isEmpty || url.contains('your-project-id')) {
        _isInitialized = false;
        return false;
      }

      final cleanUrl = sanitizeUrl(url);

      // إذا كان مهيأ مسبقاً بنفس الإعدادات ولا يوجد إجبار لإعادة التهيئة
      if (_isInitialized && !forceReinit && _currentUrl == cleanUrl) {
        return true;
      }

      _currentUrl = cleanUrl;
      await Supabase.initialize(
        url: cleanUrl,
        publishableKey: key,
        debug: kDebugMode,
      );

      _isInitialized = true;
      lastErrorNotifier.value = null;

      // تفعيل المزامنة التلقائية والوقت الفعلي إذا كانت مفعلة
      final prefs = await SharedPreferences.getInstance();
      final realtimeEnabled = prefs.getBool(_prefRealtimeKey) ?? true;
      if (realtimeEnabled) {
        startRealtimeSubscription();
      }

      return true;
    } catch (e) {
      debugPrint('Error initializing Supabase: $e');
      lastErrorNotifier.value = e.toString();
      _isInitialized = false;
      return false;
    }
  }

  /// قراءة الورش من Supabase دون رفع أو تعديل أي سجل.
  static Future<List<Workshop>> fetchWorkshops() async {
    if (!isConfigured) {
      throw StateError('لم يتم إعداد اتصال Supabase.');
    }

    final rows = await Supabase.instance.client
        .from('workshops')
        .select()
        .order('id');
    return rows.map((row) => Workshop.fromJson(row)).toList();
  }

  /// جلب أحدث إعلان منشور، إن وجد.
  static Future<Map<String, dynamic>?> fetchLatestAnnouncement() async {
    if (!isConfigured) {
      throw StateError('لم يتم إعداد اتصال Supabase.');
    }

    final rows = await Supabase.instance.client
        .from('announcements')
        .select()
        .order('id', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// جلب أحدث معلومات إصدار منشورة، إن وجدت.
  static Future<Map<String, dynamic>?> fetchLatestUpdate() async {
    if (!isConfigured) {
      throw StateError('لم يتم إعداد اتصال Supabase.');
    }

    final rows = await Supabase.instance.client
        .from('app_updates')
        .select()
        .order('id', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// اختبار الاتصال بسيرفر Supabase
  static Future<bool> testConnection() async {
    try {
      if (!isConfigured) return false;
      final res = await Supabase.instance.client
          .from('workshops')
          .select('id')
          .limit(1);
      return res.isNotEmpty || res.isEmpty;
    } catch (e) {
      debugPrint('Supabase connection test failed: $e');
      return false;
    }
  }



  // ─────────────────────────────────────────────────────────────────────────
  // المزامنة الثنائية الرئيسية (Bidirectional Sync)
  // ─────────────────────────────────────────────────────────────────────────

  /// تنفيذ مزامنة كاملة بالاتجاهين:
  /// 1. Hive -> Supabase (رفع التغييرات المحلية المعلقة)
  /// 2. Supabase -> Hive (جلب التغييرات والتحديثات من السيرفر ودمجها)
  static Future<SyncResult> syncAll({bool fullSync = false}) async {
    if (isSyncingNotifier.value) {
      return SyncResult(
        isSuccess: false,
        errorMessage: 'عملية مزامنة أخرى جارية حالياً.',
      );
    }

    if (!isConfigured) {
      return SyncResult(
        isSuccess: false,
        errorMessage: 'لم يتم إعداد رابط ومفتاح Supabase في التطبيق بعد.',
      );
    }

    isSyncingNotifier.value = true;
    lastErrorNotifier.value = null;

    int pushedCount = 0;
    int pulledCount = 0;

    try {
      final client = Supabase.instance.client;

      // ── المرحلة الأولى: Push (من الـ Hive المحلي إلى سيرفر Supabase) ──
      final pendingWorkshops = CacheService.getPendingSyncWorkshops();
      if (pendingWorkshops.isNotEmpty) {
        final payloads = pendingWorkshops
            .map((w) => w.toSupabaseMap())
            .toList();
        await client.from('workshops').upsert(payloads, onConflict: 'id');

        final syncedIds = pendingWorkshops.map((w) => w.id).toList();
        await CacheService.markWorkshopsAsSynced(syncedIds, DateTime.now());
        pushedCount = pendingWorkshops.length;
      }

      // ── المرحلة الثانية: Pull (من سيرفر Supabase إلى الـ Hive المحلي) ──
      final lastSync = fullSync ? null : CacheService.getLastSyncTime();
      dynamic response;

      if (lastSync != null) {
        // جلب السجلات التي تم تعديلها على السيرفر بعد آخر مزامنة
        response = await client
            .from('workshops')
            .select()
            .gt('updated_at', lastSync.toUtc().toIso8601String());
      } else {
        // مزامنة أولية كاملة
        response = await client.from('workshops').select();
      }

      if (response != null && response is List && response.isNotEmpty) {
        final remoteWorkshops = response
            .map((item) => Workshop.fromJson(item as Map<String, dynamic>))
            .toList();

        final mergedCount = await CacheService.upsertRemoteWorkshops(
          remoteWorkshops,
        );
        pulledCount = mergedCount;
      }

      final now = DateTime.now();
      await CacheService.setLastSyncTime(now);
      lastSyncNotifier.value = now;
      isSyncingNotifier.value = false;

      return SyncResult(
        isSuccess: true,
        pushedCount: pushedCount,
        pulledCount: pulledCount,
      );
    } catch (e) {
      final errorMsg = e.toString().replaceAll('Exception: ', '');
      lastErrorNotifier.value = errorMsg;
      isSyncingNotifier.value = false;
      return SyncResult(
        isSuccess: false,
        pushedCount: pushedCount,
        pulledCount: pulledCount,
        errorMessage: errorMsg,
      );
    }
  }

  /// رفع ورشة واحدة فوراً إلى Supabase (إذا كان التطبيق متصلاً)
  static Future<bool> pushSingleWorkshop(Workshop workshop) async {
    // 1. الحفظ المحلي فوراً في Hive
    await CacheService.saveWorkshop(workshop, markSyncPending: true);

    // 2. إذا كان Supabase مهيأ والمتصفح متصل، نحاول الرفع المباشر
    if (isConfigured) {
      try {
        final client = Supabase.instance.client;
        await client
            .from('workshops')
            .upsert(workshop.toSupabaseMap(), onConflict: 'id');
        await CacheService.markWorkshopsAsSynced([workshop.id], DateTime.now());
        return true;
      } catch (e) {
        debugPrint('Will retry syncing workshop later: $e');
        return false;
      }
    }
    return false;
  }

  /// حذف ورشة ومزامنة الحذف إلى Supabase
  static Future<void> deleteSingleWorkshop(String id) async {
    // 1. الحذف المحلي كـ Soft Delete
    await CacheService.deleteWorkshop(id, softDelete: true);

    // 2. مزامنة علامة الحذف إلى السيرفر
    if (isConfigured) {
      try {
        final client = Supabase.instance.client;
        await client
            .from('workshops')
            .update({
              'is_deleted': true,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', id);

        // تأكيد الحذف النهائي من الكاش المحلي
        await CacheService.deleteWorkshop(id, softDelete: false);
      } catch (e) {
        debugPrint('Will retry syncing delete later: $e');
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // المزامنة اللحظية بالوقت الفعلي (Realtime Changes)
  // ─────────────────────────────────────────────────────────────────────────

  /// الاشتراك في التحديثات الفورية لسيرفر Supabase (Realtime)
  static void startRealtimeSubscription({
    Function(Workshop workshop)? onRemoteChange,
  }) {
    if (!isConfigured) return;
    try {
      _workshopsChannel?.unsubscribe();
      final client = Supabase.instance.client;

      _workshopsChannel = client
          .channel('public:workshops')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'workshops',
            callback: (payload) async {
              debugPrint(
                'Supabase Realtime event received: ${payload.eventType}',
              );
              final record = payload.newRecord;
              if (record.isNotEmpty) {
                final workshop = Workshop.fromJson(record);
                await CacheService.upsertRemoteWorkshops([workshop]);
                if (onRemoteChange != null) {
                  onRemoteChange(workshop);
                }
              } else if (payload.eventType == PostgresChangeEvent.delete) {
                final oldId = payload.oldRecord['id']?.toString();
                if (oldId != null) {
                  await CacheService.deleteWorkshop(oldId, softDelete: false);
                }
              }
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('Error starting realtime: $e');
    }
  }

  /// إيقاف اشتراك التحديثات الفورية
  static void stopRealtimeSubscription() {
    _workshopsChannel?.unsubscribe();
    _workshopsChannel = null;
  }

  /// مؤقت المزامنة الدورية في الخلفية
  static void startAutoSyncTimer({
    Duration interval = const Duration(minutes: 5),
  }) {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(interval, (_) {
      if (isConfigured && !isSyncingNotifier.value) {
        syncAll();
      }
    });
  }

  static void stopAutoSyncTimer() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // سكريبت إنشاء جداول Supabase SQL جاهز للنسخ
  // ─────────────────────────────────────────────────────────────────────────

  static String getSqlMigrationScript() {
    return '''
-- =========================================================================
-- سكريبت إنشاء جداول دليل المواقع (إدارة الورش والحراسة) في Supabase
-- قم بلصق هذا الكود في Supabase -> SQL Editor واضغط RUN
-- =========================================================================

-- 1. جدول الورش والحراسة (workshops)
CREATE TABLE IF NOT EXISTS public.workshops (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL DEFAULT '',
    area TEXT NOT NULL DEFAULT '',
    workshop TEXT NOT NULL DEFAULT '',
    guard1 TEXT DEFAULT '',
    guard1_phone1 TEXT DEFAULT '',
    guard1_phone2 TEXT DEFAULT '',
    guard2 TEXT DEFAULT '',
    guard2_phone1 TEXT DEFAULT '',
    guard2_phone2 TEXT DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    is_deleted BOOLEAN NOT NULL DEFAULT false
);

-- إنشاء فهارس لتحسين سرعة الاستعلامات والبحث
CREATE INDEX IF NOT EXISTS idx_workshops_area ON public.workshops(area);
CREATE INDEX IF NOT EXISTS idx_workshops_updated_at ON public.workshops(updated_at);

-- تمكين سياسات الأمان Row Level Security (RLS)
ALTER TABLE public.workshops ENABLE ROW LEVEL SECURITY;

-- السماح بالقراءة والكتابة العامة
DROP POLICY IF EXISTS "Allow public full access for workshops" ON public.workshops;
CREATE POLICY "Allow public full access for workshops"
ON public.workshops
FOR ALL
USING (true)
WITH CHECK (true);

-- 2. (تمت إزالة جدول regions — المناطق تُدار محليًا فقط)

-- 3. بيانات الكتب في technician_guides والملفات في Supabase Storage
CREATE TABLE IF NOT EXISTS public.technician_guides (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT 'عام',
    file_name TEXT NOT NULL DEFAULT '',
    file_size_bytes BIGINT NOT NULL DEFAULT 0,
    page_count INTEGER NOT NULL DEFAULT 1,
    last_read_page INTEGER NOT NULL DEFAULT 1,
    is_downloaded BOOLEAN NOT NULL DEFAULT false,
    upload_date TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    base64_pdf TEXT,
    local_path TEXT
);

ALTER TABLE public.technician_guides ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow public full access for technician guides"
ON public.technician_guides;
CREATE POLICY "Allow public full access for technician guides"
ON public.technician_guides
FOR ALL
USING (true)
WITH CHECK (true);

INSERT INTO storage.buckets (id, name, public)
VALUES ('technician-guides', 'technician-guides', false)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Allow anonymous technician guide upload"
ON storage.objects;
CREATE POLICY "Allow anonymous technician guide upload"
ON storage.objects
FOR INSERT TO anon
WITH CHECK (bucket_id = 'technician-guides');

DROP POLICY IF EXISTS "Allow anonymous technician guide download"
ON storage.objects;
CREATE POLICY "Allow anonymous technician guide download"
ON storage.objects
FOR SELECT TO anon
USING (bucket_id = 'technician-guides');

DROP POLICY IF EXISTS "Allow anonymous technician guide cleanup"
ON storage.objects;
CREATE POLICY "Allow anonymous technician guide cleanup"
ON storage.objects
FOR DELETE TO anon
USING (bucket_id = 'technician-guides');

-- 4. تفعيل التحديثات الحية Realtime
ALTER PUBLICATION supabase_realtime ADD TABLE public.workshops;
''';
  }
}
