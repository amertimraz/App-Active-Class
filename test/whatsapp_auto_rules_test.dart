// test/whatsapp_auto_rules_test.dart — spec 056: قواعد الإرسال التلقائي الصرفة.
import 'package:flutter_test/flutter_test.dart';

import 'package:active_class/utils/whatsapp_auto_rules.dart';

void main() {
  examResultTests();
  test('مفتاح منع التكرار ثابت لنفس الطالب واليوم، ومختلف بين الأيام والطلاب', () {
    final a = waAbsenceDedupeKey('o1', 7, DateTime(2026, 11, 9, 8));
    final b = waAbsenceDedupeKey('o1', 7, DateTime(2026, 11, 9, 23, 30));
    expect(a, b);
    expect(a, 'o1|7|absence|2026-11-09');
    expect(waAbsenceDedupeKey('o1', 7, DateTime(2026, 11, 10)), isNot(a));
    expect(waAbsenceDedupeKey('o1', 8, DateTime(2026, 11, 9)), isNot(a));
  });

  test('رقم ولي الأمر: وطني، دولي، أرقام عربية، وغير صالح', () {
    expect(waRecipientPhone('01095258041', '20'), '201095258041');
    expect(waRecipientPhone('+201095258041', '20'), '201095258041');
    expect(waRecipientPhone('٠١٠٩٥٢٥٨٠٤١', '20'), '201095258041');
    expect(waRecipientPhone('', '20'), isNull);
    expect(waRecipientPhone(null, '20'), isNull);
    expect(waRecipientPhone('12', '20'), isNull);
  });

  test('متغيرات قالب الغياب: ترتيب الحقول واستبدال الفاضي', () {
    final v = waAbsenceVars(
      studentName: ' أحمد ',
      groupName: '',
      day: DateTime(2026, 11, 9),
      teacherName: '',
    );
    expect(v['student'], 'أحمد');
    expect(v['group'], '-');
    expect(v['date'], '2026-11-09');
    expect(v['teacher'], 'Active Class');
    expect(v['teacher_phone'], 'غير متاح'); // بدون رقم
    final w = waAbsenceVars(
        studentName: 'أ', groupName: 'ج', day: DateTime(2026, 11, 9),
        teacherName: 'أ/ سعد', teacherPhone: '+201012345678');
    expect(w['teacher_phone'], '+201012345678');
  });

  test('رقم المدرس للتواصل: صيغة دولية بـ+، وفاضي لو غير صالح', () {
    expect(waTeacherPhoneText('01012345678', '20'), '+201012345678');
    expect(waTeacherPhoneText('+201012345678', '20'), '+201012345678');
    expect(waTeacherPhoneText('', '20'), '');
    expect(waTeacherPhoneText(null, '20'), '');
    expect(waTeacherPhoneText('12', '20'), '');
  });

  test('مبلغ الرسالة: بدون كسور لو صحيح', () {
    expect(waAmountText(150), '150');
    expect(waAmountText(150.0), '150');
    expect(waAmountText(99.5), '99.50');
    expect(waAmountText(33.333), '33.33');
  });

  test('أسبوع ISO ومفتاح تذكير التأخر: نفس الأسبوع = نفس المفتاح', () {
    // الاثنين 2026-11-09 والأحد 2026-11-15 نفس الأسبوع، والاثنين اللي بعده لأ
    expect(waIsoWeekKey(DateTime(2026, 11, 9)), waIsoWeekKey(DateTime(2026, 11, 15)));
    expect(waIsoWeekKey(DateTime(2026, 11, 16)), isNot(waIsoWeekKey(DateTime(2026, 11, 15))));
    expect(waIsoWeekKey(DateTime(2026, 1, 1)), '2026-W01');
    expect(waIsoWeekKey(DateTime(2027, 1, 1)), '2026-W53'); // الجمعة 1 يناير 2027
    expect(waLateDedupeKey('o', 5, DateTime(2026, 11, 9)),
        waLateDedupeKey('o', 5, DateTime(2026, 11, 13)));
    expect(waLateDedupeKey('o', 5, DateTime(2026, 11, 9)),
        isNot(waLateDedupeKey('o', 6, DateTime(2026, 11, 9))));
  });

  test('إيصال: مفتاح منع التكرار بالدفعة، والمتغيرات والمتبقي ما يقلش عن صفر', () {
    final at = DateTime(2026, 11, 9, 10, 30);
    expect(waReceiptDedupeKey('o', 1, at, 200), waReceiptDedupeKey('o', 1, at, 200));
    expect(waReceiptDedupeKey('o', 1, at, 200), isNot(waReceiptDedupeKey('o', 1, at, 300)));
    final v = waReceiptVars(
        amount: 200, studentName: 'أحمد', monthLabel: 'نوفمبر 2026',
        remaining: -50, teacherName: 'أ/ سعد', teacherPhone: '+201012345678');
    expect(v['amount'], '200');
    expect(v['remaining'], '0');
    expect(v['teacher_phone'], '+201012345678');
    expect(waReceiptVars(amount: 1, studentName: 'أ', monthLabel: 'م', remaining: 0, teacherName: '')['teacher_phone'], 'غير متاح');
  });

  test('تذكير التأخر: المتغيرات', () {
    final v = waLateVars(studentName: 'أحمد', amount: 150.5, teacherName: '', teacherPhone: '');
    expect(v['amount'], '150.50');
    expect(v['teacher'], 'Active Class');
    expect(v['teacher_phone'], 'غير متاح');
  });

  group('waAbsenceNotBefore (مهلة قبل الإرسال)', () {
    final now = DateTime.utc(2026, 11, 19, 12, 0);
    test('تلقائي = ساعة', () {
      expect(waAbsenceNotBefore(now, auto: true), '2026-11-19T13:00:00.000Z');
    });
    test('يدوي = 3 دقايق', () {
      expect(waAbsenceNotBefore(now, auto: false), '2026-11-19T12:03:00.000Z');
    });
  });
}

