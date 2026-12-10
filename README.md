

## التحميل

| المنصة | الصيغة | الرابط |
| :--- | :--- | :--- |
| **Android** | `APK` | [تنزيل نسخة الأندرويد (v1.3.2)](https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.3.2) |
| **Windows** | `Setup.exe` | [تنزيل نسخة الويندوز (v1.3.2)](https://github.com/IbrIx-ibra7im/flutter_application_sudatel/releases/tag/v1.3.2) |

## تحديثات Android وإعلانات GitHub

يقرأ التطبيق إصدارات Android المستقرة من GitHub Releases في المستودع
`IbrIx-ibra7im/flutter_application_sudatel`. يحتوي كل إصدار Android على ملف
`Daleel-AlMawaqi-vX.Y.Z.apk` وملف `update.json`. ينشئهما سير العمل
`.github/workflows/release-android.yml` عند دفع وسم إصدار `v*`.

### إعداد التوقيع مرة واحدة

التحديث فوق نسخة مثبتة يتطلب **نفس applicationId ونفس شهادة التوقيع** المستخدمة
في النسخة المنشورة للمستخدمين. قيمة applicationId الحالية هي
`com.example.flutter_application`. خزّن keystore المستخدم سابقاً في GitHub
Actions Secrets ولا ترفعه إلى المستودع:

- `ANDROID_KEYSTORE_BASE64`: محتوى keystore بترميز Base64.
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`
- `ANDROID_STORE_PASSWORD`

إذا لم يعد keystore السابق متاحاً، لن يقبل Android تثبيت APK كتحديث؛ يلزم حينها
استعادة المفتاح الأصلي، ولا يمكن تجاوز تحقق Android أو موافقة المستخدم.

### إعداد بيانات كل إصدار

عرّف Repository Variables التالية قبل دفع الوسم:

- `ANDROID_VERSION_CODE`: رقم صحيح أكبر من رقم النسخة المثبتة السابقة.
- `MINIMUM_SUPPORTED_VERSION`: أقل إصدار مسموح له بالاستمرار، مثل `1.3.2`.
- `UPDATE_TITLE` و`UPDATE_DESCRIPTION`: عنوان التحديث ووصفه.
- `UPDATE_NOTES_JSON`: مصفوفة JSON من سلاسل المميزات والإصلاحات.
- `FORCE_UPDATE`: `true` لجعل التحديث إلزامياً، أو `false` للتحديث الاختياري.

ثم ادفع إصداراً مستقراً جديداً:

```powershell
flutter analyze
flutter test
git tag v1.3.3
git push origin v1.3.3
```

استبدل رقم الوسم برقم الإصدار الفعلي، وزِد `ANDROID_VERSION_CODE` في كل إصدار.
ينشئ GitHub Actions APK موقّعاً وملف `update.json` ببصمة SHA-256، ثم يرفعهما إلى
GitHub Release. لا تضع GitHub Token أو كلمات مرور التوقيع في Dart أو ملفات Git.

### نشر إشعارات GitHub

حدّث الملف الجذري `message.json` في هذا المستودع لإرسال إشعار أو أكثر. مثال
لصيغة الحقول (ارفع المحتوى الفعلي عند النشر):

```json
{
  "message_id": 1,
  "show_announcement": true,
  "show_dialog": false,
  "notifications": [
    {
      "id": "announcement-1",
      "title": "عنوان الإشعار",
      "body": "نص الإشعار"
    }
  ]
}
```

بعد دفع التغيير، يجلب التطبيق الرسائل من GitHub عند فتحه وينشئ إشعارات Android
المحلية مرة واحدة لكل معرّف. يتطلب Android 13 وما بعده موافقة المستخدم على
الإشعارات. GitHub Releases لا يرسل Push مباشرة إلى الأجهزة؛ لذلك لن يصل إشعار
فوري أثناء إغلاق التطبيق دون خدمة Push خارجية أو آلية خلفية مخصصة.


