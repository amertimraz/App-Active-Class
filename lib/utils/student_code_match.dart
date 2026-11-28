// lib/utils/student_code_match.dart
//
// مفتاح مقارنة متسامح لكود الطالب المقروء من QR/الباركود: بيتجاهل المسافات
// والحروف الخفية (اتجاه النص/عرض صفري) واختلاف حالة الحروف. مثال حقيقي: كارت
// مطبوع قديم فيه "G8- m07" وكود الطالب الحالي "G8-m07".
// دالة صرفة، بتتستخدم في بحث الماسحات بس (فحص تكرار الكود تطابق تام).

/// حروف خفية بتتجاهلها المقارنة (بالأرقام عشان ماتكتبش حروف اتجاه في الكود).
bool _isInvisible(int r) =>
    (r >= 0x200B && r <= 0x200F) || // عرض صفري + علامات الاتجاه
    (r >= 0x202A && r <= 0x202E) || // تضمين/تجاوز الاتجاه
    (r >= 0x2060 && r <= 0x2064) || // وصل الكلمات وغيره
    (r >= 0x2066 && r <= 0x2069) || // عزل الاتجاه
    r == 0xFEFF; // BOM

/// كود مُطبَّع للمقارنة: من غير مسافات ولا حروف خفية، وبحروف صغيرة.
String studentCodeKey(String raw) {
  final out = StringBuffer();
  for (final r in raw.runes) {
    if (_isInvisible(r)) continue;
    final ch = String.fromCharCode(r);
    if (ch.trim().isEmpty) continue; // مسافات/تابات/أسطر/NBSP
    out.write(ch);
  }
  return out.toString().toLowerCase();
}
