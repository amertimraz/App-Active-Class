// test/promo_code_test.dart — أكواد خصم المدرسين المسوّقين: المنطق والرسالة
// وخانة الكود في صفحة الباقات (من غير Firebase).
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:active_class/services/promo_code_service.dart';
import 'package:active_class/utils/promo_code.dart';
import 'package:active_class/views/license/promo_code_card.dart';

const _promo =
    PromoCode(code: 'AHMED20', percent: 20, teacherName: 'أحمد علي');

void main() {
  group('تنظيف الكود', () {
    test('حروف كبيرة وأرقام عربية وبلا مسافات/شرطات/علامات اتجاه', () {
      expect(normalizePromoCode(' ahmed-20 '), 'AHMED20');
      expect(normalizePromoCode('\u200Fahmed_٢٠\u202C'), 'AHMED20');
    });
    test('الصيغة', () {
      expect(isValidPromoCodeFormat('AHMED20'), isTrue);
      expect(isValidPromoCodeFormat('AB'), isFalse);
      expect(isValidPromoCodeFormat('أحمد'), isFalse);
      expect(isValidPromoCodeFormat('A/B/C'), isFalse);
      expect(isValidPromoCodeFormat('A' * 21), isFalse);
    });
  });

  group('المستند', () {
    final now = DateTime(2026, 12, 4);
    Map<String, dynamic> doc([Map<String, dynamic>? o]) =>
        {'percent': 20, 'teacherName': 'أحمد علي', 'active': true, ...?o};

    test('كود شغّال', () {
      final r = evaluatePromo('AHMED20', doc(), now);
      expect(r.error, isNull);
      expect([r.promo!.percent, r.promo!.teacherName], [20, 'أحمد علي']);
    });
    test('غير موجود / موقوف / منتهي / نسبة غلط / بلا اسم → مرفوض', () {
      for (final d in [
        null,
        doc({'active': false}),
        doc({'expiresAt': Timestamp.fromDate(DateTime(2026, 12, 3))}),
        doc({'percent': 0}),
        doc({'percent': 91}),
        doc({'percent': '20'}),
        doc({'teacherName': ' '}),
      ]) {
        expect(evaluatePromo('X20', d, now).error, kPromoErrInvalid,
            reason: '$d');
      }
    });
    test('تاريخ انتهاء في المستقبل مقبول', () {
      final r = evaluatePromo('X20',
          doc({'expiresAt': Timestamp.fromDate(DateTime(2027))}), now);
      expect(r.promo, isNotNull);
    });
  });

  test('حقول الطلب: الكود ونسبته وصاحبه بس، من غير أسعار', () {
    expect(promoRequestFields(_promo), {
      'promoCode': 'AHMED20',
      'promoPercent': 20,
      'promoTeacher': 'أحمد علي',
    });
  });

  test('صفحة الباقات ما بتعرضش أي سعر باقة', () {
    final src =
        File('lib/views/license/plans_page.dart').readAsStringSync();
    // المسموح الوحيد: فحص الخانة فاضية ولا لأ (بيحدد وظيفة الزر).
    final uses = RegExp(r'\.(price|originalPrice)\b(?!\.isEmpty)')
        .allMatches(src)
        .map((m) => m.group(0))
        .toList();
    expect(uses, isEmpty);
  });

  test('الكود للمدرسين الجدد بس', () {
    expect(canUsePromoCode('trial'), isTrue);
    expect(canUsePromoCode('trialExpired'), isTrue);
    for (final s in ['active', 'expired', 'suspended', 'loading']) {
      expect(canUsePromoCode(s), isFalse, reason: s);
    }
  });

  group('رسالة الواتساب', () {
    test('طلب تفعيل بكل التفاصيل', () {
      final m = buildPromoMessage(
        promo: _promo,
        isRequest: true,
        planName: 'باقة 4 شهور',
        teacherName: 'منى',
        teacherPhone: '01000000000',
        paymentMethod: 'InstaPay',
      );
      expect(m, contains('طلب تفعيل'));
      for (final line in [
        'كود الخصم: AHMED20',
        'نسبة الخصم: 20%',
        'صاحب الكود: أحمد علي',
        'الباقة: باقة 4 شهور',
        'الاسم: منى',
        'رقم الهاتف: 01000000000',
        'طريقة التحويل: InstaPay',
      ]) {
        expect(m, contains(line));
      }
      expect(m, isNot(contains('ملاحظة')));
      expect(m, isNot(contains('السعر')));
    });
    test('استفسار: بالكود من غير بيانات المدرس', () {
      final m = buildPromoMessage(
          promo: _promo, isRequest: false, planName: 'مدى الحياة');
      expect(m, contains('أستفسر'));
      expect(m, contains('كود الخصم: AHMED20'));
      expect(m, isNot(contains('السعر')));
      expect(m, isNot(contains('الاسم:')));
    });
  });

  group('خانة الكود', () {
    Future<void> pump(WidgetTester t, Widget child,
        {double scale = 1}) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        builder: (c, ch) => MediaQuery(
          data:
              MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: Directionality(textDirection: TextDirection.rtl, child: ch!),
        ),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ));
    }

    for (final scale in [1.0, 1.6]) {
      testWidgets('تحقق ناجح بيعرض النسبة وصاحب الكود، واستفسار وإلغاء ×$scale',
          (t) async {
        PromoCode? applied;
        var inquiries = 0;
        String? typed;
        await pump(
          t,
          StatefulBuilder(
            builder: (_, set) => PromoCodeCard(
              applied: applied,
              onChanged: (p) => set(() => applied = p),
              onInquire: () => inquiries++,
              lookup: (raw) async {
                typed = raw;
                return const PromoLookup.ok(_promo);
              },
            ),
          ),
          scale: scale,
        );
        await t.enterText(find.byType(TextField), 'ahmed20');
        await t.tap(find.text('تحقق'));
        await t.pumpAndSettle();
        expect(typed, 'ahmed20');
        expect(find.text('خصم 20% على اشتراكك'), findsOneWidget);
        expect(find.textContaining('تبع المدرس: أحمد علي'), findsOneWidget);
        await t.tap(find.text('استفسر على واتساب'));
        expect(inquiries, 1);
        await t.tap(find.text('إلغاء الكود'));
        await t.pumpAndSettle();
        expect(find.text('معاك كود خصم؟'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('كود غلط بيعرض الرسالة وما بيطبّقش حاجة', (t) async {
      var changed = false;
      await pump(
        t,
        PromoCodeCard(
          applied: null,
          onChanged: (_) => changed = true,
          onInquire: () {},
          lookup: (_) async => const PromoLookup.fail(kPromoErrInvalid),
        ),
      );
      await t.enterText(find.byType(TextField), 'NOPE');
      await t.tap(find.text('تحقق'));
      await t.pumpAndSettle();
      expect(find.text(kPromoErrInvalid), findsOneWidget);
      expect(changed, isFalse);
    });

    testWidgets('ملخص الخصم في نموذج الطلب: نسبة بس', (t) async {
      await pump(t, const PromoSummary(promo: _promo), scale: 1.6);
      expect(find.text('خصم 20% — كود المدرس: أحمد علي'), findsOneWidget);
      expect(find.textContaining('جنيه'), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}
