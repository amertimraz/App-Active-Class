// lib/utils/transfer_suggestions.dart
// spec 060 — اكتشاف الطلاب اللي اتنقلوا بين مجموعات قبل ما التطبيق يسجّل تاريخ النقل.
//
// مفيش أثر مباشر للنقل، فبنستنتج: لو طالب عنده أيام حضور كان فيها **الوحيد** من
// طلاب مجموعته الحالية اللي ليه سجل (والمجموعة فيها طلاب تانيين موجودين وقتها)، فالأيام
// دي غالبًا من مجموعته القديمة. التاريخ المقترح = أول يوم بعد آخر يوم من دول.
// ده تخمين: الشاشة بتعرضه للمدرس يراجعه ويوافق، مش بيتطبّق لوحده.
import 'package:active_class/models/attendance_model.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/utils/session_guest.dart';

class TransferSuggestion {
  final Student student;
  final DateTime suggestedSince;

  /// عدد أيام الحضور اللي كان فيها الطالب الوحيد في مجموعته (دليل على إنها من مجموعة تانية).
  final int isolatedDays;
  const TransferSuggestion({
    required this.student,
    required this.suggestedSince,
    required this.isolatedDays,
  });
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// [students] طلاب نشطين؛ اللي عندهم `groupSince` بالفعل بيتخطّوا. [minOthers] أقل عدد
/// طلاب تانيين في المجموعة (موجودين وقت اليوم) عشان اليوم "المنفرد" يتعدّ دليل.
List<TransferSuggestion> suggestTransfers({
  required List<Student> students,
  required List<Attendance> attendance,
  int minOthers = 2,
}) {
  // سجلات الحضور الحقيقية فقط (بدون الضيف) لكل طالب.
  final daysByStudent = <int, Set<DateTime>>{};
  for (final a in attendance) {
    if (guestGroupIdOf(a) != null) continue;
    (daysByStudent[a.studentId] ??= <DateTime>{}).add(_day(a.date));
  }

  final byGroup = <int, List<Student>>{};
  for (final s in students) {
    if (s.id == null || s.isArchived) continue;
    (byGroup[s.groupId] ??= []).add(s);
  }

  final out = <TransferSuggestion>[];
  for (final members in byGroup.values) {
    if (members.length < minOthers + 1) continue;
    // كام عضو من المجموعة ليه سجل في كل يوم.
    final countPerDay = <DateTime, int>{};
    for (final m in members) {
      for (final d in daysByStudent[m.id] ?? const <DateTime>{}) {
        countPerDay[d] = (countPerDay[d] ?? 0) + 1;
      }
    }
    for (final s in members) {
      if (s.groupSince != null) continue;
      final myDays = (daysByStudent[s.id] ?? const <DateTime>{}).toList()
        ..sort();
      if (myDays.isEmpty) continue;
      final isolated = <DateTime>[];
      for (final d in myDays) {
        if (countPerDay[d] != 1) continue;
        // لازم يكون فيه طلاب تانيين موجودين في المجموعة وقتها (انضموا قبل اليوم ده).
        final others = members.where((o) {
          if (o.id == s.id) return false;
          final start = o.attendanceStart ?? o.createdAt;
          return start == null || !_day(start).isAfter(d);
        }).length;
        if (others >= minOthers) isolated.add(d);
      }
      if (isolated.isEmpty) continue;
      final last = isolated.last;
      DateTime? firstAfter;
      for (final d in myDays) {
        if (d.isAfter(last)) {
          firstAfter = d;
          break;
        }
      }
      out.add(TransferSuggestion(
        student: s,
        suggestedSince: firstAfter ?? DateTime(last.year, last.month, last.day + 1),
        isolatedDays: isolated.length,
      ));
    }
  }
  out.sort((a, b) => b.isolatedDays.compareTo(a.isolatedDays));
  return out;
}
