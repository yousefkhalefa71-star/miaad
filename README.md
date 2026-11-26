# ميعاد — Miaad

نقل طلاب منظم: الطالب يحجز أيام الأسبوع ويدفع مقدم، والإدارة تطلب أرخص عربيات لكل منطقة.

## الهيكل
| المسار | المحتوى |
|---|---|
| `docs/` | نموذج العمل، القرارات والمخاطر، القانوني، الخطة، قاعدة البيانات |
| `supabase/` | هيكل قاعدة البيانات (`migrations/`) وبيانات تجريبية (`seed.sql`) |
| `packages/miaad_core` | كود مشترك: قواعد الأسبوع والقفل، حساب أرخص عربيات، تنسيق عربي، الثيم |
| `apps/student` | تطبيق الطالب (Android / iPhone / ويب) |
| `apps/admin` | لوحة الإدارة (ويب) |

## التشغيل
Flutter 3.50.1 مثبّت في `C:\Users\Youssef.Mohamed\dev\flutter` (مش مضاف للـPATH).

```powershell
$flutter = "C:\Users\Youssef.Mohamed\dev\flutter\bin\flutter.bat"
cd apps\student; & $flutter run -d chrome      # تطبيق الطالب
cd ..\admin;     & $flutter run -d chrome      # لوحة الإدارة
```

الاختبارات: `flutter test` داخل `packages/miaad_core` و`apps/student`.

## الحالة
- التطبيقين شغالين على **بيانات تجريبية في الذاكرة** — لسه مش متوصلين بـSupabase.
- ملف قاعدة البيانات **ماتشغّلش على Postgres لسه**.
- Android على موبايل/محاكي محتاج Android Studio؛ iPhone محتاج بناء على Mac (خدمة سحابية).
