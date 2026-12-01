// الوصف المقروء لملاحظة الدفعة بدل الصيغة التقنية (months=...;custom=1;note=...).
import 'package:active_class/utils/payment_note.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ar');
  });

  group('PaymentNote.readable', () {
    test('فاضية أو null: null', () {
      expect(PaymentNote.readable(null), isNull);
      expect(PaymentNote.readable('   '), isNull);
    });

    test('ملاحظة حرة أو إسقاط: زي ما هي', () {
      expect(PaymentNote.readable('دفعة من ولي الأمر'), 'دفعة من ولي الأمر');
      expect(PaymentNote.readable('إسقاط مديونية'), 'إسقاط مديونية');
      expect(PaymentNote.readable('تخفيض باقة'), 'تخفيض باقة');
    });

    test('شهر + ملاحظة (دفع باقة مقدّمًا)', () {
      final s = PaymentNote.readable('months=2026-12;custom=1;note=دفع باقة مقدّمًا')!;
      expect(s, contains('2026'));
      expect(s, contains('دفع باقة مقدّمًا'));
      expect(s, isNot(contains('months=')));
      expect(s, isNot(contains('custom=')));
    });

    test('hideMonths لمجموعة الباقة: من غير شهور', () {
      expect(
          PaymentNote.readable('months=2026-12;custom=1;note=دفع باقة مقدّمًا',
              hideMonths: true),
          'دفع باقة مقدّمًا');
    });

    test('أكتر من شهر', () {
      final s = PaymentNote.readable('months=2026-09,2026-10')!;
      expect(s, startsWith('عن '));
      expect(s, contains('،'));
    });

    test('حصص وإخوة ومبلغ معدّل من غير نص', () {
      expect(PaymentNote.readable('months=2026-12;sessions=3', hideMonths: true), '3 حصة');
      expect(PaymentNote.readable('months=2026-12;siblings=2', hideMonths: true),
          'عرض إخوة (2)');
      expect(PaymentNote.readable('months=2026-12;custom=1', hideMonths: true),
          'مبلغ معدّل يدويًا');
    });

    test('شهر بس من غير تفاصيل', () {
      expect(PaymentNote.readable('months=2026-12'), startsWith('عن '));
    });
  });
}
