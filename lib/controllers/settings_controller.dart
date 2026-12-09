// lib/controllers/settings_controller.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:active_class/config/constants.dart';
import 'package:active_class/controllers/at_risk_controller.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/team_settings_service.dart';
import 'package:active_class/services/notification_service.dart';
import 'package:active_class/controllers/dashboard_controller.dart';
import 'package:active_class/controllers/license_controller.dart';
import 'package:active_class/services/parent_portal_service.dart';
import 'package:active_class/utils/auto_absent.dart';
import 'package:active_class/utils/recitation.dart';
import 'package:active_class/utils/billing_day.dart';
import 'package:active_class/utils/pricing_helper.dart';

class CurrencyOption {
  final String code; // e.g., SAR
  final String nameAr; // e.g., ريال سعودي
  final String symbol; // e.g., ر.س or ريال

  const CurrencyOption(
      {required this.code, required this.nameAr, required this.symbol});
}

class CountryDialOption {
  final String code; // ISO alpha-2/3 approx
  final String nameAr;
  final String dial; // e.g., 20 for Egypt
  const CountryDialOption(
      {required this.code, required this.nameAr, required this.dial});
}

class SettingsController extends GetxController {
  // Supported Arabic currencies + USD
  static const List<CurrencyOption> supported = [
    CurrencyOption(code: 'EGP', nameAr: 'جنيه مصري', symbol: 'جنيه'),
    CurrencyOption(code: 'SAR', nameAr: 'ريال سعودي', symbol: 'ريال'),
    CurrencyOption(code: 'AED', nameAr: 'درهم إماراتي', symbol: 'درهم'),
    CurrencyOption(code: 'KWD', nameAr: 'دينار كويتي', symbol: 'دينار'),
    CurrencyOption(code: 'QAR', nameAr: 'ريال قطري', symbol: 'ريال'),
    CurrencyOption(code: 'BHD', nameAr: 'دينار بحريني', symbol: 'دينار'),
    CurrencyOption(code: 'OMR', nameAr: 'ريال عماني', symbol: 'ريال'),
    CurrencyOption(code: 'JOD', nameAr: 'دينار أردني', symbol: 'دينار'),
    CurrencyOption(code: 'MAD', nameAr: 'درهم مغربي', symbol: 'درهم'),
    CurrencyOption(code: 'TND', nameAr: 'دينار تونسي', symbol: 'دينار'),
    CurrencyOption(code: 'DZD', nameAr: 'دينار جزائري', symbol: 'دينار'),
    CurrencyOption(code: 'LYD', nameAr: 'دينار ليبي', symbol: 'دينار'),
    CurrencyOption(code: 'IQD', nameAr: 'دينار عراقي', symbol: 'دينار'),
    CurrencyOption(code: 'LBP', nameAr: 'ليرة لبنانية', symbol: 'ليرة'),
    CurrencyOption(code: 'SYP', nameAr: 'ليرة سورية', symbol: 'ليرة'),
    CurrencyOption(code: 'YER', nameAr: 'ريال يمني', symbol: 'ريال'),
    CurrencyOption(code: 'SDG', nameAr: 'جنيه سوداني', symbol: 'جنيه'),
    CurrencyOption(code: 'MRU', nameAr: 'أوقية موريتانية', symbol: 'أوقية'),
    CurrencyOption(code: 'USD', nameAr: 'دولار أمريكي', symbol: 'دولار'),
  ];

  static const String _keyCurrency = 'currency_code';
  static const String _keyCountryDial = 'country_dial';
  static const String _keyUse24h = 'use_24h_time_format';

  // WhatsApp group-send button control
  static const String _keyWaEnabled = 'wa_button_enabled';
  static const String _keyWaSendDay = 'wa_send_day';

  // إخفاء ماسح QR — للمدرسين اللي مش بيطبعوا أكواد QR للطلاب
  static const String _keyHideQrPayment = 'hide_qr_payment';
  static const String _keyHideQrAttendance = 'hide_qr_attendance';

  // مهلة السماح قبل ما الطالب يتعتبر "متأخر" عن دفع الشهر الحالي
  static const String _keyPaymentGraceDays = 'payment_grace_days';

  // Teacher info keys
  static const String _keyTeacherFullName = 'teacher_full_name';
  static const String _keyTeacherAvatar = 'teacher_avatar_path';
  static const String _keyTeacherSpecialization = 'teacher_specialization';
  static const String _keyTeacherPhone = 'teacher_phone';
  static const String _keyTeacherEmail = 'teacher_email';
  static const String _keyTeacherSchool = 'teacher_school';
  static const String _keyTeacherGender = 'teacher_gender'; // 'male' | 'female'

  final RxString currencyCode = 'EGP'.obs; // افتراضي: جنيه مصري
  final RxString countryDial = '20'.obs; // افتراضي: مصر
  final RxBool use24hFormat = true.obs;

  // زر إرسال الواتساب للمجموعة
  final RxBool whatsappEnabled = true.obs; // إظهار/إخفاء الزر
  final RxInt whatsappSendDay = 1.obs; // اليوم الذي يظهر فيه الزر (1-28)

  // إخفاء ماسح QR في شاشتي الدفع/الحضور، ويظهر بس البحث اليدوي
  final RxBool hideQrInPayment = false.obs;
  final RxBool hideQrInAttendance = false.obs;

