// lib/models/student_model.dart

class Student {
  final int? id;
  final String name;
  final String code;
  final int groupId;
  final double price;
  final String? qrPath;
  final int?
      siblingId; // قديم (ربط ثنائي) — راجع specs/007-three-sibling-support
  final double? siblingsTotal;
  final int?
      siblingGroupId; // مشترك بين كل أعضاء مجموعة الإخوة (2-3)، = أصغر id بينهم
  final String?
      siblingGroupUuid; // نفس المجموعة بس UUID ثابت للمزامنة عبر الأجهزة
  final int?
      siblingGroupCommittedCount; // عدد الأعضاء وقت آخر قرار واعي — spec 035
  final DateTime?
      siblingsFrom; // أول شهر بسعر الإخوة؛ null = كل الشهور
  final DateTime? createdAt;
  final DateTime? attendanceStart;
  /// spec 060 — أول يوم للطالب في مجموعته الحالية (بيتحدد عند النقل). حضوره قبل التاريخ ده
  /// ما بيتعدّش من أيام حصص المجموعة. null = من البداية.
  final DateTime? groupSince;
  final String? guardianPhone;
  final String? studentPhone; // رقم الطالب نفسه (اختياري) — v40
  final String?
      guardianWhatsapp; // spec 033 — رابط wa.me أو اسم مستخدم (اختياري)
  final DateTime? birthDate; // تاريخ الميلاد
  final double exemptPercent; // 0 = لا إعفاء، 100 = إعفاء كامل، 50 = 50%
  final String? exemptReason; // سبب الإعفاء
  final bool isArchived; // مؤرشف؟ (بديل الحذف النهائي)
  final DateTime? archivedAt; // تاريخ آخر أرشفة، null لو نشط

  Student({
    this.id,
    required this.name,
    required this.code,
    required this.groupId,
    required this.price,
    this.qrPath,
    this.siblingId,
    this.siblingsTotal,
    this.siblingGroupId,
    this.siblingGroupUuid,
    this.siblingGroupCommittedCount,
    this.siblingsFrom,
    this.createdAt,
    this.attendanceStart,
    this.groupSince,
    this.guardianPhone,
    this.studentPhone,
    this.guardianWhatsapp,
    this.birthDate,
    this.exemptPercent = 0,
    this.exemptReason,
    this.isArchived = false,
    this.archivedAt,
  });

  /// هل الطالب معفى (كلياً أو جزئياً)؟
  bool get isExempt => exemptPercent > 0;

  /// هل الإعفاء كامل؟
  bool get isFullyExempt => exemptPercent >= 100;