// ── spec 061: درجة الامتحان ──
void examResultTests() {
  WaExamCandidate cand(int id,
          {double? grade = 15,
          bool absent = false,
          String? phone = '201000000000',
          bool consent = true,
          bool stopped = false}) =>
      WaExamCandidate(
          studentId: id,
          name: 'ط$id',
          grade: grade,
          absent: absent,
          phone: phone,
          consentGranted: consent,
          consentStopped: stopped);
  WaExamPrior prior(int sid, double g, String st, {String suffix = ''}) =>
      WaExamPrior.parse('o|$sid|exam_result|5|${waGradeText(g)}|20$suffix', st)!;
  WaExamPlan plan(List<WaExamCandidate> c, [List<WaExamPrior> p = const []]) =>
      planExamGradeSends(
          ownerId: 'o', examId: 5, maxGrade: 20, candidates: c, priors: p);

  group('spec 061 planExamGradeSends', () {
    test('مستوفي يتبعت، والباقي يتخطى بالسبب الصح', () {
      final r = plan([
        cand(1),
        cand(2, absent: true, grade: null),
        cand(3, grade: null),
        cand(4, phone: null),
        cand(5, consent: false),
        cand(6, stopped: true),
      ]);
      expect(r.sends.map((s) => s.candidate.studentId), [1]);
      expect(r.sends.single.dedupeKey, 'o|1|exam_result|5|15|20');
      expect(r.skipped[WaExamSkip.absent], ['ط2']);
      expect(r.skipped[WaExamSkip.noGrade], ['ط3']);
      expect(r.skipped[WaExamSkip.noPhone], ['ط4']);
      expect(r.skipped[WaExamSkip.noConsent], ['ط5']);
      expect(r.skipped[WaExamSkip.stopped], ['ط6']);
    });

    test('الصفر درجة صحيحة', () {
      final r = plan([cand(1, grade: 0)]);
      expect(r.sends.single.dedupeKey, 'o|1|exam_result|5|0|20');
    });

    test('نفس الدرجة اتبعتت = تخطي، حتى لو pending', () {
      for (final st in ['pending', 'sent', 'delivered', 'read']) {
        final r = plan([cand(1)], [prior(1, 15, st)]);
        expect(r.sends, isEmpty, reason: st);
        expect(r.skipped[WaExamSkip.alreadySent], ['ط1']);
      }
    });

    test('درجة معدّلة بعد إرسال = تصحيح بمفتاح جديد', () {
      final r = plan([cand(1, grade: 18)], [prior(1, 15, 'sent')]);
      expect(r.sends.single.isCorrection, isTrue);
      expect(r.sends.single.dedupeKey, 'o|1|exam_result|5|18|20');
      expect(r.corrections, 1);
    });

    test('pending بدرجة قديمة تتلغي ومش بتتحسب تصحيح', () {
      final r = plan([cand(1, grade: 18)], [prior(1, 15, 'pending')]);
      expect(r.cancelKeys, ['o|1|exam_result|5|15|20']);
      expect(r.sends.single.isCorrection, isFalse);
    });

    test('pending لطالب بقى غايب أو من غير درجة يتلغي', () {
      final r = plan([cand(1, absent: true, grade: null)],
          [prior(1, 15, 'pending')]);
      expect(r.cancelKeys, hasLength(1));
      expect(r.sends, isEmpty);
    });

    test('رسالة اتمنعت أو فشلت تتعاد بلاحقة، ومش بتتحسب تصحيح', () {
      var r = plan([cand(1)], [prior(1, 15, 'blocked')]);
      expect(r.sends.single.dedupeKey, 'o|1|exam_result|5|15|20|r1');
      expect(r.sends.single.isCorrection, isFalse);
      r = plan([cand(1)], [
        prior(1, 15, 'failed'),
        prior(1, 15, 'blocked', suffix: '|r1'),
      ]);
      expect(r.sends.single.dedupeKey, 'o|1|exam_result|5|15|20|r2');
    });

    test('تحليل مفتاح غريب يرجّع null', () {
      expect(WaExamPrior.parse('o|1|absence|2026-11-09', 'sent'), isNull);
    });

    test('متغيرات القالب: ترتيب وتنسيق وافتراضيات', () {
      final v = waExamResultVars(
          studentName: ' أحمد ',
          examName: 'اختبار',
          grade: 17.5,
          maxGrade: 20,
          teacherName: '');
      expect(v['grade'], '17.5');
      expect(v['max'], '20');
      expect(v['teacher'], 'Active Class');
      expect(v['teacher_phone'], 'غير متاح');
      expect(waExamResultVars(
              studentName: 'أ', examName: 'ب', grade: 0, maxGrade: 20,
              teacherName: 'م')['grade'],
          '0');
    });
  });
}
