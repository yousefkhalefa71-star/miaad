import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/supabase_mapping.dart';

void main() {
  test('return slot labels are 12-hour Arabic', () {
    expect(slotLabel('14:30:00'), '٢:٣٠');
    expect(slotLabel('16:00:00'), '٤:٠٠');
    expect(slotLabel('12:15:00'), '١٢:١٥');
  });

  test('dates round-trip in the database format', () {
    expect(formatDate(DateTime(2027, 2, 6)), '2027-02-06');
    expect(parseDate('2027-02-06'), DateTime(2027, 2, 6));
  });

  test('stop row with its zone', () {
    final stop = stopFromRow({
      'id': 's1',
      'name': 'الموقف',
      'zones': {'name': 'منطقة ١', 'departure_time': '06:45:00'},
    });
    expect(stop.zoneName, 'منطقة ١');
    expect(stop.departure, '06:45');
  });

  test('order row with active and cancelled days and an open refund', () {
    final order = orderFromRow({
      'id': 'o1',
      'week_start': '2027-02-06',
      'reference_code': 'MI-000123',
      'status': 'paid',
      'pay_by': '2027-02-04T20:00:00+00:00',
      'total_amount': 240,
      'bookings': [
        {
          'id': 'b2',
          'service_date': '2027-02-08',
          'status': 'cancelled_by_student',
          'price': 120,
          'return_slot_id': 'r1',
          'stops': {
            'id': 's1',
            'name': 'الموقف',
            'zones': {'name': 'منطقة ١', 'departure_time': '06:45:00'},
          },
        },
        {
          'id': 'b1',
          'service_date': '2027-02-06',
          'status': 'active',
          'price': 120,
          'return_slot_id': 'r2',
          'stops': {
            'id': 's1',
            'name': 'الموقف',
            'zones': {'name': 'منطقة ١', 'departure_time': '06:45:00'},
          },
        },
      ],
      'refunds': [
        {'amount': 120, 'status': 'pending'},
        {'amount': 50, 'status': 'paid_out'},
      ],
    });

    expect(order.status, OrderStatus.paid);
    expect(order.days.map((d) => d.date), [DateTime(2027, 2, 6)]);
    expect(order.cancelledDays.map((d) => d.date), [DateTime(2027, 2, 8)]);
    expect(order.unitPrice, 120);
    expect(order.refundDue, 120, reason: 'paid-out refunds are not owed any more');
    expect(order.stop.name, 'الموقف');
    expect(order.payBy.isUtc, isFalse);
  });

  test('create_order items', () {
    const stop = Stop(id: 's9', name: '', zoneName: '', departure: '');
    final items = orderItems(stop, [DayChoice(date: DateTime(2027, 2, 6), returnSlotId: 'r1')]);
    expect(items, [
      {'date': '2027-02-06', 'stop_id': 's9', 'return_slot_id': 'r1'},
    ]);
  });

  test('phones from Supabase get a plus sign', () {
    expect(e164('201012345678'), '+201012345678');
    expect(e164('+201012345678'), '+201012345678');
  });

  test('staff order row: only the submitted payment counts as the transfer', () {
    final o = staffOrderFromRow({
      'id': 'o1',
      'reference_code': 'MI-100200',
      'total_amount': 240,
      'status': 'payment_submitted',
      'profiles': {'full_name': 'سارة'},
      'payments': [
        {'method': 'instapay', 'transaction_ref': 'OLD', 'status': 'rejected'},
        {'method': 'wallet', 'transaction_ref': null, 'proof_path': 'u/o1/1.jpg', 'status': 'submitted'},
      ],
    });
    expect(o.studentName, 'سارة');
    expect(o.status, OrderStatus.paymentSubmitted);
    expect(o.transfer, (method: PaymentMethod.wallet, ref: '', proofPath: 'u/o1/1.jpg'));
    final cash = staffOrderFromRow({
      'id': 'o2',
      'reference_code': 'MI-1',
      'total_amount': 120,
      'status': 'pending_payment',
      'payments': [],
    });
    expect(cash.transfer, isNull);
  });
}
