# اختبار قاعدة البيانات على Postgres عادي

بيتأكد إن `migrations/` و`seed.sql` بيشتغلوا، وإن رحلة الحجز الأساسية سليمة، من غير ما نحتاج مشروع Supabase.

```bash
createdb miaad
psql -d miaad -f supabase/tests/00_supabase_stub.sql \
              -f supabase/migrations/20261126000000_init.sql \
              -f supabase/seed.sql \
              -f supabase/tests/01_smoke_test.sql
```

- `00_supabase_stub.sql`: نسخة مبسطة من `auth.users` و`auth.uid()` والأدوار بتاعة Supabase. **ما يتشغّلش على Supabase نفسه.**
- `01_smoke_test.sql`: طالب يسجّل ← يحجز يومين ← يبعت تحويل ← (يتأكد إنه ما يقدرش يأكد الدفع بنفسه) ← المالك يأكد ← الطالب يلغي يوم ← يطلع طلب استرداد.

## اختبار على Supabase نفسه
- `03_staff_and_trips.sql`: الصقه في **SQL Editor** في مشروع Supabase واضغط **Run** قبل وبعد أي تعديل في الداتابيز. بيختبر قواعد الموظفين، وإن المساعد مايقدرش يعمل شغل المدير، و«اتحركنا» لو اتبعتت مرتين، وميعاد «هتوصلك حوالي»، وتوقيت تذكير الخميس.
- **مابيغيّرش حاجة:** في الآخر بيطلع خطأ بقصد، فكل اللي عمله بيترجع. النجاح شكله `ERROR: ALL OK: ...`. أي خطأ أوله `BUG` معناه إن فيه حاجة اتكسرت.
