// lib/widgets/add_student_sheet.dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:active_class/tour/tour.dart';
import 'package:active_class/config/theme.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:active_class/utils/phone_helper.dart';
import 'package:active_class/widgets/code_scanner_page.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/contact_picker_service.dart';
import 'package:active_class/services/notification_service.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/widgets/custom_widgets.dart';
import 'package:active_class/widgets/phone_field.dart';
import 'package:active_class/widgets/exempt_widgets.dart';
import 'package:active_class/widgets/app_toast.dart';
import 'package:active_class/widgets/import_students_dialog.dart';
import 'package:active_class/widgets/student_form/student_date_button.dart';
import 'package:active_class/widgets/student_form/sibling_picker.dart';
import 'package:active_class/widgets/student_form/form_sections.dart';

/// يفتح bottom sheet لإضافة طالب.
/// [preselectedGroup] : لو جاي من صفحة تفاصيل المجموعة — المجموعة محددة مسبقاً.
/// [onAdded]         : callback بعد كل إضافة ناجحة.
Future<void> showAddStudentSheet(
  BuildContext context, {
  required StudentController controller,
  Group? preselectedGroup,
  VoidCallback? onAdded,
  String? initialName,
  String? initialPhone,
}) {
  return showDialog(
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
          // الفعلي بدل ما ياخد 85% من الشاشة دايمًا حتى لو الفورم قصير.
          constraints: BoxConstraints(
            minWidth: size.width * 0.92,
            maxWidth: size.width * 0.92,
            maxHeight: size.height * 0.85,
          ),
          child: _AddStudentSheet(
            controller: controller,
            preselectedGroup: preselectedGroup,
            onAdded: onAdded,
            initialName: initialName,
            initialPhone: initialPhone,
          ),
        ),
      );
    },
  );
}

class _AddStudentSheet extends StatefulWidget {
  final StudentController controller;
  final Group? preselectedGroup;
  final VoidCallback? onAdded;
  final String? initialName;
  final String? initialPhone;

  const _AddStudentSheet({
    required this.controller,
    this.preselectedGroup,
    this.onAdded,
    this.initialName,
    this.initialPhone,
  });

  @override
  State<_AddStudentSheet> createState() => _AddStudentSheetState();
}

class _AddStudentSheetState extends State<_AddStudentSheet> {
  // Controllers
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();
  final _studentPhoneCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();

  String get _dialCode => Get.isRegistered<SettingsController>()
      ? Get.find<SettingsController>().countryDial.value
      : '20';
  final _sibTotalCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  // State
  List<Group> _groups = [];
  Group? _selectedGroup;
  String _nextCode = '';
  bool _codeIsManual = false;
  DateTime? _attendanceStart = DateTime.now();
  DateTime? _birthDate;
  // كل الطلاب الآخرين اللي هيتربطوا كإخوة مع الطالب الجديد ده (بحد
  // أقصى عضوين إضافيين — يعني مجموعة كاملة حتى 3). راجع
  // specs/007-three-sibling-support.
  List<Student> _siblings = [];
  bool _loading = false;
  bool _loadingGroups = true;

  // Focus
  final _nameFocus = FocusNode();

  // Inline success hint below name field
  String? _savedName;

  // Exemption
  bool _isExempt = false;
  double _exemptPercent = 100;
  String? _exemptReasonPreset;
  final _exemptCustomCtrl = TextEditingController();

  // ثابت: لون المجموعة المحددة
  Color get _primary => context.tokens.brand;

  @override
  void initState() {
    super.initState();
    if (widget.initialName != null) _nameCtrl.text = widget.initialName!;
    if (widget.initialPhone != null) {
      _phoneCtrl.text = PhoneHelper.cleanForStorage(widget.initialPhone!);
    }
    _init();
  }

  Future<void> _init() async {
    _groups = await widget.controller.loadAllGroups();
    _selectedGroup =
        widget.preselectedGroup ?? (_groups.isNotEmpty ? _groups.first : null);
    await _refreshCode();
    _prefillPrice();
    if (mounted) setState(() => _loadingGroups = false);
  }

