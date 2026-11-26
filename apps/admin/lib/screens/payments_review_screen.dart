import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

class _Transfer {
  _Transfer(this.student, this.code, this.method, this.ref, this.amount);
  final String student;
  final String code;
  final PaymentMethod method;
  final String ref;
  final num amount;
  String? decision;
}

/// Assistant's main screen: match each transfer against the bank/wallet app,
/// then confirm or reject. Demo rows until the database is connected.
class PaymentsReviewScreen extends StatefulWidget {
  const PaymentsReviewScreen({super.key});

  @override
  State<PaymentsReviewScreen> createState() => _PaymentsReviewScreenState();
}

class _PaymentsReviewScreenState extends State<PaymentsReviewScreen> {
  final _rows = [
    _Transfer('أحمد محمود', 'MI-482113', PaymentMethod.instapay, '7731920045', 600),
    _Transfer('مريم علي', 'MI-093551', PaymentMethod.wallet, '010288811', 480),
    _Transfer('يوسف حسن', 'MI-771204', PaymentMethod.instapay, '7731920102', 720),
  ];

  @override
  Widget build(BuildContext context) {
    final pending = _rows.where((r) => r.decision == null).length;
    return Scaffold(
      appBar: AppBar(title: Text('تحويلات محتاجة مراجعة (${arabicDigits(pending)})')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'طابق الكود ورقم العملية والمبلغ مع تطبيق البنك أو المحفظة قبل التأكيد. صورة الشاشة لوحدها مش كفاية.',
          ),
          const SizedBox(height: 16),
          for (final r in _rows)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    SizedBox(width: 90, child: Text(egp(r.amount), style: Theme.of(context).textTheme.titleMedium)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${r.student} · ${r.code}'),
                          Text(
                            '${r.method.label} · رقم العملية ${r.ref}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (r.decision != null)
                      Text(r.decision!)
                    else ...[
                      OutlinedButton(onPressed: () => setState(() => r.decision = 'مرفوض'), child: const Text('رفض')),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: () => setState(() => r.decision = 'مؤكد'), child: const Text('تأكيد')),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
