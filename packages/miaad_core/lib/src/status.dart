/// Mirrors the Postgres enums in supabase/migrations, with Arabic labels.
library;

enum OrderStatus {
  pendingPayment('pending_payment', 'في انتظار الدفع'),
  paymentSubmitted('payment_submitted', 'تم إرسال الدفع'),
  paid('paid', 'مدفوع ومؤكد'),
  cancelled('cancelled', 'ملغي');

  const OrderStatus(this.wire, this.label);

  final String wire;
  final String label;

  static OrderStatus fromWire(String value) =>
      values.firstWhere((s) => s.wire == value, orElse: () => throw ArgumentError.value(value, 'OrderStatus'));
}

enum PaymentMethod {
  instapay('instapay', 'InstaPay'),
  wallet('wallet', 'محفظة إلكترونية'),
  cash('cash', 'كاش'),
  gateway('gateway', 'دفع إلكتروني');

  const PaymentMethod(this.wire, this.label);

  final String wire;
  final String label;
}

/// Server error codes raised by the RPCs, translated for students.
const rpcErrorMessages = <String, String>{
  'account_not_active': 'حسابك موقوف. كلّم الإدارة.',
  'no_days_selected': 'اختار يوم واحد على الأقل.',
  'not_an_operating_day': 'اليوم ده مفيهوش رحلات.',
  'invalid_stop': 'نقطة الركوب دي مش متاحة.',
  'invalid_return_slot': 'ميعاد العودة ده مش متاح.',
  'late_booking_closed': 'الحجز المتأخر لليوم ده قفل.',
  'no_seats_left': 'مفيش كراسي فاضية في منطقتك اليوم ده.',
  'day_already_booked': 'انت حاجز اليوم ده بالفعل.',
  'payment_deadline_passed': 'معاد الدفع عدّى والحجز اتلغى.',
  'transaction_ref_required': 'اكتب رقم العملية.',
  'transaction_ref_already_used': 'رقم العملية ده اتسجّل قبل كده.',
  'cancellation_closed': 'الإلغاء قفل بعد قفل الحجز يوم الخميس.',
  'payment_under_review': 'الدفع بتاعك تحت المراجعة، استنى التأكيد.',
  'invalid_phone': 'اكتب رقم موبايل مصري صحيح (010 / 011 / 012 / 015).',
  'invalid_credentials': 'الرقم أو الباسورد غلط.',
  'user_already_exists': 'الرقم ده عنده حساب بالفعل — ادخل بيه.',
  'weak_password': 'الباسورد لازم يبقى ٨ حروف أو أرقام على الأقل.',
  'email_confirm_on': 'إنشاء الحسابات مقفول من الإعدادات — بلّغ الإدارة (Confirm email لازم يتقفل في Supabase).',
  'phone_taken': 'الرقم ده عنده حساب بالفعل — ادخل بيه.',
  'phone_required': 'اكتب رقم موبايلك عشان الإدارة توصلك.',
  'has_upcoming_bookings': 'عندك حجز جاي أو دفع لسه مخلصش — لغيه أو استنى يعدّي، وبعدين امسح الحساب.',
  'staff_account': 'ده حساب موظف — المالك يشيله من الإدارة الأول.',
  'stops_required': 'لازم تفضل نقطة ركوب واحدة على الأقل.',
  'stop_name_required': 'اكتب اسم النقطة.',
  'invalid_time': 'الميعاد لازم يبقى زي 08:05.',
  'stop_has_bookings': 'فيه طلاب حاجزين على النقطة دي في أيام جاية — سيبها لحد ما الأيام دي تعدّي.',
  'invalid_code': 'الكود ٦ أرقام.',
  'name_required': 'اكتب اسمك بالكامل.',
  'university_required': 'اكتب اسم جامعتك.',
  'booking_not_active': 'اليوم ده مش محجوز.',
  'order_not_awaiting_payment': 'الحجز ده مش مستني دفع.',
  // Staff
  'forbidden': 'مش مسموحلك تعمل ده.',
  'amount_mismatch': 'المبلغ مش مطابق لإجمالي الحجز.',
  'payment_not_pending': 'التحويل ده اتراجع قبل كده.',
  'payment_not_found': 'التحويل مش موجود.',
  'order_not_found': 'الحجز مش موجود.',
  'refund_not_found': 'الاسترداد مش موجود.',
  'refund_not_pending': 'الاسترداد ده مش مستني ترجيع.',
  'owner_approval_required': 'الاستثناء محتاج موافقة المالك الأول.',
  'refund_not_awaiting_owner': 'الاسترداد ده مش مستني موافقة.',
  'refund_exceeds_paid': 'المبلغ أكبر من اللي الطالب دفعه (بعد الاستردادات اللي قبل كده).',
};

String messageForRpcError(String raw) {
  for (final entry in rpcErrorMessages.entries) {
    if (raw.contains(entry.key)) return entry.value;
  }
  return 'حصلت مشكلة، جرّب تاني.';
}
