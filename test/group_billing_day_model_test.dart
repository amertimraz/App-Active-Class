// spec 059 — Group.billingDay: التخزين والقراءة الآمنة.
import 'package:active_class/models/group_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Group.billingDay', () {
    test('الافتراضي null (زي الإعدادات العامة)', () {
      expect(Group(name: 'أ').billingDay, isNull);
    });

    test('toMap/fromMap بيحافظوا على القيمة', () {
      final g = Group(name: 'أ', billingDay: 15);
      expect(g.toMap()['billing_day'], 15);
      expect(Group.fromMap({...g.toMap(), 'id': 1}).billingDay, 15);
    });

    test('null بيفضل null', () {
      final g = Group(name: 'أ');
      expect(g.toMap()['billing_day'], isNull);
      expect(Group.fromMap({...g.toMap(), 'id': 1}).billingDay, isNull);
    });

    test('قيمة خارج 1..28 في fromMap تتعامل كـ null', () {
      for (final bad in [0, 29, -1, 100]) {
        final m = {...Group(name: 'أ').toMap(), 'id': 1, 'billing_day': bad};
        expect(Group.fromMap(m).billingDay, isNull, reason: '$bad');
      }
    });

    test('copyWith وclearBillingDay', () {
      final g = Group(name: 'أ', billingDay: 10);
      expect(g.copyWith(billingDay: 20).billingDay, 20);
      expect(g.copyWith(name: 'ب').billingDay, 10);
      expect(g.copyWith(clearBillingDay: true).billingDay, isNull);
    });
  });
}
