// spec 060 — Group: حقول باقة الحصص (التخزين والقراءة الآمنة)، ودالة فرق المزامنة.
import 'package:active_class/models/group_model.dart';
import 'package:active_class/services/sync_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Group.package*', () {
    test('الافتراضي: مش باقة وبدون إعدادات', () {
      final g = Group(name: 'أ');
      expect(g.isPackage, isFalse);
      expect(g.packageSessions, isNull);
      expect(g.packageStartDate, isNull);
      expect(g.effectivePackageSessions, kDefaultPackageSessions);
    });

    test('toMap/fromMap بيحافظوا على القيم (التاريخ بدون وقت)', () {
      final g = Group(
        name: 'أ',
        pricingType: GroupPricingType.package,
        packageSessions: 12,
        packageStartDate: DateTime(2026, 8, 14, 9, 30),
      );
      final m = g.toMap();
      expect(m['pricing_type'], 'package');
      expect(m['package_sessions'], 12);
      expect(m['package_start_date'], '2026-08-14');
      final back = Group.fromMap({...m, 'id': 1});
      expect(back.isPackage, isTrue);
      expect(back.packageSessions, 12);
      expect(back.packageStartDate, DateTime(2026, 8, 14));
      expect(back.effectivePackageSessions, 12);
    });

    test('قيم تالفة في fromMap بتتعامل كأنها مش محددة', () {
      for (final bad in [0, 61, -3, 500]) {
        final m = {
          ...Group(name: 'أ').toMap(),
          'id': 1,
          'package_sessions': bad,
          'package_start_date': 'مش تاريخ',
        };
        final g = Group.fromMap(m);
        expect(g.packageSessions, isNull, reason: '$bad');
        expect(g.packageStartDate, isNull);
        expect(g.effectivePackageSessions, kDefaultPackageSessions);
      }
    });

    test('copyWith وclearPackage', () {
      final g = Group(
          name: 'أ',
          pricingType: GroupPricingType.package,
          packageSessions: 8,
          packageStartDate: DateTime(2026, 8, 14));
      expect(g.copyWith(packageSessions: 10).packageSessions, 10);
      expect(g.copyWith(name: 'ب').packageStartDate, DateTime(2026, 8, 14));
      final cleared = g.copyWith(clearPackage: true);
      expect(cleared.packageSessions, isNull);
      expect(cleared.packageStartDate, isNull);
    });
  });

  group('packageDiffers', () {
    test('نفس القيم: مفيش فرق', () {
      expect(packageDiffers(8, '2026-08-14', 8, '2026-08-14'), isFalse);
      expect(packageDiffers(null, null, null, null), isFalse);
      expect(packageDiffers(8, '2026-08-14T00:00:00', 8, '2026-08-14'), isFalse);
    });

    test('أي فرق في العدد أو التاريخ', () {
      expect(packageDiffers(12, '2026-08-14', 8, '2026-08-14'), isTrue);
      expect(packageDiffers(8, '2026-08-15', 8, '2026-08-14'), isTrue);
      expect(packageDiffers(8, '2026-08-14', null, null), isTrue);
    });

    test('قيمة تالفة = null', () {
      expect(packageDiffers(0, 'x', null, null), isFalse);
      expect(packageDiffers(99, '', null, null), isFalse);
    });
  });
}
