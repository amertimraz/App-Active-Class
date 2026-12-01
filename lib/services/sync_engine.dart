// lib/services/sync_engine.dart
//
// محرك مزامنة "وضع الفريق" — SQLite المحلي يفضل هو مصدر البيانات
// الأساسي حتى مع تفعيل الميزة دي؛ الكلاس ده بس طبقة إضافية:
//   - Push: بيفرّغ sync_outbox (التغييرات المحلية) لسيرفر Supabase.
//   - Pull: مشترك في Realtime عشان يستقبل تغييرات الأجهزة التانية
//     فورًا، ويطبّقها محليًا (last-write-wins بمقارنة updated_at).
//
// كل جدول قابل للمشاركة (groups/students/attendance/payments) بيتربط
// بأبوه عن طريق remote UUID بتاعه (group_remote_id/student_remote_id)
// مش رقم محلي — لأن الـ id المحلي مش فريد عبر الأجهزة المختلفة.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter/widgets.dart'
    show WidgetsBinding, WidgetsBindingObserver, AppLifecycleState;
import 'package:get/get.dart';
import 'package:active_class/utils/recitation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:active_class/config/constants.dart';
import 'package:active_class/controllers/at_risk_controller.dart';
import 'package:active_class/controllers/attendance_controller.dart';
import 'package:active_class/controllers/dashboard_controller.dart';
import 'package:active_class/controllers/exam_controller.dart';
import 'package:active_class/controllers/group_controller.dart';
import 'package:active_class/controllers/homework_controller.dart';
import 'package:active_class/controllers/payment_controller.dart';
import 'package:active_class/controllers/question_bank_controller.dart';
import 'package:active_class/controllers/session_override_controller.dart';
import 'package:active_class/controllers/booklet_controller.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/sync_visibility.dart';
import 'package:active_class/services/team_mode_service.dart';
import 'package:active_class/services/whatsapp_auto_service.dart';
import 'package:active_class/utils/sync_retry_policy.dart';
import 'package:active_class/utils/sync_conflict.dart';

// مهلة زمنية موحّدة لكل طلبات الشبكة في المحرك — من غيرها، طلب واحد
// "معلّق" (مثلاً النت اتقطع في نص الرد، من غير حتى timeout/error من
// نظام التشغيل) بيسيب `_draining`/`_pulling` علي true للأبد، فمحرك
// الإرسال/السحب بالكامل بيقف صامت لحد ما التطبيق يتقفل ويتفتح تاني —
// حادثة إنتاج فعلية (مدرّس معملش أي push لدقايق رغم فتح التطبيق).
const Duration _kNetworkTimeout = Duration(seconds: 20);

class SyncEngine with WidgetsBindingObserver {
  final SupabaseClient client;
  final String teamId;
  final String deviceId;

  /// بتتنادى لو اكتشفنا إن المستخدم بقى مش عضو في الفريق ده (المدرس
  /// شاله، أو حذف الفريق) — RLS بتقفل القراءة/الكتابة صامتة (نتيجة
  /// فاضية، مش error)، فمن غير الفحص الصريح ده الجهاز كان هيفضل شغال
  /// بصلاحيات bypass للأبد من غير ما حد يعرف إنه اتشال فعليًا.
  final VoidCallback? onRemovedFromTeam;

  /// بتتنادى لو ترخيص المدرس الحقيقي (Firebase) بقى موقوف/منتهي —
  /// RLS بتقفل السيرفر فورًا (وده شغال ومتأكد منه)، بس ده بيوقف
  /// المزامنة بس صامت في الخلفية؛ من غير الفحص ده مفيش أي حاجة كانت
  /// بتوقف الـ bypass المحلي (teamModeBypassLimits) على جهاز المساعد،
  /// فكان بيفضل يقدر يضيف بيانات محليًا من غير حدود وكأن حاجة ملحصلتش.
  final VoidCallback? onLicenseInactive;

  /// بتتنادى لو المدرس فكّ ارتباط الجهاز ده (من شاشة إدارة الأعضاء)
  /// عشان يسمح لجهاز جديد ياخد مكانه — الجهاز القديم (اللي شغال دلوقتي)
  /// لازم يتقفل فورًا بدل ما يفضل شغال وكأن حاجة ملحصلتش.
  final VoidCallback? onDeviceUnbound;

  /// بتتنادى مع كل catchUpPull (أول اتصال وكل إعادة اتصال) — team_members
  /// (صلاحيات الأعضاء) مش من ضمن الجداول المتزامنة/الـ Realtime هنا،
  /// فلو المدرس غيّر صلاحية لمساعد (زي منح/سحب حذف الطلاب) وجهاز
  /// المساعد شغال بالفعل، مكانش هياخد التحديث ده إلا لو قفل التطبيق
  /// وفتحه تاني (أول مرة بس بتتقرا الصلاحيات في _startEngine).
  final VoidCallback? onReconnected;

  /// spec 058 — بتتنادى لما وصول المستخدم (مقيَّد؟ وكام مجموعة ظاهرة) يتغيّر: التطبيق
  /// بيمنع المساعد المقيَّد بلا مجموعات من الدخول برسالة، ويفتحله لما المدرس يمنحه مجموعات.
  final void Function(TeamAccess access)? onAccessChanged;

  SyncEngine({
    required this.client,
    required this.teamId,
    required this.deviceId,
    this.onRemovedFromTeam,
    this.onLicenseInactive,
    this.onDeviceUnbound,
    this.onReconnected,
    this.onAccessChanged,
  });

  // الترتيب مهم للـpull/push: كل جدول لازم يتطبّق بعد آبائه (exam_questions
  // و exam_groups و exam_grades بعد exams؛ exam_submissions بعد exams
  // و students).
  static const _tables = [
    TABLE_GROUPS,
    TABLE_STUDENTS,
    TABLE_ATTENDANCE,
    TABLE_PAYMENTS,
    TABLE_HOMEWORK,
    TABLE_SESSION_OVERRIDES, // spec 032 — أبوه المجموعة (موجود فوق)
    TABLE_STUDENT_ARCHIVE_EVENTS, // spec 047 — أبوه الطالب (موجود فوق)
    TABLE_EXAMS,
    TABLE_EXAM_QUESTIONS, // spec 024
    TABLE_BANK_QUESTIONS, // spec 025 — مستقل (بلا أب)
    TABLE_EXAM_GROUPS,
    TABLE_EXAM_GRADES,
    TABLE_EXAM_SUBMISSIONS, // spec 024 — آخر القائمة (محتاج exams + students)
    // spec 041 — الملازم: بعد groups/students، الأب booklets أولًا
    TABLE_BOOKLETS,
    TABLE_BOOKLET_GROUPS,
    TABLE_BOOKLET_RECORDS,
    TABLE_BOOKLET_PAYMENTS,
    // ملحوظة: spec 021 أضاف TABLE_STUDENT_FOLLOW_UPS هنا، لكن جدول
    // student_follow_ups على Supabase (migration_student_follow_ups.sql)
    // لسه مش مُطبَّق على كل الـ backends — نرجّعه للمزامنة في إصدار لاحق
    // بعد تأكيد الـmigration. راجع _drainOutbox (يمسح صفوف الجداول المشالة).
  ];

  // spec 024 — قناتان Realtime: الأساسية (_channel) للجداول اللي migration
  // بتاعها مؤكّد على كل الـbackends؛ الممتدة (_channelX) للجداول الأحدث.
  // فشل اشتراك جدول ناقص على قناة بيرمي CHANNEL_ERROR للقناة **دي بس** —
  // فعزل الجداول الجديدة يمنع تكرار حادثة student_follow_ups (spec 021).
  static const _coreTables = [
    TABLE_GROUPS,
    TABLE_STUDENTS,
    TABLE_ATTENDANCE,
    TABLE_PAYMENTS,
    TABLE_HOMEWORK,
    TABLE_SESSION_OVERRIDES, // spec 032
    TABLE_EXAMS,
    TABLE_EXAM_GROUPS,
    TABLE_EXAM_GRADES,
  ];
  static const _extendedTables = [
    TABLE_EXAM_QUESTIONS,
    TABLE_EXAM_SUBMISSIONS,
    TABLE_STUDENT_ARCHIVE_EVENTS, // spec 047
    TABLE_BANK_QUESTIONS, // spec 025
    TABLE_BOOKLETS, // spec 041
    TABLE_BOOKLET_GROUPS,
    TABLE_BOOKLET_RECORDS,
    TABLE_BOOKLET_PAYMENTS,
  ];

  final DatabaseService _dbService = DatabaseService();

  // ── spec 058 / P3 — عزل المساعد المقيَّد ────────────────────────────────
  /// وصول المستخدم الحالي (من RPC my_team_access). null = لسه ما اتحمّلش أو السيرفر لسه
  /// من غير migration P2 → بنعامله كغير مقيَّد (صفر تغيير في السلوك).
  TeamAccess? access;
  bool get restricted => access?.restricted == true && access?.isOwner != true;

  /// معرّفات الصفوف اللي السيرفر رجّعها في آخر سحب كامل (بتتجمّع للمقيَّد بس).
  final Map<String, Set<String>> _visibleIds = {};
  final Set<String> _visibleComplete = {}; // جداول اتسحبت كل صفحاتها بنجاح
  bool _collectVisible = false;

  Future<void> refreshAccess() async {
    try {
      if (!_sessionUsable()) return;
      final res = await client
          .rpc('my_team_access', params: {'_team_id': teamId})
          .timeout(_kNetworkTimeout);
      final a = TeamAccess.fromRpc(res);
      if (a != null) {
        final changed = access == null ||
            access!.restricted != a.restricted ||
            access!.visibleGroups != a.visibleGroups ||
            access!.isOwner != a.isOwner;
        access = a;
        if (changed) onAccessChanged?.call(a);
      }
    } catch (e) {
      // السيرفر لسه من غير P2، أو شبكة: نسيب آخر قيمة معروفة (الافتراضي: غير مقيَّد).
      debugPrint('SyncEngine: تعذّر قراءة وصول الفريق — $e');
    }
  }

  Timer? _pushTimer;
  Timer? _membershipTimer;
  Timer? _catchUpTimer; // spec 030 — سحب لحاق دوري (لو Realtime وقع)
  RealtimeChannel? _channel;
  RealtimeChannel? _channelX; // spec 024 — القناة الممتدة
  bool _draining = false;
  bool _pulling = false;

  // spec 030 — تقوية طابور الإرسال: صف بيفشل باستمرار مايوقفش الطابور.
  final Map<int, int> _outboxFails = {}; // outboxId → عدد الفشل المتتالي
  final Map<int, String> _lastOutboxErr = {}; // outboxId → آخر نص خطأ (للّوج)
  final Set<int> _transientErrIds =
      {}; // أخطاء شبكة/جلسة مؤقتة (مش عيب في الصف)
  final Set<int> _loggedPoison = {}; // اتسجّل في اللوج مرة واحدة
  int _drainRound = 0;

  // spec 030 — حارس فحص الخروج من الفريق: هبّة شبكة/توكن متأخّر مايسجّلش
  // خروج المساعد؛ لازم نتائج فاضية متتالية + جلسة صالحة.
  int _emptyMembershipStreak = 0;
  int _deviceUnboundStreak = 0;

  String _pkCol(String table) => switch (table) {
        TABLE_GROUPS => COL_GROUP_ID,
        TABLE_STUDENTS => COL_STUDENT_ID,
        TABLE_ATTENDANCE => COL_ATTENDANCE_ID,
        TABLE_PAYMENTS => COL_PAYMENT_ID,
        TABLE_HOMEWORK => COL_HOMEWORK_ID,
        TABLE_SESSION_OVERRIDES => COL_SO_ID,
        TABLE_STUDENT_ARCHIVE_EVENTS => COL_SAE_ID,
        TABLE_EXAMS => COL_EXAM_ID,
        TABLE_EXAM_QUESTIONS => COL_EQ_ID,
        TABLE_BANK_QUESTIONS => COL_BQ_ID,
        TABLE_BOOKLETS => COL_BK_ID,
        TABLE_BOOKLET_GROUPS => COL_BG_ID,
        TABLE_BOOKLET_RECORDS => COL_BR_ID,
        TABLE_BOOKLET_PAYMENTS => COL_BP_ID,
        TABLE_EXAM_GROUPS => COL_EG_ID,
        TABLE_EXAM_GRADES => COL_GRADE_ID,
        TABLE_EXAM_SUBMISSIONS => COL_ES_ID,
        TABLE_STUDENT_FOLLOW_UPS => COL_SFU_ID,
        _ => throw ArgumentError('جدول غير قابل للمزامنة: $table'),
      };

  void start() {
    DatabaseService.teamModeEnabled = true;
    _pushTimer =
        Timer.periodic(const Duration(seconds: 3), (_) => drainOutbox());
    // Realtime بس بتوصّل أحداث الجداول المشتركة (groups/students/...)،
    // مش team_members/teams — فلو المدرس عطّل وضع الفريق أو شال المساعد
    // وهو متصل بالفعل (من غير أي قطع/إعادة اتصال)، من غير الفحص الدوري
    // ده مكناش هنعرف غير لما الاتصال يقطع ويرجع (ممكن ياخد وقت طويل).
    // مفيش داعي نشغّله على جهاز المدرس نفسه — الكولباكين التنين
    // (onRemovedFromTeam/onLicenseInactive) مستبعدين له عمدًا، فالفحص
    // هيكون طلب شبكة كل 15 ثانية للأبد من غير أي فايدة على السيرفر.
    if (onRemovedFromTeam != null ||
        onLicenseInactive != null ||
        onDeviceUnbound != null) {
      _membershipTimer = Timer.periodic(
          const Duration(seconds: 15), (_) => _checkStillAllowed());
    }
    // spec 030 — سحب لحاق دوري: Realtime وحده مش كفاية على الموبايل
    // (الـsocket بيموت في الخلفية وإعادة الاتصال بتفشل صامت كتير).
    // catchUpPull عنده _lastCatchUp guard (≥3s) فالنداءات المتقاربة
    // من (التايمر + Realtime subscribed + resume) مش بتتكرر.
    _catchUpTimer = Timer.periodic(
        const Duration(seconds: 50), (_) => unawaited(catchUpPull()));
    WidgetsBinding.instance.addObserver(this);
    unawaited(drainOutbox());
    _subscribeRealtime();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // spec 030 — سحب فوري عند رجوع التطبيق من الخلفية.
    if (state == AppLifecycleState.resumed) unawaited(catchUpPull());
  }

  Future<void> stop() async {
    DatabaseService.teamModeEnabled = false;
    _pushTimer?.cancel();
    _pushTimer = null;
    _membershipTimer?.cancel();
    _membershipTimer = null;
    _catchUpTimer?.cancel();
    _catchUpTimer = null;
    WidgetsBinding.instance.removeObserver(this);
    access = null;
    _visibleIds.clear();
    _visibleComplete.clear();
    _collectVisible = false;
    _outboxFails.clear();
    _lastOutboxErr.clear();
    _loggedPoison.clear();
    _drainRound = 0;
    _emptyMembershipStreak = 0;
    _deviceUnboundStreak = 0;
    _lastRefreshAttempt = null;
    final ch = _channel;
    final chX = _channelX;
    _channel = null;
    _channelX = null;
    if (ch != null) {
      await client.removeChannel(ch);
    }
    if (chX != null) {
      await client.removeChannel(chX);
    }
  }

