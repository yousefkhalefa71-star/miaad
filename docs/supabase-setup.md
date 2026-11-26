# توصيل ميعاد بـSupabase (مشروع التطوير)

الخطوات دي **انت اللي تعملها** من حسابك (إنشاء الحساب وكلمة سر قاعدة البيانات بتاعتك وما تتكتبش في أي ملف). أنا جهّزت الكود اللي بيتوصل.

> ⚠️ **بيانات تجريبية بس** في المشروع ده لحد ما مركز حماية البيانات يرد على سؤال تخزين البيانات خارج مصر (R7 في `risks-and-decisions.md`). ما تسجّلش أرقام طلاب حقيقيين.

## ١) إنشاء المشروع
1. ادخل [supabase.com](https://supabase.com) واعمل حساب.
2. **New project** — الاسم: `miaad-dev`، المنطقة: **Central EU (Frankfurt)** (الأقرب لمصر)، الخطة المجانية كفاية للتطوير.
3. احفظ كلمة سر قاعدة البيانات في مدير كلمات السر بتاعك. **ما تبعتهاليش وما تحطهاش في المشروع.**
4. ملحوظة: المشروع المجاني بيقف لو ماحدش استخدمه فترة — بيرجع بضغطة من اللوحة.

## ٢) تشغيل قاعدة البيانات
1. من القايمة: **SQL Editor** ← New query.
2. افتح الملف `supabase/migrations/20261126000000_init.sql`، انسخ كل اللي فيه، الصقه، واضغط **Run**.
3. **لو ظهر خطأ:** انسخ رسالة الخطأ كاملة وابعتهالي — الملف ده لسه أول مرة يشتغل على Postgres حقيقي.
4. لو نجح: query جديدة ← الصق محتوى `supabase/seed.sql` ← **Run** (خط الشروق، المناطق، مواعيد العودة، السعر ١٢٠).

## ٣) تسجيل الدخول برقم الموبايل
1. **Authentication ← Sign In / Providers ← Phone** ← فعّله.
2. للتطوير من غير ما تدفع رسايل SMS: ضيف **أرقام اختبار بأكواد ثابتة** (Test phone numbers and OTPs)، مثلًا `201000000001=123456`.
   ❓ لو اللوحة طلبت مزود SMS قبل ما تقبل أرقام الاختبار، قولّي وهنشوف أنسب مزود (مزود مصري أو تجربة مجانية).
3. فرصة لبعدين: Supabase بيدعم إرسال الكود على **واتساب** بدل SMS — يتماشى مع قرار الإشعارات (D13).

## ٤) ربط التطبيق
1. **Project Settings ← API Keys**: انسخ **Project URL** و**Publishable key** (أو الـ anon key القديم).
   ⛔ **ما تستخدمش أبدًا** الـ secret / service_role key في التطبيق.
2. في `apps/student` انسخ `supabase.env.example.json` لملف اسمه `supabase.env.json` وحط فيه القيمتين. الملف ده متجاهل في git.
3. شغّل:
```powershell
cd C:\Users\Youssef.Mohamed\Desktop\startup\apps\student; & "C:\Users\Youssef.Mohamed\dev\flutter\bin\flutter.bat" run -d chrome --dart-define-from-file=supabase.env.json
```
   من غير الملف، التطبيق بيشتغل على البيانات التجريبية زي الأول.

## ٥) إلغاء الحجوزات غير المدفوعة تلقائيًا
1. **Database ← Extensions** ← فعّل `pg_cron`.
2. في SQL Editor:
```sql
select cron.schedule('cancel-unpaid-orders', '*/10 * * * *', $$select private.cancel_unpaid_orders()$$);
```

## ٦) خلّي نفسك "مالك"
بعد أول تسجيل دخول من التطبيق، في SQL Editor:
```sql
insert into public.staff (user_id, role, display_name)
select id, 'owner', 'اسمك' from auth.users where phone = '201000000001';
```

## التحقق
- سجّل برقم الاختبار ← الكود الثابت ← الاسم ← احجز يومين ← ابعت رقم عملية.
- في **Table Editor**: هتلاقي سطر في `orders` بحالة `payment_submitted`، ويومين في `bookings`، وسطر في `payments`.
- من SQL Editor تقدر تأكد الدفع كأنك الإدارة — لوحة الإدارة هتتوصل في الخطوة الجاية.
