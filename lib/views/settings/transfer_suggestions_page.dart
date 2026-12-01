// lib/views/settings/transfer_suggestions_page.dart
//
// spec 060 — «الطلاب المنقولين»: يقترح تاريخ نقل لطلاب اتنقلوا بين مجموعات قبل ما التطبيق
// يسجّل التاريخ ده، والمدرس يراجع ويعدّل ويوافق دفعة واحدة. الاقتراح تخمين من الحضور
// (راجع utils/transfer_suggestions.dart) فمفيش حاجة بتتطبّق من غير موافقته.
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:active_class/config/theme.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/models/group_model.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/utils/transfer_suggestions.dart';
import 'package:active_class/widgets/app_chrome.dart';

class TransferSuggestionsPage extends StatefulWidget {
  const TransferSuggestionsPage({super.key});

  @override
  State<TransferSuggestionsPage> createState() =>
      _TransferSuggestionsPageState();
}

class _TransferSuggestionsPageState extends State<TransferSuggestionsPage> {
  bool _loading = true;
  bool _applying = false;
  List<TransferSuggestion> _items = [];
  final Map<int, DateTime> _dates = {}; // تاريخ معدّل لكل طالب
  final Set<int> _selected = {};
  Map<int, String> _groupNames = {};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() => _loading = true);
    try {
      final db = DatabaseService();
      final students = (await db.getAllStudents()).where((s) => !s.isArchived).toList();
      final attendance = await db.getAllAttendance();
      final groups = await db.getAllGroups();
      final items = suggestTransfers(students: students, attendance: attendance);
      if (!mounted) return;
      setState(() {
        _groupNames = {for (final Group g in groups) if (g.id != null) g.id!: g.name};
        _items = items;
        _dates.clear();
        _selected
          ..clear()
          ..addAll(items.map((e) => e.student.id!));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ToastHelper.error('تعذّر الفحص: $e');
    }
  }

  DateTime _dateOf(TransferSuggestion s) =>
      _dates[s.student.id!] ?? s.suggestedSince;

  Future<void> _pickDate(TransferSuggestion s) async {
    final p = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDate: _dateOf(s),
    );
    if (p != null && mounted) setState(() => _dates[s.student.id!] = p);
  }

  Future<void> _apply() async {
    final chosen = _items.where((e) => _selected.contains(e.student.id)).toList();
    if (chosen.isEmpty) return;
    setState(() => _applying = true);
    try {
      final db = DatabaseService();
      for (final s in chosen) {
        final d = _dateOf(s);
        await db.updateStudent(s.student
            .copyWith(groupSince: DateTime(d.year, d.month, d.day)));
      }
      if (Get.isRegistered<StudentController>()) {
        await Get.find<StudentController>().loadAllStudents();
      }
      ToastHelper.success('اتسجّل تاريخ النقل لـ${chosen.length} طالب');
      await _scan();
    } catch (e) {
      ToastHelper.error('حصل خطأ: $e');
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.page,
      appBar: buildBoardAppBar(context, title: 'الطلاب المنقولين'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'مفيش طلاب باين إنهم اتنقلوا من غير تاريخ نقل.\n'
                      'لو طالب اتنقل ومش ظاهر هنا، افتح تعديله واضبط «في المجموعة دي من».',
                      textAlign: TextAlign.center,
                      style: AppType.body.copyWith(color: t.inkSoft),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                  children: [
                    Text(
                      'الطلاب دول عندهم أيام حضور كانوا فيها الوحيدين من مجموعتهم الحالية، '
                      'يعني غالبًا اتنقلوا. التاريخ المقترح تخمين من الحضور: راجعه وعدّله، '
                      'وشيل علامة اللي مش صح.',
                      style: AppType.caption.copyWith(color: t.inkSoft),
                    ),
                    const SizedBox(height: 12),
                    for (final s in _items) _tile(t, s),
                  ],
                ),
      bottomNavigationBar: _items.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed:
                      _applying || _selected.isEmpty ? null : _apply,
                  icon: _applying
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check_rounded),
                  label: Text('سجّل تاريخ النقل (${_selected.length})'),
                ),
              ),
            ),
    );
  }

  Widget _tile(AppTokens t, TransferSuggestion s) {
    final id = s.student.id!;
    final on = _selected.contains(id);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: t.line),
      ),
      child: CheckboxListTile(
        value: on,
        onChanged: (v) => setState(() {
          if (v == true) {
            _selected.add(id);
          } else {
            _selected.remove(id);
          }
        }),
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(s.student.name,
            style: AppType.label.copyWith(color: t.ink)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_groupNames[s.student.groupId] ?? ''} — ${s.isolatedDays} يوم حضور منفرد',
              style: AppType.caption.copyWith(color: t.inkSoft),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => _pickDate(s),
                icon: const Icon(Icons.event_rounded, size: 16),
                label: Text('نُقل من ${FormatHelper.formatDate(_dateOf(s))}'),
                style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
