// lib/widgets/edit_student_sheet.dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:active_class/config/theme.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/contact_picker_service.dart';
import 'package:active_class/services/notification_service.dart';
import 'package:active_class/widgets/custom_widgets.dart';
import 'package:active_class/widgets/phone_field.dart';
import 'package:active_class/widgets/write_off_warning.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:active_class/widgets/exempt_widgets.dart';
import 'package:active_class/widgets/code_scanner_page.dart';
import 'package:active_class/widgets/student_form/student_date_button.dart';
import 'package:active_class/widgets/student_form/sibling_picker.dart';
import 'package:active_class/widgets/student_form/form_sections.dart';

/// يفتح bottom sheet لتعديل بيانات طالب.
/// يرجع الطالب المُحدَّث عند الحفظ، أو null لو اتلغى.
/// [groups] لو اتبعتت، بيظهر قائمة تغيير المجموعة (شاشة الطلاب
/// بتبعتها؛ شاشة تفاصيل الطالب ممكن تسيبها من غير تغيير مجموعة).
Future<Student?> showEditStudentSheet(
  BuildContext context, {
  required Student student,
  required Color accentColor,
  StudentController? controller,
  List<Group>? groups,
}) {
  return showDialog<Student>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      final size = MediaQuery.of(ctx).size;
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: size.width * 0.04,
          vertical: size.height * 0.075,
        ),
        child: ConstrainedBox(
          // maxHeight بدل height ثابت — الشيت بقى بيتقاس على حجم محتواه
          // الفعلي بدل ما ياخد 85% من الشاشة دايمًا حتى لو الفورم قصير
          // (نفس تعديل شيتي إضافة المجموعة/الطالب).
          constraints: BoxConstraints(
            minWidth: size.width * 0.92,
            maxWidth: size.width * 0.92,
            maxHeight: size.height * 0.85,
          ),
          child: EditStudentSheet(
            student: student,
            accentColor: accentColor,
            controller: controller,
            groups: groups,
          ),
        ),
      );
    },
  );
}

class EditStudentSheet extends StatefulWidget {
  final Student student;
  final Color accentColor;
  final StudentController? controller;
  final List<Group>? groups;

  const EditStudentSheet({
    super.key,
    required this.student,
    required this.accentColor,
    this.controller,
    this.groups,
  });

  @override
  State<EditStudentSheet> createState() => _EditStudentSheetState();
}