  // دعم جهاز قارئ باركود خارجي (HID) في شاشتَي الحضور/الدفع (spec 027)
  final RxBool hardwareScannerEnabled = false.obs;

  // إرسال تقرير واتساب تلقائي لأولياء الأمور بعد اكتمال تسجيل حضور
  // المجموعة — افتراضيًا معطّل، المدرس يفعّله بنفسه من الإعدادات.
  final RxBool reportOnCompletionEnabled = false.obs;

  // مهلة السماح (بالأيام) في أول الشهر قبل ما شارات/تنبيهات "متأخر"
  // تظهر — افتراضيًا 0 (زي السلوك القديم بالظبط: يظهر من أول يوم).
  // ملحوظة: المديونية الفعلية (المبلغ المستحق) بتتحسب صح من أول يوم
  // دايمًا — المهلة دي بتأخّر ظهور "تنبيه" بس، مش حساب الفلوس.
  final RxInt paymentGraceDays = 0.obs;

  /// هل وصل اليوم المحدد للإرسال في الشهر الحالي؟
  bool get isWhatsappDayReached => DateTime.now().day >= whatsappSendDay.value;

  /// هل زر الواتساب مرئي ومتاح الآن؟
  bool get isWhatsappAvailable => whatsappEnabled.value && isWhatsappDayReached;

  // Teacher info state
  final RxString teacherFullName = ''.obs;
  final RxString teacherAvatarPath = ''.obs;
  final RxString teacherSpecialization = ''.obs;
  final RxString teacherPhone = ''.obs;
  final RxString teacherEmail = ''.obs;
  final RxString teacherSchool = ''.obs;
  final RxString teacherGender = 'male'.obs; // 'male' | 'female'

  /// "مستر" or "مس" based on gender
  String get teacherTitle => teacherGender.value == 'female' ? 'مس' : 'مستر';

  @override
  void onInit() {
    super.onInit();
    reloadFromDatabase();
  }

  /// يعيد تحميل كل الإعدادات من القاعدة — لازم بعد استعادة نسخة
  /// احتياطية (قاعدة البيانات اتستبدلت بالكامل، والقيم في الذاكرة
  /// لسه القديمة لحد ما نعيد تحميلها).
  Future<void> reloadFromDatabase() async {
    _loading = true;
    try {
      await _reloadAll();
    } finally {
      _loading = false;
    }
  }

  // أثناء التحميل بنسمح لـ_dbSet بالكتابة (ترحيل قديم) من غير قفل الفريق.
  bool _loading = false;

  Future<void> _reloadAll() async {
    await Future.wait([
      _loadCurrency(),
      _loadCountryDial(),
      _loadUse24hFormat(),
      _loadTeacherInfo(),
      _loadWhatsappSettings(),
      _loadHideQrSettings(),
      _loadReportOnCompletionSetting(),
      _loadPaymentGraceDays(),
      _loadLateAttendanceSettings(),
      _loadBillingSettings(),
      _loadAtRiskSettings(),
    ]);
  }

  // ── تخزين الإعدادات في قاعدة البيانات (جدول app_settings) بدل
  // SharedPreferences — عشان تتضمن تلقائيًا في أي نسخة احتياطية (النسخ
  // الاحتياطي بينسخ ملف قاعدة البيانات فقط). بنقرأ من SharedPreferences
  // كخطوة ترحيل لمرة واحدة فقط لو المفتاح مش موجود لسه في القاعدة،
  // عشان مستخدمين النسخة القديمة ميفقدوش إعداداتهم المحفوظة.
  Future<String?> _dbGet(String key) => DatabaseService().getSetting(key);
  Future<void> _dbSet(String key, String value) async {
    // وضع الفريق: الإعداد المشترك بيتحكم فيه المدرس بس. المساعد لو وصل
    // لهنا (الواجهة المفروض مقفولة) ما بنكتبش، ونرجّع القيم في الذاكرة
    // للمحفوظ فعليًا.
    if (!_loading && TeamSettingsService.isLocked(key)) {
      TeamSettingsService.notifyLocked();
      unawaited(reloadFromDatabase());
      return;
    }
    await DatabaseService().setSetting(key, value);
    TeamSettingsService().onLocalWrite(key, value);
  }

