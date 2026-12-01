// lib/views/groups/group_form/group_form_sheet.dart
// شيت إضافة/تعديل المجموعة الموحَّد — النسخة الأكمل (اختيار أيقونة/لون/
// نوع تسعير + تحقق تكرار الاسم/الكود + رسائل خطأ inline)، مُستخرَجة من
// _GroupFormSheet في groups_page.dart لتُستخدَم من groups_page.dart
// وgroup_details_page.dart معًا بدل نسختين منفصلتين (spec 039،
// راجع research.md #2).
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:active_class/controllers/attendance_controller.dart';
import 'package:active_class/controllers/payment_controller.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/models/payment_model.dart';
import 'package:active_class/utils/group_pricing_preview.dart';
import 'package:active_class/tour/tour.dart';
import 'package:active_class/utils/whatsapp_targets.dart';
import 'package:active_class/config/theme.dart';
import 'package:active_class/controllers/group_controller.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/services/team_mode_service.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/utils/billing_day.dart';
import 'package:active_class/utils/pricing_helper.dart';
import 'package:active_class/widgets/chalk_dialog.dart';
import 'package:active_class/widgets/custom_widgets.dart';
import 'package:active_class/views/groups/group_form/group_schedule_conflict.dart';
import 'package:active_class/views/groups/group_form/group_schedule_editor.dart';
import 'package:active_class/views/groups/group_widgets.dart';
import 'package:active_class/widgets/student_form/form_sections.dart';

class GroupFormSheet extends StatefulWidget {
  final Group? group;
  final List<Group> existingGroups;
  final Future<bool> Function(Group) onSave;
  final void Function(String groupName, double newPrice)? onSaved;

  /// سنتر مبدئي للمجموعة الجديدة (لما تتضاف من جوّه قسم سنتر).
  final String? initialCenter;

  const GroupFormSheet({
    super.key,
    required this.group,
    required this.existingGroups,
    required this.onSave,
    this.onSaved,
    this.initialCenter,
  });

  @override
  State<GroupFormSheet> createState() => GroupFormSheetState();
}