class _EditStudentSheetState extends State<EditStudentSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _whatsappCtrl;
  late final TextEditingController _studentPhoneCtrl;
  late final TextEditingController _exemptCustomCtrl;

  String get _dialCode => Get.isRegistered<SettingsController>()
      ? Get.find<SettingsController>().countryDial.value
      : '20';
  late final TextEditingController _sibTotalCtrl;

  DateTime? _attendanceStart;
  // spec 060 — أول يوم في المجموعة الحالية. عند النقل بيتحدد النهارده تلقائي (ويتعدّل).
  DateTime? _groupSince;
  bool _groupSinceTouched = false;
  // أول شهر بسعر الإخوة (null = كل الشهور). لو المدرس ما لمسهوش وربط إخوة جداد
  // بيتحدد تلقائي بالشهر الحالي، عشان الشهور اللي فاتت تفضل بسعره القديم.
  DateTime? _siblingsFrom;
  bool _sibFromTouched = false;
  DateTime? _birthDate;
  bool _saving = false;
  late String _code;
  late final TextEditingController _codeCtrl;
  bool _codeIsManual = false;

  Group? _selectedGroup;
  // باقي أعضاء مجموعة إخوة الطالب ده (بحد أقصى عضوين، أي مجموعة حتى
  // 3 مع الطالب الحالي). راجع specs/007-three-sibling-support.
  List<Student> _siblings = [];
  // نسخة من _siblings وقت فتح الشيت — بنقارن بيها عند الحفظ عشان نعرف
  // مين اتشال (فك ربط جزئي لعضو واحد بس، من غير ما يأثر على الباقي).
  List<Student> _initialSiblings = [];

  // الإعفاء
  bool _isExempt;
  double _exemptPercent;
  String? _exemptPreset;

  _EditStudentSheetState()
      : _isExempt = false,
        _exemptPercent = 100;

  late final StudentController _sc;

  /// اتغيّرت المجموعة في الشيت ده؟
  bool get _groupChanged =>
      _selectedGroup != null && _selectedGroup!.id != widget.student.groupId;

  /// اللي هيتخزّن: عند النقل لحظة النقل الفعلية (حضور قبلها يفضل للمجموعة القديمة)، ولو
  /// المدرس اختار تاريخ فبداية اليوم ده، وإلا القيمة الحالية زي ما هي.
  DateTime? get _groupSinceToSave {
    if (_groupChanged && !_groupSinceTouched) return DateTime.now();
    final d = _groupSince;
    if (d == null) return null;
    return _groupSinceTouched ? DateTime(d.year, d.month, d.day) : d;
  }

  @override
  void initState() {
    super.initState();
    final s = widget.student;
    _nameCtrl = TextEditingController(text: s.name);
    _priceCtrl = TextEditingController(text: s.price.toStringAsFixed(0));
    _phoneCtrl = TextEditingController(text: s.guardianPhone ?? '');
    _whatsappCtrl = TextEditingController(text: s.guardianWhatsapp ?? '');
    _studentPhoneCtrl = TextEditingController(text: s.studentPhone ?? '');
    _sibTotalCtrl =
        TextEditingController(text: s.siblingsTotal?.toString() ?? '');
    _attendanceStart = s.attendanceStart ?? DateTime.now();
    _groupSince = s.groupSince;
    _siblingsFrom = s.siblingsFrom;
    _birthDate = s.birthDate;
    _code = s.code;
    _codeCtrl = TextEditingController(text: _code);

    if (widget.groups != null) {
      _selectedGroup =
          widget.groups!.where((g) => g.id == s.groupId).firstOrNull;
    }

    // الإعفاء
    _isExempt = s.isExempt;
    _exemptPercent = s.exemptPercent > 0 ? s.exemptPercent : 100;
    _exemptCustomCtrl = TextEditingController();
    // لو السبب من القائمة الجاهزة اختاره، غير كده اعتبره "أخرى"
    const presets = [
      'يتيم',
      'مكفول',
      'إعفاء مؤسسي',
      'ظروف اجتماعية',
      'أخ / أخت لطالب',
      'أخرى',
    ];
    if (s.exemptReason != null && s.exemptReason!.isNotEmpty) {
      if (presets.contains(s.exemptReason)) {
        _exemptPreset = s.exemptReason;
      } else {
        _exemptPreset = 'أخرى';
        _exemptCustomCtrl.text = s.exemptReason!;
      }
    }

    _sc = widget.controller ??
        (Get.isRegistered<StudentController>()
            ? Get.find<StudentController>()
            : Get.put(StudentController()));

    _loadSibling();
  }

  Future<void> _loadSibling() async {
    final groupId = widget.student.siblingGroupId;
    if (groupId != null) {
      final List<Student> members;
      try {
        members = await DatabaseService()
            .getStudentsInSiblingGroup(groupId, excludeId: widget.student.id);
      } catch (_) {
        return; // نفتح النافذة من غير الإخوة بدل ما تقع.
      }
      if (mounted) {
        setState(() {
          _siblings = members;
          _initialSiblings = members;
        });
      }
      return;
    }
    // توافق قديم: طالب لسه معندوش siblingGroupId (نادر بعد الـmigration).
    if (widget.student.siblingId != null) {
      final s = await DatabaseService().getStudent(widget.student.siblingId!);
      if (mounted && s != null) {
        setState(() {
          _siblings = [s];
          _initialSiblings = [s];
        });
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _phoneCtrl.dispose();
    _whatsappCtrl.dispose();
    _studentPhoneCtrl.dispose();
    _exemptCustomCtrl.dispose();
    _sibTotalCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickSibling() async {
    final merged = await showSiblingPicker(
      context,
      currentSiblings: _siblings,
      excludeStudentId: widget.student.id,
      accentColor: widget.accentColor,
    );
    if (merged != null && mounted) setState(() => _siblings = merged);
  }

  // ── مسح QR من كرت مطبوع مسبقاً واستبدال كود الطالب بيه ───────────
  Future<void> _scanPrintedCode() async {
    final scanned = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const CodeScannerPage()));
    if (scanned == null || !mounted) return;
    final trimmed = scanned.trim();
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('كود QR غير صالح')),
      );
      return;
    }
    if (trimmed == _code) return;
    final existing = await DatabaseService().getStudentByCode(trimmed);
    if (!mounted) return;
    if (existing != null && existing.id != widget.student.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('هذا الكود مستخدم بالفعل للطالب: ${existing.name}')),
      );
      return;
    }
    setState(() {
      _code = trimmed;
      _codeCtrl.text = trimmed;
    });
  }

  void _resetCode() => setState(() {
        _code = widget.student.code;
        _codeCtrl.text = _code;
      });

  void _onManualSwitchChanged(bool value) {
    setState(() {
      _codeIsManual = value;
      _codeCtrl.text = _code;
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل اسم الطالب')),
      );
      return;
    }
    if (_siblings.isNotEmpty) {
      final total = double.tryParse(_sibTotalCtrl.text.trim());
      if (total == null || total < 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('يرجى إدخال الإجمالي المشترك للإخوة')),
        );
        return;
      }
    }
    final price = double.tryParse(_priceCtrl.text.trim());
    if (price == null || price < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رسوم صحيحة')),
      );
      return;
    }

    String? finalReason;
    if (_isExempt) {
      if (_exemptPreset == 'أخرى') {
        finalReason = _exemptCustomCtrl.text.trim().isEmpty
            ? 'أخرى'
            : _exemptCustomCtrl.text.trim();
      } else {
        finalReason = _exemptPreset;
      }
    }

    setState(() => _saving = true);
    try {
      final newTotal = _siblings.isNotEmpty
          ? double.tryParse(_sibTotalCtrl.text.trim())
          : null;

      final explicit = _sibFromTouched;
      final updated = widget.student.copyWith(
        name: name,
        code: _code,
        price: price,
        groupId: _selectedGroup?.id ?? widget.student.groupId,
        siblingsTotal: _siblings.isNotEmpty ? newTotal : null,
        clearSiblingsTotal: _siblings.isEmpty,
        clearSiblingGroupId: _siblings.isEmpty,
        clearSiblingGroupUuid: _siblings.isEmpty,
        clearSiblingGroupCommittedCount: _siblings.isEmpty,
        siblingsFrom: explicit ? _siblingsFrom : null,
        clearSiblingsFrom:
            _siblings.isEmpty || (explicit && _siblingsFrom == null),
        attendanceStart: _attendanceStart,
        groupSince: _groupSinceToSave,
        clearGroupSince: _groupSinceToSave == null,
        guardianPhone:
            _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
        guardianWhatsapp: _whatsappCtrl.text.trim().isEmpty
            ? null
            : _whatsappCtrl.text.trim(),
        clearGuardianWhatsapp: _whatsappCtrl.text.trim().isEmpty,
        studentPhone: _studentPhoneCtrl.text.trim().isEmpty
            ? null
            : _studentPhoneCtrl.text.trim(),
        clearStudentPhone: _studentPhoneCtrl.text.trim().isEmpty,
        birthDate: _birthDate,
        exemptPercent: _isExempt ? _exemptPercent : 0,
        exemptReason: finalReason,
        clearExemptReason: !_isExempt,
      );

      // قبل أي كتابة: تنبيه لو التعديل هيحوّل إسقاط مديونية سابق لرصيد زيادة.
      if (!await confirmWriteOffExcess(context, widget.student, updated)) return;

      final db = DatabaseService();
      // فك ربط الأعضاء اللي اتشالوا من القائمة (فك جزئي — عضو ده بس،
      // مش هيأثر على باقي المجموعة لو فيها أكتر من واحد).
      final currentIds = _siblings.map((s) => s.id).toSet();
      final removed = _initialSiblings.where((s) => !currentIds.contains(s.id));
      for (final r in removed) {
        final fresh = await db.getStudent(r.id!);
        if (fresh == null) continue;
        final cleared = fresh.unlinkedFromSiblings();
        await db.updateStudent(cleared);
        final idx = _sc.students.indexWhere((s) => s.id == cleared.id);
        if (idx != -1) _sc.students[idx] = cleared;
      }

      if (_siblings.isNotEmpty && newTotal != null) {
        // اربط الطالب الحالي مع كل الأعضاء الحاليين بإجمالي موحّد —
        // linkSiblingGroup بيحدّث الطالب الحالي كمان فمفيش داعي لـ
        // updateStudent منفصلة له.
        final members = [
          updated.copyWith(siblingsTotal: newTotal),
          for (final s in _siblings)
            s.copyWith(
                siblingsTotal: newTotal,
                siblingsFrom: explicit ? _siblingsFrom : null,
                clearSiblingsFrom: explicit && _siblingsFrom == null),
        ];
        await _sc.linkSiblingGroup(members, autoDate: !explicit);
      } else {
        await _sc.updateStudent(updated);
      }
      NotificationService().syncAllScheduledNotifications();
      _sc.filterStudents();

      final fresh = updated.id == null ? null : await db.getStudent(updated.id!);
      if (mounted) Navigator.of(context).pop(fresh ?? updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حدث خطأ أثناء الحفظ')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final primary = t.brand;

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppRadius.board),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // الهيدر: شريط سبورة
          Container(
            color: t.board,
            padding: const EdgeInsetsDirectional.fromSTEB(
                AppSpace.lg, AppSpace.md, AppSpace.xs, AppSpace.md),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: t.chalk,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
                child: Icon(Icons.edit_rounded, color: t.onChalk),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('تعديل بيانات الطالب',
                          style: AppType.title.copyWith(color: t.boardInk)),
                      Text(widget.student.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              AppType.caption.copyWith(color: t.boardInkSoft)),
                    ]),
              ),
              IconButton(
                  tooltip: 'إغلاق',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: t.boardInk)),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FormSectionTitle('الأساسي', icon: Icons.badge_rounded),
                  Builder(builder: (context) {
                    final changed = _code != widget.student.code;
                    final boxColor = changed ? t.brand : t.positive;
                    return NameWithCodeRow(
                      nameField: CustomTextField(
                          dense: true,
                          controller: _nameCtrl,
                          label: 'اسم الطالب'),
                      codeController: _codeCtrl,
                      isManual: _codeIsManual,
                      boxColor: boxColor,
                      icon: changed
                          ? Icons.qr_code_2_rounded
                          : Icons.qr_code_rounded,
                      chipText: _code,
                      displayText: changed
                          ? 'كود من كرت مطبوع: $_code'
                          : 'الكود: $_code',
                      manualHint: 'اكتب كود الطالب',
                      onManualChanged: _onManualSwitchChanged,
                      onCodeChanged: (v) => setState(() => _code = v.trim()),
                      onScanQr: _scanPrintedCode,
                      onReset: changed ? _resetCode : null,
                    );
                  }),
                  const SizedBox(height: 12),
                  if (widget.groups != null && widget.groups!.isNotEmpty) ...[
                    DropdownButtonFormField<Group>(
                      isExpanded: true,
                      initialValue: _selectedGroup,
                      decoration: InputDecoration(
                        labelText: 'المجموعة',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        border: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(AppRadius.control),
                            borderSide: BorderSide(color: t.line)),
                        enabledBorder: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.circular(AppRadius.control),
                            borderSide: BorderSide(color: t.line)),
                      ),
                      items: widget.groups!
                          .map((g) => DropdownMenuItem(
                                value: g,
                                child: Text(g.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (g) {
                        setState(() => _selectedGroup = g);
                        // بنفصل بس (مش بنغيّر الرسوم تلقائي) عشان معندناش أي
                        // فكرة هل الرسوم الحالية مخصصة عمدًا أو كانت افتراضية
                        // من المجموعة القديمة — لو غيّرناها من غير تنبيه ممكن
                        // نمسح سعر مخصص المدرّس حطه بنفسه.
                        final newPrice = g?.price;
                        final currentPrice =
                            double.tryParse(_priceCtrl.text.trim());
                        if (g != null &&
                            newPrice != null &&
                            currentPrice != null &&
                            newPrice != currentPrice) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(
                                'سعر مجموعة "${g.name}" مختلف — راجع خانة الرسوم قبل الحفظ'),
                            duration: const Duration(seconds: 3),
                          ));
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    StudentDateButton(
                      fieldLabel: _groupChanged
                          ? 'منقول للمجموعة من'
                          : 'في المجموعة دي من',
                      dense: true,
                      icon: Icons.swap_horiz_rounded,
                      label: _groupChanged || _groupSince != null
                          ? FormatHelper.formatDate(
                              _groupSinceToSave ?? DateTime.now())
                          : 'من البداية',
                      hasValue: _groupChanged || _groupSince != null,
                      color: primary,
                      onTap: () async {
                        final p = await showDatePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                          initialDate: _groupSinceToSave ?? DateTime.now(),
                        );
                        if (p != null) {
                          setState(() {
                            _groupSince = p;
                            _groupSinceTouched = true;
                          });
                        }
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'حضوره قبل التاريخ ده ما بيتحسبش من حصص المجموعة (مهم لباقة الحصص).',
                        style: AppType.caption.copyWith(color: t.inkSoft),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 14),
                  const FormSectionTitle('ولي الأمر',
                      icon: Icons.family_restroom_rounded),
                  GuardianPhoneSection(
                    phoneController: _phoneCtrl,
                    whatsappController: _whatsappCtrl,
                    dialCode: _dialCode,
                    label: 'رقم الهاتف',
                    onContactPick: () async {
                      final phone =
                          await ContactPickerService.pickPhoneNumber(context);
                      if (phone != null && mounted) {
                        setState(() => _phoneCtrl.text = phone);
                      }
                    },
                  ),
                  // رقم الطالب نفسه (اختياري) — لرسائل واتساب للطالب
                  Obx(() => Get.find<SettingsController>()
                          .studentWhatsappEnabled
                          .value
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 14),
                            const FormSectionTitle('الطالب (اختياري)',
                                icon: Icons.person_rounded),
                            PhoneField(
                              controller: _studentPhoneCtrl,
                              dialCode: _dialCode,
                              label: 'رقم الطالب نفسه',
                              dense: true,
                            ),
                          ],
                        )
                      : const SizedBox.shrink()),
                  const SizedBox(height: 14),
                  const FormSectionTitle('الاشتراك',
                      icon: Icons.payments_rounded),
                  Row(children: [
                    Expanded(
                      child: CustomTextField(
                          dense: true,
                          controller: _priceCtrl,
                          label: 'الرسوم',
                          keyboardType: TextInputType.number),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StudentDateButton(
                        fieldLabel: 'تاريخ بداية الحضور',
                        dense: true,
                        icon: Icons.date_range_rounded,
                        label: _attendanceStart != null
                            ? '${_attendanceStart!.day}/${_attendanceStart!.month}/${_attendanceStart!.year}'
                            : 'بداية الحضور',
                        hasValue: true,
                        color: primary,
                        onTap: () async {
                          final p = await showDatePicker(
                            context: context,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                            initialDate: _attendanceStart ?? DateTime.now(),
                          );
                          if (p != null) setState(() => _attendanceStart = p);
                        },
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  const SizedBox(height: 14),
                  MoreOptionsPanel(
                    initiallyOpen: _isExempt || _siblings.isNotEmpty,
                    summary: [
                      if (_isExempt) 'إعفاء ${_exemptPercent.round()}%',
                      if (_siblings.isNotEmpty) 'إخوة ${_siblings.length + 1}',
                    ],
                    children: [
                      StudentDateButton(
                        dense: true,
                        icon: Icons.cake_rounded,
                        label: _birthDate != null
                            ? '${_birthDate!.day}/${_birthDate!.month}/${_birthDate!.year}'
                            : 'تاريخ الميلاد',
                        hasValue: _birthDate != null,
                        color: primary,
                        onTap: () async {
                          final p = await showDatePicker(
                            context: context,
                            firstDate: DateTime(2000),
                            lastDate: DateTime.now(),
                            initialDate: _birthDate ?? DateTime(2010),
                          );
                          if (p != null) setState(() => _birthDate = p);
                        },
                      ),
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: _siblings.length >= 2 ? null : _pickSibling,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            color: t.page,
                            border: Border.all(color: t.line),
                            borderRadius:
                                BorderRadius.circular(AppRadius.control),
                          ),
                          child: Row(children: [
                            Icon(Icons.group_rounded,
                                color:
                                    _siblings.isNotEmpty ? primary : t.inkSoft,
                                size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _siblings.isNotEmpty
                                    ? 'الإخوة (${_siblings.length + 1}/3)'
                                    : 'ربط بطالب آخر (أخ / أخت)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: _siblings.isNotEmpty
                                        ? Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.55)),
                              ),
                            ),
                            if (_siblings.length < 2)
                              Icon(Icons.add_circle_outline_rounded,
                                  color: t.inkSoft, size: 20),
                          ]),
                        ),
                      ),
                      if (_siblings.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ..._siblings.map((s) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(children: [
                                Expanded(
                                  child: Text('${s.name} (${s.code})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13)),
                                ),
                                GestureDetector(
                                  onTap: () => setState(() => _siblings =
                                      _siblings
                                          .where((x) => x.id != s.id)
                                          .toList()),
                                  child: Icon(Icons.close_rounded,
                                      size: 20, color: t.danger),
                                ),
                              ]),
                            )),
                        const SizedBox(height: 8),
                        CustomTextField(
                          dense: true,
                          controller: _sibTotalCtrl,
                          label: 'الإجمالي المشترك للإخوة للشهر',
                          keyboardType: TextInputType.number,
                        ),
                        const SizedBox(height: 10),
                        Builder(builder: (_) {
                          final newly = _initialSiblings.isEmpty;
                          final shown = _sibFromTouched
                              ? _siblingsFrom
                              : (newly
                                  ? DateTime(DateTime.now().year,
                                      DateTime.now().month, 1)
                                  : widget.student.siblingsFrom);
                          return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                StudentDateButton(
                                  fieldLabel: 'سعر الإخوة يسري من شهر',
                                  dense: true,
                                  icon: Icons.event_available_rounded,
                                  label: shown != null
                                      ? '${shown.month}/${shown.year}'
                                      : 'كل الشهور',
                                  hasValue: shown != null,
                                  color: primary,
                                  onTap: () async {
                                    final p = await showDatePicker(
                                      context: context,
                                      firstDate: DateTime(2020),
                                      lastDate: DateTime(2100),
                                      initialDate: shown ?? DateTime.now(),
                                    );
                                    if (p != null) {
                                      setState(() {
                                        _siblingsFrom =
                                            DateTime(p.year, p.month, 1);
                                        _sibFromTouched = true;
                                      });
                                    }
                                  },
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                      shown != null
                                          ? 'الشهور قبل ${shown.month}/${shown.year} بتتحسب بسعره الفردي، وبعده بسعر الإخوة.'
                                          : 'سعر الإخوة بيتطبّق على كل الشهور من أول ما بدأ.',
                                      style: TextStyle(
                                          fontSize: 12, color: t.inkSoft)),
                                ),
                                if (shown != null)
                                  TextButton(
                                    onPressed: () => setState(() {
                                      _siblingsFrom = null;
                                      _sibFromTouched = true;
                                    }),
                                    child: const Text('طبّق على كل الشهور'),
                                  ),
                              ]);
                        }),
                      ],
                      const SizedBox(height: 12),
                      ExemptionSection(
                        isExempt: _isExempt,
                        exemptPercent: _exemptPercent,
                        selectedPreset: _exemptPreset,
                        customCtrl: _exemptCustomCtrl,
                        accentColor: primary,
                        onToggle: (v) => setState(() => _isExempt = v),
                        onPercentChanged: (v) =>
                            setState(() => _exemptPercent = v),
                        onPresetChanged: (v) =>
                            setState(() => _exemptPreset = v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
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
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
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
                      : const Icon(Icons.save_rounded),
                  label: Text('حفظ التعديلات',
                      style: AppType.label.copyWith(color: t.onChalk)),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