  Future<String?> _migrateString(String key) async {
    final v = await _dbGet(key);
    if (v != null) return v;
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(key);
      if (legacy != null) await _dbSet(key, legacy);
      return legacy;
    } catch (_) {
      return null;
    }
  }

  Future<bool?> _migrateBool(String key) async {
    final v = await _dbGet(key);
    if (v != null) return v == '1';
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getBool(key);
      if (legacy != null) await _dbSet(key, legacy ? '1' : '0');
      return legacy;
    } catch (_) {
      return null;
    }
  }

  Future<int?> _migrateInt(String key) async {
    final v = await _dbGet(key);
    if (v != null) return int.tryParse(v);
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getInt(key);
      if (legacy != null) await _dbSet(key, legacy.toString());
      return legacy;
    } catch (_) {
      return null;
    }
  }

  /// السماح بإرسال رسائل واتساب للطالب نفسه (مش ولي الأمر بس) — محلي، مطفي.
  final RxBool studentWhatsappEnabled = false.obs;

  Future<void> setStudentWhatsappEnabled(bool v) async {
    studentWhatsappEnabled.value = v;
    try {
      await _dbSet(SETTING_STUDENT_WHATSAPP_ENABLED, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> _loadWhatsappSettings() async {
    try {
      studentWhatsappEnabled.value =
          (await _dbGet(SETTING_STUDENT_WHATSAPP_ENABLED)) == '1';
      whatsappEnabled.value = await _migrateBool(_keyWaEnabled) ?? true;
      whatsappSendDay.value = await _migrateInt(_keyWaSendDay) ?? 1;
    } catch (_) {}
  }

  Future<void> _loadHideQrSettings() async {
    try {
      hideQrInPayment.value = await _migrateBool(_keyHideQrPayment) ?? false;
      hideQrInAttendance.value =
          await _migrateBool(_keyHideQrAttendance) ?? false;
      hardwareScannerEnabled.value =
          await _migrateBool(SETTING_HARDWARE_SCANNER_ENABLED) ?? false;
    } catch (_) {}
  }

  Future<void> setHardwareScannerEnabled(bool v) async {
    hardwareScannerEnabled.value = v;
    try {
      await _dbSet(SETTING_HARDWARE_SCANNER_ENABLED, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setHideQrInPayment(bool v) async {
    hideQrInPayment.value = v;
    try {
      await _dbSet(_keyHideQrPayment, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setHideQrInAttendance(bool v) async {
    hideQrInAttendance.value = v;
    try {
      await _dbSet(_keyHideQrAttendance, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setWhatsappEnabled(bool v) async {
    whatsappEnabled.value = v;
    try {
      await _dbSet(_keyWaEnabled, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> _loadReportOnCompletionSetting() async {
    try {
      reportOnCompletionEnabled.value =
          await _migrateBool(SETTING_REPORT_ON_COMPLETION_ENABLED) ?? false;
    } catch (_) {}
  }

  Future<void> setReportOnCompletionEnabled(bool v) async {
    reportOnCompletionEnabled.value = v;
    try {
      await _dbSet(SETTING_REPORT_ON_COMPLETION_ENABLED, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> _loadPaymentGraceDays() async {
    try {
      paymentGraceDays.value = await _migrateInt(_keyPaymentGraceDays) ?? 0;
    } catch (_) {}
  }

  Future<void> setPaymentGraceDays(int days) async {
    final d = days.clamp(0, 28);
    paymentGraceDays.value = d;
    try {
      await _dbSet(_keyPaymentGraceDays, d.toString());
    } catch (_) {}
    // إشارة "تأخّر الدفع" في spec 021 بتستخدم نفس المهلة دي — لازم
    // تتحدّث فورًا زيها بالظبط.
    _refreshAtRiskController();
  }

  // ── حالة حضور "متأخر" (spec 011) ──────────────────────────────
  // مهلة السماح بالدقايق بعد بداية الحصة قبل ما مسح الـQR يسجّل "متأخر".
  final RxInt lateGraceMinutes = 15.obs;
  // تفعيل حساب "متأخر" تلقائيًا عند مسح الـQR (لو معطّل → "حاضر" دايمًا).
  final RxBool qrAutoLateEnabled = true.obs;

  // إظهار تنبيه "متأخر في الدفع" في شاشات الحضور (spec 029) — افتراضي مفعّل.
  final RxBool attendanceOverdueWarning = true.obs;

  // كارت "محتاجين متابعة" العريض في الرئيسية — افتراضي مخفي (الأيقونة فوق كفاية).
  final RxBool homeAtRiskCard = false.obs;

  Future<void> setHomeAtRiskCard(bool v) async {
    homeAtRiskCard.value = v;
    try {
      await _dbSet(SETTING_HOME_AT_RISK_CARD, v ? '1' : '0');
    } catch (_) {}
  }

  // spec 056 — واتساب تلقائي: التفعيل العام + نوع تنبيه الغياب. افتراضي مقفول.
  final RxBool waAutoEnabled = false.obs;
  final RxBool waAutoAbsence = true.obs;
  final RxBool waAutoLate = true.obs; // تذكير تأخر الدفع (أسبوعي)
  final RxBool waAutoReceipt = true.obs; // إيصال عند تسجيل دفعة
  final RxBool waAutoExam = true.obs; // درجة الامتحان (spec 061) — بزر المدرس

  /// تطبيق واتساب للإرسال اليدوي (أندرويد): default = اختيار الجهاز،
  /// ask = اسأل كل مرة (واتساب / Business / نسخة تانية)، whatsapp، business.
  final RxString waApp = 'default'.obs;

  Future<void> setWaApp(String v) async {
    waApp.value = v;
    try {
      await _dbSet(SETTING_WA_APP, v);
    } catch (_) {}
  }

  Future<void> setWaAutoEnabled(bool v) async {
    waAutoEnabled.value = v;
    try {
      await _dbSet(SETTING_WA_AUTO_ENABLED, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setWaAutoLate(bool v) async {
    waAutoLate.value = v;
    try {
      await _dbSet(SETTING_WA_AUTO_LATE, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setWaAutoReceipt(bool v) async {
    waAutoReceipt.value = v;
    try {
      await _dbSet(SETTING_WA_AUTO_RECEIPT, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setWaAutoExam(bool v) async {
    waAutoExam.value = v;
    try {
      await _dbSet(SETTING_WA_AUTO_EXAM, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setWaAutoAbsence(bool v) async {
    waAutoAbsence.value = v;
    try {
      await _dbSet(SETTING_WA_AUTO_ABSENCE, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> _loadLateAttendanceSettings() async {
    try {
      waApp.value = (await _dbGet(SETTING_WA_APP)) ?? 'default';
      waAutoEnabled.value = (await _dbGet(SETTING_WA_AUTO_ENABLED)) == '1';
      waAutoAbsence.value = (await _dbGet(SETTING_WA_AUTO_ABSENCE)) != '0';
      waAutoLate.value = (await _dbGet(SETTING_WA_AUTO_LATE)) != '0';
      waAutoReceipt.value = (await _dbGet(SETTING_WA_AUTO_RECEIPT)) != '0';
      waAutoExam.value = (await _dbGet(SETTING_WA_AUTO_EXAM)) != '0';
      homeAtRiskCard.value = (await _dbGet(SETTING_HOME_AT_RISK_CARD)) == '1';
      lateGraceMinutes.value =
          await _migrateInt(SETTING_LATE_GRACE_MINUTES) ?? 15;
      qrAutoLateEnabled.value =
          await _migrateBool(SETTING_QR_AUTO_LATE_ENABLED) ?? true;
      attendanceOverdueWarning.value =
          await _migrateBool(SETTING_ATTENDANCE_OVERDUE_WARNING) ?? true;
      portalCodeOnly.value = (await _dbGet(SETTING_PORTAL_CODE_ONLY)) == '1';
      recitationMax.value = currentRecitationMax(
          int.tryParse(await _dbGet(SETTING_RECITATION_MAX) ?? ''));
      showHomework.value = (await _dbGet(SETTING_SHOW_HOMEWORK)) != '0';
      showRecitation.value = (await _dbGet(SETTING_SHOW_RECITATION)) != '0';
      showInteraction.value = (await _dbGet(SETTING_SHOW_INTERACTION)) != '0';
      allowGuestStudents.value =
          (await _dbGet(SETTING_ALLOW_GUEST_STUDENTS)) == '1';
      autoAbsentEnabled.value =
          (await _dbGet(SETTING_AUTO_ABSENT_ENABLED)) == '1';
      autoAbsentGraceMinutes.value = clampAutoAbsentGrace(
          int.tryParse(await _dbGet(SETTING_AUTO_ABSENT_GRACE_MINUTES) ?? ''));
    } catch (_) {}
  }

  // ── الدرجة العظمى لتسميع الحصة (افتراضيًا 10) ──
  final RxInt recitationMax = kRecitationDefaultMax.obs;

  /// يغيّر الدرجة العظمى للتسجيلات الجديدة. السجلات القديمة بتحتفظ بدرجتها
  /// العظمى وقت التسجيل (فمفيش تحويل ولا بوظان في المتوسطات).
  Future<void> setRecitationMax(int max) async {
    final m = currentRecitationMax(max);
    recitationMax.value = m;
    try {
      await _dbSet(SETTING_RECITATION_MAX, m.toString());
    } catch (_) {}
    // ملخصات البوابة بتعرض "من X" — نعيد النشر (لو البوابة شغّالة).
    try {
      if (Get.isRegistered<LicenseController>() &&
          LicenseController.to.parentPortalActiveNow) {
        unawaited(
            ParentPortalService().publishAllStudents().catchError((_) => 0));
      }
    } catch (_) {}
  }

  // ── بوابة أولياء الأمور: الدخول بالكود فقط ──
  final RxBool portalCodeOnly = false.obs;

  /// يغيّر طريقة دخول ولي الأمر (كود فقط / كود + آخر 4 أرقام) ويعيد نشر
  /// كل ملخصات الطلاب بمعرّفات المستندات الجديدة (والقديمة بتتمسح).
  /// بيرجّع false لو إعادة النشر فشلت (والإعداد بيرجع زي ما كان).
  Future<bool> setPortalCodeOnly(bool v) async {
    final old = portalCodeOnly.value;
    portalCodeOnly.value = v;
    try {
      await _dbSet(SETTING_PORTAL_CODE_ONLY, v ? '1' : '0');
    } catch (_) {}
    try {
      if (Get.isRegistered<LicenseController>() &&
          LicenseController.to.parentPortalActiveNow) {
        await ParentPortalService().switchLoginMode();
      }
      return true;
    } catch (_) {
      portalCodeOnly.value = old;
      try {
        await _dbSet(SETTING_PORTAL_CODE_ONLY, old ? '1' : '0');
      } catch (_) {}
      // switchLoginMode بيمسح مستندات الطلاب قبل إعادة النشر؛ لو فشل في
      // النص، الصفحة العامة كانت هتفضل فاضية لحد النشر الجاي. نحاول نرجّع
      // النشر بالوضع القديم (best-effort، من غير ما يعطّل الواجهة).
      try {
        if (Get.isRegistered<LicenseController>() &&
            LicenseController.to.parentPortalActiveNow) {
          unawaited(
              ParentPortalService().publishAllStudents().catchError((_) => 0));
        }
      } catch (_) {}
      return false;
    }
  }

  // ── إظهار/إخفاء الواجب والتسميع والتفاعل في ورقة حضور اليوم ──
  final RxBool showHomework = true.obs;
  final RxBool showRecitation = true.obs;
  final RxBool showInteraction = true.obs;

  /// السماح بإضافة طالب ضيف (من مجموعة تانية) لحصة مجموعة — محلي، مطفي
  /// افتراضيًا. بيتحكم في ظهور زر "إضافة ضيف" بس؛ الضيوف اللي اتسجّلوا قبل
  /// كده بيفضلوا ظاهرين.
  final RxBool allowGuestStudents = false.obs;

  Future<void> setShowHomework(bool v) async {
    showHomework.value = v;
    try {
      await _dbSet(SETTING_SHOW_HOMEWORK, v ? '1' : '0');
    } catch (_) {}
    // spec 050 — مؤشر الواجب في قسم المستوى على البوابة يظهر/يختفي فورًا.
    try {
      if (Get.isRegistered<LicenseController>() &&
          LicenseController.to.parentPortalActiveNow) {
        unawaited(
            ParentPortalService().publishAllStudents().catchError((_) => 0));
      }
    } catch (_) {}
  }

  Future<void> setShowRecitation(bool v) async {
    showRecitation.value = v;
    try {
      await _dbSet(SETTING_SHOW_RECITATION, v ? '1' : '0');
    } catch (_) {}
    // الأهالي يشوفوا/يخفوا التسميع على البوابة فورًا (لو البوابة شغّالة).
    try {
      if (Get.isRegistered<LicenseController>() &&
          LicenseController.to.parentPortalActiveNow) {
        unawaited(
            ParentPortalService().publishAllStudents().catchError((_) => 0));
      }
    } catch (_) {}
  }

  Future<void> setAllowGuestStudents(bool v) async {
    allowGuestStudents.value = v;
    try {
      await _dbSet(SETTING_ALLOW_GUEST_STUDENTS, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setShowInteraction(bool v) async {
    showInteraction.value = v;
    try {
      await _dbSet(SETTING_SHOW_INTERACTION, v ? '1' : '0');
    } catch (_) {}
  }

  // ── الغياب التلقائي بعد انتهاء الحصة (spec 046) — محلي، مطفي افتراضيًا ──
  final RxBool autoAbsentEnabled = false.obs;
  final RxInt autoAbsentGraceMinutes = 15.obs;

  /// عند التفعيل بنسجّل لحظته: الغياب التلقائي يخص الحصص اللي بتقفل بعدها
  /// بس (مفيش أثر رجعي على أيام فاتت قبل التفعيل).
  Future<void> setAutoAbsentEnabled(bool v) async {
    autoAbsentEnabled.value = v;
    try {
      if (v) {
        await _dbSet(
            SETTING_AUTO_ABSENT_ENABLED_AT, DateTime.now().toIso8601String());
      }
      await _dbSet(SETTING_AUTO_ABSENT_ENABLED, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setAutoAbsentGraceMinutes(int minutes) async {
    final m = clampAutoAbsentGrace(minutes);
    autoAbsentGraceMinutes.value = m;
    try {
      await _dbSet(SETTING_AUTO_ABSENT_GRACE_MINUTES, m.toString());
    } catch (_) {}
  }

  Future<DateTime?> autoAbsentEnabledAt() async {
    final raw = await _dbGet(SETTING_AUTO_ABSENT_ENABLED_AT);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<Set<String>> loadAutoAbsentProcessed() async {
    final raw = await _dbGet(SETTING_AUTO_ABSENT_PROCESSED) ?? '';
    return raw.split(',').where((e) => e.isNotEmpty).toSet();
  }

  Future<void> saveAutoAbsentProcessed(Set<String> keys) async {
    try {
      await _dbSet(SETTING_AUTO_ABSENT_PROCESSED, keys.join(','));
    } catch (_) {}
  }

  Future<void> setAttendanceOverdueWarning(bool v) async {
    attendanceOverdueWarning.value = v;
    try {
      await _dbSet(SETTING_ATTENDANCE_OVERDUE_WARNING, v ? '1' : '0');
    } catch (_) {}
  }

  Future<void> setLateGraceMinutes(int minutes) async {
    final m = minutes.clamp(0, 120);
    lateGraceMinutes.value = m;
    try {
      await _dbSet(SETTING_LATE_GRACE_MINUTES, m.toString());
    } catch (_) {}
  }

  Future<void> setQrAutoLateEnabled(bool v) async {
    qrAutoLateEnabled.value = v;
    try {
      await _dbSet(SETTING_QR_AUTO_LATE_ENABLED, v ? '1' : '0');
    } catch (_) {}
  }

  // ── نظام تحصيل الاشتراك الشهري (spec 012) ──────────────────────
  // false = مقدّم (الافتراضي)، true = مؤخّر (الشهر الجاري ما يتحسبش لحد
  // ما يخلص). حساب نسبي للشهر الأول منفصل، افتراضيًا مطفي.
  final RxBool billingArrears = false.obs;
  final RxBool prorateFirstMonth = false.obs;
  // spec 045 — يوم نزول المديونية (1..28)، الافتراضي 1 = من أول الشهر.
  final RxInt billingDay = 1.obs;

  Future<void> _loadBillingSettings() async {
    try {
      billingArrears.value =
          await _migrateBool(SETTING_BILLING_ARREARS) ?? false;
      prorateFirstMonth.value =
          await _migrateBool(SETTING_PRORATE_FIRST_MONTH) ?? false;
      billingDay.value = clampBillingDay(
          int.tryParse(await _dbGet(SETTING_BILLING_DAY) ?? ''));
    } catch (_) {}
    _applyBillingToPricingHelper();
  }

  void _applyBillingToPricingHelper() {
    PricingHelper.billingArrears = billingArrears.value;
    PricingHelper.prorateFirstMonth = prorateFirstMonth.value;
    PricingHelper.billingDay = billingDay.value;
  }

  /// تغيير أي إعداد تحصيل بيغيّر أرقام المديونية: نحدّث الداشبورد وتذكير
  /// المتأخرين وملخصات بوابة أولياء الأمور (لو شغّالة) فورًا بدل ما تفضل
  /// القيم القديمة لحد أول إعادة تحميل.
  void _onBillingChanged() {
    try {
      if (Get.isRegistered<DashboardController>()) {
        Get.find<DashboardController>().loadDashboardData();
      }
      unawaited(NotificationService().scheduleLatePaymentReminder());
      if (Get.isRegistered<LicenseController>() &&
          LicenseController.to.parentPortalActiveNow) {
        unawaited(
            ParentPortalService().publishAllStudents().catchError((_) => 0));
      }
    } catch (_) {}
  }

  Future<void> setBillingArrears(bool v) async {
    billingArrears.value = v;
    _applyBillingToPricingHelper();
    try {
      await _dbSet(SETTING_BILLING_ARREARS, v ? '1' : '0');
    } catch (_) {}
    _onBillingChanged();
  }

  Future<void> setProrateFirstMonth(bool v) async {
    prorateFirstMonth.value = v;
    _applyBillingToPricingHelper();
    try {
      await _dbSet(SETTING_PRORATE_FIRST_MONTH, v ? '1' : '0');
    } catch (_) {}
    _onBillingChanged();
  }

  /// spec 045 — يوم نزول المديونية (1..28).
  Future<void> setBillingDay(int day) async {
    billingDay.value = clampBillingDay(day);
    _applyBillingToPricingHelper();
    try {
      await _dbSet(SETTING_BILLING_DAY, '${billingDay.value}');
    } catch (_) {}
    _onBillingChanged();
  }

  Future<void> setWhatsappSendDay(int day) async {
    final d = day.clamp(1, 28);
    whatsappSendDay.value = d;
    try {
      await _dbSet(_keyWaSendDay, d.toString());
    } catch (_) {}
  }

  // ── طلاب محتاجين متابعة (spec 021) ────────────────────────────
  // تفعيل/عتبة كل إشارة + مدة التهدئة + جدولة الإشعار الأسبوعي.
  // تأخّر الدفع بيستخدم paymentGraceDays فوق — مفيش عتبة مستقلة له هنا.
  final RxBool atRiskAbsenceEnabled = true.obs;
  final RxInt atRiskAbsenceThreshold = 2.obs;
  final RxBool atRiskHomeworkEnabled = true.obs;
  final RxInt atRiskHomeworkM = 3.obs;
  final RxInt atRiskHomeworkW = 5.obs;
  final RxBool atRiskGradeEnabled = true.obs;
  final RxInt atRiskGradeDropPoints = 15.obs;
  final RxBool atRiskPaymentEnabled = true.obs;
  final RxInt atRiskCooldownDays = 7.obs;
  final RxBool atRiskWeeklyNotifEnabled = true.obs;
  final RxString atRiskWeeklyNotifDay = 'الأحد'.obs;
  final RxInt atRiskWeeklyNotifHour = 9.obs;
  final RxInt atRiskWeeklyNotifMinute = 0.obs;

  Future<void> _loadAtRiskSettings() async {
    try {
      atRiskAbsenceEnabled.value =
          await _migrateBool(SETTING_ATRISK_ABSENCE_ENABLED) ?? true;
      atRiskAbsenceThreshold.value =
          await _migrateInt(SETTING_ATRISK_ABSENCE_THRESHOLD) ?? 2;
      atRiskHomeworkEnabled.value =
          await _migrateBool(SETTING_ATRISK_HOMEWORK_ENABLED) ?? true;
      atRiskHomeworkM.value = await _migrateInt(SETTING_ATRISK_HOMEWORK_M) ?? 3;
      atRiskHomeworkW.value = await _migrateInt(SETTING_ATRISK_HOMEWORK_W) ?? 5;
      atRiskGradeEnabled.value =
          await _migrateBool(SETTING_ATRISK_GRADE_ENABLED) ?? true;
      atRiskGradeDropPoints.value =
          await _migrateInt(SETTING_ATRISK_GRADE_DROP_POINTS) ?? 15;
      atRiskPaymentEnabled.value =
          await _migrateBool(SETTING_ATRISK_PAYMENT_ENABLED) ?? true;
      atRiskCooldownDays.value =
          await _migrateInt(SETTING_ATRISK_COOLDOWN_DAYS) ?? 7;
      atRiskWeeklyNotifEnabled.value =
          await _migrateBool(SETTING_ATRISK_NOTIF_ENABLED) ?? true;
      atRiskWeeklyNotifDay.value =
          await _migrateString(SETTING_ATRISK_NOTIF_DAY) ?? 'الأحد';
      atRiskWeeklyNotifHour.value =
          await _migrateInt(SETTING_ATRISK_NOTIF_HOUR) ?? 9;
      atRiskWeeklyNotifMinute.value =
          await _migrateInt(SETTING_ATRISK_NOTIF_MINUTE) ?? 0;
    } catch (_) {}
  }

  // FR-019: أي تغيير في إعدادات المتابعة لازم ينعكس على الرصد فورًا —
  // مش لازم نستنى المدرس يقفل ويفتح الشاشة. AtRiskController مسجَّل من
  // home_page.dart (أول شاشة)، فبيكون موجود دايمًا وقت ما شاشة الإعدادات
  // بتتفتح؛ الفحص هنا احتياطي بس.
  void _refreshAtRiskController() {
    if (Get.isRegistered<AtRiskController>()) {
      Get.find<AtRiskController>().refresh();
    }
  }

  Future<void> setAtRiskAbsence({bool? enabled, int? threshold}) async {
    if (enabled != null) {
      atRiskAbsenceEnabled.value = enabled;
      await _dbSet(SETTING_ATRISK_ABSENCE_ENABLED, enabled ? '1' : '0');
    }
    if (threshold != null) {
      final t = threshold.clamp(1, 10);
      atRiskAbsenceThreshold.value = t;
      await _dbSet(SETTING_ATRISK_ABSENCE_THRESHOLD, t.toString());
    }
    _refreshAtRiskController();
  }

  Future<void> setAtRiskHomework({bool? enabled, int? m, int? w}) async {
    if (enabled != null) {
      atRiskHomeworkEnabled.value = enabled;
      await _dbSet(SETTING_ATRISK_HOMEWORK_ENABLED, enabled ? '1' : '0');
    }
    if (w != null) {
      final ww = w.clamp(1, 20);
      atRiskHomeworkW.value = ww;
      await _dbSet(SETTING_ATRISK_HOMEWORK_W, ww.toString());
    }
    if (m != null) {
      final mm = m.clamp(1, atRiskHomeworkW.value);
      atRiskHomeworkM.value = mm;
      await _dbSet(SETTING_ATRISK_HOMEWORK_M, mm.toString());
    }
    _refreshAtRiskController();
  }

  Future<void> setAtRiskGrade({bool? enabled, int? dropPoints}) async {
    if (enabled != null) {
      atRiskGradeEnabled.value = enabled;
      await _dbSet(SETTING_ATRISK_GRADE_ENABLED, enabled ? '1' : '0');
    }
    if (dropPoints != null) {
      final p = dropPoints.clamp(1, 100);
      atRiskGradeDropPoints.value = p;
      await _dbSet(SETTING_ATRISK_GRADE_DROP_POINTS, p.toString());
    }
    _refreshAtRiskController();
  }

  Future<void> setAtRiskPaymentEnabled(bool v) async {
    atRiskPaymentEnabled.value = v;
    await _dbSet(SETTING_ATRISK_PAYMENT_ENABLED, v ? '1' : '0');
    _refreshAtRiskController();
  }

  Future<void> setAtRiskCooldownDays(int days) async {
    final d = days.clamp(1, 60);
    atRiskCooldownDays.value = d;
    await _dbSet(SETTING_ATRISK_COOLDOWN_DAYS, d.toString());
    _refreshAtRiskController();
  }

  Future<void> setAtRiskWeeklyNotif({
    bool? enabled,
    String? day,
    int? hour,
    int? minute,
  }) async {
    if (enabled != null) {
      atRiskWeeklyNotifEnabled.value = enabled;
      await _dbSet(SETTING_ATRISK_NOTIF_ENABLED, enabled ? '1' : '0');
    }
    if (day != null) {
      atRiskWeeklyNotifDay.value = day;
      await _dbSet(SETTING_ATRISK_NOTIF_DAY, day);
    }
    if (hour != null) {
      final h = hour.clamp(0, 23);
      atRiskWeeklyNotifHour.value = h;
      await _dbSet(SETTING_ATRISK_NOTIF_HOUR, h.toString());
    }
    if (minute != null) {
      final m = minute.clamp(0, 59);
      atRiskWeeklyNotifMinute.value = m;
      await _dbSet(SETTING_ATRISK_NOTIF_MINUTE, m.toString());
    }
    // نفس نمط setUse24hFormat: تغيير ميعاد/تفعيل الإشعار لازم إعادة
    // جدولة فورية عشان يعكس القيمة الجديدة على طول.
    unawaited(NotificationService().scheduleWeeklyAtRiskDigest());
  }

  Future<void> _loadCurrency() async {
    try {
      final saved = await _migrateString(_keyCurrency);
      if (saved != null && supported.any((c) => c.code == saved)) {
        currencyCode.value = saved;
      }
    } catch (_) {}
  }

  Future<void> _loadCountryDial() async {
    try {
      final saved = await _migrateString(_keyCountryDial);
      if (saved != null && saved.isNotEmpty) {
        countryDial.value = saved;
      }
    } catch (_) {}
  }

  Future<void> _loadUse24hFormat() async {
    try {
      use24hFormat.value = await _migrateBool(_keyUse24h) ?? true;
    } catch (_) {}
  }

  Future<void> _loadTeacherInfo() async {
    try {
      teacherFullName.value = await _migrateString(_keyTeacherFullName) ?? '';
      teacherAvatarPath.value = await _migrateString(_keyTeacherAvatar) ?? '';
      teacherSpecialization.value =
          await _migrateString(_keyTeacherSpecialization) ?? '';
      teacherPhone.value = await _migrateString(_keyTeacherPhone) ?? '';
      teacherEmail.value = await _migrateString(_keyTeacherEmail) ?? '';
      teacherSchool.value = await _migrateString(_keyTeacherSchool) ?? '';
      teacherGender.value = await _migrateString(_keyTeacherGender) ?? 'male';
    } catch (_) {}
  }

  CurrencyOption get currentCurrency {
    return supported.firstWhere(
      (c) => c.code == currencyCode.value,
      orElse: () => supported.first,
    );
  }

  String get symbol => currentCurrency.symbol;

  Future<void> setCurrency(String code) async {
    if (supported.any((c) => c.code == code)) {
      currencyCode.value = code;
      try {
        await _dbSet(_keyCurrency, code);
      } catch (_) {}
    }
  }

  // ===== Country Dials =====
  static const List<CountryDialOption> arabCountryDials = [
    CountryDialOption(code: 'EG', nameAr: 'مصر', dial: '20'),
    CountryDialOption(code: 'SA', nameAr: 'السعودية', dial: '966'),
    CountryDialOption(code: 'AE', nameAr: 'الإمارات', dial: '971'),
    CountryDialOption(code: 'KW', nameAr: 'الكويت', dial: '965'),
    CountryDialOption(code: 'QA', nameAr: 'قطر', dial: '974'),
    CountryDialOption(code: 'BH', nameAr: 'البحرين', dial: '973'),
    CountryDialOption(code: 'OM', nameAr: 'عُمان', dial: '968'),
    CountryDialOption(code: 'JO', nameAr: 'الأردن', dial: '962'),
    CountryDialOption(code: 'MA', nameAr: 'المغرب', dial: '212'),
    CountryDialOption(code: 'TN', nameAr: 'تونس', dial: '216'),
    CountryDialOption(code: 'DZ', nameAr: 'الجزائر', dial: '213'),
    CountryDialOption(code: 'LY', nameAr: 'ليبيا', dial: '218'),
    CountryDialOption(code: 'IQ', nameAr: 'العراق', dial: '964'),
    CountryDialOption(code: 'LB', nameAr: 'لبنان', dial: '961'),
    CountryDialOption(code: 'SY', nameAr: 'سوريا', dial: '963'),
    CountryDialOption(code: 'YE', nameAr: 'اليمن', dial: '967'),
    CountryDialOption(code: 'SD', nameAr: 'السودان', dial: '249'),
    CountryDialOption(code: 'PS', nameAr: 'فلسطين', dial: '970'),
    CountryDialOption(code: 'MR', nameAr: 'موريتانيا', dial: '222'),
    CountryDialOption(code: 'SO', nameAr: 'الصومال', dial: '252'),
    CountryDialOption(code: 'KM', nameAr: 'جزر القمر', dial: '269'),
    CountryDialOption(code: 'DJ', nameAr: 'جيبوتي', dial: '253'),
  ];

  Future<void> setCountryDial(String dial) async {
    countryDial.value = dial;
    try {
      await _dbSet(_keyCountryDial, dial);
    } catch (_) {}
  }

  Future<void> setUse24hFormat(bool v) async {
    use24hFormat.value = v;
    try {
      await _dbSet(_keyUse24h, v ? '1' : '0');
    } catch (_) {}
    // نصوص الإشعارات المجدولة (تذكير الحصة، ملخص اليوم) بتتحدّد وقت
    // الجدولة، فلازم إعادة جدولة عشان تظهر بالصيغة الجديدة.
    unawaited(NotificationService().syncAllScheduledNotifications());
  }

  // ===== Teacher Info =====
  void setTeacherFullName(String v) => teacherFullName.value = v;
  void setTeacherAvatarPath(String v) => teacherAvatarPath.value = v;
  void setTeacherSpecialization(String v) => teacherSpecialization.value = v;
  void setTeacherPhone(String v) => teacherPhone.value = v;
  void setTeacherEmail(String v) => teacherEmail.value = v;
  void setTeacherSchool(String v) => teacherSchool.value = v;
  void setTeacherGender(String v) => teacherGender.value = v;

  Future<void> saveTeacherInfo() async {
    try {
      await _dbSet(_keyTeacherFullName, teacherFullName.value);
      await _dbSet(_keyTeacherAvatar, teacherAvatarPath.value);
      await _dbSet(_keyTeacherSpecialization, teacherSpecialization.value);
      await _dbSet(_keyTeacherPhone, teacherPhone.value);
      await _dbSet(_keyTeacherEmail, teacherEmail.value);
      await _dbSet(_keyTeacherSchool, teacherSchool.value);
      await _dbSet(_keyTeacherGender, teacherGender.value);
    } catch (_) {}
  }

  /// Export all data to a JSON file and return the full file path
  Future<String> backupData() async {
    final db = DatabaseService();
    // Fetch all tables
    final groups = await db.getAllGroups();
    final students = await db.getAllStudents();
    final attendance = await db.getAllAttendance();
    final payments = await db.getAllPayments();

    // Build JSON payload
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final ts =
        '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';

    final payload = {
      'version': DATABASE_VERSION,
      'exported_at': now.toIso8601String(),
      'groups': groups.map((e) => e.toMap()).toList(),
      'students': students.map((e) => e.toMap()).toList(),
      'attendance': attendance.map((e) => e.toMap()).toList(),
      'payments': payments.map((e) => e.toMap()).toList(),
    };

    final encoder = const JsonEncoder.withIndent('  ');
    final jsonStr = encoder.convert(payload);

    // Choose app documents directory (no extra permissions needed)
    final dir = await getApplicationDocumentsDirectory();
    final fileName = 'active_class_backup_$ts.json';
    final fullPath = p.join(dir.path, fileName);
    final file = File(fullPath);
    await file.writeAsString(jsonStr);

    return fullPath;
  }

  /// Delete all data from the database
  Future<void> deleteAllData() async {
    final db = DatabaseService();
    await db.deleteAllData();
  }
}