class GroupFormSheetState extends State<GroupFormSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _scheduleCtrl;
  late final TextEditingController _waLinkCtrl;
  // السنتر المختار (null = بدون سنتر) + سناتر اتضافت من الفورم ده لسه ما اتحفظتش.
  String? _center;
  final List<String> _newCenters = [];
  // spec 059 — يوم نزول المديونية الخاص بالمجموعة (null = زي الإعدادات العامة).
  int? _billingDay;
  // spec 060 — باقة الحصص: عدد حصص الباقة وتاريخ بدايتها (للمدرس بس).
  late final TextEditingController _pkgSessionsCtrl;
  DateTime? _pkgStart;
  String? _pkgError;

  late String _selectedIcon;
  late int _selectedColor;
  late String _pricingType;
  bool _saving = false;

  // Inline validation errors
  String? _nameError;
  String? _codeError;
  String? _priceError;
  String? _scheduleError;
  String? _waLinkError;

  static const _iconOptions = <String, IconData>{
    'group': Icons.groups_rounded,
    'class': Icons.class_rounded,
    'book': Icons.menu_book_rounded,
    'math': Icons.calculate_rounded,
    'science': Icons.science_rounded,
    'language': Icons.language_rounded,
    'code': Icons.code_rounded,
    'star': Icons.star_rounded,
    'music': Icons.music_note_rounded,
    'art': Icons.brush_rounded,
    'sport': Icons.sports_soccer_rounded,
    'english': Icons.translate_rounded,
  };

  static const _colorOptions = <int>[
    0xFFE53935, // أحمر
    0xFF1E88E5, // أزرق
    0xFF43A047, // أخضر
    0xFFFB8C00, // برتقالي
    0xFF8E24AA, // بنفسجي
    0xFF00ACC1, // سماوي
    0xFFEC407A, // وردي
    0xFFFFB300, // ذهبي
    0xFF6D4C41, // بني
    0xFF546E7A, // رمادي
    0xFF00897B, // تيل
    0xFF3949AB, // نيلي
  ];

  @override
  void initState() {
    super.initState();
    final g = widget.group;
    _nameCtrl = TextEditingController(text: g?.name ?? '');
    _codeCtrl = TextEditingController(text: g?.code ?? '');
    _priceCtrl = TextEditingController(text: g?.price?.toString() ?? '');
    _scheduleCtrl = TextEditingController(text: g?.schedule ?? '');
    _waLinkCtrl = TextEditingController(text: g?.whatsappLink ?? '');
    _center = GroupController.normalizeCenter(g?.center ?? widget.initialCenter);
    _pricingType = g?.pricingType ?? GroupPricingType.monthly;
    _billingDay = g?.billingDay;
    _pkgSessionsCtrl = TextEditingController(
        text: '${g?.packageSessions ?? kDefaultPackageSessions}');
    _pkgStart = g?.packageStartDate;
    _pkgSessionsCtrl.addListener(() {
      if (mounted) setState(() {});
    });

    // اختيار أيقونة ولون افتراضيين
    if (g?.icon != null && _iconOptions.containsKey(g!.icon)) {
      _selectedIcon = g.icon!;
    } else {
      final usedIcons =
          widget.existingGroups.map((x) => x.icon).whereType<String>().toSet();
      _selectedIcon = _iconOptions.keys.firstWhere(
        (k) => !usedIcons.contains(k),
        orElse: () => 'group',
      );
    }

    if (g?.color != null) {
      _selectedColor = g!.color!;
    } else {
      final usedColors =
          widget.existingGroups.map((x) => x.color).whereType<int>().toSet();
      _selectedColor = _colorOptions.firstWhere(
        (c) => !usedColors.contains(c),
        orElse: () => _colorOptions.first,
      );
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _priceCtrl.dispose();
    _scheduleCtrl.dispose();
    _waLinkCtrl.dispose();
    _pkgSessionsCtrl.dispose();
    super.dispose();
  }

  /// السناتر المتاحة للاختيار: الموجودة في المجموعات + اللي اتضافت هنا + المختار حاليًا.
  List<String> get _centerOptions {
    final set = <String>{
      ...GroupController.centersOf(widget.existingGroups),
      ..._newCenters,
      if (_center != null) _center!,
    };
    return set.toList()..sort();
  }

  /// اختيار السنتر من القايمة (من غير كتابة حرة): «بدون سنتر» + كل سنتر
  /// موجود + «سنتر جديد» لإضافة اسم جديد.
  Widget _buildCenterPicker() {
    final t = context.tokens;
    Widget choice(String label, bool selected, VoidCallback onTap) => Semantics(
          button: true,
          selected: selected,
          label: label,
          child: Material(
            color: selected ? t.board : t.surface,
            shape: StadiumBorder(
                side: BorderSide(color: selected ? t.board : t.line)),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Text(label,
                    style: AppType.label.copyWith(
                        color: selected ? t.boardInk : t.ink,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600)),
              ),
            ),
          ),
        );

    return Wrap(spacing: 8, runSpacing: 8, children: [
      choice('بدون سنتر', _center == null, () => setState(() => _center = null)),
      for (final c in _centerOptions)
        choice(c, _center == c, () => setState(() => _center = c)),
      ActionChip(
        avatar: const Icon(Icons.add_rounded, size: 18),
        label: const Text('سنتر جديد'),
        onPressed: _addNewCenter,
      ),
    ]);
  }

  // ── باقة الحصص (spec 060) ─────────────────────────────────────────────
  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// تغيير نوع التسعير. باقة الحصص للمدرس بس (تغييرها بيعيد حساب مديونية الطلاب).
  void _setPricing(String type) {
    final assistant = TeamModeService().isAssistant;
    final touchesPackage =
        type == GroupPricingType.package || widget.group?.isPackage == true;
    if (assistant && touchesPackage && type != _pricingType) {
      ToastHelper.info('ضبط باقة الحصص بيتم من المدرس بس.');
      return;
    }
    setState(() {
      _pricingType = type;
      if (type == GroupPricingType.package) _pkgStart ??= _today();
    });
  }

  Future<void> _pickPackageStart() async {
    final now = _today();
    final picked = await showDatePicker(
      context: context,
      initialDate: _pkgStart ?? now,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 90)),
      helpText: 'تاريخ بداية الباقة',
    );
    if (picked != null && mounted) {
      setState(() => _pkgStart = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Widget _buildPackageSection() {
    final t = context.tokens;
    final assistant = TeamModeService().isAssistant;
    final g = widget.group;
    final sessions = int.tryParse(_pkgSessionsCtrl.text.trim());
    final converting = g != null && !g.isPackage;
    final start = _pkgStart;
    final midMonth = start != null && start.day != 1;
    final progress = (g != null && g.isPackage && g.id != null)
        ? PricingHelper.packageProgress(g)
        : null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'المديونية بتنزل بعد كل ${sessions ?? kDefaultPackageSessions} حصة للمجموعة (بغض النظر عن حضور الطالب)، '
            'ومالهاش علاقة بيوم نزول المديونية.',
            style: AppType.caption.copyWith(color: t.inkSoft),
          ),
          const SizedBox(height: 10),
          Opacity(
            opacity: assistant ? 0.5 : 1,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: CustomTextField(
                    dense: true,
                    controller: _pkgSessionsCtrl,
                    label: 'عدد حصص الباقة *',
                    hint: '8',
                    keyboardType: TextInputType.number,
                    enabled: !assistant,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'تاريخ بداية الباقة',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: assistant
                          ? () => ToastHelper.info('ضبط باقة الحصص بيتم من المدرس بس.')
                          : _pickPackageStart,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'تاريخ بداية الباقة *',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        child: Text(
                          start == null ? 'اختار تاريخ' : FormatHelper.formatDate(start),
                          style: AppType.body,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_pkgError != null) ErrorText(_pkgError!),
          const SizedBox(height: 8),
          if (progress != null)
            Text(
              'الباقة الجارية: ${progress.inCurrent} من ${progress.size} حصة · باقات اتقفلت: ${progress.completed}',
              style: AppType.caption.copyWith(color: t.ink, fontWeight: FontWeight.w700),
            ),
          if (converting)
            Text(
              'الشهور قبل شهر تاريخ البداية بتتحسب بالنظام الشهري زي ما هي، والعدّ بالحصص بيبدأ من التاريخ ده.',
              style: AppType.caption.copyWith(color: t.inkSoft),
            ),
          if (midMonth)
            Text(
              'تنبيه: تاريخ البداية في نص الشهر. الحصص اللي قبله في نفس الشهر ما بتتحسبش في الباقات ولا في الحساب الشهري، فيفضّل أول يوم في الشهر أو أول حصة في دورة جديدة.',
              style: AppType.caption.copyWith(color: t.caution),
            ),
        ],
      ),
    );
  }

  // ── يوم نزول المديونية للمجموعة (spec 059) ─────────────────────────
  Widget _choiceChip(String label, bool selected, VoidCallback? onTap) {
    final t = context.tokens;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: label,
      child: Material(
        color: selected ? t.board : t.surface,
        shape: StadiumBorder(
            side: BorderSide(color: selected ? t.board : t.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(label,
                style: AppType.label.copyWith(
                    color: selected ? t.boardInk : t.ink,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
          ),
        ),
      ),
    );
  }

  /// منتقي اليوم (1..28) — بيفتح لوحة أرقام بدل ما يستنى المدرس يدوّر على قايمة.
  Future<void> _pickBillingDay() async {
    final t = context.tokens;
    final current = _billingDay;
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => PickerSheet(
        title: 'اختر يوم نزول المديونية',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var d = kBillingDayMin; d <= kBillingDayMax; d++)
              Semantics(
                button: true,
                selected: current == d,
                label: 'يوم $d',
                child: Material(
                  color: current == d ? t.board : t.surface,
                  shape: CircleBorder(
                      side: BorderSide(
                          color: current == d ? t.board : t.line)),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(ctx).pop(d),
                    child: SizedBox(
                      width: 46,
                      height: 46,
                      child: Center(
                        child: Text('$d',
                            style: AppType.label.copyWith(
                                color: current == d ? t.boardInk : t.ink)),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _billingDay = picked);
  }

  /// الخانة مقفولة (تحصيل مؤخّر أو حساب مساعد): نشرح السبب بدل ما الضغطة متعملش حاجة.
  void _explainBillingDayLocked() {
    ToastHelper.info(
      'يوم نزول المديونية بيضبطه المدرس بس.',
    );
  }

  Widget _buildBillingDayPicker() {
    final t = context.tokens;
    final arrears = PricingHelper.billingArrears;
    // المساعد بيشوف بس (زي السنتر: المدرس هو اللي بيضبط).
    final locked = TeamModeService().isAssistant;
    final globalDay = clampBillingDay(PricingHelper.billingDay);
    final custom = _billingDay != null;
    final day = _billingDay ?? globalDay;

    final now = DateTime.now();
    // المقدّم: الشهر الجاري بينزل يوم N. المؤخّر: الشهر السابق بينزل يوم N.
    final landed = monthHasLanded(
      month: arrears
          ? DateTime(now.year, now.month - 1, 1)
          : DateTime(now.year, now.month, 1),
      now: now,
      arrears: arrears,
      billingDay: day,
    );
    final which = arrears ? 'الشهر الماضي' : 'الشهر الجاري';
    final effect = day == 1
        ? 'مديونية $which بتنزل من أول الشهر.'
        : landed
            ? 'مديونية $which ظهرت بالفعل (من يوم $day).'
            : 'مديونية $which هتظهر من يوم $day.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Opacity(
          // الخانة مقفولة: نبيّن ده بصريًا بدل ما تبان شغالة وما تردش.
          opacity: locked ? 0.45 : 1,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
          _choiceChip(
            'زي الإعدادات العامة (اليوم $globalDay)',
            !custom,
            locked
                ? _explainBillingDayLocked
                : () => setState(() => _billingDay = null),
          ),
          _choiceChip(
            custom ? 'يوم محدد: $day' : 'يوم محدد',
            custom,
            locked
                ? _explainBillingDayLocked
                : () {
                    // أول ضغطة بتفتح لوحة الأيام على طول؛ والضغط تاني بيغيّر اليوم.
                    _billingDay ??= globalDay > 1 ? globalDay : 10;
                    _pickBillingDay();
                  },
          ),
        ])),
        const SizedBox(height: 6),
        Text(
          effect,
          style: AppType.caption.copyWith(color: t.inkSoft),
        ),
        if (arrears)
          Text(
            'التحصيل المؤخّر شغّال: الاشتراك بينزل يوم $day من الشهر اللي بعده.',
            style: AppType.caption.copyWith(color: t.inkSoft),
          ),
      ],
    );
  }

  Future<void> _addNewCenter() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سنتر جديد'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'اسم السنتر'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: const Text('إضافة')),
        ],
      ),
    );
    ctrl.dispose();
    final n = GroupController.normalizeCenter(name);
    if (n == null || !mounted) return;
    setState(() {
      // لو الاسم موجود بنفس الشكل نختاره بدل ما نكرّره.
      final existing = _centerOptions.firstWhere((c) => c == n, orElse: () => '');
      if (existing.isEmpty) _newCenters.add(n);
      _center = n;
    });
  }

  /// أثر التغيير على مديونية طلاب المجموعة؛ null لو البيانات مش متاحة (مثلًا في اختبار).
  GroupPricingPreview? _previewImpact(Group before, Group after) {
    try {
      if (before.id == null) return null;
      final students = Get.find<StudentController>().students;
      final members = students.where((s) => s.groupId == before.id).toList();
      final byStudent = <int, List<Payment>>{};
      for (final p in Get.find<PaymentController>().payments) {
        byStudent.putIfAbsent(p.studentId, () => []).add(p);
      }
      final grace = Get.isRegistered<SettingsController>()
          ? Get.find<SettingsController>().paymentGraceDays.value
          : 0;
      return previewGroupPricingChange(
        before: before,
        after: after,
        students: members,
        paymentsByStudent: byStudent,
        attendance: Get.find<AttendanceController>().attendance.toList(),
        allStudents: students.toList(),
        graceDays: grace,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    final priceText = _priceCtrl.text.trim();
    final slots =
        _scheduleCtrl.text.split(',').where((e) => e.trim().isNotEmpty).length;

    // تحقق مبدئي من التكرار قبل ما نلجأ لقاعدة البيانات — بيدّي رسالة
    // أوضح فوراً بدل ما ننتظر خطأ UNIQUE constraint من الـDB.
    final nameTaken = widget.existingGroups.any((g) =>
        g.id != widget.group?.id &&
        g.name.trim().toLowerCase() == name.toLowerCase());
    final codeTaken = code.isNotEmpty &&
        widget.existingGroups.any((g) =>
            g.id != widget.group?.id &&
            (g.code?.trim().toLowerCase() ?? '') == code.toLowerCase());

    // تعارض مع ميعاد مجموعة أخرى (نفس اليوم ونطاق وقت متداخل)
    final otherGroups =
        widget.existingGroups.where((g) => g.id != widget.group?.id).toList();
    final conflictingGroup =
        slots >= 1 && !hasScheduleOverlap(_scheduleCtrl.text)
            ? findConflictingGroup(_scheduleCtrl.text, otherGroups)
            : null;

    // Inline validation
    setState(() {
      _nameError = name.isEmpty
          ? 'مطلوب'
          : nameTaken
              ? 'الاسم ده مستخدم بالفعل'
              : null;
      _codeError = code.isEmpty
          ? 'مطلوب'
          : codeTaken
              ? 'الكود ده مستخدم بالفعل'
              : null;
      _priceError = priceText.isEmpty
          ? 'مطلوب'
          : double.tryParse(priceText) == null
              ? 'رقم غير صالح'
              : null;
      _scheduleError = slots < 1
          ? 'أضف موعد واحد على الأقل'
          : hasScheduleOverlap(_scheduleCtrl.text)
              ? 'فيه موعدين متداخلين في نفس اليوم'
              : conflictingGroup != null
                  ? 'الميعاد ده متعارض مع ميعاد مجموعة "${conflictingGroup.name}"'
                  : null;
    });

    // رابط جروب واتساب (اختياري): لو مكتوب لازم يكون رابط واتساب صحيح.
    final rawLink = _waLinkCtrl.text.trim();
    final waLink = normalizeWhatsappGroupLink(rawLink);
    _waLinkError = rawLink.isNotEmpty && waLink == null
        ? 'الرابط مش صحيح — لازم يبدأ بـ chat.whatsapp.com'
        : null;
    // باقة الحصص: عدد 1..60 وتاريخ بداية.
    if (_pricingType == GroupPricingType.package &&
        !TeamModeService().isAssistant) {
      final n = int.tryParse(_pkgSessionsCtrl.text.trim());
      _pkgError = (n == null || n < 1 || n > 60)
          ? 'عدد حصص الباقة من 1 لـ60'
          : _pkgStart == null
              ? 'اختار تاريخ بداية الباقة'
              : null;
    } else {
      _pkgError = null;
    }
    setState(() {});
    if (_nameError != null ||
        _codeError != null ||
        _priceError != null ||
        _scheduleError != null ||
        _waLinkError != null ||
        _pkgError != null) return;

    // تحويل مجموعة موجودة لباقة حصص بيغيّر طريقة حساب مديونية طلابها: نأكّد قبل الحفظ.
    final g0 = widget.group;
    if (g0 != null &&
        !g0.isPackage &&
        _pricingType == GroupPricingType.package &&
        !TeamModeService().isAssistant) {
      final ok = await showChalkConfirm(
        context,
        icon: Icons.inventory_2_rounded,
        tone: ChalkTone.caution,
        title: 'تحويل المجموعة لباقة حصص؟',
        message:
            'المديونية من ${FormatHelper.formatDate(_pkgStart)} هتتحسب بالباقات (كل ${_pkgSessionsCtrl.text.trim()} حصة للمجموعة).\n\n'
            '• الشهور قبل شهر التاريخ ده بتفضل بالنظام الشهري ومديونية الطلاب القديمة ما بتتغيّرش.\n'
            '• تغيير العدد أو التاريخ بعدين بيعيد حساب المديونية للكل.',
        confirmLabel: 'حوّل',
        confirmIcon: Icons.check_rounded,
      );
      if (!ok || !mounted) return;
    }

    final price = double.parse(priceText);
    final newGroup = Group(
      id: widget.group?.id,
      name: name,
      code: code,
      price: price,
      color: _selectedColor,
      icon: _selectedIcon,
      schedule:
          _scheduleCtrl.text.trim().isEmpty ? null : _scheduleCtrl.text.trim(),
      createdAt: widget.group?.createdAt,
      pricingType: _pricingType,
      whatsappLink: waLink,
      center: _center,
      billingDay: _pricingType == GroupPricingType.monthly &&
              !TeamModeService().isAssistant
          ? _billingDay
          : widget.group?.billingDay,
      // spec 060 — إعدادات الباقة للمدرس بس؛ المساعد بيفضل على اللي المدرس ضبطه.
      packageSessions: TeamModeService().isAssistant
          ? widget.group?.packageSessions
          : _pricingType == GroupPricingType.package
              ? int.tryParse(_pkgSessionsCtrl.text.trim())
              : null,
      packageStartDate: TeamModeService().isAssistant
          ? widget.group?.packageStartDate
          : _pricingType == GroupPricingType.package
              ? _pkgStart
              : null,
    );

    // تغيير نظام التسعير أو إعدادات الباقة لمجموعة موجودة: معاينة أثره على
    // مديونية الطلاب قبل الحفظ. الخروج من الباقة بيمسح إعداداتها فبنأكّد صراحةً.
    if (g0 != null && !TeamModeService().isAssistant) {
      final leavingPackage = g0.isPackage && !newGroup.isPackage;
      final pkgChanged = newGroup.isPackage &&
          g0.isPackage &&
          (g0.packageSessions != newGroup.packageSessions ||
              g0.packageStartDate != newGroup.packageStartDate);
      final typeChanged = g0.pricingType != newGroup.pricingType;
      if (leavingPackage ||
          pkgChanged ||
          (typeChanged && !newGroup.isPackage)) {
        final preview = _previewImpact(g0, newGroup);
        final text = preview?.summary(FormatHelper.formatCurrency) ??
            'مش قادر أحسب الأثر دلوقتي.';
        final ok = await showChalkConfirm(
          context,
          icon: Icons.swap_horiz_rounded,
          tone: ChalkTone.caution,
          title: leavingPackage
              ? 'إلغاء نظام باقة الحصص؟'
              : pkgChanged
                  ? 'تعديل إعدادات الباقة؟'
                  : 'تغيير نظام التسعير؟',
          message: '${leavingPackage ? 'إعدادات الباقة (عدد الحصص وتاريخ البداية) هتتمسح، ومديونية الطلاب هتتحسب من جديد بالنظام ${newGroup.pricingType == GroupPricingType.monthly ? 'الشهري' : 'الجديد'}.\n\n' : 'مديونية الطلاب هتتحسب من جديد بالإعدادات دي.\n\n'}$text',
          confirmLabel: 'احفظ',
          confirmIcon: Icons.check_rounded,
        );
        if (!ok || !mounted) return;
      }
    }

    setState(() => _saving = true);
    try {
      final success = await widget.onSave(newGroup);
      if (!mounted) return;
      if (success) {
        widget.onSaved?.call(name, price);
        Navigator.of(context).pop();
      }
      // لو فشل: الـcontroller أظهر رسالة الخطأ بالفعل، خلّي الشيت مفتوح
    } catch (e) {
      if (mounted) ToastHelper.error('حدث خطأ: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── منتقي اللون (منبثق) ─────────────────────────────────────
  Future<void> _pickColor() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => PickerSheet(
        title: 'اختر لون المجموعة',
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: _colorOptions.map((c) {
            final selected = _selectedColor == c;
            return GestureDetector(
              onTap: () => Navigator.of(context).pop(c),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: selected
                      ? Border.all(color: Colors.white, width: 2.5)
                      : null,
                  boxShadow: selected
                      ? [
                          BoxShadow(
                              color: Color(c).withValues(alpha: 0.5),
                              blurRadius: 8,
                              spreadRadius: 1)
                        ]
                      : null,
                ),
                child: selected
                    ? const Icon(Icons.check_rounded,
                        color: Colors.white, size: 20)
                    : null,
              ),
            );
          }).toList(),
        ),
      ),
    );
    if (picked != null) setState(() => _selectedColor = picked);
  }

  // ── منتقي الأيقونة (منبثق) ──────────────────────────────────
  Future<void> _pickIcon() async {
    final primary = Color(_selectedColor);
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => PickerSheet(
        title: 'اختر أيقونة المجموعة',
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: _iconOptions.entries.map((e) {
            final selected = _selectedIcon == e.key;
            return GestureDetector(
              onTap: () => Navigator.of(context).pop(e.key),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: selected
                      ? primary.withValues(alpha: 0.15)
                      : context.tokens.page,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(
                    color: selected ? primary : context.tokens.line,
                    width: selected ? 1.5 : 1,
                  ),
                ),
                child: Icon(e.value,
                    color: selected ? primary : context.tokens.inkSoft,
                    size: 24),
              ),
            );
          }).toList(),
        ),
      ),
    );
    if (picked != null) setState(() => _selectedIcon = picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final primary = Color(_selectedColor);
    final isEdit = widget.group != null;

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppRadius.board),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // الهيدر: شريط سبورة، وأيقونة المجموعة بلونها (معاينة حيّة)
          Container(
            color: t.board,
            padding: const EdgeInsetsDirectional.fromSTEB(
                AppSpace.lg, AppSpace.md, AppSpace.xs, AppSpace.md),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: primary,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
                child: Icon(_iconOptions[_selectedIcon]!,
                    color: Colors.white, size: 24),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(isEdit ? 'تعديل المجموعة' : 'مجموعة جديدة',
                        style: AppType.title.copyWith(color: t.boardInk)),
                    Text(
                      isEdit ? widget.group!.name : 'أدخل بيانات المجموعة',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption.copyWith(color: t.boardInkSoft),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'إغلاق',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: t.boardInk),
              ),
            ]),
          ),

          // Flexible+SingleChildScrollView: الشيت ياخد حجم محتواه، ويتمرّر
          // بس لو المحتوى أطول من المساحة المتاحة.
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FormSectionTitle('الأساسي', icon: Icons.badge_rounded),
                  TourTarget(id: 'group.name', child: CustomTextField(
                    dense: true,
                    controller: _nameCtrl,
                    label: 'اسم المجموعة *',
                  )),
                  if (_nameError != null) ErrorText(_nameError!),
                  const SizedBox(height: 12),

                  // بادئة الكود والسعر في صف
                  TourTarget(id: 'group.codePrice', child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CustomTextField(
                              dense: true,
                              controller: _codeCtrl,
                              label: 'بادئة الكود *',
                              hint: 'مثال: G4A',
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.left,
                            ),
                            if (_codeError != null) ErrorText(_codeError!),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CustomTextField(
                              dense: true,
                              controller: _priceCtrl,
                              label: _pricingType == GroupPricingType.perSession
                                  ? 'سعر الحصة *'
                                  : _pricingType == GroupPricingType.package
                                      ? 'سعر الباقة *'
                                      : 'سعر الاشتراك *',
                              keyboardType: TextInputType.number,
                            ),
                            if (_priceError != null) ErrorText(_priceError!),
                          ],
                        ),
                      ),
                    ],
                  )),
                  const SizedBox(height: 12),

                  // نوع التسعير — شهري أو بالحصة أو باقة حصص
                  const FormLabel('نوع التسعير'),
                  const SizedBox(height: 6),
                  TourTarget(id: 'group.pricing', child: Row(children: [
                    Expanded(
                      child: PricingTypeChip(
                        label: 'شهري',
                        selected: _pricingType == GroupPricingType.monthly,
                        onTap: () => _setPricing(GroupPricingType.monthly),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PricingTypeChip(
                        label: 'بالحصة',
                        selected: _pricingType == GroupPricingType.perSession,
                        onTap: () => _setPricing(GroupPricingType.perSession),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PricingTypeChip(
                        label: 'باقة حصص',
                        selected: _pricingType == GroupPricingType.package,
                        onTap: () => _setPricing(GroupPricingType.package),
                      ),
                    ),
                  ])),
                  if (_pricingType == GroupPricingType.package) ...[
                    const SizedBox(height: 12),
                    _buildPackageSection(),
                  ],
                  const SizedBox(height: 18),

                  // يوم نزول المديونية — للمجموعات الشهرية بس (بالحصة المديونية
                  // بتتحسب من الحصص المحضورة فاليوم مالوش معنى).
                  if (_pricingType == GroupPricingType.monthly) ...[
                    const FormLabel('يوم نزول المديونية'),
                    const SizedBox(height: 6),
                    _buildBillingDayPicker(),
                    const SizedBox(height: 18),
                  ],

                  // السنتر (اختياري) — تنظيم وفلترة بس. للمدرس بس (المساعد ما بيغيّرهوش).
                  if (!TeamModeService().isAssistant) ...[
                    const FormSectionTitle('السنتر (اختياري)',
                        icon: Icons.apartment_rounded),
                    _buildCenterPicker(),
                    const SizedBox(height: 18),
                  ],

                  // رابط جروب واتساب (اختياري)
                  const FormSectionTitle('جروب الواتساب (اختياري)',
                      icon: Icons.chat_rounded),
                  CustomTextField(
                    dense: true,
                    controller: _waLinkCtrl,
                    label: 'رابط جروب واتساب',
                    keyboardType: TextInputType.url,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.left,
                  ),
                  if (_waLinkError != null) ErrorText(_waLinkError!),
                  const SizedBox(height: 18),

                  // مظهر المجموعة — لون وأيقونة (معاينة مدمجة تفتح منتقي)
                  const FormSectionTitle('مظهر المجموعة',
                      icon: Icons.palette_rounded),
                  Row(
                    children: [
                      Expanded(
                        child: AppearancePreviewTile(
                          label: 'اللون',
                          onTap: _pickColor,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: t.line, width: 1),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppearancePreviewTile(
                          label: 'الأيقونة',
                          onTap: _pickIcon,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.15),
                              borderRadius:
                                  BorderRadius.circular(AppRadius.chip),
                            ),
                            child: Icon(_iconOptions[_selectedIcon]!,
                                color: primary, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // المواعيد
                  TourTarget(id: 'group.schedule', child: GroupScheduleEditor(
                    controller: _scheduleCtrl,
                    onChanged: () {
                      if (_scheduleError != null) {
                        setState(() => _scheduleError = null);
                      }
                    },
                  )),
                  if (_scheduleError != null) ErrorText(_scheduleError!),
                ],
              ),
            ),
          ),

          // شريط ثابت: إغلاق + حفظ
          Padding(
            padding: EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.sm, AppSpace.lg,
                MediaQuery.of(context).viewInsets.bottom + AppSpace.lg),
            child: Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.ink,
                    side: BorderSide(color: t.line),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control)),
                  ),
                  child: const Text('إغلاق'),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                flex: 2,
                child: TourTarget(id: 'group.save', child: FilledButton.icon(
                  onPressed: _saving ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: t.chalk,
                    foregroundColor: t.onChalk,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control)),
                  ),
                  icon: _saving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: t.onChalk))
                      : Icon(isEdit ? Icons.save_rounded : Icons.add_rounded),
                  label: Text(isEdit ? 'حفظ التعديلات' : 'إضافة المجموعة',
                      style: AppType.label.copyWith(color: t.onChalk)),
                )),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
