// lib/utils/promo_code.dart
//
// أكواد خصم المدرسين المسوّقين — منطق صرف (بيتختبر): تنظيف الكود، قراءة
// المستند، ونص رسالة الواتساب. بنعرض نسبة الخصم بس من غير أي سعر. المستند في
// promo_codes/{CODE} بيكتبه الأدمن بس من لوحة التحكم.
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:active_class/models/free_month_promo.dart';
import 'package:active_class/utils/phone_helper.dart';

const kPromoMinPercent = 1;
const kPromoMaxPercent = 90;

/// الكود للمدرسين الجدد بس (تجربة جارية أو منتهية)، مش للتجديد.
/// [stateName] = LicenseState.name.
bool canUsePromoCode(String stateName) =>
    promoAudienceForState(stateName) == kPromoAudienceNew;

final _codeFormat = RegExp(r'^[A-Z0-9]{3,20}$');

// مسافات وشرطات وعلامات اتجاه بتيجي مع النسخ من واتساب.
final _codeNoise =
    RegExp(r'[\s\-_\u200B-\u200F\u202A-\u202E\u2066-\u2069\u061C\uFEFF]');

/// نفس التنظيف لازم يتطبّق في لوحة الأدمن عند حفظ الكود (معرّف المستند).
String normalizePromoCode(String raw) =>
    PhoneHelper.toLatinDigits(raw).replaceAll(_codeNoise, '').toUpperCase();

bool isValidPromoCodeFormat(String normalized) =>
    _codeFormat.hasMatch(normalized);

class PromoCode {
  final String code;
  final int percent;

  /// اسم المدرس صاحب الكود زي ما كتبه الأدمن.
  final String teacherName;
  final bool active;
  final DateTime? expiresAt;

  const PromoCode({
    required this.code,
    required this.percent,
    required this.teacherName,
    this.active = true,
    this.expiresAt,
  });

  /// null لو المستند ناقص أو نسبته برّه المسموح.
  static PromoCode? fromMap(String code, Map<String, dynamic>? m) {
    if (m == null) return null;
    final percent = m['percent'];
    final name = m['teacherName'];
    if (percent is! int ||
        percent < kPromoMinPercent ||
        percent > kPromoMaxPercent) {
      return null;
    }
    if (name is! String || name.trim().isEmpty) return null;
    final exp = m['expiresAt'];
    return PromoCode(
      code: code,
      percent: percent,
      // من غير trim: قاعدة Firestore بتقارن الاسم حرفيًا بالمستند.
      teacherName: name,
      active: m['active'] == true,
      expiresAt: exp is Timestamp ? exp.toDate() : null,
    );
  }

  bool isUsable(DateTime now) =>
      active && (expiresAt == null || expiresAt!.isAfter(now));
}

/// الحقول اللي بتتضاف على مستند upgrade_requests. قاعدة Firestore بترفض
/// الطلب لو الكود/النسبة/الاسم مش مطابقين للمستند.
Map<String, dynamic> promoRequestFields(PromoCode promo) => {
      'promoCode': promo.code,
      'promoPercent': promo.percent,
      'promoTeacher': promo.teacherName,
    };

/// رسالة الواتساب الجاهزة. [isRequest] طلب تفعيل اتبعت من النموذج، وإلا
/// استفسار قبل الطلب.
String buildPromoMessage({
  required PromoCode promo,
  required bool isRequest,
  String? planName,
  String? teacherName,
  String? teacherPhone,
  String? paymentMethod,
  String? note,
}) {
  final b = StringBuffer()
    ..writeln(isRequest
        ? 'مرحبًا، بعت طلب تفعيل لتطبيق Active Class بكود خصم.'
        : 'مرحبًا، أنا مدرس وعايز أستفسر عن تطبيق Active Class ومعايا كود خصم.');
  void line(String label, String? v) {
    final t = v?.trim() ?? '';
    if (t.isNotEmpty) b.writeln('$label: $t');
  }

  line('كود الخصم', promo.code);
  line('نسبة الخصم', '${promo.percent}%');
  line('صاحب الكود', promo.teacherName);
  line('الباقة', planName);
  line('الاسم', teacherName);
  line('رقم الهاتف', teacherPhone);
  line('طريقة التحويل', paymentMethod);
  line('ملاحظة', note);
  return b.toString().trimRight();
}
