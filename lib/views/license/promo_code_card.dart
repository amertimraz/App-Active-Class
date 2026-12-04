// lib/views/license/promo_code_card.dart
//
// خانة «كود خصم» في صفحة الباقات، وملخص الخصم في نموذج الطلب. نسبة بس،
// من غير أي سعر.
import 'package:flutter/material.dart';

import 'package:active_class/config/theme.dart';
import 'package:active_class/services/promo_code_service.dart';
import 'package:active_class/utils/promo_code.dart';

const _green = Color(0xFF10B981);
const _whatsapp = Color(0xFF128C7E);

class PromoCodeCard extends StatefulWidget {
  final PromoCode? applied;
  final ValueChanged<PromoCode?> onChanged;
  final VoidCallback onInquire;
  final PromoLookupFn lookup;
  const PromoCodeCard({
    super.key,
    required this.applied,
    required this.onChanged,
    required this.onInquire,
    this.lookup = lookupPromoCode,
  });

  @override
  State<PromoCodeCard> createState() => _PromoCodeCardState();
}

class _PromoCodeCardState extends State<PromoCodeCard> {
  final _ctrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await widget.lookup(_ctrl.text);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = r.error;
    });
    if (r.promo != null) widget.onChanged(r.promo);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final applied = widget.applied;
    final accent = applied == null ? AppTheme.primaryColor : _green;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141B2D) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: applied == null ? _input(isDark) : _result(applied, isDark),
    );
  }

  Widget _title(String text, Color color, IconData icon) => Row(children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                  color: color)),
        ),
      ]);

  Widget _hint(String text, bool isDark) => Text(text,
      style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11.5,
          color: isDark ? Colors.white60 : Colors.black54));

  Widget _input(bool isDark) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('معاك كود خصم؟', isDark ? Colors.white : Colors.black87,
              Icons.local_offer_rounded),
          const SizedBox(height: 4),
          _hint('لو مدرس رشّحلك التطبيق، اكتب كوده هنا وشوف نسبة خصمك',
              isDark),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                textDirection: TextDirection.ltr,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _check(),
                style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5),
                decoration: InputDecoration(
                  hintText: 'كود الخصم',
                  hintStyle: const TextStyle(
                      fontFamily: 'Cairo', fontSize: 13, letterSpacing: 0),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _loading ? null : _check,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                minimumSize: const Size(76, 46),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Text('تحقق',
                      style: TextStyle(
                          fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
            ),
          ]),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!,
                style: const TextStyle(
                    fontFamily: 'Cairo', fontSize: 12, color: Colors.red)),
          ],
        ],
      );

  Widget _result(PromoCode p, bool isDark) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('خصم ${p.percent}% على اشتراكك', _green,
              Icons.check_circle_rounded),
          const SizedBox(height: 6),
          Text('كود الخصم ${p.code} تبع المدرس: ${p.teacherName}',
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : Colors.black87)),
          const SizedBox(height: 4),
          _hint('اختار باقتك وابعت طلب التفعيل، والخصم هيتبعت معاه.',
              isDark),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilledButton.icon(
              onPressed: widget.onInquire,
              style: FilledButton.styleFrom(backgroundColor: _whatsapp),
              icon: const Icon(Icons.chat_rounded, size: 16),
              label: const Text('استفسر على واتساب',
                  style: TextStyle(
                      fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
            ),
            TextButton(
              onPressed: () {
                _ctrl.clear();
                widget.onChanged(null);
              },
              child: const Text('إلغاء الكود',
                  style: TextStyle(fontFamily: 'Cairo', color: Colors.grey)),
            ),
          ]),
        ],
      );
}

/// ملخص الخصم جوه نموذج طلب الاشتراك.
class PromoSummary extends StatelessWidget {
  final PromoCode promo;
  const PromoSummary({super.key, required this.promo});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _green.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _green.withValues(alpha: 0.4)),
        ),
        child: Text('خصم ${promo.percent}% — كود المدرس: ${promo.teacherName}',
            style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12.5,
                fontWeight: FontWeight.w800)),
      );
}