  Future<void> _checkStillAllowed() async {
    if (await _wasRemovedFromTeam()) return;
    if (await _wasLicenseDeactivated()) return;
    if (await _wasDeviceUnbound()) return;
    // team_members (صلاحيات الأعضاء) مش من ضمن الجداول المتزامنة، فمن
    // غير استدعاء onReconnected هنا كمان، أي صلاحية يغيّرها المدرس
    // (زي حذف الطلاب أو رؤية الأرقام المالية) كانت مش هتوصل للمساعد
    // إلا لو قفل التطبيق وفتحه تاني — دلوقتي بتوصل خلال 15 ثانية
    // كحد أقصى زي باقي الفحوصات الدورية.
    onReconnected?.call();
  }

  // ── Push: تفريغ sync_outbox ──────────────────────────────────────
  /// آخر لحظة بدأت فيها drainOutbox فعليًا تنفّذ — نبضة حياة بسيطة
  /// لشاشة التشخيص: لو الوقت ده واقف من قديم رغم إن التطبيق مفتوح،
  /// يبقى التايمر الدوري نفسه توقف (مش بس فشل الإرسال).
  DateTime? lastDrainAt;

  /// آخر مرة صف اترفع للسيرفر بنجاح (للنبضة اللي المدرّس بيشوفها).
  DateTime? lastPushOkAt;

  Future<void> drainOutbox() async {
    if (_draining) return;
    _draining = true;
    lastDrainAt = DateTime.now();
    _drainRound++;
    try {
      final db = await _dbService.database;
      // أول جولة وكل 200 جولة: ننضّف تكرار الطابور (نفس الصف بعدة عمليات) —
      // كان بيضاعف وقت الرفع أضعاف. جوه _draining فمفيش دفع متزامن.
      if (_drainRound % 200 == 1) {
        try {
          final removed = await _dbService.dedupeOutbox();
          if (removed > 0) {
            debugPrint('SyncEngine: تنضيف الطابور — اتشال $removed عملية مكررة');
          }
        } catch (e) {
          debugPrint('SyncEngine: تعذّر تنضيف الطابور — $e');
        }
      }
      // spec 030 — صفوف "مسمومة" (`_loggedPoison` = بلغت عتبة الفشل)
      // تُستبعَد من نافذة الـ50 عشان متحتكرهاش وتمنع الصفوف الأحدث توصل.
      // بنعيد المحاولة عليها كل kPoisonRetryEvery جولة بس.
      final retryPoison = _drainRound % kPoisonRetryEvery == 0;
      final where = StringBuffer('$COL_OUTBOX_SYNCED = 0');
      if (_loggedPoison.isNotEmpty && !retryPoison) {
        where.write(' AND $COL_OUTBOX_ID NOT IN (${_loggedPoison.join(',')})');
      }
      final rows = await db.query(
        TABLE_SYNC_OUTBOX,
        where: where.toString(),
        orderBy: '$COL_OUTBOX_ID ASC',
        limit: 50,
      );
      for (final row in rows) {
        final table = row[COL_OUTBOX_TABLE] as String;
        final rowId = row[COL_OUTBOX_ROW_ID] as int;
        final op = row[COL_OUTBOX_OP] as String;
        final payloadStr = row[COL_OUTBOX_PAYLOAD] as String?;
        final outboxId = row[COL_OUTBOX_ID] as int;
        // جدول اتشال من قائمة المزامنة (مثلاً student_follow_ups) — نمسح
        // صفّه من الطابور بدل ما يفشل push كل جولة للأبد ويسدّ رأس
        // الطابور قدّام صفوف الواجب/الدرجات الأحدث منه.
        if (!_tables.contains(table)) {
          await db.delete(TABLE_SYNC_OUTBOX,
              where: '$COL_OUTBOX_ID = ?', whereArgs: [outboxId]);
          _forgetOutbox(outboxId);
          continue;
        }
        try {
          final done = await _pushOne(table, rowId, op, payloadStr);
          if (done) {
            lastPushOkAt = DateTime.now();
            // مفيش حد بيقرا صفوف outbox بعد ما تتزامن — نمسحها بدل ما
            // نعلّمها بس synced=1 ونسيبها تتراكم في الداتابيز المحلية
            // للأبد (وضع الفريق شغال باستمرار، يعني آلاف الصفوف بمرور
            // الوقت من غير أي فايدة).
            await db.delete(TABLE_SYNC_OUTBOX,
                where: '$COL_OUTBOX_ID = ?', whereArgs: [outboxId]);
            _forgetOutbox(outboxId);
          } else {
            // done == false = "الأب لسه بلا remote_id" — ده مش خطأ، ده
            // انتظار طبيعي (الأب بيتزامن في جولة أو اتنين). منعدّهوش
            // فشلة بعتبة قليلة عشان متتخطّاش صفوف سليمة بتستنى أباها
            // بالغلط. لكن حادثة إنتاج فعلية أثبتت إن الانتظار كان أبديًا
            // حرفيًا (الأب — مجموعة/طالب — اتمسح محليًا وعمره ما هيرجع)
            // — فلازم عتبة استسلام نهائية معقولة (دقايق، مش ساعات) بدل
            // انتظار للأبد.
            final giveUp = _recordOutboxFail(
                outboxId, table, rowId, 'الأب لسه بلا remote_id',
                maxFails: kMaxOutboxFails * 4);
            if (giveUp) {
              await db.delete(TABLE_SYNC_OUTBOX,
                  where: '$COL_OUTBOX_ID = ?', whereArgs: [outboxId]);
              _forgetOutbox(outboxId);
              debugPrint('SyncEngine: استسلام نهائي (أب مش هيرجع) — '
                  '$table/$rowId (${_describeRow(payloadStr)})');
            }
          }
        } catch (e) {
          // تعارض مفتاح أجنبي (23503) = الأب (الطالب/المجموعة) اللي الصف
          // ده بيشير له مش موجود على الخادم وعمره ما هيوصل — ده صف يتيم
          // (غالبًا فاضل من مجموعة تجريبية اتمسحت). إعادة المحاولة عليه
          // للأبد بتغرق الخادم بآلاف الطلبات الفاشلة. نمسحه من الطابور.
          if (e is PostgrestException && e.code == '23503') {
            await db.delete(TABLE_SYNC_OUTBOX,
                where: '$COL_OUTBOX_ID = ?', whereArgs: [outboxId]);
            _forgetOutbox(outboxId);
            debugPrint('SyncEngine: صف يتيم (مفتاح أجنبي مفقود) اتشال من '
                'الطابور — $table/$rowId (${_describeRow(payloadStr)}) — '
                '${e.message}');
            continue;
          }
          // spec 058 — المساعد المقيَّد: رفض RLS (42501) على صف مجموعة اتسحبت منه (أو مش
          // بتاعته) مش خطأ مؤقت: نشيله من الطابور بدل ما يتعاد للأبد. للمقيَّد بس — لغير
          // المقيَّدين 42501 معناها غالبًا الترخيص موقوف، وساعتها لازم الصفوف تفضل في الطابور.
          if (restricted && e is PostgrestException && e.code == '42501') {
            await db.delete(TABLE_SYNC_OUTBOX,
                where: '$COL_OUTBOX_ID = ?', whereArgs: [outboxId]);
            _forgetOutbox(outboxId);
            debugPrint('SyncEngine: صف مرفوض بالصلاحيات (مساعد مقيَّد) اتشال من '
                'الطابور — $table/$rowId');
            continue;
          }
          // انقطاع نت/مهلة/جلسة: العيب مش في الصف. مانعدّهاش فشلة (وإلا بعد
          // دقيقتين أوفلاين الدفعة كانت بتتمسح من الطابور وتفضل على الجهاز ده
          // بس)، ونوقف الجولة لأن باقي الصفوف هتفشل بنفس السبب.
          if (isTransientSyncError(e)) {
            _lastOutboxErr[outboxId] = e.toString();
            _transientErrIds.add(outboxId);
            debugPrint('SyncEngine: فشل مؤقت (شبكة/جلسة) — الجولة اتوقفت '
                'والصف فاضل في الطابور — $table/$rowId — $e');
            break;
          }
          // استثناء فعلي (RLS/trigger) — ده اللي بيسدّ رأس الطابور.
          // لو تكرر بعد عدد معقول من المحاولات، امسحه بدل ما يفضل عالق
          // للأبد (كان بيتسجّل تحذير بس من غير أي تنظيف فعلي).
          final giveUp =
              _recordOutboxFail(outboxId, table, rowId, e.toString());
          debugPrint('SyncEngine: فشل push لـ $table/$rowId '
              '(${_describeRow(payloadStr)}) — $e');
          if (giveUp) {
            await db.delete(TABLE_SYNC_OUTBOX,
                where: '$COL_OUTBOX_ID = ?', whereArgs: [outboxId]);
            _forgetOutbox(outboxId);
          }
        }
      }
    } finally {
      _draining = false;
      unawaited(reportDeviceStatus());
    }
  }

  DateTime? _lastStatusReport;
  static String? _cachedAppVersion;

  /// نبضة حالة الجهاز للسيرفر (آخر رفع/سحب + معلّق + ناقص + آخر خطأ) علشان
  /// المدرّس يشوف حالة كل أجهزة الفريق. best-effort: أي فشل (نت، أو الـmigration
  /// لسه ما اتطبّقتش) بيتتجاهل بهدوء. بحد أدنى 45 ثانية بين نبضتين.
  Future<void> reportDeviceStatus({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastStatusReport != null &&
        now.difference(_lastStatusReport!) < const Duration(seconds: 45)) {
      return;
    }
    _lastStatusReport = now;
    try {
      final pending = await pendingOutboxCount();
      final unsynced =
          (await unsyncedRowCounts()).values.fold<int>(0, (a, b) => a + b);
      _cachedAppVersion ??= await _readAppVersion();
      await client.rpc('report_device_status', params: {
        '_team_id': teamId,
        '_device_id': deviceId,
        '_pending': pending,
        '_unsynced': unsynced,
        '_last_push_at': lastPushOkAt?.toUtc().toIso8601String(),
        '_last_pull_at': lastFullPullAt?.toUtc().toIso8601String(),
        '_last_error': lastOutboxErrorIsTransient ? null : lastOutboxError,
        '_app_version': _cachedAppVersion,
      }).timeout(_kNetworkTimeout);
    } catch (e) {
      debugPrint('SyncEngine: تعذّر إرسال نبضة الحالة — $e');
    }
  }

