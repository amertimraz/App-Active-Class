// lib/views/exams/wa_exam_send_sheet.dart
//
// spec 061 — إرسال درجات امتحان لأولياء الأمور تلقائيًا عبر واتساب الرسمي.
// بتتنده من شاشتي رصد الدرجات ونتائج الامتحان الإلكتروني. بتجهّز خطة
// (مين يتبعتله ومين يتخطى وليه)، وتعرض تأكيد فيه العدد والرصيد، وبعدها بتحط
// الطلبات. مفيش إرسال من غير ضغطة التأكيد.
import 'package:flutter/material.dart';

import 'package:active_class/models/exam_grade_model.dart';
import 'package:active_class/models/exam_model.dart';
import 'package:active_class/services/whatsapp_auto_service.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/utils/whatsapp_auto_rules.dart';
import 'package:active_class/views/settings/settings_page.dart'
    show openWaAutoSettings;

const _kSkipLabels = <WaExamSkip, String>{
  WaExamSkip.absent: 'غايب عن الامتحان',
  WaExamSkip.noGrade: 'من غير درجة',
  WaExamSkip.noPhone: 'من غير رقم ولي أمر صالح',
  WaExamSkip.noConsent: 'من غير موافقة ولي الأمر',
  WaExamSkip.stopped: 'ولي الأمر أوقف الرسايل',
  WaExamSkip.alreadySent: 'اتبعتت له الدرجة دي قبل كده',
};

/// بيجهّز ويؤكد وينفّذ. [grades] = الدرجات المراد إرسالها (الإلكتروني: المعتمدة).
Future<void> sendExamGradesAuto(
    BuildContext context, Exam exam, List<ExamGrade> grades) async {
  final svc = WhatsAppAutoService.instance;
  final state = await svc.examSendState();
  if (!context.mounted) return;
  if (state != WaExamSendState.ready) {
    await _showNotReady(context, state);
    return;
  }
  WaExamPlan plan;
  ({int remaining, int limit, int used, int extra})? quota;
  try {
    plan = await svc.planExam(exam, grades);
    quota = await svc.loadQuota().catchError((_) => null);
  } on WaAutoException catch (e) {
    ToastHelper.error(e.message);
    return;
  } catch (_) {
    ToastHelper.error('تعذّر تجهيز الإرسال. ما اتبعتش حاجة، حاول تاني');
    return;
  }
  if (!context.mounted) return;

  if (plan.sends.isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مفيش جديد يتبعت'),
        content: SingleChildScrollView(child: _skippedList(plan)),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('تمام')),
        ],
      ),
    );
    // لو فيه رسايل pending قديمة اتلغت من الخطة، نلغيها برضه.
    if (plan.cancelKeys.isNotEmpty) {
      try {
        await svc.sendExamPlan(exam, plan);
      } catch (_) {}
    }
    return;
  }

  final n = plan.sends.length;
  final overBalance = quota != null && quota.remaining < n;
  final nightNote = _outsideWindow(DateTime.now());
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('إرسال الدرجات تلقائيًا؟'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('هيتبعت $n رسالة بدرجة "${exam.name}" من رقم Active Class، '
                  'وكل رسالة بتتخصم من رصيدك.'),
              if (plan.corrections > 0) ...[
                const SizedBox(height: 6),
                Text('منهم ${plan.corrections} درجة معدّلة بعد ما اتبعتت قبل كده.',
                    style: TextStyle(color: Colors.blue.shade800)),
              ],
              if (quota != null) ...[
                const SizedBox(height: 6),
                Text('رصيدك المتبقي: ${quota.remaining} رسالة.'),
              ],
              if (overBalance) ...[
                const SizedBox(height: 6),
                Text(
                    'الرصيد أقل من العدد: هيتبعت ${quota!.remaining} بس والباقي هيتوقف لحد ما تزوّد الباقة.',
                    style: TextStyle(color: Colors.red.shade800)),
              ],
              if (nightNote) ...[
                const SizedBox(height: 6),
                Text('الوقت دلوقتي برّه ساعات الإرسال، الرسايل هتتبعت الصبح.',
                    style: TextStyle(color: Colors.orange.shade800)),
              ],
              if (plan.skippedCount > 0) ...[
                const SizedBox(height: 10),
                _skippedList(plan),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('إرسال $n')),
      ],
    ),
  );
  if (ok != true) return;

  try {
    final queued = await svc.sendExamPlan(exam, plan);
    ToastHelper.success('اتحطت $queued رسالة في الإرسال، وحالتها هتظهر في '
        '«آخر الرسايل» في صفحة الإرسال التلقائي');
  } on WaAutoException catch (e) {
    ToastHelper.error(e.message);
  }
}

bool _outsideWindow(DateTime now) {
  // ساعات الإرسال الافتراضية 8-22 (القيمة الفعلية على السيرفر، دي للتنبيه بس).
  final h = now.hour;
  return h < 8 || h >= 22;
}

Widget _skippedList(WaExamPlan plan) {
  final entries = plan.skipped.entries.toList();
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text('هيتخطّوا:',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
      for (final e in entries)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('• ${_kSkipLabels[e.key]} (${e.value.length}): '
              '${e.value.join("، ")}',
              style: const TextStyle(fontSize: 12)),
        ),
    ],
  );
}

/// الخدمة مش جاهزة: نقول للمدرس إيه الناقص، ونوديه للصفحة لو هو اللي يقدر يصلّحه.
Future<void> _showNotReady(BuildContext context, WaExamSendState s) async {
  final (String msg, bool canOpen) = switch (s) {
    WaExamSendState.autoOff => (
        'الإرسال التلقائي مقفول عندك. افتح «الإرسال التلقائي» وفعّل '
            '**إرسال واتساب تلقائي**، وبعدين ارجع واضغط الزر تاني.',
        true
      ),
    WaExamSendState.examTypeOff => (
        'نوع «درجة الامتحان» مقفول. افتح «الإرسال التلقائي» وشغّله من '
            '«أنواع الرسايل التلقائية».',
        true
      ),
    WaExamSendState.locked => (
        'الخدمة لسه ما اتفتحتش لحسابك من الإدارة. افتح «الإرسال التلقائي» '
            'واضغط «اطلب التفعيل على واتساب».',
        true
      ),
    WaExamSendState.paused => (
        'الخدمة موقوفة مؤقتًا من الإدارة. تواصل معانا من صفحة الإرسال التلقائي.',
        true
      ),
    WaExamSendState.ready => ('', false),
  };
  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('الإرسال التلقائي مش جاهز'),
      content: Text(msg.replaceAll('**', '')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('لاحقًا')),
        if (canOpen)
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('افتح الإرسال التلقائي')),
      ],
    ),
  );
  if (open == true) await openWaAutoSettings();
}
