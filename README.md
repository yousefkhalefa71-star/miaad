# ميعاد — Miaad

نقل طلاب منظم: الطالب يحجز أيام الأسبوع ويدفع مقدم، والإدارة تطلب أرخص عربيات لكل منطقة.

## الهيكل
| المسار | المحتوى |
|---|---|
| `docs/` | نموذج العمل، القرارات والمخاطر، القانوني، الخطة، قاعدة البيانات |
| `supabase/` | هيكل قاعدة البيانات (`migrations/`) وبيانات تجريبية (`seed.sql`) |
| `packages/miaad_core` | كود مشترك: قواعد الأسبوع والقفل، حساب أرخص عربيات، تنسيق عربي، الثيم |
| `apps/miaad` | **التطبيق الواحد** (Android / iPhone / ويب): الطالب والإدارة. الدخول برقم الموبايل، والرقم المسجّل كموظف بيفتح شاشات الإدارة حسب دوره |

## التشغيل
Flutter 3.50.2 (نفس نسخة الـCI) مثبّت في `C:\Users\Youssef.Mohamed\dev\flutter` (مش مضاف للـPATH).

```powershell
$flutter = "C:\Users\Youssef.Mohamed\dev\flutter\bin\flutter.bat"
cd apps\miaad; & $flutter run -d chrome   # الطالب والإدارة في تطبيق واحد
```

الاختبارات: `flutter test` داخل `packages/miaad_core` و`apps/miaad`.

من غير ملف `supabase.env.json` التطبيق بيشتغل على بيانات تجريبية في الذاكرة.

## الحالة
- متوصل بـSupabase، والويب بيتنشر على GitHub Pages، والأندرويد بيتبني على GitHub Releases (الـworkflows في `.github/workflows`).
- الحالة بالتفصيل وإيه اللي جاي في `docs/roadmap.md`.