  Future<String?> _readAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return null;
    }
  }

  /// تشخيص: عدد صفوف الطابور اللي لسه معلّقة (مش اتبعتت بنجاح). لواجهة
  /// تشخيص بسيطة تفضح الرقم الحقيقي بدل التخمين وقت الدعم الفني.
  Future<int> pendingOutboxCount() async {
    final db = await _dbService.database;
    final rows = await db.query(TABLE_SYNC_OUTBOX,
        columns: [COL_OUTBOX_ID], where: '$COL_OUTBOX_SYNCED = 0');
    return rows.length;
  }

  /// آخر رسالة خطأ فعلية اتسجّلت لأي صف في الطابور (لو موجودة).
  String? get lastOutboxError =>
      _lastOutboxErr.values.isEmpty ? null : _lastOutboxErr.values.last;

  /// آخر خطأ ده مؤقت (شبكة/جلسة) وهيتعاد تلقائيًا — الواجهة تعرضه بهدوء مش بالأحمر.
  bool get lastOutboxErrorIsTransient =>
      _lastOutboxErr.isNotEmpty &&
      _transientErrIds.contains(_lastOutboxErr.keys.last);

  /// تشخيص إضافي: عدد الصفوف المعلّقة مقسّمة حسب الجدول — بتوضّح فورًا
  /// مين المحتلّ الحقيقي للطابور (مثلاً "attendance: 118" يعني أب واحد
  /// بس عالق ومعاه ١١٨ سجل حضور مستنيينه).
  Future<Map<String, int>> pendingOutboxByTable() async {
    final db = await _dbService.database;
    final rows = await db.query(TABLE_SYNC_OUTBOX,
        columns: [COL_OUTBOX_TABLE], where: '$COL_OUTBOX_SYNCED = 0');
    final counts = <String, int>{};
    for (final r in rows) {
      final t = r[COL_OUTBOX_TABLE] as String;
      counts[t] = (counts[t] ?? 0) + 1;
    }
    return counts;
  }

  // حادثة إنتاج فعلية: ١١٩ صف "مستني أباه" (maxFails العالية عمدًا —
  // ×40 — عشان منديش عليه بدري) احتلّوا نافذة الـ٥٠ بالكامل كل جولة
  // للأبد (أباهم نفسه عالق)، فمنعوا أي صف جديد جاهز (حتى لو مضاف
  // النهارده) من الوصول للطابور خالص — التطبيق بيفضل "شغّال" (نبضة
  // drainOutbox بتتحدّث عادي) بس بلا أي تقدّم حقيقي. الاستبعاد من
  // النافذة دلوقتي بيحصل بعد محاولات قليلة جدًا (مش لازم ننتظر maxFails
  // الكاملة) — الصف برضو بيتعاد فحصه كل kPoisonRetryEvery جولة، بس
  // مابيحتلّش مكان صفوف تانية طول ما هو عالق.
  static const int kWindowExcludeThreshold = 3;

  /// بترجع true لو الصف وصل لعتبة "استسلام نهائي" (maxFails) — المُنادي
  /// مسؤول وقتها يمسح الصف فعليًا من الطابور، مش يكتفي بتسجيل تحذير
  /// وسيبه عالق للأبد (حادثة إنتاج فعلية: طلاب بيشيروا لمجموعة اتمسحت
  /// محليًا — الأب عمره ما هيرجع، والانتظار كان أبديًا حرفيًا).
  /// اسم مقروء للصف من الـpayload المخزّن (لو موجود) — عشان سجلات
  /// التشخيص تبقى مفيدة فعليًا ("مازن حمادة نادي" بدل "students/53"
  /// اللي مفيش أي شاشة في التطبيق بتوريها للمستخدم أصلاً).
  String _describeRow(String? payloadStr) {
    if (payloadStr == null) return 'بلا اسم';
    try {
      final map = jsonDecode(payloadStr) as Map<String, dynamic>;
      final name = map['name'] as String?;
      return name ?? 'بلا اسم';
    } catch (_) {
      return 'بلا اسم';
    }
  }

  bool _recordOutboxFail(int id, String table, int rowId, String err,
      {int maxFails = kMaxOutboxFails}) {
    final n = (_outboxFails[id] ?? 0) + 1;
    _outboxFails[id] = n;
    _lastOutboxErr[id] = err;
    if (n >= kWindowExcludeThreshold) _loggedPoison.add(id);
    if (n >= maxFails) {
      debugPrint(
          'SyncEngine: ⚠️ صف عالق بعد $n محاولات — $table/$rowId — آخر خطأ: $err');
      return true;
    }
    return false;
  }

  void _forgetOutbox(int id) {
    _outboxFails.remove(id);
    _lastOutboxErr.remove(id);
    _transientErrIds.remove(id);
    _loggedPoison.remove(id);
  }

  Future<bool> _pushOne(
      String table, int rowId, String op, String? payloadStr) async {
    if (op == 'delete') {
      // لو الصف كان متزامن قبل الحذف (عنده remote_id)، لازم نستهدفه
      // بيه — مش بـ origin_device_id+local_id، اللي بيفشل صامت (0 صف
      // اتأثر، من غير أي error) لو الصف الأصلي جه من جهاز تاني (زي
      // مساعد بيحذف مجموعة أنشأها المدرس، أو العكس): كان بيتمسح محليًا
      // عند اللي حذف بس يفضل موجود بالكامل عند بقية الفريق، وبيرجع
      // "يتكاثر" تاني عند أي جهاز يعمل full pull بعد كده.
      final remoteId = payloadStr != null
          ? (jsonDecode(payloadStr) as Map<String, dynamic>)['remote_id']
              as String?
          : null;
      if (remoteId != null) {
        await client
            .from(table)
            .update({'deleted_at': DateTime.now().toUtc().toIso8601String()})
            .eq('id', remoteId)
            .timeout(_kNetworkTimeout);
      } else {
        // الصف ده اتحذف قبل حتى ما يتزامن أصلاً — لازم يكون جه من نفس
        // الجهاز ده (مستحيل يكون عند زميل عرفه من غيرنا)، فالطريقة
        // القديمة صحيحة هنا بالظبط.
        await client
            .from(table)
            .update({'deleted_at': DateTime.now().toUtc().toIso8601String()})
            .eq('team_id', teamId)
            .eq('origin_device_id', deviceId)
            .eq('local_id', rowId)
            .timeout(_kNetworkTimeout);
      }
      return true;
    }
    if (payloadStr == null) return true;
    final payload = jsonDecode(payloadStr) as Map<String, dynamic>;
    var remoteRow = await _buildRemoteRow(table, rowId, payload);
    if (remoteRow == null) return false; // الأب لسه ملوش remote_id

    // spec 049 — صف اتزامن قبل كده (عنده remote_id): نحدّثه بالـid على
    // السيرفر. المفتاح (origin_device_id, local_id) بيتغيّر لو هوية الجهاز
    // اتغيّرت (أو الصف جه أصلاً من جهاز تاني)، وبالـupsert كان كل تعديل
    // بيولّد نسخة مكرّرة. لو الصف مش موجود على السيرفر → نكمّل للـupsert.
    final knownRemoteId = await _localRemoteId(table, _pkCol(table), rowId);
    if (knownRemoteId != null) {
      if ((table == TABLE_GROUPS || table == TABLE_STUDENTS) &&
          (await _suffixedRemoteIds()).contains(knownRemoteId)) {
        // الاسم/الكود المحلي معدّل بسبب تعارض — مانرفعوش للصف الأصلي.
        remoteRow = {...remoteRow}
          ..remove('name')
          ..remove('code');
      }
      Future<List> updateWith(Map<String, dynamic> row) async => await client
          .from(table)
          .update(inPlaceUpdateColumns(row))
          .eq('id', knownRemoteId)
          .eq('team_id', teamId)
          .select('id,updated_at')
          .timeout(_kNetworkTimeout) as List;
      List updated;
      try {
        updated = await updateWith(remoteRow);
      } on PostgrestException catch (e) {
        // نفس حالة sibling_remote_id التالف الموثّقة تحت في مسار الـupsert.
        if (table == TABLE_STUDENTS &&
            e.code == '23503' &&
            e.message.contains('sibling_remote_id') &&
            remoteRow['sibling_remote_id'] != null) {
          updated = await updateWith({...remoteRow, 'sibling_remote_id': null});
        } else {
          rethrow;
        }
      }
      if (updated.isNotEmpty) {
        await _adoptServerStamp(table, rowId, payload[COL_SYNC_UPDATED_AT],
            (updated.first as Map)['updated_at']);
        return true;
      }
    }

    Map<String, dynamic> res;
    try {
      res = await client
          .from(table)
          .upsert(remoteRow, onConflict: 'team_id,origin_device_id,local_id')
          .select('id,updated_at')
          .single()
          .timeout(_kNetworkTimeout);
    } on PostgrestException catch (e) {
      // حادثة إنتاج فعلية: حقل sibling_remote_id القديم (نظام الإخوة
      // الثنائي المهجور، قبل sibling_group_uuid) بيحمل مرجع تالف عند
      // عشرات الطلاب من قديم — بيمنع الطالب كله من الوصول للأبد رغم
      // إن بياناته الحقيقية (اسم، مجموعة، سعر...) سليمة تمامًا. بدل ما
      // نرمي الطالب كله، نعيد المحاولة بلا الحقل القديم ده تحديدًا —
      // الربط الحديث (sibling_group_uuid) مش متأثر خالص، هو حقل منفصل.
      if (table == TABLE_STUDENTS &&
          e.code == '23503' &&
          (e.message.contains('sibling_remote_id') == true) &&
          remoteRow['sibling_remote_id'] != null) {
        debugPrint('SyncEngine: تجاهل sibling_remote_id قديم تالف '
            'وإعادة المحاولة — $table/$rowId');
        final retryRow = {...remoteRow, 'sibling_remote_id': null};
        res = await client
            .from(table)
            .upsert(retryRow, onConflict: 'team_id,origin_device_id,local_id')
            .select('id,updated_at')
            .single()
            .timeout(_kNetworkTimeout);
      } else {
        rethrow;
      }
    }
    final remoteId = res['id'] as String;
    final db = await _dbService.database;
    await db.update(table, {COL_SYNC_REMOTE_ID: remoteId},
        where: '${_pkCol(table)} = ?', whereArgs: [rowId]);
    await _adoptServerStamp(
        table, rowId, payload[COL_SYNC_UPDATED_AT], res['updated_at']);
    return true;
  }

  /// بعد نجاح الـpush السيرفر بيختم الصف بوقته (trg_set_updated_at). نتبنّى
  /// الطابع ده محليًا بدل ساعة الجهاز، عشان مقارنة LWW مع تعديلات الزملاء
  /// تبقى على نفس الساعة. بنكتبه بس لو الصف ما اتعدّلش محليًا من وقت الـpush
  /// (الطابع لسه نفس طابع الـpayload) — وإلا التعديل الأحدث هيتخطّى.
  Future<void> _adoptServerStamp(
      String table, int rowId, Object? pushedStamp, Object? serverStamp) async {
    if (pushedStamp == null || serverStamp == null) return;
    final db = await _dbService.database;
    await db.update(table, {COL_SYNC_UPDATED_AT: serverStamp.toString()},
        where: '${_pkCol(table)} = ? AND $COL_SYNC_UPDATED_AT = ?',
        whereArgs: [rowId, pushedStamp.toString()]);
  }

  Future<Map<String, dynamic>?> _buildRemoteRow(
      String table, int localId, Map<String, dynamic> payload) async {
    final base = <String, dynamic>{
      'team_id': teamId,
      'origin_device_id': deviceId,
      'local_id': localId,
      'updated_at': payload[COL_SYNC_UPDATED_AT],
    };
    switch (table) {
      case TABLE_GROUPS:
        return {
          ...base,
          'name': payload[COL_GROUP_NAME],
          'code': payload[COL_GROUP_CODE],
          'price': payload[COL_GROUP_PRICE],
          'color': payload[COL_GROUP_COLOR],
          'icon': payload[COL_GROUP_ICON],
          'schedule': payload[COL_GROUP_SCHEDULE],
          'pricing_type': payload[COL_GROUP_PRICING_TYPE],
          'whatsapp_link': payload[COL_GROUP_WHATSAPP_LINK],
          'center': payload[COL_GROUP_CENTER],
          // spec 059 — يوم نزول المديونية (null = زي الإعدادات العامة)
          'billing_day': payload[COL_GROUP_BILLING_DAY],
          // spec 060 — باقة الحصص: عدد حصص الباقة وتاريخ بدايتها
          'package_sessions': payload[COL_GROUP_PACKAGE_SESSIONS],
          'package_start_date': payload[COL_GROUP_PACKAGE_START],
        };
      case TABLE_STUDENTS:
        final groupLocalId = payload[COL_STUDENT_GROUP_ID] as int?;
        String? groupRemoteId;
        if (groupLocalId != null) {
          groupRemoteId =
              await _localRemoteId(TABLE_GROUPS, COL_GROUP_ID, groupLocalId);
          if (groupRemoteId == null) return null;
        }
        // ملحوظة: عكس group_remote_id، لو الأخ/الأخت لسه ملهوش remote_id
        // (الاتنين ممكن يتزامنوا في نفس اللحظة تقريبًا) بنسيب الحقل
        // فاضي بدل ما نمنع تزامن الطالب كله — وإلا لو الاتنين مستنيين
        // remote_id بعض، محدش هياخد remote_id أبدًا (deadlock). الربط
        // هيتزامن لاحقًا أول ما الطرفين يبقى عندهم remote_id.
        final siblingLocalId = payload[COL_STUDENT_SIBLING_ID] as int?;
        final siblingRemoteId = siblingLocalId != null
            ? await _localRemoteId(
                TABLE_STUDENTS, COL_STUDENT_ID, siblingLocalId)
            : null;
        return {
          ...base,
          'group_remote_id': groupRemoteId,
          'sibling_remote_id': siblingRemoteId,
          'sibling_group_uuid': payload[COL_STUDENT_SIBLING_GROUP_UUID],
          'sibling_group_committed_count':
              payload[COL_STUDENT_SIBLING_GROUP_COMMITTED_COUNT],
          'siblings_total': payload[COL_STUDENT_SIBLINGS_TOTAL],
          // بيتبعت بس لو متحدد — عشان سيرفر لسه ما اتحدّثش بالعمود ما يرفضش
          // أي تعديل عادي على الطالب.
          if (payload[COL_STUDENT_SIBLINGS_FROM] != null)
            'siblings_from': payload[COL_STUDENT_SIBLINGS_FROM],
          'name': payload[COL_STUDENT_NAME],
          'code': payload[COL_STUDENT_CODE],
          'price': payload[COL_STUDENT_PRICE],
          'guardian_phone': payload[COL_STUDENT_GUARDIAN_PHONE],
          'student_phone': payload[COL_STUDENT_STUDENT_PHONE],
          'guardian_whatsapp': payload[COL_STUDENT_GUARDIAN_WHATSAPP],
          'birth_date': payload[COL_STUDENT_BIRTH_DATE],
          'attendance_start': payload[COL_STUDENT_ATTENDANCE_START],
          // spec 060 — بيتبعت بس لو متحدد (نفس نمط siblings_from).
          if (payload[COL_STUDENT_GROUP_SINCE] != null)
            'group_since': payload[COL_STUDENT_GROUP_SINCE],
          'exempt_percent': payload[COL_STUDENT_EXEMPT_PERCENT],
          'exempt_reason': payload[COL_STUDENT_EXEMPT_REASON],
          // العمود البعيد boolean بينما المحلي INTEGER (0/1) — بنفس نمط
          // is_absent في TABLE_EXAM_GRADES.
          'is_archived': (payload[COL_STUDENT_IS_ARCHIVED] as int? ?? 0) == 1,
          'archived_at': payload[COL_STUDENT_ARCHIVED_AT],
        };
      case TABLE_ATTENDANCE:
        final studentLocalId = payload[COL_ATTENDANCE_STUDENT_ID] as int?;
        String? studentRemoteId;
        if (studentLocalId != null) {
          studentRemoteId = await _localRemoteId(
              TABLE_STUDENTS, COL_STUDENT_ID, studentLocalId);
          if (studentRemoteId == null) return null;
        }
        return {
          ...base,
          'student_remote_id': studentRemoteId,
          'date': payload[COL_ATTENDANCE_DATE],
          'status': payload[COL_ATTENDANCE_STATUS],
          'notes': payload[COL_ATTENDANCE_NOTES],
          'interaction': payload[COL_ATTENDANCE_INTERACTION],
          'recitation': payload[COL_ATTENDANCE_RECITATION],
          'recitation_max': payload[COL_ATTENDANCE_RECITATION_MAX],
        };
      case TABLE_PAYMENTS:
        final studentLocalId = payload[COL_PAYMENT_STUDENT_ID] as int?;
        String? studentRemoteId;
        if (studentLocalId != null) {
          studentRemoteId = await _localRemoteId(
              TABLE_STUDENTS, COL_STUDENT_ID, studentLocalId);
          if (studentRemoteId == null) return null;
        }
        return {
          ...base,
          'student_remote_id': studentRemoteId,
          'date': payload[COL_PAYMENT_DATE],
          'amount': payload[COL_PAYMENT_AMOUNT],
          'note': payload[COL_PAYMENT_NOTE],
          'kind': payload[COL_PAYMENT_KIND],
        };
      case TABLE_HOMEWORK:
        final studentLocalId = payload[COL_HOMEWORK_STUDENT_ID] as int?;
        String? studentRemoteId;
        if (studentLocalId != null) {
          studentRemoteId = await _localRemoteId(
              TABLE_STUDENTS, COL_STUDENT_ID, studentLocalId);
          if (studentRemoteId == null) return null;
        }
        return {
          ...base,
          'student_remote_id': studentRemoteId,
          'date': payload[COL_HOMEWORK_DATE],
          'status': payload[COL_HOMEWORK_STATUS],
        };
      case TABLE_STUDENT_ARCHIVE_EVENTS: // spec 047 — أبوه الطالب
        final saeStudentLocal = payload[COL_SAE_STUDENT_ID] as int?;
        String? saeStudentRemote;
        if (saeStudentLocal != null) {
          saeStudentRemote = await _localRemoteId(
              TABLE_STUDENTS, COL_STUDENT_ID, saeStudentLocal);
          if (saeStudentRemote == null) return null;
        }
        return {
          ...base,
          'student_remote_id': saeStudentRemote,
          'type': payload[COL_SAE_TYPE],
          'event_at': payload[COL_SAE_EVENT_AT],
        };
      case TABLE_SESSION_OVERRIDES: // spec 032 — أبوه المجموعة
        final groupLocalId = payload[COL_SO_GROUP_ID] as int?;
        String? groupRemoteId;
        if (groupLocalId != null) {
          groupRemoteId =
              await _localRemoteId(TABLE_GROUPS, COL_GROUP_ID, groupLocalId);
          if (groupRemoteId == null) return null;
        }
        return {
          ...base,
          'group_remote_id': groupRemoteId,
          'date': payload[COL_SO_DATE],
          'type': payload[COL_SO_TYPE],
          'compensates_date': payload[COL_SO_COMPENSATES_DATE],
          'note': payload[COL_SO_NOTE],
          'session_time': payload[COL_SO_SESSION_TIME],
        };
      case TABLE_BOOKLETS: // spec 041
        return {
          ...base,
          'name': payload[COL_BK_NAME],
          'price': payload[COL_BK_PRICE],
        };
      case TABLE_BOOKLET_GROUPS: // spec 041
        final bkLocal = payload[COL_BG_BOOKLET_ID] as int?;
        final grpLocal = payload[COL_BG_GROUP_ID] as int?;
        String? bkRemote, grpRemote;
        if (bkLocal != null) {
          bkRemote = await _localRemoteId(TABLE_BOOKLETS, COL_BK_ID, bkLocal);
          if (bkRemote == null) return null;
        }
        if (grpLocal != null) {
          grpRemote =
              await _localRemoteId(TABLE_GROUPS, COL_GROUP_ID, grpLocal);
          if (grpRemote == null) return null;
        }
        return {
          ...base,
          'booklet_remote_id': bkRemote,
          'group_remote_id': grpRemote,
        };
      case TABLE_BOOKLET_RECORDS: // spec 041
      case TABLE_BOOKLET_PAYMENTS:
        final isRec = table == TABLE_BOOKLET_RECORDS;
        final bkLocal =
            payload[isRec ? COL_BR_BOOKLET_ID : COL_BP_BOOKLET_ID] as int?;
        final stLocal =
            payload[isRec ? COL_BR_STUDENT_ID : COL_BP_STUDENT_ID] as int?;
        String? bkRemote, stRemote;
        if (bkLocal != null) {
          bkRemote = await _localRemoteId(TABLE_BOOKLETS, COL_BK_ID, bkLocal);
          if (bkRemote == null) return null;
        }
        if (stLocal != null) {
          stRemote =
              await _localRemoteId(TABLE_STUDENTS, COL_STUDENT_ID, stLocal);
          if (stRemote == null) return null;
        }
        if (isRec) {
          return {
            ...base,
            'booklet_remote_id': bkRemote,
            'student_remote_id': stRemote,
            'delivered': (payload[COL_BR_DELIVERED] as int? ?? 0) == 1,
            'delivered_at': payload[COL_BR_DELIVERED_AT],
            'excluded': (payload[COL_BR_EXCLUDED] as int? ?? 0) == 1,
          };
        }
        return {
          ...base,
          'booklet_remote_id': bkRemote,
          'student_remote_id': stRemote,
          'amount': payload[COL_BP_AMOUNT],
          'date': payload[COL_BP_DATE],
        };
      case TABLE_EXAMS:
        return {
          ...base,
          'name': payload[COL_EXAM_NAME],
          'exam_date': payload[COL_EXAM_DATE],
          'report_month': payload[COL_EXAM_REPORT_MONTH],
          'max_grade': payload[COL_EXAM_MAX_GRADE],
          'passing_grade': payload[COL_EXAM_PASSING_GRADE],
          // spec 024 — حقول الامتحان الإلكتروني
          'is_online': (payload[COL_EXAM_IS_ONLINE] as int? ?? 0) == 1,
          'online_status': payload[COL_EXAM_ONLINE_STATUS],
          'opens_at': payload[COL_EXAM_OPENS_AT],
          'closes_at': payload[COL_EXAM_CLOSES_AT],
          'duration_minutes': payload[COL_EXAM_DURATION_MIN],
        };
      case TABLE_EXAM_QUESTIONS:
        final examLocalId = payload[COL_EQ_EXAM_ID] as int?;
        String? examRemoteId;
        if (examLocalId != null) {
          examRemoteId =
              await _localRemoteId(TABLE_EXAMS, COL_EXAM_ID, examLocalId);
          if (examRemoteId == null) return null;
        }
        return {
          ...base,
          'exam_remote_id': examRemoteId,
          'position': payload[COL_EQ_POSITION],
          'type': payload[COL_EQ_TYPE],
          'text': payload[COL_EQ_TEXT],
          'options': payload[COL_EQ_OPTIONS],
          'correct_index': payload[COL_EQ_CORRECT_INDEX],
          'points': payload[COL_EQ_POINTS],
          'image_url': payload[COL_EQ_IMAGE_URL],
          'explanation': payload[COL_EQ_EXPLANATION],
          'explanation_image_url': payload[COL_EQ_EXPLANATION_IMAGE_URL],
          'option_image_urls': payload[COL_EQ_OPTION_IMAGE_URLS],
        };
      case TABLE_BANK_QUESTIONS: // spec 025 — مستقل، بلا أب
        return {
          ...base,
          'type': payload[COL_BQ_TYPE],
          'text': payload[COL_BQ_TEXT],
          'options': payload[COL_BQ_OPTIONS],
          'correct_index': payload[COL_BQ_CORRECT_INDEX],
          'points': payload[COL_BQ_POINTS],
          'image_url': payload[COL_BQ_IMAGE_URL],
          'explanation': payload[COL_BQ_EXPLANATION],
          'explanation_image_url': payload[COL_BQ_EXPLANATION_IMAGE_URL],
          'option_image_urls': payload[COL_BQ_OPTION_IMAGE_URLS],
          'subject': payload[COL_BQ_SUBJECT],
          'tags': payload[COL_BQ_TAGS],
        };
      case TABLE_EXAM_SUBMISSIONS:
        final examLocalId = payload[COL_ES_EXAM_ID] as int?;
        final studentLocalId = payload[COL_ES_STUDENT_ID] as int?;
        String? examRemoteId, studentRemoteId;
        if (examLocalId != null) {
          examRemoteId =
              await _localRemoteId(TABLE_EXAMS, COL_EXAM_ID, examLocalId);
          if (examRemoteId == null) return null;
        }
        if (studentLocalId != null) {
          studentRemoteId = await _localRemoteId(
              TABLE_STUDENTS, COL_STUDENT_ID, studentLocalId);
          if (studentRemoteId == null) return null;
        }
        return {
          ...base,
          'exam_remote_id': examRemoteId,
          'student_remote_id': studentRemoteId,
          'started_at': payload[COL_ES_STARTED_AT],
          'submitted_at': payload[COL_ES_SUBMITTED_AT],
          'answers_json': payload[COL_ES_ANSWERS_JSON],
          'auto_score': payload[COL_ES_AUTO_SCORE],
          'final_grade': payload[COL_ES_FINAL_GRADE],
          'status': payload[COL_ES_STATUS],
          'auto_submitted': (payload[COL_ES_AUTO_SUBMITTED] as int? ?? 0) == 1,
          // pulled_at مستبعد عمدًا — محلي لكل جهاز.
        };
      case TABLE_EXAM_GROUPS:
        final examLocalId = payload[COL_EG_EXAM_ID] as int?;
        final groupLocalId = payload[COL_EG_GROUP_ID] as int?;
        String? examRemoteId, groupRemoteId;
        if (examLocalId != null) {
          examRemoteId =
              await _localRemoteId(TABLE_EXAMS, COL_EXAM_ID, examLocalId);
          if (examRemoteId == null) return null;
        }
        if (groupLocalId != null) {
          groupRemoteId =
              await _localRemoteId(TABLE_GROUPS, COL_GROUP_ID, groupLocalId);
          if (groupRemoteId == null) return null;
        }
        return {
          ...base,
          'exam_remote_id': examRemoteId,
          'group_remote_id': groupRemoteId,
        };
      case TABLE_EXAM_GRADES:
        final examLocalId = payload[COL_GRADE_EXAM_ID] as int?;
        final studentLocalId = payload[COL_GRADE_STUDENT_ID] as int?;
        String? examRemoteId, studentRemoteId;
        if (examLocalId != null) {
          examRemoteId =
              await _localRemoteId(TABLE_EXAMS, COL_EXAM_ID, examLocalId);
          if (examRemoteId == null) return null;
        }
        if (studentLocalId != null) {
          studentRemoteId = await _localRemoteId(
              TABLE_STUDENTS, COL_STUDENT_ID, studentLocalId);
          if (studentRemoteId == null) return null;
        }
        return {
          ...base,
          'exam_remote_id': examRemoteId,
          'student_remote_id': studentRemoteId,
          'grade': payload[COL_GRADE_VALUE],
          'notes': payload[COL_GRADE_NOTES],
          'is_absent': (payload[COL_GRADE_IS_ABSENT] as int? ?? 0) == 1,
        };
      case TABLE_STUDENT_FOLLOW_UPS:
        final studentLocalId = payload[COL_SFU_STUDENT_ID] as int?;
        String? studentRemoteId;
        if (studentLocalId != null) {
          studentRemoteId = await _localRemoteId(
              TABLE_STUDENTS, COL_STUDENT_ID, studentLocalId);
          if (studentRemoteId == null) return null;
        }
        return {
          ...base,
          'student_remote_id': studentRemoteId,
          'reason_types': payload[COL_SFU_REASON_TYPES],
          'acknowledged_at': payload[COL_SFU_ACKNOWLEDGED_AT],
          'note': payload[COL_SFU_NOTE],
        };
    }
    return null;
  }

  Future<String?> _localRemoteId(
      String table, String pkCol, int localId) async {
    final db = await _dbService.database;
    final rows = await db.query(table,
        columns: [COL_SYNC_REMOTE_ID],
        where: '$pkCol = ?',
        whereArgs: [localId]);
    if (rows.isEmpty) return null;
    return rows.first[COL_SYNC_REMOTE_ID] as String?;
  }

  Future<int?> _localIdForRemote(String table, String pkCol, String remoteId,
      {DatabaseExecutor? executor}) async {
    final db = executor ?? await _dbService.database;
    final rows = await db.query(table,
        columns: [pkCol],
        where: '$COL_SYNC_REMOTE_ID = ?',
        whereArgs: [remoteId]);
    if (rows.isEmpty) return null;
    return rows.first[pkCol] as int;
  }

  /// كل الصفوف المحلية الموجودة فعلاً وقت ما المدرس يفعّل وضع الفريق
  /// لأول مرة — نضيفهم لطابور الإرسال (بترتيب الجداول: مجموعات قبل
  /// طلاب قبل حضور/مدفوعات، عشان الآباء يتزامنوا قبل الأبناء).
  Future<void> enqueueAllExistingLocalRows() => _enqueueExistingRows(_tables);

  /// إعادة إرسال الامتحانات/الدرجات الموجودة محليًا بالفعل — لمدرّس كان
  /// شغّال بالفعل بوضع الفريق قبل ما الامتحانات تتوصّل بالمزامنة أصلاً
  /// (enqueueAllExistingLocalRows بتتنادى مرة واحدة بس وقت أول تفعيل،
  /// فامتحاناته القديمة فاتها الركب). زرار "مزامنة الامتحانات القديمة"
  /// في صفحة الامتحانات بينادي عليها يدويًا.
  Future<void> enqueueExistingExams() =>
      _enqueueExistingRows([TABLE_EXAMS, TABLE_EXAM_GROUPS, TABLE_EXAM_GRADES]);

  /// صفوف محلية عمرها ما اتزامنت (بلا remote_id) ومالهاش صف معلّق في الطابور —
  /// يعني اتشالت من الطابور بعد فشل متكرر (النسخ القديمة كانت بتمسح الصف بعد
  /// دقيقتين أوفلاين) أو اتسجّلت قبل تفعيل الفريق. كل جدول: العدد.
  Future<Map<String, int>> unsyncedRowCounts() async {
    final db = await _dbService.database;
    final out = <String, int>{};
    for (final table in _tables) {
      try {
        final r =
            await db.rawQuery(_unsyncedRowsSql(table, count: true), [table]);
        final n = (r.first.values.first as int?) ?? 0;
        if (n > 0) out[table] = n;
      } catch (_) {
        // جدول من غير عمود المزامنة — مش من اللي بنعدّه.
      }
    }
    return out;
  }

  String _unsyncedRowsSql(String table, {bool count = false}) =>
      'SELECT ${count ? 'COUNT(*)' : '*'} FROM $table '
      'WHERE $COL_SYNC_REMOTE_ID IS NULL AND ${_pkCol(table)} NOT IN '
      '(SELECT $COL_OUTBOX_ROW_ID FROM $TABLE_SYNC_OUTBOX '
      'WHERE $COL_OUTBOX_TABLE = ? AND $COL_OUTBOX_SYNCED = 0)';

  /// يرجّع للطابور الصفوف اللي ما اتزامنتش بس — من غير ما يلمس أي صف متزامن
  /// (عكس [enqueueAllExistingLocalRows] اللي بيكتب نسخة الجهاز فوق السيرفر).
  /// الإرسال upsert بمفتاح (team,device,local_id) فمفيش تكرار. بالترتيب:
  /// الآباء قبل الأبناء. بيرجّع عدد الصفوف اللي اتضافت.
  Future<int> enqueueUnsyncedRows({bool drain = true}) async {
    final db = await _dbService.database;
    var added = 0;
    for (final table in _tables) {
      final pkCol = _pkCol(table);
      List<Map<String, Object?>> rows;
      try {
        rows = await db.rawQuery(_unsyncedRowsSql(table), [table]);
      } catch (_) {
        continue;
      }
      for (final row in rows) {
        final id = row[pkCol] as int;
        final map = Map<String, dynamic>.from(row);
        if (map[COL_SYNC_UPDATED_AT] == null) {
          map[COL_SYNC_UPDATED_AT] = DateTime.now().toIso8601String();
          await db.update(
              table, {COL_SYNC_UPDATED_AT: map[COL_SYNC_UPDATED_AT]},
              where: '$pkCol = ?', whereArgs: [id]);
        }
        await db.insert(TABLE_SYNC_OUTBOX, {
          COL_OUTBOX_TABLE: table,
          COL_OUTBOX_ROW_ID: id,
          COL_OUTBOX_OP: 'insert',
          COL_OUTBOX_PAYLOAD: jsonEncode(map),
          COL_OUTBOX_CREATED_AT: DateTime.now().toIso8601String(),
          COL_OUTBOX_SYNCED: 0,
        });
        added++;
      }
    }
    if (added > 0 && drain) unawaited(drainOutbox());
    return added;
  }

  Future<void> _enqueueExistingRows(List<String> tables) async {
    final db = await _dbService.database;
    for (final table in tables) {
      final pkCol = _pkCol(table);
      final rows = await db.query(table);
      for (final row in rows) {
        final id = row[pkCol] as int;
        final map = Map<String, dynamic>.from(row);
        if (map[COL_SYNC_UPDATED_AT] == null) {
          map[COL_SYNC_UPDATED_AT] = DateTime.now().toIso8601String();
          await db.update(
              table, {COL_SYNC_UPDATED_AT: map[COL_SYNC_UPDATED_AT]},
              where: '$pkCol = ?', whereArgs: [id]);
        }
        await db.insert(TABLE_SYNC_OUTBOX, {
          COL_OUTBOX_TABLE: table,
          COL_OUTBOX_ROW_ID: id,
          COL_OUTBOX_OP: 'insert',
          COL_OUTBOX_PAYLOAD: jsonEncode(map),
          COL_OUTBOX_CREATED_AT: DateTime.now().toIso8601String(),
          COL_OUTBOX_SYNCED: 0,
        });
      }
    }
    unawaited(drainOutbox());
  }

  // ── Pull: أول تحميل كامل (وقت ما مساعد ينضم لفريق) ────────────────
  Future<void> initialFullPull() async {
    await _fullPull(includeDeleted: false);
  }

  /// Realtime بس بتبعت الأحداث اللي بتحصل وهي متصلة — أي تغيير حصل
  /// من زميل وأنا offline (التطبيق مقفول/في الخلفية/النت مقطوع، وده
  /// عادي جدًا على الموبايل) هيضيع للأبد لو معتمدين على Realtime بس،
  /// لأنها مش بتعيد بث اللي فات وقت إعادة الاتصال. عشان كده بنعمل
  /// "تحميل لحاق" كامل (يشمل الصفوف المحذوفة كمان، عكس initialFullPull،
  /// عشان نعرف بحذف حصل وإحنا offline) كل ما القناة تتصل/تعيد الاتصال.
  DateTime? _lastCatchUp;

  Future<void> catchUpPull() async {
    // spec 024 — القناتان (الأساسية والممتدة) بتنادوا ده لما يتصلوا،
    // غالبًا في نفس اللحظة عند بدء التطبيق/إعادة الاتصال. نكتفي بواحدة
    // كل ~3 ثواني — التانية بتغطّي نفس _tables بالكامل.
    final now = DateTime.now();
    if (_lastCatchUp != null &&
        now.difference(_lastCatchUp!) < const Duration(seconds: 3)) {
      return;
    }
    _lastCatchUp = now;
    if (await _wasRemovedFromTeam()) return;
    if (await _wasLicenseDeactivated()) return;
    if (await _wasDeviceUnbound()) return;
    onReconnected?.call();
    // spec 058 — وصول المساعد (مقيَّد؟) بيتحمّل قبل السحب؛ لو مقيَّد بنجمّع IDs الصفوف
    // الظاهرة، وبعد سحب كامل ناجح بنمسح محليًا اللي اتخفّى.
    await refreshAccess();
    _visibleIds.clear();
    _visibleComplete.clear();
    _collectVisible = restricted;
    final ok = await _fullPull(includeDeleted: true);
    _collectVisible = false;
    if (ok && restricted) await _purgeHiddenRows();
    _visibleIds.clear();
    _visibleComplete.clear();
    _autoRepairUnsynced();
  }

  DateTime? _lastAutoRepair;

  /// علاج ذاتي: صفوف محلية عمرها ما اتزامنت (بلا remote_id ومش في الطابور)
  /// بتتعاد للطابور تلقائيًا بعد أي سحب ناجح، بحد أقصى مرة كل 10 دقايق.
  /// قبل كده كان العلاج ده زرار يدوي («رفع الصفوف الناقصة») في شاشة الفريق،
  /// وبلاغ 2026-11-08 كان فيه تابلت مساعد عنده ~30 تحضير ما وصلوش
  /// السيرفر (اتشالوا من الطابور بعد فشل متكرر) فمدرّس شاف أرقام مختلفة.
  /// آمن: الرفع upsert بمفتاح (team,device,local_id) فمفيش تكرار.
  void _autoRepairUnsynced() {
    if (lastFullPullAt == null) return;
    final now = DateTime.now();
    if (_lastAutoRepair != null &&
        now.difference(_lastAutoRepair!) < const Duration(minutes: 10)) {
      return;
    }
    _lastAutoRepair = now;
    unawaited(enqueueUnsyncedRows().then((n) {
      if (n > 0) debugPrint('SyncEngine: علاج ذاتي — أعدت $n صف ناقص للطابور');
    }, onError: (e) => debugPrint('SyncEngine: تعذّر العلاج الذاتي — $e')));
  }

  /// بتتحقق من عضوية المستخدم في الفريق ده لسه موجودة على السيرفر —
  /// RLS بترفض بصمت (نتيجة فاضية) مش بترمي error، فمن غير الفحص
  /// الصريح ده محدش هيعرف إنه اتشال. بتتنادى مع catchUpPull (كل ما
  /// الاتصال يرجع) عشان نلحق الحالة دي بسرعة معقولة.
  /// spec 030 — هل جلسة الدخول الحالية صالحة؟ RLS بترجّع نتيجة فاضية
  /// (مش error) لو التوكن خلص/التحديث اتأخّر — واللي كان بيتفهم غلط
  /// إنه "المساعد اتشال من الفريق" ويسجّل خروجه. لو الجلسة مش صالحة
  /// منستنتجش أي إزالة، ونحاول نجدّدها ونأجّل الفحص.
  DateTime? _lastRefreshAttempt;

  bool _sessionUsable() {
    final s = client.auth.currentSession;
    if (s == null || s.isExpired) {
      // _sessionUsable بتتنادى 3 مرات كل _checkStillAllowed + 3 مع
      // catchUpPull — منكرّرش refreshSession أكتر من مرة كل 15 ثانية.
      final now = DateTime.now();
      if (_lastRefreshAttempt == null ||
          now.difference(_lastRefreshAttempt!) > const Duration(seconds: 15)) {
        _lastRefreshAttempt = now;
        unawaited(client.auth.refreshSession().then((_) {}, onError: (_) {}));
        debugPrint(
            'SyncEngine: جلسة غير صالحة — محاولة تجديد وتأجيل فحوصات الفريق');
      }
      return false;
    }
    return true;
  }

  Future<bool> _wasRemovedFromTeam() async {
    final uid = client.auth.currentUser?.id;
    if (uid == null) return false;
    if (!_sessionUsable()) return false; // spec 030 — FR-011
    try {
      final rows = await client
          .from('team_members')
          .select('user_id')
          .eq('team_id', teamId)
          .eq('user_id', uid)
          .limit(1)
          .timeout(_kNetworkTimeout);
      if ((rows as List).isEmpty) {
        // spec 030 — FR-012: لازم نتائج فاضية متتالية قبل تسجيل الخروج.
        _emptyMembershipStreak++;
        if (shouldFireTeamExit(
            sessionUsable: true, emptyStreak: _emptyMembershipStreak)) {
          debugPrint('SyncEngine: تأكّدت الإزالة بعد '
              '$_emptyMembershipStreak نتائج عضوية فاضية');
          onRemovedFromTeam?.call();
          return true;
        }
        debugPrint('SyncEngine: عضوية فاضية '
            '($_emptyMembershipStreak/$kTeamExitStreak) — بانتظار تأكيد');
        return false;
      }
      _emptyMembershipStreak = 0; // أي نتيجة صحيحة تُصفّر العدّاد
      return false;
    } catch (e) {
      debugPrint('SyncEngine: فشل التحقق من العضوية — $e');
      return false;
    }
  }

  /// بتتحقق من owner_license_active على الفريق ده — بيتحدّث بس من
  /// جهاز المدرس نفسه لما حالة ترخيصه الحقيقي (Firebase) تتغيّر
  /// (TeamModeService._watchOwnerLicense). لو موقوف، لازم نعطّل الـ
  /// bypass المحلي هنا كمان، مش بس نعتمد على RLS إنها تقفل السيرفر.
  Future<bool> _wasLicenseDeactivated() async {
    if (!_sessionUsable()) return false; // spec 030 — FR-014
    try {
      final row = await client
          .from('teams')
          .select('owner_license_active')
          .eq('id', teamId)
          .single()
          .timeout(_kNetworkTimeout);
      final active = row['owner_license_active'] as bool? ?? true;
      if (!active) {
        onLicenseInactive?.call();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('SyncEngine: فشل التحقق من حالة الترخيص — $e');
      return false;
    }
  }

  /// بتتحقق إن الجهاز ده لسه هو الجهاز المرتبط بحساب المساعد —
  /// is_device_still_bound قراءة بس (بدون ربط تلقائي، عكس claim_device)
  /// عمدًا، عشان لو المدرس فكّ الارتباط، الجهاز القديم (لو لسه شغال)
  /// مايربطش نفسه تاني تلقائيًا قبل ما جهاز جديد ياخد الفرصة.
  Future<bool> _wasDeviceUnbound() async {
    if (!_sessionUsable()) return false; // spec 030 — FR-013
    try {
      final stillBound = await client.rpc('is_device_still_bound', params: {
        '_team_id': teamId,
        '_device_id': deviceId
      }).timeout(_kNetworkTimeout) as bool;
      if (!stillBound) {
        // spec 030 — نفس منطق العتبة المتتالية لتفادي الإيجابيات الكاذبة.
        _deviceUnboundStreak++;
        if (shouldFireTeamExit(
            sessionUsable: true, emptyStreak: _deviceUnboundStreak)) {
          debugPrint('SyncEngine: تأكّد فكّ الجهاز بعد '
              '$_deviceUnboundStreak نتائج متتالية');
          onDeviceUnbound?.call();
          return true;
        }
        debugPrint('SyncEngine: الجهاز يبدو غير مرتبط '
            '($_deviceUnboundStreak/$kTeamExitStreak) — بانتظار تأكيد');
        return false;
      }
      _deviceUnboundStreak = 0;
      return false;
    } catch (e) {
      debugPrint('SyncEngine: فشل التحقق من ارتباط الجهاز — $e');
      return false;
    }
  }

  /// _pulling بتمنع initialFullPull وcatchUpPull يشتغلوا في نفس
  /// اللحظة (بيحصل غالبًا لحظة أول انضمام — الاتنين بيتنادوا قريب من
  /// بعض) — لو اشتغلوا مع بعض ممكن الاتنين يحاولوا يدرجوا نفس الصف
  /// الجديد محليًا في نفس الوقت قبل ما أي حد يسجّل remote_id، فيتكرر
  /// الصف بدل ما يتوحّد.
  // حجم صفحة السحب من الخادم، وحجم دفعة التطبيق المحلي. جدول الحضور
  // بيوصل لآلاف الصفوف — لو جبناه كله في طلب واحد وطبّقناه في transaction
  // واحدة، الطلب بيفشل/يتقطع على النت الضعيف، والـtransaction الكبيرة لو
  // التطبيق راح للخلفية قبل ما تعمل commit بترجع (rollback) وكل الصفوف
  // بتضيع — فالجدول عمره ما بيوصل. الصفحات + الدفعات الصغيرة بتخلي اللي
  // اتطبّق يفضل محفوظ حتى لو القطع حصل في النص.
  static const int _pullPageSize = 500;
  static const int _applyBatchSize = 200;

  /// وقت آخر سحب كامل **ناجح لكل الجداول** (static عشان خدمات زي الغياب
  /// التلقائي تتأكد إن تحضير الزملاء وصل قبل ما تسجّل أي حاجة).
  static DateTime? lastFullPullAt;

  /// أخطاء آخر سحب (جدول: الخطأ) — بتتعرض على شاشة دخول الويب للتشخيص
  /// بدل ما تفضل في الـconsole بس.
  static final List<String> lastPullErrors = [];

  Future<bool> _fullPull({required bool includeDeleted}) async {
    if (_pulling) return false;
    _pulling = true;
    lastPullErrors.clear();
    var failed = false;
    try {
      final db = await _dbService.database;
      // بالتتابع (مش Future.wait) — الترتيب بيضمن الآباء قبل الأبناء،
      // و12 طلب كبير متوازيين كانوا بيزوّدوا فرص الفشل على الموبايل.
      // فشل جدول واحد (مثلاً جدول لسه مالوش migration على الخادم) بيتسجّل
      // ويكمل للباقي — مايوقفش السحب كله.
      for (final table in _tables) {
        try {
          await _pullTable(db, table, includeDeleted: includeDeleted);
        } catch (e) {
          failed = true;
          lastPullErrors.add('$table: $e');
          debugPrint('SyncEngine: فشل سحب جدول $table — $e');
        }
      }
      if (!failed) lastFullPullAt = DateTime.now();
      return !failed;
    } finally {
      _pulling = false;
      unawaited(reportDeviceStatus());
    }
  }

  Future<void> _pullTable(Database db, String table,
      {required bool includeDeleted}) async {
    var offset = 0;
    var appliedAny = false;
    while (true) {
      final base = client.from(table).select().eq('team_id', teamId);
      final filtered =
          includeDeleted ? base : base.isFilter('deleted_at', null);
      // ترتيب بالـid (UUID فريد وثابت) — updated_at ممكن يتكرر لصفوف
      // اترفعت في نفس المعاملة (نفس طابع now())، فالترقيم بيه بيتخطّى/يكرّر.
      final page = (await filtered
          .order('id', ascending: true)
          .range(offset, offset + _pullPageSize - 1)
          .timeout(_kNetworkTimeout)) as List;
      if (page.isEmpty) break;
      if (_collectVisible) {
        final ids = _visibleIds.putIfAbsent(table, () => <String>{});
        for (final r in page) {
          final id = (r as Map)['id'];
          if (id is String) ids.add(id);
        }
      }
      for (var i = 0; i < page.length; i += _applyBatchSize) {
        final end = (i + _applyBatchSize < page.length)
            ? i + _applyBatchSize
            : page.length;
        // كل دفعة transaction مستقلة — لو صف واحد رمى استثناء بنمسكه هنا
        // عشان الـtransaction ماترجعش وتضيّع باقي صفوف الدفعة.
        await db.transaction((txn) async {
          for (var j = i; j < end; j++) {
            try {
              await _applyRemoteRow(table, page[j] as Map<String, dynamic>,
                  executor: txn);
            } catch (e) {
              debugPrint('SyncEngine: تعذر تطبيق صف من $table — $e');
            }
          }
        });
      }
      appliedAny = true;
      if (page.length < _pullPageSize) break;
      offset += _pullPageSize;
    }
    if (_collectVisible) _visibleComplete.add(table); // كل الصفحات اتسحبت بنجاح
    if (appliedAny) _refreshUiForTable(table);
  }

  /// spec 058 / P3 — بيمسح محليًا صفوف المساعد المقيَّد اللي السيرفر بطّل يعرضها له
  /// (مجموعة/سنتر اتسحب منه). أمان على 3 مستويات:
  ///  1) بيشتغل بس لو وصوله «مقيَّد» اتأكد في نفس الدورة، والسحب كله نجح.
  ///  2) المرشّحين (محلي − اللي رجع في السحب) بنتأكد منهم بطلب مباشر للسيرفر قبل المسح، لأن
  ///     السحب بالـoffset ممكن يفوّت صف اتغيّر أثناءه.
  ///  3) المسح محلي بس (من غير طابور حذف) فبيانات المدرس على السيرفر مش بتتأثر.
  /// الجداول الأبناء الأول (عكس ترتيب _tables).
  Future<void> _purgeHiddenRows() async {
    if (!_sessionUsable() || !restricted) return;
    final db = await _dbService.database;
    for (final table in _tables.reversed) {
      if (table == TABLE_BANK_QUESTIONS) continue; // مشترك لكل الفريق
      if (!_visibleComplete.contains(table)) continue;
      try {
        final pkCol = _pkCol(table);
        final rows = await db.query(table,
            columns: [COL_SYNC_REMOTE_ID],
            where: '$COL_SYNC_REMOTE_ID IS NOT NULL');
        final candidates = hiddenCandidates(
            localRemoteIds: [
              for (final r in rows) r[COL_SYNC_REMOTE_ID] as String
            ],
            visibleRemoteIds: _visibleIds[table] ?? const <String>{});
        if (candidates.isEmpty) continue;
        final stillVisible = <String>{};
        for (final batch in chunked(candidates, 100)) {
          final res = await client
              .from(table)
              .select('id')
              .eq('team_id', teamId)
              .inFilter('id', batch)
              .timeout(_kNetworkTimeout) as List;
          for (final r in res) {
            stillVisible.add((r as Map)['id'] as String);
          }
        }
        final toPurge = [
          for (final id in candidates)
            if (!stillVisible.contains(id)) id
        ];
        if (toPurge.isEmpty) continue;
        final n =
            await _dbService.purgeSyncedRowsByRemoteId(table, pkCol, toPurge);
        if (n > 0) {
          debugPrint(
              'SyncEngine: مسح محلي لصفوف اتخفّت عن المساعد — $table: $n');
          _refreshUiForTable(table);
        }
      } catch (e) {
        // أي خطأ (شبكة…): نسيب الجدول كما هو ونحاول في السحب الجاي. عمره ما بيمسح بالغلط.
        debugPrint('SyncEngine: تعذّر مسح الصفوف المخفية من $table — $e');
      }
    }
  }

  /// بيانات الفريق الواردة (أول تحميل كامل أو Realtime) بتتكتب في
  /// SQLite مباشرة — الكنترولرز (GroupController/StudentController/...)
  /// بتاعت الشاشات مبتعرفش إن حاجة اتغيّرت غير لو حد عمل reload صريح
  /// (زي فتح الصفحة من الأول). من غير الاستدعاء ده، بيانات المدرس
  /// كانت بتوصل فعليًا لقاعدة بيانات المساعد، بس مش بتظهر على شاشته
  /// إلا لو قفل الشاشة وفتحها تاني — وده اللي كان شكله "المزامنة مش
  /// شغالة خالص".
  void _refreshUiForTable(String table) {
    switch (table) {
      case TABLE_GROUPS:
        if (Get.isRegistered<GroupController>()) {
          Get.find<GroupController>().loadGroups();
        }
        break;
      case TABLE_STUDENTS:
        if (Get.isRegistered<StudentController>()) {
          Get.find<StudentController>().loadAllStudents();
        }
        break;
      case TABLE_ATTENDANCE:
        if (Get.isRegistered<AttendanceController>()) {
          Get.find<AttendanceController>().loadAttendance();
        }
        break;
      case TABLE_PAYMENTS:
        if (Get.isRegistered<PaymentController>()) {
          Get.find<PaymentController>().loadPayments();
        }
        break;
      case TABLE_HOMEWORK:
        if (Get.isRegistered<HomeworkController>()) {
          Get.find<HomeworkController>().loadHomework();
        }
        break;
      case TABLE_EXAMS:
      case TABLE_EXAM_QUESTIONS:
      case TABLE_EXAM_GROUPS:
      case TABLE_EXAM_GRADES:
      case TABLE_EXAM_SUBMISSIONS:
        if (Get.isRegistered<ExamController>()) {
          Get.find<ExamController>().loadExams();
        }
        break;
      case TABLE_BANK_QUESTIONS: // spec 025
        if (Get.isRegistered<QuestionBankController>()) {
          Get.find<QuestionBankController>().refresh();
        }
        break;
      case TABLE_BOOKLETS: // spec 041
      case TABLE_BOOKLET_GROUPS:
      case TABLE_BOOKLET_RECORDS:
      case TABLE_BOOKLET_PAYMENTS:
        if (Get.isRegistered<BookletController>()) {
          Get.find<BookletController>().load();
        }
        break;
      case TABLE_STUDENT_FOLLOW_UPS:
        if (Get.isRegistered<AtRiskController>()) {
          Get.find<AtRiskController>().refresh();
        }
        break;
      case TABLE_STUDENT_ARCHIVE_EVENTS: // spec 047
        if (Get.isRegistered<AttendanceController>()) {
          Get.find<AttendanceController>().loadArchiveEvents();
        }
        break;
      case TABLE_SESSION_OVERRIDES: // spec 032
        if (Get.isRegistered<SessionOverrideController>()) {
          Get.find<SessionOverrideController>().load();
        }
        if (Get.isRegistered<AttendanceController>()) {
          Get.find<AttendanceController>().loadAttendance();
        }
        break;
    }
    if (Get.isRegistered<DashboardController>()) {
      Get.find<DashboardController>().loadDashboardData();
    }
  }

  // ── Pull: اشتراك Realtime ─────────────────────────────────────────
  // spec 024 — قناتان: الأساسية (_coreTables) والممتدة (_extendedTables).
  // كل قناة بتشترك لوحدها؛ لو جدول على القناة الممتدة مش موجود على
  // الخادم (migration_online_exam_sync.sql لسه ماتشغّلش)، القناة الممتدة
  // تدخل CHANNEL_ERROR **بس** — الأساسية تفضل شغّالة 100% وبثّ الواجب/
  // الحضور/الدرجات ما يتأثرش. (درس student_follow_ups — spec 021.)
  void _subscribeRealtime() {
    _channel = _makeChannel('team-$teamId', _coreTables);
    _channelX = _makeChannel('team-$teamId-x', _extendedTables);
  }

  RealtimeChannel _makeChannel(String name, List<String> tables) {
    final channel = client.channel(name);
    for (final table in tables) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'team_id',
          value: teamId,
        ),
        callback: (payload) {
          final newRow = payload.newRecord;
          if (newRow.isEmpty)
            return; // DELETE فعلي (مش بنستخدمه — بنعمل soft-delete)
          unawaited(_applyRemoteRow(table, newRow)
              .then((_) => _refreshUiForTable(table)));
        },
      );
    }
    // بتتنادى وقت أول اشتراك ناجح، وكمان أوتوماتيك كل ما الـ socket
    // يعيد الاتصال بعد انقطاع (الحزمة بتعمل reconnect+rejoin لوحدها) —
    // فبتغطي بالظبط اللحظة اللي كنا محتاجين فيها تحميل لحاق. النداء من
    // القناتين آمن — catchUpPull عنده _pulling guard (idempotent).
    channel.subscribe((status, error) {
      if (status == RealtimeSubscribeStatus.subscribed) {
        unawaited(catchUpPull());
      }
    });
    return channel;
  }

  /// للاختبارات فقط: يطبّق صف وارد بنفس مسار السحب (جوّه transaction
  /// المستدعي) — لإعادة إنتاج حالات التعارض/الـdeadlock (2026-10).
  @visibleForTesting
  Future<void> applyRemoteRowForTest(String table, Map<String, dynamic> remote,
          {DatabaseExecutor? executor}) =>
      _applyRemoteRow(table, remote, executor: executor);

  /// فيه تعديل محلي لسه ما اترفعش (صف في الـoutbox) للصف ده؟
  Future<bool> _hasPendingLocalChange(
      DatabaseExecutor db, String table, int rowId) async {
    final r = await db.query(TABLE_SYNC_OUTBOX,
        columns: [COL_OUTBOX_ID],
        where:
            '$COL_OUTBOX_TABLE = ? AND $COL_OUTBOX_ROW_ID = ? AND $COL_OUTBOX_SYNCED = 0',
        whereArgs: [table, rowId],
        limit: 1);
    return r.isNotEmpty;
  }

  /// غلاف حول التطبيق الفعلي: على جهاز المدرس (اللي بيبعت واتساب الغياب)، لو حضور وارد من
  /// زميل (مساعد) حوّل طالب من «غائب» لأي حالة تانية (أو اتمسح)، نلغي رسالة الغياب
  /// المعلّقة (لو لسه في مهلتها). من غيره: الغياب التلقائي على جهاز المدرس ممكن يسبق وصول
  /// تحضير المساعد، فتحضيره يحل محل الغياب بس الرسالة تتبعت برضه.
  Future<void> _applyRemoteRow(String table, Map<String, dynamic> remote,
      {DatabaseExecutor? executor}) async {
    if (table != TABLE_ATTENDANCE || TeamModeService().isAssistant) {
      return _applyRemoteRowCore(table, remote, executor: executor);
    }
    // الحالة الشائعة (السحب الكامل كل ~50ث بيعيد كل الحضور): الوارد «غائب»، أو الصف المحلي
    // المعروف بالـremote_id مش غائب → مفيش حاجة نلغيها، فنتخطى الفحص التقيل.
    if (normalizeAttendanceStatus(remote['status'] as String?) ==
        ATTENDANCE_ABSENT) {
      return _applyRemoteRowCore(table, remote, executor: executor);
    }
    final db = executor ?? await _dbService.database;
    final known = await db.query(TABLE_ATTENDANCE,
        columns: [COL_ATTENDANCE_STATUS],
        where: '$COL_SYNC_REMOTE_ID = ?',
        whereArgs: [remote['id']],
        limit: 1);
    if (known.isNotEmpty &&
        normalizeAttendanceStatus(
                known.first[COL_ATTENDANCE_STATUS] as String?) !=
            ATTENDANCE_ABSENT) {
      return _applyRemoteRowCore(table, remote, executor: executor);
    }
    int? studentId;
    String? day;
    var wasAbsent = false;
    try {
      final sr = remote['student_remote_id'] as String?;
      final date = remote['date'] as String?;
      if (sr != null && date != null && date.length >= 10) {
        studentId = await _localIdForRemote(TABLE_STUDENTS, COL_STUDENT_ID, sr,
            executor: executor);
        day = date.substring(0, 10);
        if (studentId != null) {
          wasAbsent = await _isAbsentLocally(db, studentId, day);
        }
      }
    } catch (_) {}
    await _applyRemoteRowCore(table, remote, executor: executor);
    if (wasAbsent && studentId != null && day != null) {
      try {
        if (!await _isAbsentLocally(db, studentId, day)) {
          unawaited(WhatsAppAutoService.instance
              .cancelAbsence(studentId, DateTime.parse(day)));
        }
      } catch (_) {}
    }
  }

  Future<bool> _isAbsentLocally(
      DatabaseExecutor db, int studentId, String day) async {
    final rows = await db.query(TABLE_ATTENDANCE,
        columns: [COL_ATTENDANCE_STATUS],
        where:
            '$COL_ATTENDANCE_STUDENT_ID = ? AND substr($COL_ATTENDANCE_DATE, 1, 10) = ?',
        whereArgs: [studentId, day],
        limit: 1);
    return rows.isNotEmpty &&
        normalizeAttendanceStatus(rows.first[COL_ATTENDANCE_STATUS] as String?) ==
            ATTENDANCE_ABSENT;
  }

  Future<void> _applyRemoteRowCore(String table, Map<String, dynamic> remote,
      {DatabaseExecutor? executor}) async {
    final db = executor ?? await _dbService.database;
    final pkCol = _pkCol(table);
    final remoteId = remote['id'] as String;
    final remoteUpdatedAt =
        DateTime.tryParse(remote['updated_at'] as String? ?? '');
    final remoteDeleted = remote['deleted_at'] != null;
    final remoteOriginDevice = remote['origin_device_id'] as String?;
    final remoteLocalId = remote['local_id'] as int?;

    // 1) الصف ده معروف عندي محليًا (متسجّل remote_id) — طبّق آخر تعديل.
    final existing = await db
        .query(table, where: '$COL_SYNC_REMOTE_ID = ?', whereArgs: [remoteId]);
    if (existing.isNotEmpty) {
      final localRow = existing.first;
      if (remoteDeleted) {
        await db
            .delete(table, where: '$pkCol = ?', whereArgs: [localRow[pkCol]]);
        return;
      }
      final localUpdatedAt =
          DateTime.tryParse(localRow[COL_SYNC_UPDATED_AT] as String? ?? '');
      // spec 031 — الطوابع دلوقتي موحّدة من الخادم (trg_set_updated_at)،
      // فالمقارنة دي متسقة رغم انحراف ساعات أجهزة الفريق.
      if (localUpdatedAt != null &&
          remoteUpdatedAt != null &&
          !remoteUpdatedAt.isAfter(localUpdatedAt)) {
        // نفس الطابع بالظبط = صدى تعديلي أنا (بعد ما تبنّيت طابع السيرفر
        // عند الـpush). طابع أقدم + عندي تعديل لسه ما اترفعش = نسختي أحدث
        // فعلاً. أما طابع أقدم ومفيش عندي أي تعديل معلّق فده معناه إن ساعة
        // جهازي كانت متقدّمة عن السيرفر وقت ما ختمت الصف، ونسخة السيرفر
        // (تعديل زميل) هي الأحدث — لازم تتطبّق وإلا الجهازين يختلفوا في
        // القيمة للأبد (بلاغ فرق المدفوعات بين المدرس والمساعد).
        // مجموعة بنفس الطابع بس السنتر مختلف (المساعد سحب الصف قبل ما نسخته تعرف عمود
        // السنتر، فالعمود اتضاف فاضي والطابع بقى متساوي) → نطبّق السيرفر، وإلا السنتر
        // ما يوصلش للمساعد أبدًا. بس لو مفيش تعديل محلي معلّق.
        final centerGap = table == TABLE_GROUPS &&
            centerDiffers(remote['center'], localRow[COL_GROUP_CENTER]) &&
            !await _hasPendingLocalChange(db, table, localRow[pkCol] as int);
        // spec 059 — نفس الفكرة لـ«يوم نزول المديونية»: نسخة المساعد القديمة
        // سحبت الصف قبل ما تعرف العمود، فاليوم فاضي والطابع متساوي → نطبّق السيرفر.
        final billingDayGap = table == TABLE_GROUPS &&
            billingDayDiffers(
                remote['billing_day'], localRow[COL_GROUP_BILLING_DAY]) &&
            !await _hasPendingLocalChange(db, table, localRow[pkCol] as int);
        // spec 060 — نفس الفكرة لحقول باقة الحصص (نسخة قديمة سحبت الصف قبل ما تعرفها).
        final packageGap = table == TABLE_GROUPS &&
            packageDiffers(
                remote['package_sessions'],
                remote['package_start_date'],
                localRow[COL_GROUP_PACKAGE_SESSIONS],
                localRow[COL_GROUP_PACKAGE_START]) &&
            !await _hasPendingLocalChange(db, table, localRow[pkCol] as int);
        if (!centerGap &&
            !billingDayGap &&
            !packageGap &&
            (remoteUpdatedAt.isAtSameMomentAs(localUpdatedAt) ||
                await _hasPendingLocalChange(
                    db, table, localRow[pkCol] as int))) {
          return;
        }
      }
      final localMap = await _toLocalMap(table, remote, executor: executor);
      if (localMap == null) return;
      // أول عضو من مجموعة إخوة عنده sibling_group_uuid بس مفيش عضو تاني
      // بنفس الـuuid موجود محليًا لسه — يتبنى رقمه المحلي هو نفسه (نفس
      // قاعدة "أصغر id" الحالية)، بدل ما يترحّل فاضي.
      if (table == TABLE_STUDENTS &&
          localMap[COL_STUDENT_SIBLING_GROUP_UUID] != null &&
          localMap[COL_STUDENT_SIBLING_GROUP_ID] == null) {
        localMap[COL_STUDENT_SIBLING_GROUP_ID] = localRow[pkCol];
      }
      await db.update(table, localMap,
          where: '$pkCol = ?', whereArgs: [localRow[pkCol]]);
      return;
    }

    // 2) مفيش remote_id مسجّل عندي — يمكن ده صدى push بتاعي أنا لسه
    //    مستني تأكيد (سباق)، أو صف جديد من عضو تاني.
    if (remoteOriginDevice == deviceId && remoteLocalId != null) {
      final mine = await db
          .query(table, where: '$pkCol = ?', whereArgs: [remoteLocalId]);
      if (mine.isNotEmpty) {
        if (remoteDeleted) {
          await db
              .delete(table, where: '$pkCol = ?', whereArgs: [remoteLocalId]);
        } else {
          await db.update(table, {COL_SYNC_REMOTE_ID: remoteId},
              where: '$pkCol = ?', whereArgs: [remoteLocalId]);
        }
        return;
      }
    }

    if (remoteDeleted) return; // اتحذف قبل ما نستلمه أصلاً

    // 3) صف جديد فعليًا من عضو تاني.
    try {
      final localMap = await _toLocalMap(table, remote, executor: executor);
      if (localMap == null) return; // الأب لسه مش موجود محليًا — best effort

      // حضور: ممكن جهازين (المدرس + المساعد) يسجّلوا حضور نفس الطالب
      // في نفس اليوم كل واحد من عنده قبل ما تتم المزامنة بينهم. الفهرس
      // UNIQUE على مستوى اليوم بيمنع الإدراج المباشر، لكن لازم نتأكد
      // هنا صراحة عشان نتجاهل الصف بهدوء بدل ما نعتمد على استثناء القاعدة.
      if (table == TABLE_ATTENDANCE) {
        final studentId = localMap[COL_ATTENDANCE_STUDENT_ID];
        final date = localMap[COL_ATTENDANCE_DATE] as String?;
        if (studentId != null && date != null && date.length >= 10) {
          final dayPrefix = date.substring(0, 10);
          final dup = await db.query(
            table,
            where:
                '$COL_ATTENDANCE_STUDENT_ID = ? AND substr($COL_ATTENDANCE_DATE, 1, 10) = ?',
            whereArgs: [studentId, dayPrefix],
            limit: 1,
          );
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }
      // نفس منطق التكرار اليومي بالظبط، لكن لجدول الواجب (نفس الفهرس
      // الفريد المحلي: طالب واحد + يوم واحد).
      if (table == TABLE_HOMEWORK) {
        final studentId = localMap[COL_HOMEWORK_STUDENT_ID];
        final date = localMap[COL_HOMEWORK_DATE] as String?;
        if (studentId != null && date != null && date.length >= 10) {
          final dayPrefix = date.substring(0, 10);
          final dup = await db.query(
            table,
            where:
                '$COL_HOMEWORK_STUDENT_ID = ? AND substr($COL_HOMEWORK_DATE, 1, 10) = ?',
            whereArgs: [studentId, dayPrefix],
            limit: 1,
          );
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }
      // نفس المنطق: مجموعة اتضافت للامتحان من الجهازين قبل ما تتم
      // المزامنة (الفهرس الفريد المحلي: امتحان واحد + مجموعة واحدة).
      if (table == TABLE_EXAM_GROUPS) {
        final examId = localMap[COL_EG_EXAM_ID];
        final groupId = localMap[COL_EG_GROUP_ID];
        if (examId != null && groupId != null) {
          final dup = await db.query(table,
              where: '$COL_EG_EXAM_ID = ? AND $COL_EG_GROUP_ID = ?',
              whereArgs: [examId, groupId],
              limit: 1);
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }
      // نفس المنطق: درجة اتسجّلت لنفس الطالب في نفس الامتحان من
      // الجهازين قبل ما تتم المزامنة (الفهرس الفريد المحلي: امتحان
      // واحد + طالب واحد).
      if (table == TABLE_EXAM_GRADES) {
        final examId = localMap[COL_GRADE_EXAM_ID];
        final studentId = localMap[COL_GRADE_STUDENT_ID];
        if (examId != null && studentId != null) {
          final dup = await db.query(table,
              where: '$COL_GRADE_EXAM_ID = ? AND $COL_GRADE_STUDENT_ID = ?',
              whereArgs: [examId, studentId],
              limit: 1);
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }
      // spec 024 — نفس المنطق: تسليم لنفس الطالب في نفس الامتحان
      // (UNIQUE(exam_id, student_id) محلي) اتعمل على الجهازين قبل تبادل
      // المزامنة.
      if (table == TABLE_EXAM_SUBMISSIONS) {
        final examId = localMap[COL_ES_EXAM_ID];
        final studentId = localMap[COL_ES_STUDENT_ID];
        if (examId != null && studentId != null) {
          final dup = await db.query(table,
              where: '$COL_ES_EXAM_ID = ? AND $COL_ES_STUDENT_ID = ?',
              whereArgs: [examId, studentId],
              limit: 1);
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }

      // spec 032 — نفس المنطق: استثناء حصة لنفس (المجموعة، اليوم)
      // (UNIQUE(group_id, date) محلي) اتعمل على الجهازين قبل تبادل المزامنة.
      if (table == TABLE_SESSION_OVERRIDES) {
        final groupId = localMap[COL_SO_GROUP_ID];
        final date = localMap[COL_SO_DATE] as String?;
        if (groupId != null && date != null) {
          final dayPrefix = date.length >= 10 ? date.substring(0, 10) : date;
          final dup = await db.query(table,
              where: '$COL_SO_GROUP_ID = ? AND $COL_SO_DATE = ?',
              whereArgs: [groupId, dayPrefix],
              limit: 1);
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }

      // spec 047 — حدث أرشفة نفس (الطالب، النوع، الوقت) اتسجّل على جهازين
      // (مثلًا backfill الترقية) — يتوفّق بدل ما يتكرر.
      if (table == TABLE_STUDENT_ARCHIVE_EVENTS) {
        final st = localMap[COL_SAE_STUDENT_ID];
        final ty = localMap[COL_SAE_TYPE];
        final at = localMap[COL_SAE_EVENT_AT];
        if (st != null && ty != null && at != null) {
          final dup = await db.query(table,
              where:
                  '$COL_SAE_STUDENT_ID = ? AND $COL_SAE_TYPE = ? AND $COL_SAE_EVENT_AT = ?',
              whereArgs: [st, ty, at],
              limit: 1);
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }

      // spec 041 — نفس المنطق للملازم: سجل (ملزمة، طالب) وربط (ملزمة، مجموعة)
      // فريدين محليًا، ممكن يتعملوا على جهازين قبل تبادل المزامنة.
      if (table == TABLE_BOOKLET_RECORDS) {
        final bk = localMap[COL_BR_BOOKLET_ID];
        final st = localMap[COL_BR_STUDENT_ID];
        if (bk != null && st != null) {
          final dup = await db.query(table,
              where: '$COL_BR_BOOKLET_ID = ? AND $COL_BR_STUDENT_ID = ?',
              whereArgs: [bk, st],
              limit: 1);
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }
      if (table == TABLE_BOOKLET_GROUPS) {
        final bk = localMap[COL_BG_BOOKLET_ID];
        final gr = localMap[COL_BG_GROUP_ID];
        if (bk != null && gr != null) {
          final dup = await db.query(table,
              where: '$COL_BG_BOOKLET_ID = ? AND $COL_BG_GROUP_ID = ?',
              whereArgs: [bk, gr],
              limit: 1);
          if (dup.isNotEmpty) {
            await _reconcileDuplicate(
                db, table, pkCol, dup.first, remote, localMap);
            return;
          }
        }
      }

      final newId = await _insertWithCodeRetry(db, table, localMap);
      await _noteIfSuffixed(db, table, newId, localMap);
      // أول عضو من مجموعة إخوة يوصل الجهاز ده (مفيش عضو تاني بنفس الـ
      // uuid محليًا لسه) — نديه sibling_group_id = معرّفه المحلي هو
      // (نفس قاعدة "أصغر id" الحالية). أي عضو تاني من نفس المجموعة
      // يوصل بعد كده هيلاقيه ويتبنى نفس الرقم (راجع _toLocalMap).
      if (table == TABLE_STUDENTS &&
          localMap[COL_STUDENT_SIBLING_GROUP_UUID] != null &&
          localMap[COL_STUDENT_SIBLING_GROUP_ID] == null) {
        await db.update(TABLE_STUDENTS, {COL_STUDENT_SIBLING_GROUP_ID: newId},
            where: '$COL_STUDENT_ID = ?', whereArgs: [newId]);
      }
    } catch (e) {
      // فشل نهائي حتى بعد محاولات تعديل الكود — نتجاهل الصف بدل ما
      // نكسر حلقة المزامنة كلها.
      debugPrint('SyncEngine: تعذر إدراج صف مستلم من $table — $e');
    }
  }

  // spec 049 — صفوف (مجموعة/طالب) اتسجّلت محليًا باسم/كود مختلف عن اللي
  // على السيرفر بسبب تعارض (لاحقة "(2)" / "-2"). لازم الاسم/الكود المعدّل
  // ده ما يترفعش تاني لنفس الصف على السيرفر (كان هيغيّر أصل زميل الفريق).
  static const _kSuffixedKey = 'sync_suffixed_remote_ids';

  /// [on]: لازم يتمرّر لما النداء جوّه transaction السحب — استخدام الـdb
  /// الرئيسي هناك كان بيعمل deadlock دائم (كل استعلام بعده بيتعلّق: داشبورد
  /// بدوّامة، نسخ احتياطي بيعلّق، الحفظ التلقائي يقف).
  Future<Set<String>> _suffixedRemoteIds([DatabaseExecutor? on]) async {
    final raw = await _dbService.getSetting(_kSuffixedKey, on: on) ?? '';
    return raw.split(',').where((e) => e.isNotEmpty).toSet();
  }

  Future<void> _noteIfSuffixed(DatabaseExecutor db, String table, int newId,
      Map<String, dynamic> incoming) async {
    if (table != TABLE_GROUPS && table != TABLE_STUDENTS) return;
    try {
      final row = await db.query(table,
          where: '${_pkCol(table)} = ?', whereArgs: [newId], limit: 1);
      if (row.isEmpty) return;
      final changed = table == TABLE_GROUPS
          ? row.first[COL_GROUP_NAME] != incoming[COL_GROUP_NAME] ||
              row.first[COL_GROUP_CODE] != incoming[COL_GROUP_CODE]
          : row.first[COL_STUDENT_CODE] != incoming[COL_STUDENT_CODE];
      final rid = row.first[COL_SYNC_REMOTE_ID] as String?;
      if (!changed || rid == null) return;
      final set = await _suffixedRemoteIds(db)
        ..add(rid);
      await _dbService.setSetting(_kSuffixedKey, set.join(','), on: db);
    } catch (e) {
      debugPrint('SyncEngine: تعذّر تسجيل صف بلاحقة تعارض — $e');
    }
  }

  /// spec 031 — وُجد صف محلي [dupRow] يطابق منطقيًا الصف الوارد لكن
  /// بمعرّف مزامنة مختلف (المدرس والمساعد سجّلوا نفس الحضور/الدرجة قبل
  /// المزامنة). بدل تجاهل الوارد بصمت (اللي كان بيخلّي كل جهاز يفضل
  /// على نسخته للأبد)، نطبّق LWW على حقول البيانات:
  ///  - الوارد أحدث (بوقت الخادم) → نحدّث الصف المحلي.
  ///  - أقدم → نبقيه.
  /// **بنحتفظ بـ remote_id المحلي زي ما هو** — تغييره بيربك دفعات
  /// الـoutbox اللاحقة. الصف "الخاسر" على الخادم بيفضل يعيد البثّ لكنه
  /// بيخسر LWW كل مرة (اتساق نهائي).
  Future<void> _reconcileDuplicate(
    DatabaseExecutor db,
    String table,
    String pkCol,
    Map<String, Object?> dupRow,
    Map<String, dynamic> remote,
    Map<String, dynamic> localMap,
  ) async {
    final localUpdatedAt =
        DateTime.tryParse(dupRow[COL_SYNC_UPDATED_AT] as String? ?? '');
    final remoteUpdatedAt =
        DateTime.tryParse(remote['updated_at'] as String? ?? '');
    final localRid = dupRow[COL_SYNC_REMOTE_ID] as String? ?? '';
    final remoteRid = remote['id'] as String;
    // الحضور: التحضير اليدوي يكسب على "غياب تلقائي" مهما كان الأحدث
    // (غير كده غياب المالك التلقائي كان بيمسح تحضير المساعد).
    final wins = table == TABLE_ATTENDANCE
        ? attendanceConflictIncomingWins(
            localStatus: dupRow[COL_ATTENDANCE_STATUS] as String?,
            localNotes: dupRow[COL_ATTENDANCE_NOTES] as String?,
            remoteStatus: localMap[COL_ATTENDANCE_STATUS] as String?,
            remoteNotes: localMap[COL_ATTENDANCE_NOTES] as String?,
            localUpdatedAt: localUpdatedAt,
            remoteUpdatedAt: remoteUpdatedAt,
            localRemoteId: localRid,
            remoteRemoteId: remoteRid,
          )
        : syncConflictIncomingWins(
            localUpdatedAt: localUpdatedAt,
            remoteUpdatedAt: remoteUpdatedAt,
            localRemoteId: localRid,
            remoteRemoteId: remoteRid,
          );
    if (!wins) {
      debugPrint('SyncEngine: صف مكرر وارد أقدم/خاسر — إبقاء المحلي ($table)');
      return;
    }
    // الصف المحلي يتبنّى هوية الفائز (remote_id الوارد) مش بس بياناته. قبل كده
    // كنا نشيل الـremote_id ونسيبه مربوط بصف الخاسر على السيرفر (A): فأول ما A
    // يتسحب تاني (طابع أقدم ومفيش تعديل معلّق) كان بيرجّع بياناته القديمة فوق
    // بيانات الفائز، وبعده الفائز يرجّع، وكل سحب كامل يقلب النتيجة حسب ترتيب
    // الـid (بلاغ 2026-11-08: حضور المساعد vs غياب المالك التلقائي). دلوقتي
    // لما A يوصل تاني مفيش صف محلي بـremote_id بتاعه، فيتوفّق مع الفائز
    // ويخسر بثبات.
    final data = Map<String, Object?>.from(localMap);
    await db
        .update(table, data, where: '$pkCol = ?', whereArgs: [dupRow[pkCol]]);
    debugPrint('SyncEngine: توفيق صف مكرر — طُبِّق الوارد الأحدث ($table)');
  }

  /// كود الطالب بيتولّد محليًا على كل جهاز لوحده (بعدّ طلاب نفس
  /// المجموعة عنده هو بس)، فلو المدرس والمساعد ضافوا طالب جديد في
  /// نفس المجموعة قريب من بعض، الاتنين ممكن يولّدوا نفس الكود.
  /// عمود code عنده UNIQUE محليًا، فالـ insert العادي كان بيفشل
  /// ويتجاهل صف الطالب الجديد بصمت (يختفي عند الزميل). هنا بدل
  /// التجاهل، لو الفشل بسبب تعارض الكود، نضيف لاحقة ونعيد المحاولة
  /// كذا مرة — الطالب يفضل موجود بكود مختلف شوية بدل ما يضيع تمامًا.
  ///
  /// نفس المشكلة بالظبط موجودة في المجموعات: اسم المجموعة (وكودها)
  /// UNIQUE محليًا على كل جهاز. لو المساعد عنده أصلاً مجموعة بنفس
  /// اسم مجموعة عند المدرس (قبل ما يتوصلوا)، الإدراج كان بيفشل
  /// بصمت — والأخطر إن أي طالب/حضور/دفعة تابعة للمجموعة دي كانت
  /// بتضيع هي كمان لأن _toLocalMap بيرجع null لو الأب (المجموعة)
  /// مش موجود محليًا. فبنعمل نفس منطق اللاحقة على الاسم والكود.
  Future<int> _insertWithCodeRetry(
      DatabaseExecutor db, String table, Map<String, dynamic> localMap) async {
    try {
      return await db.insert(table, localMap);
    } catch (e) {
      if (table == TABLE_STUDENTS && localMap[COL_STUDENT_CODE] != null) {
        final baseCode = localMap[COL_STUDENT_CODE] as String;
        for (var suffix = 2; suffix <= 20; suffix++) {
          final map = {...localMap, COL_STUDENT_CODE: '$baseCode-$suffix'};
          try {
            final id = await db.insert(table, map);
            debugPrint(
                'SyncEngine: تعارض كود طالب ($baseCode) — اتسجّل بكود بديل ($baseCode-$suffix)');
            return id;
          } catch (_) {
            continue;
          }
        }
        rethrow;
      }
      if (table == TABLE_GROUPS) {
        final baseName = localMap[COL_GROUP_NAME] as String?;
        final baseCode = localMap[COL_GROUP_CODE] as String?;
        if (baseName == null) rethrow;
        for (var suffix = 2; suffix <= 20; suffix++) {
          final map = {
            ...localMap,
            COL_GROUP_NAME: '$baseName ($suffix)',
            if (baseCode != null) COL_GROUP_CODE: '$baseCode-$suffix',
          };
          try {
            final id = await db.insert(table, map);
            debugPrint(
                'SyncEngine: تعارض اسم مجموعة ($baseName) — اتسجّلت باسم بديل ($baseName ($suffix))');
            return id;
          } catch (_) {
            continue;
          }
        }
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _toLocalMap(
      String table, Map<String, dynamic> remote,
      {DatabaseExecutor? executor}) async {
    final updatedAt = remote['updated_at'] as String?;
    switch (table) {
      case TABLE_GROUPS:
        return {
          COL_GROUP_NAME: remote['name'],
          COL_GROUP_CODE: remote['code'],
          COL_GROUP_PRICE: remote['price'],
          COL_GROUP_COLOR: remote['color'],
          COL_GROUP_ICON: remote['icon'],
          COL_GROUP_SCHEDULE: remote['schedule'],
          COL_GROUP_PRICING_TYPE: remote['pricing_type'],
          COL_GROUP_WHATSAPP_LINK: remote['whatsapp_link'],
          COL_GROUP_CENTER: remote['center'],
          COL_GROUP_BILLING_DAY: remote['billing_day'],
          COL_GROUP_PACKAGE_SESSIONS: remote['package_sessions'],
          COL_GROUP_PACKAGE_START: remote['package_start_date'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_STUDENTS:
        final groupRemoteId = remote['group_remote_id'] as String?;
        final localGroupId = groupRemoteId != null
            ? await _localIdForRemote(TABLE_GROUPS, COL_GROUP_ID, groupRemoteId,
                executor: executor)
            : null;
        if (groupRemoteId != null && localGroupId == null) return null;
        // عكس المجموعة، رابط الأخ/الأخت مش شرط لإدراج الطالب — لو
        // لسه مش عندنا الطالب التاني محليًا (وصل بترتيب مختلف)، بنسيب
        // الرابط فاضي بدل ما نأجّل الطالب كله؛ هيتصحّح لما يحصل تعديل
        // تاني على أي واحد فيهم.
        final siblingRemoteId = remote['sibling_remote_id'] as String?;
        final localSiblingId = siblingRemoteId != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, siblingRemoteId,
                executor: executor)
            : null;
        // sibling_group_id المحلي (رقم = أصغر id) بلا معنى عبر الأجهزة،
        // فبنستخدم sibling_group_uuid الثابت كمفتاح بحث: لو عضو تاني من
        // نفس المجموعة وصل الجهاز ده قبل كده، نتبنى نفس رقمه المحلي —
        // وإلا نسيبه فاضي دلوقتي (هيتحدد بعد الإدراج، راجع _applyRemoteRow).
        final siblingGroupUuid = remote['sibling_group_uuid'] as String?;
        int? localSiblingGroupId;
        if (siblingGroupUuid != null) {
          final dbForLookup = executor ?? await _dbService.database;
          final rows = await dbForLookup.query(TABLE_STUDENTS,
              columns: [COL_STUDENT_SIBLING_GROUP_ID],
              where: '$COL_STUDENT_SIBLING_GROUP_UUID = ? '
                  'AND $COL_STUDENT_SIBLING_GROUP_ID IS NOT NULL',
              whereArgs: [siblingGroupUuid],
              limit: 1);
          if (rows.isNotEmpty) {
            localSiblingGroupId =
                rows.first[COL_STUDENT_SIBLING_GROUP_ID] as int?;
          }
        }
        return {
          COL_STUDENT_GROUP_ID: localGroupId,
          COL_STUDENT_SIBLING_ID: localSiblingId,
          COL_STUDENT_SIBLING_GROUP_ID: localSiblingGroupId,
          COL_STUDENT_SIBLING_GROUP_UUID: siblingGroupUuid,
          COL_STUDENT_SIBLING_GROUP_COMMITTED_COUNT:
              remote['sibling_group_committed_count'],
          COL_STUDENT_SIBLINGS_TOTAL: remote['siblings_total'],
          COL_STUDENT_SIBLINGS_FROM: remote['siblings_from'],
          COL_STUDENT_NAME: remote['name'],
          COL_STUDENT_CODE: remote['code'],
          COL_STUDENT_PRICE: remote['price'],
          COL_STUDENT_GUARDIAN_PHONE: remote['guardian_phone'],
          COL_STUDENT_STUDENT_PHONE: remote['student_phone'],
          COL_STUDENT_GUARDIAN_WHATSAPP: remote['guardian_whatsapp'],
          COL_STUDENT_BIRTH_DATE: remote['birth_date'],
          COL_STUDENT_ATTENDANCE_START: remote['attendance_start'],
          COL_STUDENT_GROUP_SINCE: remote['group_since'],
          COL_STUDENT_EXEMPT_PERCENT: remote['exempt_percent'],
          COL_STUDENT_EXEMPT_REASON: remote['exempt_reason'],
          // العمود المحلي INTEGER (0/1) بينما Supabase بيرجّعه boolean —
          // لازم تحويل صريح، مش تمرير القيمة زي ما هي، وإلا sqflite هيرفضها.
          COL_STUDENT_IS_ARCHIVED:
              (remote['is_archived'] as bool? ?? false) ? 1 : 0,
          COL_STUDENT_ARCHIVED_AT: remote['archived_at'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_ATTENDANCE:
        final studentRemoteId = remote['student_remote_id'] as String?;
        final localStudentId = studentRemoteId != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, studentRemoteId,
                executor: executor)
            : null;
        if (studentRemoteId != null && localStudentId == null) return null;
        return {
          COL_ATTENDANCE_STUDENT_ID: localStudentId,
          COL_ATTENDANCE_DATE: remote['date'],
          COL_ATTENDANCE_STATUS: remote['status'],
          COL_ATTENDANCE_NOTES: remote['notes'],
          COL_ATTENDANCE_INTERACTION: remote['interaction'],
          COL_ATTENDANCE_RECITATION: normalizeRecitationStored(
              remote['recitation'] as int?,
              max: (remote['recitation_max'] as int?) ?? kRecitationDefaultMax),
          COL_ATTENDANCE_RECITATION_MAX: remote['recitation_max'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_PAYMENTS:
        final studentRemoteId = remote['student_remote_id'] as String?;
        final localStudentId = studentRemoteId != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, studentRemoteId,
                executor: executor)
            : null;
        if (studentRemoteId != null && localStudentId == null) return null;
        return {
          COL_PAYMENT_STUDENT_ID: localStudentId,
          COL_PAYMENT_DATE: remote['date'],
          COL_PAYMENT_AMOUNT: remote['amount'],
          COL_PAYMENT_NOTE: remote['note'],
          COL_PAYMENT_KIND: remote['kind'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_HOMEWORK:
        final studentRemoteId = remote['student_remote_id'] as String?;
        final localStudentId = studentRemoteId != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, studentRemoteId,
                executor: executor)
            : null;
        if (studentRemoteId != null && localStudentId == null) return null;
        return {
          COL_HOMEWORK_STUDENT_ID: localStudentId,
          COL_HOMEWORK_DATE: remote['date'],
          COL_HOMEWORK_STATUS: remote['status'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_STUDENT_ARCHIVE_EVENTS: // spec 047
        final saeStudentRemote = remote['student_remote_id'] as String?;
        final saeLocalStudent = saeStudentRemote != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, saeStudentRemote,
                executor: executor)
            : null;
        if (saeStudentRemote == null || saeLocalStudent == null) return null;
        return {
          COL_SAE_STUDENT_ID: saeLocalStudent,
          COL_SAE_TYPE: remote['type'],
          COL_SAE_EVENT_AT: remote['event_at'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_SESSION_OVERRIDES: // spec 032
        final groupRemoteId = remote['group_remote_id'] as String?;
        final localGroupId = groupRemoteId != null
            ? await _localIdForRemote(TABLE_GROUPS, COL_GROUP_ID, groupRemoteId,
                executor: executor)
            : null;
        if (groupRemoteId != null && localGroupId == null) return null;
        return {
          COL_SO_GROUP_ID: localGroupId,
          COL_SO_DATE: remote['date'],
          COL_SO_TYPE: remote['type'],
          COL_SO_COMPENSATES_DATE: remote['compensates_date'],
          COL_SO_NOTE: remote['note'],
          COL_SO_SESSION_TIME: remote['session_time'],
          // created_at مش عمود على الخادم — نستخدم updated_at كتقريب بدل null
          // (عشان مايتصفّرش عند التوفيق LWW).
          COL_SO_CREATED_AT: updatedAt,
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_BOOKLETS: // spec 041
        return {
          COL_BK_NAME: remote['name'],
          COL_BK_PRICE: remote['price'],
          COL_BK_CREATED_AT: updatedAt,
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_BOOKLET_GROUPS: // spec 041
        final bkRemote = remote['booklet_remote_id'] as String?;
        final grpRemote = remote['group_remote_id'] as String?;
        final localBk = bkRemote != null
            ? await _localIdForRemote(TABLE_BOOKLETS, COL_BK_ID, bkRemote,
                executor: executor)
            : null;
        final localGrp = grpRemote != null
            ? await _localIdForRemote(TABLE_GROUPS, COL_GROUP_ID, grpRemote,
                executor: executor)
            : null;
        if ((bkRemote != null && localBk == null) ||
            (grpRemote != null && localGrp == null)) {
          return null;
        }
        return {
          COL_BG_BOOKLET_ID: localBk,
          COL_BG_GROUP_ID: localGrp,
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_BOOKLET_RECORDS: // spec 041
      case TABLE_BOOKLET_PAYMENTS:
        final bkRemote = remote['booklet_remote_id'] as String?;
        final stRemote = remote['student_remote_id'] as String?;
        final localBk = bkRemote != null
            ? await _localIdForRemote(TABLE_BOOKLETS, COL_BK_ID, bkRemote,
                executor: executor)
            : null;
        final localSt = stRemote != null
            ? await _localIdForRemote(TABLE_STUDENTS, COL_STUDENT_ID, stRemote,
                executor: executor)
            : null;
        if ((bkRemote != null && localBk == null) ||
            (stRemote != null && localSt == null)) {
          return null;
        }
        if (table == TABLE_BOOKLET_RECORDS) {
          return {
            COL_BR_BOOKLET_ID: localBk,
            COL_BR_STUDENT_ID: localSt,
            COL_BR_DELIVERED: (remote['delivered'] as bool? ?? false) ? 1 : 0,
            COL_BR_DELIVERED_AT: remote['delivered_at'],
            COL_BR_EXCLUDED: (remote['excluded'] as bool? ?? false) ? 1 : 0,
            COL_SYNC_UPDATED_AT: updatedAt,
            COL_SYNC_REMOTE_ID: remote['id'],
          };
        }
        return {
          COL_BP_BOOKLET_ID: localBk,
          COL_BP_STUDENT_ID: localSt,
          COL_BP_AMOUNT: remote['amount'],
          COL_BP_DATE: remote['date'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_EXAMS:
        return {
          COL_EXAM_NAME: remote['name'],
          COL_EXAM_DATE: remote['exam_date'],
          COL_EXAM_REPORT_MONTH: remote['report_month'],
          COL_EXAM_MAX_GRADE: remote['max_grade'],
          COL_EXAM_PASSING_GRADE: remote['passing_grade'],
          // spec 024 — حقول الامتحان الإلكتروني
          COL_EXAM_IS_ONLINE: (remote['is_online'] as bool? ?? false) ? 1 : 0,
          COL_EXAM_ONLINE_STATUS: remote['online_status'],
          COL_EXAM_OPENS_AT: remote['opens_at'],
          COL_EXAM_CLOSES_AT: remote['closes_at'],
          COL_EXAM_DURATION_MIN: remote['duration_minutes'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_EXAM_QUESTIONS:
        final examRemoteId = remote['exam_remote_id'] as String?;
        final localExamId = examRemoteId != null
            ? await _localIdForRemote(TABLE_EXAMS, COL_EXAM_ID, examRemoteId,
                executor: executor)
            : null;
        if (examRemoteId != null && localExamId == null) return null;
        return {
          COL_EQ_EXAM_ID: localExamId,
          COL_EQ_POSITION: remote['position'],
          COL_EQ_TYPE: remote['type'],
          COL_EQ_TEXT: remote['text'],
          COL_EQ_OPTIONS: remote['options'],
          COL_EQ_CORRECT_INDEX: remote['correct_index'],
          COL_EQ_POINTS: remote['points'],
          COL_EQ_IMAGE_URL: remote['image_url'],
          COL_EQ_EXPLANATION: remote['explanation'],
          COL_EQ_EXPLANATION_IMAGE_URL: remote['explanation_image_url'],
          COL_EQ_OPTION_IMAGE_URLS: remote['option_image_urls'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_BANK_QUESTIONS: // spec 025
        return {
          COL_BQ_TYPE: remote['type'],
          COL_BQ_TEXT: remote['text'],
          COL_BQ_OPTIONS: remote['options'],
          COL_BQ_CORRECT_INDEX: remote['correct_index'],
          COL_BQ_POINTS: remote['points'],
          COL_BQ_IMAGE_URL: remote['image_url'],
          COL_BQ_EXPLANATION: remote['explanation'],
          COL_BQ_EXPLANATION_IMAGE_URL: remote['explanation_image_url'],
          COL_BQ_OPTION_IMAGE_URLS: remote['option_image_urls'],
          COL_BQ_SUBJECT: remote['subject'] ?? '',
          COL_BQ_TAGS: remote['tags'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_EXAM_SUBMISSIONS:
        final examRemoteId = remote['exam_remote_id'] as String?;
        final localExamId = examRemoteId != null
            ? await _localIdForRemote(TABLE_EXAMS, COL_EXAM_ID, examRemoteId,
                executor: executor)
            : null;
        if (examRemoteId != null && localExamId == null) return null;
        final studentRemoteId = remote['student_remote_id'] as String?;
        final localStudentId = studentRemoteId != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, studentRemoteId,
                executor: executor)
            : null;
        if (studentRemoteId != null && localStudentId == null) return null;
        return {
          COL_ES_EXAM_ID: localExamId,
          COL_ES_STUDENT_ID: localStudentId,
          COL_ES_STARTED_AT: remote['started_at'],
          COL_ES_SUBMITTED_AT: remote['submitted_at'],
          COL_ES_ANSWERS_JSON: remote['answers_json'],
          COL_ES_AUTO_SCORE: remote['auto_score'],
          COL_ES_FINAL_GRADE: remote['final_grade'],
          COL_ES_STATUS: remote['status'],
          COL_ES_AUTO_SUBMITTED:
              (remote['auto_submitted'] as bool? ?? false) ? 1 : 0,
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
          // pulled_at غير متضمّن — يفضل NULL على الجهاز المستقبِل.
        };
      case TABLE_EXAM_GROUPS:
        final examRemoteId = remote['exam_remote_id'] as String?;
        final localExamId = examRemoteId != null
            ? await _localIdForRemote(TABLE_EXAMS, COL_EXAM_ID, examRemoteId,
                executor: executor)
            : null;
        if (examRemoteId != null && localExamId == null) return null;
        final groupRemoteId = remote['group_remote_id'] as String?;
        final localGroupId = groupRemoteId != null
            ? await _localIdForRemote(TABLE_GROUPS, COL_GROUP_ID, groupRemoteId,
                executor: executor)
            : null;
        if (groupRemoteId != null && localGroupId == null) return null;
        return {
          COL_EG_EXAM_ID: localExamId,
          COL_EG_GROUP_ID: localGroupId,
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_EXAM_GRADES:
        final examRemoteId = remote['exam_remote_id'] as String?;
        final localExamId = examRemoteId != null
            ? await _localIdForRemote(TABLE_EXAMS, COL_EXAM_ID, examRemoteId,
                executor: executor)
            : null;
        if (examRemoteId != null && localExamId == null) return null;
        final studentRemoteId = remote['student_remote_id'] as String?;
        final localStudentId = studentRemoteId != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, studentRemoteId,
                executor: executor)
            : null;
        if (studentRemoteId != null && localStudentId == null) return null;
        return {
          COL_GRADE_EXAM_ID: localExamId,
          COL_GRADE_STUDENT_ID: localStudentId,
          COL_GRADE_VALUE: remote['grade'],
          COL_GRADE_NOTES: remote['notes'],
          COL_GRADE_IS_ABSENT: (remote['is_absent'] as bool? ?? false) ? 1 : 0,
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
      case TABLE_STUDENT_FOLLOW_UPS:
        final studentRemoteId = remote['student_remote_id'] as String?;
        final localStudentId = studentRemoteId != null
            ? await _localIdForRemote(
                TABLE_STUDENTS, COL_STUDENT_ID, studentRemoteId,
                executor: executor)
            : null;
        if (studentRemoteId != null && localStudentId == null) return null;
        return {
          COL_SFU_STUDENT_ID: localStudentId,
          COL_SFU_REASON_TYPES: remote['reason_types'],
          COL_SFU_ACKNOWLEDGED_AT: remote['acknowledged_at'],
          COL_SFU_NOTE: remote['note'],
          COL_SYNC_UPDATED_AT: updatedAt,
          COL_SYNC_REMOTE_ID: remote['id'],
        };
    }
    return null;
  }
}
