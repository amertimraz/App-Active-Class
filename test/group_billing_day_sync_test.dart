// spec 059 — مزامنة يوم نزول المديونية: اكتشاف الفرق بين السيرفر والمحلي.
import 'package:active_class/config/constants.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/services/sync_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('billingDayDiffers', () {
    test('null مقابل null = متطابقين (زي العام)', () {
      expect(billingDayDiffers(null, null), isFalse);
    });
    test('نفس الرقم = متطابقين', () {
      expect(billingDayDiffers(15, 15), isFalse);
      expect(billingDayDiffers(15.0, 15), isFalse); // رقم عشري من JSON
      expect(billingDayDiffers('15', 15), isFalse);
    });
    test('السيرفر عنده يوم والمحلي فاضي = فرق (فجوة نسخة قديمة)', () {
      expect(billingDayDiffers(15, null), isTrue);
    });
    test('المحلي عنده يوم والسيرفر فاضي = فرق', () {
      expect(billingDayDiffers(null, 10), isTrue);
    });
    test('رقمين مختلفين = فرق', () {
      expect(billingDayDiffers(10, 20), isTrue);
    });
    test('قيمة خارج النطاق بتتعامل كـnull', () {
      expect(billingDayDiffers(0, null), isFalse);
      expect(billingDayDiffers(29, null), isFalse);
      expect(billingDayDiffers(0, 10), isTrue);
    });
  });

  group('حمولة المجموعة', () {
    test('اسم العمود المحلي والسيرفر واحد', () {
      expect(COL_GROUP_BILLING_DAY, 'billing_day');
      final g = Group(name: 'أ', billingDay: 12);
      expect(g.toMap()[COL_GROUP_BILLING_DAY], 12);
    });
    test('مجموعة بلا يوم بتبعت null صريحة (مش بتختفي)', () {
      final m = Group(name: 'أ').toMap();
      expect(m.containsKey(COL_GROUP_BILLING_DAY), isTrue);
      expect(m[COL_GROUP_BILLING_DAY], isNull);
    });
  });
}
