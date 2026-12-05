# تجربة ميعاد مع فريق الإدارة (لينك + دخول بالإيميل، ببلاش)

النتيجة في الآخر: لينك واحد `https://yousefkhalefa71-star.github.io/miaad/` تبعته لأي حد.
يفتحه من الموبايل أو الكمبيوتر، ويدخل بإيميله بكود حقيقي، ويقدر يثبّته على الآيفون أو الأندرويد زي أي تطبيق.

> الخطوات دي بتتعمل مرة واحدة، وكل خطوة ممكن تعملها بنفسك أو جلسة الكروم تعملها.

## ١) تحديث قاعدة البيانات (SQL Editor في Supabase)
شغّل الملفين دول بالترتيب، كل ملف في query لوحده:
1. `supabase/migrations/20261205000001_cap_exception_refund.sql`: بيمنع استرداد أكبر من المبلغ المدفوع.
2. `supabase/migrations/20261206000000_email_signin.sql`: بيخلّي اللي داخل بالإيميل يكتب رقم موبايله وقت التسجيل.

## ٢) الدخول بكود على الإيميل
إيميل Supabase الافتراضي مش بيبعت غير لأعضاء فريق المشروع، فهنبعت من Gmail بتاعك (ببلاش لحد حوالي ٥٠٠ إيميل في اليوم).

**أ) App Password من Gmail**
1. ادخل [myaccount.google.com](https://myaccount.google.com) ← **Security** ← فعّل **2-Step Verification** لو مش متفعّل.
2. دوّر على **App passwords** ← اعمل واحد اسمه `miaad`، هيطلعلك ١٦ حرف.
3. ⛔ **ده سر.** ما تبعتهوش في الشات ولا تكتبه في أي ملف. هتلصقه في Supabase بس.

**ب) Supabase ← Authentication**
1. **Emails ← SMTP Settings** ← Enable custom SMTP:
   - Sender email: إيميل الـ Gmail. Sender name: `ميعاد`
   - Host: `smtp.gmail.com`، Port: `465`
   - Username: إيميل الـ Gmail، Password: الـ App Password
2. **Emails ← Templates**: في القالبين **Confirm signup** و**Magic Link**، خلّي الرسالة فيها الكود بدل اللينك، مثلًا:
   ```html
   <h2>كود الدخول لميعاد</h2>
   <p style="font-size:28px;letter-spacing:6px"><b>{{ .Token }}</b></p>
   <p>لو ما طلبتش الكود ده، تجاهل الرسالة.</p>
   ```
   والعنوان (Subject): `كود ميعاد: {{ .Token }}`
3. **Sign In / Providers ← Email**: لازم يبقى متفعّل، و**Email OTP Length = 6**.
4. **Rate Limits**: لو حد قال "الكود مش بيوصل" بعد كذا محاولة، زوّد حد الإيميلات في الساعة.
5. **URL Configuration ← Site URL**: `https://yousefkhalefa71-star.github.io/miaad/`

**جرّب**: افتح التطبيق، اكتب إيميلك، والمفروض كود من ٦ أرقام يوصلك في خلال دقيقة. بُص في Spam لو ما ظهرش.

## ٣) اللينك (GitHub Pages)
1. على GitHub في الريبو: **Settings ← Pages ← Source: GitHub Actions**.
2. **Settings ← Secrets and variables ← Actions ← تبويب Variables ← New repository variable**، وضيف اتنين:
   - `SUPABASE_URL`: نفس اللي في `supabase.env.json`
   - `SUPABASE_PUBLISHABLE_KEY`: نفس اللي في `supabase.env.json` (المفتاح العام بس، **مش** الـ secret)
3. **Actions ← Deploy web ← Run workflow**. بعد حوالي ٥ دقايق اللينك يشتغل.
   بعد كده أي تعديل يتعمله merge على `main` بيتنشر لوحده.
   لو الـ workflow فشل وقال "Add SUPABASE_URL…"، يبقى المتغيرين ناقصين.

## ٤) التثبيت على الموبايل
- **آيفون**: افتح اللينك من **Safari** (مش Chrome) ← زرار المشاركة ⬆️ ← **Add to Home Screen**.
- **أندرويد**: افتح اللينك من **Chrome** ← ⋮ ← **Install app** (أو Add to Home screen).

بيفتح بأيقونة ميعاد وشاشة كاملة من غير شريط المتصفح.
تطبيق آيفون من App Store محتاج جهاز Mac واشتراك Apple بـ ٩٩$ في السنة، فده هنأجله لحد الإطلاق.

## ٥) ضيف فريق الإدارة
كل واحد يفتح اللينك ويدخل بإيميله **مرة واحدة** (هيطلب منه اسم، وده عادي). بعدها في SQL Editor:
```sql
insert into public.staff (user_id, role, display_name)
select id, 'manager', 'اسم الموظف' from auth.users where email = 'employee@gmail.com';
```
- الأدوار: `'owner'` مالك، `'manager'` مدير تشغيل، `'assistant'` مساعد.
- يخرج من التطبيق ويدخل تاني، هيفتح على شاشات الإدارة.
- **ابدأ بنفسك**: ضيف إيميلك كـ `owner` واتأكد إنك دخلت الإدارة بيه، قبل الخطوة الجاية.

## ٦) شيل الحاجات الوهمية (بعد ما الخطوة ٥ تشتغل)
```sql
delete from public.staff where user_id = (select id from auth.users where phone = '201000000001');
```
- **Authentication ← Sign In / Providers ← Phone**: امسح أرقام الاختبار واقفل Phone، لحد ما يبقى فيه مزود SMS حقيقي.
- اختبار الحماية: اعمل حساب طالب بإيميل تاني، واكتب الإيميل ده مكان `201000000002` في أول `supabase/tests/02_rls_check.sql` وشغّله. لازم يطلع **"كله تمام"**.

## يتقال للفريق
- صفحتي **الدفع** و**الاستردادات** و**الكشف الأسبوعي** شغالين على البيانات الحقيقية.
- الحجوزات، وخطة العربيات، والأسعار لسه **بيانات تجريبية**، ومكتوب ده فوق كل صفحة منهم.
- أي حد معاه اللينك يقدر يعمل حساب **طالب** ويحجز، فما تنشروش برّه الفريق دلوقتي.
