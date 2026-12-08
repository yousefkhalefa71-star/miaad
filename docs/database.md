# قاعدة البيانات — ميعاد

الملفات: [`supabase/migrations/20261126000000_init.sql`](../supabase/migrations/20261126000000_init.sql) (الهيكل والقواعد) و[`supabase/seed.sql`](../supabase/seed.sql) (بيانات تجريبية).

## الجداول
| المجموعة | الجداول | ملاحظات |
|---|---|---|
| الناس | `profiles` (الطلاب)، `staff` (مالك / مساعد) | الطالب يسجّل برقم الموبايل؛ الرقم بييجي من تسجيل الدخول مش من التطبيق |
| الشبكة | `routes` ← `zones` (ميعاد تحرك واحد) ← `stops`، و`return_slots` | الخط فيه مواعيد القفل وأيام التشغيل كإعدادات؛ أكتوبر = سطر جديد في `routes` |
| الأسعار | `price_rules` | سجل بتاريخ سريان، مفيش تعديل على سطر قديم؛ الحجز بياخد نسخة من السعر |
| العربيات | `operators`، `vehicle_types`، `vehicle_type_rates` (للمالك فقط)، `vehicles` | المساعد مايشوفش الأجرة ولا الهامش |
| الحجز والفلوس | `orders` (أسبوع الطالب، كود MI-xxxxxx)، `bookings` (يوم)، `payments`، `refunds` | الطالب مايكتبش فيها مباشرة — بس من خلال الدوال |
| التشغيل | `trips`، `trip_passengers` (الحضور)، `trip_issues` | الذهاب لكل منطقة، العودة لكل ميعاد |
| أخرى | `complaints`، `route_requests` (طلب خط جديد)، `audit_log` | سجل التعديلات للمالك فقط |

## دورة الحجز والدفع
```
create_order  →  pending_payment ──submit_payment──▶ payment_submitted ──confirm_payment──▶ paid
                       │  ▲                                  │
                       │  └────────── reject_payment ────────┘ (قبل المهلة)
                       └── المهلة عدّت ──▶ cancelled (cancel_unpaid_orders)
```
- **الدفع تحويل بس** (InstaPay أو محفظة) بصورة التحويل، مفيش كاش.
- **المهلة (`pay_by`)**: الحجز العادي = قفل الخميس ٢٣:٣٠؛ الحجز المتأخر = ٢٠:٠٠ قبل أقرب يوم فيه.
- **الحجز المتأخر** ياخد كرسي فاضي في عربيات اتخططت فعلًا للمنطقة، والسعر + الزيادة.
- **الإلغاء** قبل القفل بس؛ اليوم المدفوع يتحول لاسترداد "حسب السياسة" يقدر المساعد يصرفه. الاستثناءات تحتاج موافقة مالك.
- **منع الحجز المزدوج**: يوم واحد لكل طالب، وكود التحويل ما يتستخدمش مرتين.

## الدوال (RPC)
- **الطالب:** `register_profile`، `create_order`، `submit_payment`، `cancel_booking`، `my_trips_today`
- **الكابتن:** `mark_attendance`، `trip_event` (اتحركنا/وصلنا)، `report_trip_issue`
- **الموظفين:** `confirm_payment`، `reject_payment`، `mark_refund_paid`، `request_exception_refund`، `approve_refund` (مالك)، `set_student_status`
- **المجدول (pg_cron):** `private.cancel_unpaid_orders` كل ١٠ دقايق، و`private.weekly_reminder` كل ساعة (بيبعت تذكير الساعة ٩ بالليل يوم القفل بس).
- **الإشعارات:** جدول `notifications` (كل طالب بيشوف بتاعته بس). بتتكتب لوحدها لما الدفع يتأكد أو يترفض، أو الحجز يتلغي لعدم الدفع، أو المرتجع يتصرف، أو الشكوى تتقفل.
- **إشعار الموبايل:** أي سطر جديد في `notifications` بيبعته (عن طريق pg_net) لدالة `push` (Edge Function في `supabase/functions/push`)، اللي بتبعته بـ Firebase لأجهزة الطالب في `push_tokens`. محتاجة سر `FIREBASE_SERVICE_ACCOUNT` في Edge Function Secrets؛ من غيره بترد "push off" والجرس جوه التطبيق شغال عادي.

## لسه ماتعملش (المرحلة ٢)
اقتراح أرخص خليط عربيات، تحويل الكرسي من قايمة الانتظار، كشف الركاب، الكشف الأسبوعي للمكتب، رسائل واتساب، أولوية الكابتن.

## حالة الاختبار
⚠️ الملف **لم يُشغَّل على قاعدة بيانات بعد** (مفيش Postgres/Docker على الجهاز). أول تشغيل هيكون على مشروع Supabase للتطوير.
