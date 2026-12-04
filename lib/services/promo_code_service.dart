// lib/services/promo_code_service.dart
//
// التحقق من كود خصم: قراءة مستند واحد معروف بالاسم (get) من السيرفر. القواعد
// بتمنع السرد (list) لغير الأدمن.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'package:active_class/utils/promo_code.dart';

const kPromoErrFormat = 'اكتب الكود زي ما وصلك (حروف إنجليزي وأرقام)';
const kPromoErrInvalid = 'الكود ده غير صحيح أو انتهت صلاحيته';
const kPromoErrOffline = 'تعذر التحقق من الكود — تأكد من الإنترنت وحاول تاني';
const kPromoErrDenied = 'تعذر التحقق من الكود دلوقتي — تواصل مع الدعم';

class PromoLookup {
  final PromoCode? promo;
  final String? error;
  const PromoLookup.ok(PromoCode this.promo) : error = null;
  const PromoLookup.fail(String this.error) : promo = null;
}

typedef PromoLookupFn = Future<PromoLookup> Function(String raw);

/// الحكم على مستند اتقرا (صرف — بيتختبر).
PromoLookup evaluatePromo(
    String code, Map<String, dynamic>? data, DateTime now) {
  final p = PromoCode.fromMap(code, data);
  if (p == null || !p.isUsable(now)) {
    return const PromoLookup.fail(kPromoErrInvalid);
  }
  return PromoLookup.ok(p);
}

Future<PromoLookup> lookupPromoCode(String raw) async {
  final code = normalizePromoCode(raw);
  if (!isValidPromoCodeFormat(code)) {
    return const PromoLookup.fail(kPromoErrFormat);
  }
  try {
    final auth = FirebaseAuth.instance;
    if (auth.currentUser == null) await auth.signInAnonymously();
    // من السيرفر بس: كاش قديم ما يمرّرش كود الأدمن وقفه.
    final doc = await FirebaseFirestore.instance
        .collection('promo_codes')
        .doc(code)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 12));
    return evaluatePromo(code, doc.data(), DateTime.now());
  } on FirebaseException catch (e) {
    debugPrint('lookupPromoCode: $e');
    return PromoLookup.fail(
        e.code == 'permission-denied' ? kPromoErrDenied : kPromoErrOffline);
  } catch (e) {
    debugPrint('lookupPromoCode: $e');
    return const PromoLookup.fail(kPromoErrOffline);
  }
}
