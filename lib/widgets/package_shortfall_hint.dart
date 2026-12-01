// lib/widgets/package_shortfall_hint.dart
// spec 060 — هنت في شاشات تسجيل الدفع: الطالب دخل في نص باقة حصص فأقل من الباقة بكام
// حصة، وسعر مقترح بنسبة اللي هيحضره. «اعتمد» بينفّذ السعر المقترح (والفرق بيتسقط)،
// ولو ما اتضغطش الدفع بيتحسب عادي بالسعر الكامل.
import 'package:flutter/material.dart';
import 'package:active_class/config/theme.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/utils/pricing_helper.dart';

class PackageShortfallHint extends StatelessWidget {
  const PackageShortfallHint({
    super.key,
    required this.shortfall,
    required this.applied,
    required this.onApply,
    required this.onUndo,
  });

  final PackageShortfall shortfall;
  final bool applied;
  final VoidCallback onApply;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = shortfall;
    final suggested = FormatHelper.formatCurrency(s.suggested);
    return Container(
      key: const ValueKey('package-shortfall-hint'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cautionSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.caution.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.lightbulb_outline_rounded, color: t.caution, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'الطالب ده أقل من الباقة ${s.missedLabel} (هيحضر ${s.attends} من ${s.size} حصص).',
                style: AppType.label.copyWith(color: t.ink),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            'السعر المقترح للباقة: $suggested بدل ${FormatHelper.formatCurrency(s.fullPrice)}. '
            'لو ما اعتمدتوش بيتحاسب بالسعر العادي.',
            style: AppType.caption.copyWith(color: t.inkSoft),
          ),
          const SizedBox(height: 8),
          if (!applied)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                onPressed: onApply,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: Text('اعتمد $suggested'),
              ),
            )
          else
            Row(children: [
              Icon(Icons.check_circle_rounded, color: t.positive, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text('اتطبّق السعر المقترح ($suggested)',
                    style: AppType.label.copyWith(color: t.positive)),
              ),
              TextButton(onPressed: onUndo, child: const Text('تراجع')),
            ]),
        ],
      ),
    );
  }
}