  /// المبلغ بعد تطبيق نسبة الإعفاء
  double get effectivePrice => price * (1 - exemptPercent / 100);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'group_id': groupId,
      'price': price,
      'qr_path': qrPath,
      'sibling_id': siblingId,
      'siblings_total': siblingsTotal,
      'sibling_group_id': siblingGroupId,
      'sibling_group_uuid': siblingGroupUuid,
      'sibling_group_committed_count': siblingGroupCommittedCount,
      'siblings_from': siblingsFrom?.toIso8601String(),
      'created_at': createdAt?.toIso8601String(),
      'attendance_start': attendanceStart?.toIso8601String(),
      'group_since': groupSince?.toIso8601String(),
      'guardian_phone': guardianPhone,
      'student_phone': studentPhone,
      'guardian_whatsapp': guardianWhatsapp,
      'birth_date': birthDate?.toIso8601String(),
      'exempt_percent': exemptPercent,
      'exempt_reason': exemptReason,
      'is_archived': isArchived ? 1 : 0,
      'archived_at': archivedAt?.toIso8601String(),
    };
  }

  factory Student.fromMap(Map<String, dynamic> map) {
    return Student(
      id: map['id'] as int?,
      name: map['name'] as String,
      code: map['code'] as String,
      groupId: map['group_id'] as int,
      price: (map['price'] as num).toDouble(),
      qrPath: map['qr_path'] as String?,
      siblingId: map['sibling_id'] as int?,
      siblingsTotal: map['siblings_total'] != null
          ? (map['siblings_total'] as num).toDouble()
          : null,
      siblingGroupId: map['sibling_group_id'] as int?,
      siblingGroupUuid: map['sibling_group_uuid'] as String?,
      siblingGroupCommittedCount: map['sibling_group_committed_count'] as int?,
      siblingsFrom: map['siblings_from'] != null
          ? DateTime.tryParse(map['siblings_from'] as String)
          : null,
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'] as String)
          : null,
      attendanceStart: map['attendance_start'] != null
          ? DateTime.parse(map['attendance_start'] as String)
          : null,
      groupSince: map['group_since'] != null
          ? DateTime.tryParse(map['group_since'] as String)
          : null,
      guardianPhone: map['guardian_phone'] as String?,
      studentPhone: map['student_phone'] as String?,
      guardianWhatsapp: map['guardian_whatsapp'] as String?,
      birthDate: map['birth_date'] != null
          ? DateTime.parse(map['birth_date'] as String)
          : null,
      exemptPercent: map['exempt_percent'] != null
          ? (map['exempt_percent'] as num).toDouble()
          : 0,
      exemptReason: map['exempt_reason'] as String?,
      isArchived: (map['is_archived'] as int? ?? 0) == 1,
      archivedAt: map['archived_at'] != null
          ? DateTime.parse(map['archived_at'] as String)
          : null,
    );
  }

  /// نفس الطالب بعد فك ربطه من الإخوة بالكامل. لازم يتصفّر **كل** أثر الربط:
  /// sibling_group_uuid كمان (مش sibling_group_id بس) — وإلا الـuuid الباقي
  /// بيتبعت للمزامنة، والجهاز التاني بيرجّع الربط تاني بالـuuid، والطالب
  /// يتربط بإخوته من جديد (بلاغ "حذف الإخوة مابيثبتش").
  Student unlinkedFromSiblings() => copyWith(
        clearSiblingId: true,
        clearSiblingsTotal: true,
        clearSiblingGroupId: true,
        clearSiblingGroupUuid: true,
        clearSiblingGroupCommittedCount: true,
        clearSiblingsFrom: true,
      );

  Student copyWith({
    int? id,
    String? name,
    String? code,
    int? groupId,
    double? price,
    String? qrPath,
    int? siblingId,
    double? siblingsTotal,
    int? siblingGroupId,
    String? siblingGroupUuid,
    int? siblingGroupCommittedCount,
    DateTime? siblingsFrom,
    DateTime? createdAt,
    DateTime? attendanceStart,
    DateTime? groupSince,
    bool clearGroupSince = false,
    String? guardianPhone,
    String? studentPhone,
    bool clearStudentPhone = false,
    String? guardianWhatsapp,
    bool clearGuardianWhatsapp = false,
    DateTime? birthDate,
    double? exemptPercent,
    String? exemptReason,
    bool clearExemptReason = false,
    bool? isArchived,
    DateTime? archivedAt,
    bool clearArchivedAt = false,
    bool clearSiblingId = false,
    bool clearSiblingsTotal = false,
    bool clearSiblingGroupId = false,
    bool clearSiblingGroupUuid = false,
    bool clearSiblingGroupCommittedCount = false,
    bool clearSiblingsFrom = false,
  }) {
    return Student(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      groupId: groupId ?? this.groupId,
      price: price ?? this.price,
      qrPath: qrPath ?? this.qrPath,
      siblingId: clearSiblingId ? null : (siblingId ?? this.siblingId),
      siblingsTotal:
          clearSiblingsTotal ? null : (siblingsTotal ?? this.siblingsTotal),
      siblingGroupId:
          clearSiblingGroupId ? null : (siblingGroupId ?? this.siblingGroupId),
      siblingGroupUuid: clearSiblingGroupUuid
          ? null
          : (siblingGroupUuid ?? this.siblingGroupUuid),
      siblingGroupCommittedCount: clearSiblingGroupCommittedCount
          ? null
          : (siblingGroupCommittedCount ?? this.siblingGroupCommittedCount),
      siblingsFrom:
          clearSiblingsFrom ? null : (siblingsFrom ?? this.siblingsFrom),
      createdAt: createdAt ?? this.createdAt,
      attendanceStart: attendanceStart ?? this.attendanceStart,
      groupSince: clearGroupSince ? null : (groupSince ?? this.groupSince),
      guardianPhone: guardianPhone ?? this.guardianPhone,
      studentPhone:
          clearStudentPhone ? null : (studentPhone ?? this.studentPhone),
      guardianWhatsapp: clearGuardianWhatsapp
          ? null
          : (guardianWhatsapp ?? this.guardianWhatsapp),
      birthDate: birthDate ?? this.birthDate,
      exemptPercent: exemptPercent ?? this.exemptPercent,
      exemptReason:
          clearExemptReason ? null : (exemptReason ?? this.exemptReason),
      isArchived: isArchived ?? this.isArchived,
      archivedAt: clearArchivedAt ? null : (archivedAt ?? this.archivedAt),
    );
  }

  @override
  String toString() =>
      'Student(id: $id, name: $name, code: $code, price: $price, isArchived: $isArchived)';
}