  Future<void> _refreshCode() async {
    // في وضع الكود اليدوي (كتابة أو مسح QR) منسيبوش التوليد التلقائي
    // يدوس فوق الكود اللي المستخدم دخّله.
    if (_codeIsManual) return;
    final g = _selectedGroup;
    if (g == null || g.id == null || (g.code?.isEmpty ?? true)) {
      _nextCode = '';
      return;
    }
    _nextCode = await widget.controller
        .generateNextStudentCode(groupPrefix: g.code!, groupId: g.id!);
    if (mounted) setState(() {});
  }

  void _prefillPrice() {
    final p = _selectedGroup?.price;
    _priceCtrl.text = p != null ? p.toStringAsFixed(0) : '';
  }

  Future<void> _onGroupChanged(Group? g) async {
    setState(() {
      _selectedGroup = g;
      if (!_codeIsManual) _nextCode = '';
    });
    _prefillPrice();
    await _refreshCode();
  }

  // ── مسح QR من كرت مطبوع مسبقاً واستخدامه ككود الطالب ────────────
  Future<void> _scanPrintedCode() async {
    final scanned = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const CodeScannerPage()));
    if (scanned == null) return;
    final trimmed = scanned.trim();
    if (trimmed.isEmpty) {
      _toast('كود QR غير صالح', isError: true);
      return;
    }
    final existing = await DatabaseService().getStudentByCode(trimmed);
    if (existing != null) {
      _toast('هذا الكود مستخدم بالفعل للطالب: ${existing.name}', isError: true);
      return;
    }
    setState(() {
      _nextCode = trimmed;
      _codeCtrl.text = trimmed;
      _codeIsManual = true;
    });
  }

  // ── سويتش الكود اليدوي/التلقائي ──────────────────────────────────
  void _onManualSwitchChanged(bool value) {
    setState(() {
      _codeIsManual = value;
      if (value) {
        _codeCtrl.text = _nextCode;
      } else {
        _codeCtrl.clear();
      }
    });
    if (!value) _refreshCode();
  }

  Future<void> _pickSibling() async {
    final merged = await showSiblingPicker(
      context,
      currentSiblings: _siblings,
      accentColor: _primary,
    );
    if (merged != null && mounted) setState(() => _siblings = merged);
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    if (isError) {
      AppToast.error(context, msg);
    } else {
      AppToast.success(context, msg);
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final whatsapp = _whatsappCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim());

    if (whatsapp.isNotEmpty &&
        PhoneHelper.parseWhatsappHandle(whatsapp).kind ==
            WhatsappHandleKind.invalid) {
      _toast('حقل الواتساب مش رابط ولا اسم مستخدم واضح — هيتحفظ زي ما هو');
    }
    final g = _selectedGroup;

    if (name.isEmpty) {
      _toast('أدخل اسم الطالب', isError: true);
      return;
    }
    if (g == null || g.id == null) {
      _toast('اختر المجموعة أولاً', isError: true);
      return;
    }
    if (_nextCode.isEmpty) {
      _toast(_codeIsManual ? 'أدخل كود الطالب' : 'لم يتم توليد الكود',
          isError: true);
      return;
    }
    if (price == null || price < 0) {
      _toast('أدخل رسوم صحيحة', isError: true);
      return;
    }

    final sibTotal = _siblings.isNotEmpty
        ? double.tryParse(_sibTotalCtrl.text.trim())
        : null;
    if (_siblings.isNotEmpty && (sibTotal == null || sibTotal < 0)) {
      _toast('أدخل الإجمالي المشترك للإخوة', isError: true);
      return;
    }

    setState(() => _loading = true);

    // Build exemption reason
    String? finalReason;
    if (_isExempt) {
      if (_exemptReasonPreset == 'أخرى') {
        finalReason = _exemptCustomCtrl.text.trim().isEmpty
            ? 'أخرى'
            : _exemptCustomCtrl.text.trim();
      } else {
        finalReason = _exemptReasonPreset;
      }
    }

    // الكود التلقائي بيتحسب وقت فتح الشيت/اختيار المجموعة، وممكن جهاز
    // تاني في وضع الفريق يزامن طالب بنفس الكود قبل ما المدرّس يضغط
    // "إضافة" (خصوصًا لو قعد شوية يملا البيانات). لو الكود كان تلقائي
    // (مش مكتوب يدويًا)، نعيد توليده ونحاول تاني بدل ما نوقف المدرّس
    // برسالة "الكود محجوز" على كود هو أصلاً مااختارهوش.
    Student? created;
    for (var attempt = 0; attempt < 3; attempt++) {
      final student = Student(
        name: name,
        code: _nextCode,
        groupId: g.id!,
        price: price,
        createdAt: DateTime.now(),
        attendanceStart: _attendanceStart,
        guardianPhone: phone.isEmpty ? null : phone,
        studentPhone: _studentPhoneCtrl.text.trim().isEmpty
            ? null
            : _studentPhoneCtrl.text.trim(),
        guardianWhatsapp: whatsapp.isEmpty ? null : whatsapp,
        birthDate: _birthDate,
        siblingsTotal: sibTotal,
        exemptPercent: _isExempt ? _exemptPercent : 0,
        exemptReason: finalReason,
      );

      created = await widget.controller.addStudent(student);
      if (created != null) break;

      final isCodeConflict =
          (widget.controller.lastAddStudentError ?? '').contains('نفس الكود');
      if (_codeIsManual || !isCodeConflict) break;

      await _refreshCode();
      if (!mounted) return;
    }

    // فشلت الإضافة (كود مكرر، تجاوز حد الترخيص، ...). التوست العابر من
    // الكنترولر ممكن ميتلمحش (حصل في الإنتاج)، فبنعرض السبب في حوار
    // ظاهر لازم المدرّس يقفله. سيبي الحقول زي ما هي عشان يقدر يصلّح.
    if (created == null) {
      if (mounted) setState(() => _loading = false);
      if (mounted) {
        final reason = widget.controller.lastAddStudentError ??
            'لم تتم إضافة الطالب — حاول تاني أو غيّر كود الطالب';
        await showDialog<void>(
          context: context,
          builder: (dctx) => AlertDialog(
            title: const Text('لم تتم الإضافة'),
            content: Text(reason),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dctx).pop(),
                child: const Text('تمام'),
              ),
            ],
          ),
        );
      }
      return;
    }

    // ربط مجموعة الإخوة (تحديث ذري لكل الأعضاء مع بعض)
    final isExemptSaved = _isExempt;
    if (_siblings.isNotEmpty && sibTotal != null) {
      final members = [
        created.copyWith(siblingsTotal: sibTotal),
        for (final s in _siblings) s.copyWith(siblingsTotal: sibTotal),
      ];
      await widget.controller.linkSiblingGroup(members);
    }

    widget.onAdded?.call();
    if (created.birthDate != null) {
      NotificationService().syncAllScheduledNotifications();
    }

    // reset للإضافة التالية — بنسيب تاريخ "بداية الحضور" زي ما هو
    // عمدًا (مش بيترجع لتاريخ النهاردة)، عشان لو المدرس بيسجّل دفعة
    // طلاب حضروا يوم معيّن، يفضل نفس التاريخ لكل الطلاب اللي بيضيفهم
    // ورا بعض من غير ما يعيد اختياره كل مرة. بيرجع لتاريخ النهاردة
    // تلقائي أول ما الشيت يتقفل ويتفتح تاني.
    _nameCtrl.clear();
    _phoneCtrl.clear();
    _whatsappCtrl.clear();
    _studentPhoneCtrl.clear();
    _sibTotalCtrl.clear();
    _exemptCustomCtrl.clear();
    _birthDate = null;
    _siblings = [];
    _isExempt = false;
    _exemptPercent = 100;
    _exemptReasonPreset = null;
    _prefillPrice();
    // الكود اليدوي بيفضل مفعّل للطالب الجاي لو المدرس مسيّبهوش، لكن
    // لازم يكتب كود جديد (الكود اللي فات اتحفظ فعلاً). لو تلقائي،
    // بنولّد التسلسل الجاي زي العادة.
    if (_codeIsManual) {
      _nextCode = '';
      _codeCtrl.clear();
    } else {
      await _refreshCode();
    }

    if (mounted) {
      setState(() {
        _loading = false;
        _savedName = name + (isExemptSaved ? ' • معفى' : '');
      });
      // فوكس على حقل الاسم فوراً (اللوحة تبقى ظاهرة)
      _nameFocus.requestFocus();
      // أخفِ الهنت بعد 3 ثواني
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(() => _savedName = null);
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _whatsappCtrl.dispose();
    _studentPhoneCtrl.dispose();
    _priceCtrl.dispose();
    _sibTotalCtrl.dispose();
    _codeCtrl.dispose();
    _exemptCustomCtrl.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final primary = _primary;
    final hasPreselectedGroup = widget.preselectedGroup != null;

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppRadius.board),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
                child: Icon(Icons.person_add_rounded, color: t.onChalk),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('إضافة طالب جديد',
                        style: AppType.title.copyWith(color: t.boardInk)),
                    Text(
                      _loadingGroups
                          ? 'جاري التحميل...'
                          : _selectedGroup != null
                              ? 'المجموعة: ${_selectedGroup!.name}'
                              : 'اختر المجموعة أولاً',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.caption.copyWith(color: t.boardInkSoft),
                    ),
                  ])),
              IconButton(
                tooltip: 'إغلاق',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: t.boardInk),
              ),
            ]),
          ),

          const SizedBox(height: AppSpace.md),

          // Form
          // Flexible+SingleChildScrollView بدل Expanded+ListView — كده
          // الشيت بياخد بس المساحة اللي محتاجها فورم قصير، ويبقى قابل
          // للتمرير بس لو المحتوى فعلاً أطول من المساحة المتاحة.
          if (_loadingGroups)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── الأساسي ─────────────────────────────────────────
                    FormSectionTitle('الأساسي',
                        icon: Icons.badge_rounded,
                        trailing: _selectedGroup == null
                            ? null
                            : InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => showImportStudentsDialog(
                                  context,
                                  controller: widget.controller,
                                  groups: _groups,
                                  preselectedGroup: _selectedGroup,
                                  onImported: () {
                                    widget.onAdded?.call();
                                    widget.controller.loadAllStudents();
                                    _refreshCode();
                                  },
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4, vertical: 2),
                                  child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.upload_file_rounded,
                                            size: 14, color: primary),
                                        const SizedBox(width: 4),
                                        Flexible(
                                            child: Text('استيراد من إكسل',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: primary))),
                                      ]),
                                ),
                              )),
                    NameWithCodeRow(
                      nameField: TourTarget(
                        id: 'student.name',
                        child: CustomTextField(
                          dense: true,
                          controller: _nameCtrl,
                          label: 'اسم الطالب *',
                          focusNode: _nameFocus,
                        ),
                      ),
                      codeController: _codeCtrl,
                      isManual: _codeIsManual,
                      boxColor: _nextCode.isEmpty
                          ? t.caution
                          : (_codeIsManual ? t.brand : t.positive),
                      icon: _nextCode.isEmpty
                          ? Icons.warning_amber_rounded
                          : (_codeIsManual
                              ? Icons.qr_code_2_rounded
                              : Icons.qr_code_rounded),
                      chipText: _nextCode.isEmpty ? '—' : _nextCode,
                      displayText: _nextCode.isEmpty
                          ? 'اختر مجموعة لتوليد الكود تلقائياً'
                          : 'الكود التلقائي: $_nextCode',
                      manualHint: 'اكتب كود الطالب يدوياً',
                      onManualChanged: _onManualSwitchChanged,
                      onCodeChanged: (v) =>
                          setState(() => _nextCode = v.trim()),
                      onScanQr: _scanPrintedCode,
                    ),
                    // هنت النجاح أسفل حقل الاسم مباشرة
                    if (_savedName != null) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: t.positiveSoft,
                          borderRadius:
                              BorderRadius.circular(AppRadius.control),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle_rounded,
                                color: t.positive, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'تم إضافة $_savedName بنجاح',
                                style: AppType.body.copyWith(
                                    color: t.positive,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),
                    // ── اختيار المجموعة (فقط لو مش preselected) ────────
                    if (!hasPreselectedGroup) ...[
                      TourTarget(
                        id: 'student.group',
                        child: DropdownButtonFormField<Group>(
                          isExpanded: true,
                          value: _selectedGroup,
                          style: TextStyle(fontSize: 14, color: t.ink),
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: 'المجموعة *',
                            labelStyle: const TextStyle(fontSize: 13),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 11),
                            border: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.control),
                                borderSide: BorderSide(color: t.line)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.control),
                                borderSide: BorderSide(color: t.line)),
                          ),
                          hint: const Text('اختر المجموعة'),
                          items: _groups
                              .map((g) => DropdownMenuItem(
                                    value: g,
                                    child: Row(children: [
                                      if (g.color != null)
                                        Container(
                                          width: 10,
                                          height: 10,
                                          margin:
                                              const EdgeInsets.only(left: 8),
                                          decoration: BoxDecoration(
                                              color: Color(g.color!),
                                              shape: BoxShape.circle),
                                        ),
                                      // Expanded — من غيرها الـText كان ياخد
                                      // عرضه الطبيعي الكامل ("الاسم • السعر")
                                      // بدل ما يحترم عرض القائمة المنسدلة،
                                      // فالـellipsis ميشتغلش وكان بيعمل
                                      // overflow حقيقي بدل ما يقص بـ"...".
                                      Expanded(
                                        child: Text(
                                          g.price != null
                                              ? '${g.name} • ${FormatHelper.formatCurrency(g.price)}'
                                              : g.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ]),
                                  ))
                              .toList(),
                          onChanged: _onGroupChanged,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    const SizedBox(height: 14),

                    // ── ولي الأمر ───────────────────────────────────────
                    const FormSectionTitle('ولي الأمر',
                        icon: Icons.family_restroom_rounded),
                    TourTarget(
                      id: 'student.phone',
                      child: GuardianPhoneSection(
                        phoneController: _phoneCtrl,
                        whatsappController: _whatsappCtrl,
                        dialCode: _dialCode,
                        label: 'رقم ولي الأمر',
                        onContactPick: () async {
                          final phone =
                              await ContactPickerService.pickPhoneNumber(
                                  context);
                          if (phone != null && mounted) {
                            setState(() => _phoneCtrl.text = phone);
                          }
                        },
                      ),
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

                    // ── الاشتراك ────────────────────────────────────────
                    const FormSectionTitle('الاشتراك',
                        icon: Icons.payments_rounded),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CustomTextField(
                                dense: true,
                                controller: _priceCtrl,
                                label: _selectedGroup?.isPerSession == true
                                    ? 'سعر الحصة'
                                    : _selectedGroup?.isPackage == true
                                        ? 'سعر الباقة'
                                        : 'الرسوم الشهرية',
                                keyboardType: TextInputType.number,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              StudentDateButton(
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
                                    initialDate:
                                        _attendanceStart ?? DateTime.now(),
                                  );
                                  if (p != null) {
                                    setState(() => _attendanceStart = p);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    const SizedBox(height: 14),

                    // ── خيارات إضافية (إخوة + إعفاء) ───────────────────
                    MoreOptionsPanel(
                      summary: [
                        if (_isExempt) 'إعفاء ${_exemptPercent.round()}%',
                        if (_siblings.isNotEmpty)
                          'إخوة ${_siblings.length + 1}',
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
                              firstDate: DateTime(1990),
                              lastDate: DateTime.now(),
                              initialDate: _birthDate ?? DateTime(2012),
                            );
                            if (p != null) setState(() => _birthDate = p);
                          },
                        ),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: t.page,
                            borderRadius:
                                BorderRadius.circular(AppRadius.control),
                            border: Border.all(color: t.line),
                          ),
                          child: Column(children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 4),
                              leading: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: t.brand.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.group_rounded,
                                    color: t.brand, size: 18),
                              ),
                              title: Text(
                                _siblings.isEmpty
                                    ? 'ربط بطالب آخر (أخ / أخت)'
                                    : 'الإخوة (${_siblings.length + 1}/3)',
                                style: AppType.label.copyWith(
                                    color:
                                        _siblings.isNotEmpty ? t.brand : t.ink),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: _siblings.isEmpty
                                  ? Text('خصم مشترك حتى 3 إخوة',
                                      style: AppType.caption
                                          .copyWith(color: t.inkSoft))
                                  : null,
                              trailing: _siblings.length >= 2
                                  ? null
                                  : IconButton(
                                      onPressed: _pickSibling,
                                      icon: Icon(
                                          Icons.add_circle_outline_rounded,
                                          color: t.brand),
                                      tooltip: 'أضف عضو',
                                    ),
                            ),
                            if (_siblings.isNotEmpty) ...[
                              Divider(
                                  height: 0,
                                  indent: 16,
                                  endIndent: 16,
                                  color: t.line),
                              ..._siblings.map((s) => ListTile(
                                    dense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    title: Text(s.name,
                                        style: AppType.body
                                            .copyWith(color: t.ink)),
                                    subtitle: Text('الكود: ${s.code}',
                                        style: AppType.caption
                                            .copyWith(color: t.inkSoft)),
                                    trailing: IconButton(
                                      tooltip: 'إزالة',
                                      onPressed: () => setState(() =>
                                          _siblings = _siblings
                                              .where((x) => x.id != s.id)
                                              .toList()),
                                      icon: Icon(Icons.close_rounded,
                                          color: t.danger, size: 20),
                                    ),
                                  )),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 10, 16, 14),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _Label('الإجمالي المشترك للإخوة'),
                                      const SizedBox(height: 6),
                                      CustomTextField(
                                        dense: true,
                                        controller: _sibTotalCtrl,
                                        label: 'مثال: 300',
                                        keyboardType: TextInputType.number,
                                      ),
                                    ]),
                              ),
                            ],
                          ]),
                        ),
                        const SizedBox(height: 12),
                        ExemptionSection(
                          isExempt: _isExempt,
                          exemptPercent: _exemptPercent,
                          selectedPreset: _exemptReasonPreset,
                          customCtrl: _exemptCustomCtrl,
                          accentColor: primary,
                          onToggle: (v) => setState(() => _isExempt = v),
                          onPercentChanged: (v) =>
                              setState(() => _exemptPercent = v),
                          onPresetChanged: (v) =>
                              setState(() => _exemptReasonPreset = v),
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),

          // ── زر الإضافة ─────────────────────────────────────────────────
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
                child: TourTarget(
                  id: 'student.save',
                  child: FilledButton.icon(
                    onPressed: _loading ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: t.chalk,
                      foregroundColor: t.onChalk,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppRadius.control)),
                    ),
                    icon: _loading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: t.onChalk))
                        : const Icon(Icons.person_add_rounded),
                    label: Text('إضافة الطالب',
                        style: AppType.label.copyWith(color: t.onChalk)),
                  ),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

// ── helpers ──────────────────────────────────────────────────────────────────
class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppType.label.copyWith(color: context.tokens.ink));
}
